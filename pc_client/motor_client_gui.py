"""PC Client GUI for Arty A7-35T UDP/Ethernet DC Motor Controller (TTCS2).

Features:
- UDP binary control protocol (port 5005) + Raw UDP Echo tester (port 5006)
- Direction control (FWD / STOP / REV) + PWM Duty slider (0..100%)
- Hardware Watchdog configuration, Auto-Heartbeat, Fault Clear, Fault Injection tests
- Live FPGA hardware status LEDs (LD4..LD7 + Reversing pause indicator)
- Real-time Matplotlib RTT (ms) chart + TX/ACK/Loss/Min/Avg/Max statistics
- CSV session logger (logs/motor_log_YYYYMMDD_HHMMSS.csv)
"""

from collections import deque
import csv
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
import socket
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk
from typing import Callable, Optional, Tuple

from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg
from matplotlib.figure import Figure

from protocol import (
    ACK_OK,
    CMD_CLEAR_FAULT,
    CMD_FLAG_ALLOW_DUP,
    CMD_FLAG_WDT_EN,
    CMD_GET_STATUS,
    CMD_HEARTBEAT,
    CMD_NAMES,
    CMD_PING,
    CMD_SET_MOTOR,
    CMD_SET_WDT,
    CMD_STOP,
    DEFAULT_CTRL_PORT,
    DEFAULT_ECHO_PORT,
    DEFAULT_FPGA_IP,
    DIR_FWD,
    DIR_NAMES,
    DIR_REV,
    DIR_STOP,
    WDT_DEFAULT_MS,
    WDT_MAX_MS,
    WDT_MIN_MS,
    AckPacket,
    CommandPacket,
    unpack_ack,
)


@dataclass
class TxResult:
    ok: bool
    seq: int
    cmd: int
    rtt_ms: Optional[float]
    ack: Optional[AckPacket]
    error: str = ""


class MotorUDPClient:
    """Thread-safe synchronous UDP client for the FPGA motor controller."""

    def __init__(
        self,
        target_ip: str = DEFAULT_FPGA_IP,
        ctrl_port: int = DEFAULT_CTRL_PORT,
        echo_port: int = DEFAULT_ECHO_PORT,
        timeout_s: float = 0.5,
    ) -> None:
        self.target_ip = target_ip
        self.ctrl_port = ctrl_port
        self.echo_port = echo_port
        self.timeout_s = timeout_s

        self._lock = threading.Lock()
        self._sock: Optional[socket.socket] = None
        self._seq = 0
        self.last_seq_sent = 0

        self.tx_count = 0
        self.ack_count = 0
        self.timeout_count = 0
        self.rtt_history: deque[float] = deque(maxlen=200)

    def connect(self, target_ip: str, ctrl_port: int, echo_port: int) -> None:
        with self._lock:
            self.target_ip = target_ip
            self.ctrl_port = ctrl_port
            self.echo_port = echo_port
            self._close_locked()
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.settimeout(self.timeout_s)
            self._sock = s

    def _close_locked(self) -> None:
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
            self._sock = None

    def close(self) -> None:
        with self._lock:
            self._close_locked()

    def reset_stats(self) -> None:
        with self._lock:
            self.tx_count = 0
            self.ack_count = 0
            self.timeout_count = 0
            self.rtt_history.clear()

    def send_command(
        self,
        cmd: int,
        direction: int = DIR_STOP,
        duty: int = 0,
        flags: int = CMD_FLAG_WDT_EN,
        wdt_ms: int = 0,
        *,
        reuse_last_seq: bool = False,
        corrupt_crc: bool = False,
        raw_override: Optional[bytes] = None,
    ) -> TxResult:
        with self._lock:
            if self._sock is None:
                s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                s.settimeout(self.timeout_s)
                self._sock = s

            if reuse_last_seq and self.last_seq_sent > 0:
                seq = self.last_seq_sent
            else:
                self._seq = (self._seq + 1) & 0xFFFFFFFF
                if self._seq == 0:
                    self._seq = 1
                seq = self._seq
            self.last_seq_sent = seq

            if raw_override is not None:
                payload = raw_override
            else:
                pkt = CommandPacket(
                    cmd=cmd,
                    seq=seq,
                    direction=direction,
                    duty=duty,
                    flags=flags,
                    wdt_ms=wdt_ms,
                )
                payload = pkt.pack(corrupt_crc=corrupt_crc)

            self.tx_count += 1
            t0 = time.perf_counter()
            try:
                self._sock.sendto(payload, (self.target_ip, self.ctrl_port))
                while True:
                    resp, _ = self._sock.recvfrom(2048)
                    t1 = time.perf_counter()
                    rtt_ms = (t1 - t0) * 1000.0
                    try:
                        ack = unpack_ack(resp)
                    except ValueError as exc:
                        return TxResult(False, seq, cmd, rtt_ms, None, str(exc))
                    # Ignore stale ACKs from previous timed-out sequences if a fresh one is waiting
                    if raw_override is None and ack.seq != seq and (t1 - t0) < self.timeout_s:
                        continue
                    self.ack_count += 1
                    self.rtt_history.append(rtt_ms)
                    return TxResult(True, seq, cmd, rtt_ms, ack)
            except socket.timeout:
                self.timeout_count += 1
                return TxResult(False, seq, cmd, None, None, "TIMEOUT (no ACK)")
            except OSError as exc:
                self.timeout_count += 1
                return TxResult(False, seq, cmd, None, None, f"Socket error: {exc}")

    def send_raw_echo(self, message: bytes) -> Tuple[bool, Optional[float], bytes, str]:
        """Test the raw UDP echo listener on port 5006."""
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(self.timeout_s)
        try:
            t0 = time.perf_counter()
            s.sendto(message, (self.target_ip, self.echo_port))
            data, _ = s.recvfrom(2048)
            rtt_ms = (time.perf_counter() - t0) * 1000.0
            if data == message:
                return True, rtt_ms, data, ""
            return False, rtt_ms, data, "Echo payload mismatch"
        except socket.timeout:
            return False, None, b"", "Echo timeout"
        except OSError as exc:
            return False, None, b"", str(exc)
        finally:
            s.close()


class MotorClientApp:
    def __init__(self, root: tk.Tk) -> None:
        self.root = root
        self.root.title("Arty A7-35T FPGA UDP Motor Controller — TTCS2")
        self.root.geometry("1120x740")
        self.root.minsize(980, 660)

        self.client = MotorUDPClient()
        self.target_dir = DIR_STOP
        self.heartbeat_running = False
        self._hb_after_id: Optional[str] = None
        self._hb_in_flight = False
        self._csv_file = None
        self._csv_writer = None
        self._csv_path: Optional[Path] = None

        self._rtt_x: deque[int] = deque(maxlen=100)
        self._rtt_y: deque[float] = deque(maxlen=100)
        self._plot_idx = 0

        self._build_ui()
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)

    def _build_ui(self) -> None:
        style = ttk.Style()
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass

        # --- Top Connection Bar ---
        conn_frm = ttk.LabelFrame(self.root, text="Kết nối mạng Ethernet / UDP", padding=8)
        conn_frm.pack(fill="x", padx=10, pady=(8, 4))

        ttk.Label(conn_frm, text="FPGA IP:").pack(side="left")
        self.ip_var = tk.StringVar(value=DEFAULT_FPGA_IP)
        ttk.Entry(conn_frm, textvariable=self.ip_var, width=15).pack(side="left", padx=(4, 10))

        ttk.Label(conn_frm, text="Ctrl Port:").pack(side="left")
        self.ctrl_port_var = tk.StringVar(value=str(DEFAULT_CTRL_PORT))
        ttk.Entry(conn_frm, textvariable=self.ctrl_port_var, width=6).pack(side="left", padx=(4, 10))

        ttk.Label(conn_frm, text="Echo Port:").pack(side="left")
        self.echo_port_var = tk.StringVar(value=str(DEFAULT_ECHO_PORT))
        ttk.Entry(conn_frm, textvariable=self.echo_port_var, width=6).pack(side="left", padx=(4, 12))

        ttk.Button(conn_frm, text="Áp dụng", command=self._apply_connection).pack(side="left", padx=3)
        ttk.Button(conn_frm, text="Ping (5005)", command=self._cmd_ping).pack(side="left", padx=3)
        ttk.Button(conn_frm, text="UDP Echo (5006)", command=self._cmd_echo).pack(side="left", padx=3)
        ttk.Button(conn_frm, text="Đọc trạng thái", command=self._cmd_get_status).pack(side="left", padx=3)

        self.csv_btn_var = tk.StringVar(value="Bắt đầu ghi CSV")
        ttk.Button(conn_frm, textvariable=self.csv_btn_var, command=self._toggle_csv).pack(side="right", padx=4)

        # --- Main Two-Column Content ---
        main_pane = ttk.Frame(self.root)
        main_pane.pack(fill="both", expand=True, padx=10, pady=4)
        main_pane.columnconfigure(0, weight=0, minsize=380)
        main_pane.columnconfigure(1, weight=1)
        main_pane.rowconfigure(0, weight=1)

        left_col = ttk.Frame(main_pane)
        left_col.grid(row=0, column=0, sticky="nsew", padx=(0, 8))

        right_col = ttk.Frame(main_pane)
        right_col.grid(row=0, column=1, sticky="nsew")
        right_col.rowconfigure(1, weight=1)
        right_col.rowconfigure(2, weight=1)
        right_col.columnconfigure(0, weight=1)

        # --- Left 1: Motor Control ---
        ctrl_frm = ttk.LabelFrame(left_col, text="Điều khiển động cơ DC (PWM 20 kHz)", padding=10)
        ctrl_frm.pack(fill="x", pady=(0, 8))

        btn_row = ttk.Frame(ctrl_frm)
        btn_row.pack(fill="x", pady=(0, 10))
        self.btn_fwd = tk.Button(
            btn_row, text="CHẠY THUẬN\n(FWD)", bg="#2e7d32", fg="white",
            font=("Segoe UI", 10, "bold"), width=12, height=2,
            command=lambda: self._set_direction(DIR_FWD)
        )
        self.btn_fwd.pack(side="left", expand=True, fill="x", padx=2)

        self.btn_stop = tk.Button(
            btn_row, text="DỪNG KHẨN\n(STOP)", bg="#c62828", fg="white",
            font=("Segoe UI", 10, "bold"), width=12, height=2,
            command=self._cmd_stop
        )
        self.btn_stop.pack(side="left", expand=True, fill="x", padx=2)

        self.btn_rev = tk.Button(
            btn_row, text="CHẠY NGHỊCH\n(REV)", bg="#1565c0", fg="white",
            font=("Segoe UI", 10, "bold"), width=12, height=2,
            command=lambda: self._set_direction(DIR_REV)
        )
        self.btn_rev.pack(side="left", expand=True, fill="x", padx=2)

        duty_hdr = ttk.Frame(ctrl_frm)
        duty_hdr.pack(fill="x")
        ttk.Label(duty_hdr, text="Duty Cycle PWM:").pack(side="left")
        self.duty_var = tk.IntVar(value=0)
        self.duty_lbl = ttk.Label(duty_hdr, text="0%", font=("Segoe UI", 11, "bold"))
        self.duty_lbl.pack(side="right")

        self.duty_scale = ttk.Scale(
            ctrl_frm, from_=0, to=100, orient="horizontal",
            command=self._on_duty_slide
        )
        self.duty_scale.pack(fill="x", pady=6)
        self.duty_scale.bind("<ButtonRelease-1>", lambda _e: self._send_motor_if_running())

        preset_row = ttk.Frame(ctrl_frm)
        preset_row.pack(fill="x", pady=(2, 6))
        for val in (0, 25, 50, 75, 100):
            ttk.Button(
                preset_row, text=f"{val}%", width=5,
                command=lambda v=val: self._apply_duty_preset(v)
            ).pack(side="left", expand=True, padx=2)

        ttk.Button(ctrl_frm, text="Gửi lệnh điều khiển ngay", command=self._cmd_send_motor).pack(fill="x", pady=(4, 0))

        # --- Left 2: Watchdog & Safety ---
        wdt_frm = ttk.LabelFrame(left_col, text="Watchdog & Cơ chế an toàn", padding=10)
        wdt_frm.pack(fill="x", pady=(0, 8))

        self.wdt_en_var = tk.BooleanVar(value=True)
        ttk.Checkbutton(wdt_frm, text="Bật Hardware Watchdog (tự ngắt khi mất lệnh)", variable=self.wdt_en_var).pack(anchor="w")

        wdt_row = ttk.Frame(wdt_frm)
        wdt_row.pack(fill="x", pady=6)
        ttk.Label(wdt_row, text="Timeout (ms):").pack(side="left")
        self.wdt_ms_var = tk.StringVar(value=str(WDT_DEFAULT_MS))
        ttk.Entry(wdt_row, textvariable=self.wdt_ms_var, width=8).pack(side="left", padx=6)
        ttk.Button(wdt_row, text="Cập nhật WDT", command=self._cmd_set_wdt).pack(side="left", padx=4)

        hb_row = ttk.Frame(wdt_frm)
        hb_row.pack(fill="x", pady=4)
        ttk.Label(hb_row, text="Chu kỳ Heartbeat (ms):").pack(side="left")
        self.hb_ms_var = tk.StringVar(value="200")
        ttk.Entry(hb_row, textvariable=self.hb_ms_var, width=6).pack(side="left", padx=6)
        self.hb_btn_var = tk.StringVar(value="Bật Heartbeat")
        ttk.Button(hb_row, textvariable=self.hb_btn_var, command=self._toggle_heartbeat).pack(side="left", padx=4)

        fault_row = ttk.Frame(wdt_frm)
        fault_row.pack(fill="x", pady=(6, 2))
        ttk.Button(fault_row, text="Xóa lỗi WDT (CLEAR_FAULT)", command=self._cmd_clear_fault).pack(side="left", expand=True, fill="x", padx=2)
        ttk.Button(fault_row, text="Gửi Heartbeat 1 lần", command=self._cmd_heartbeat_once).pack(side="left", expand=True, fill="x", padx=2)

        # Fault Injection for Defense Demo
        inj_frm = ttk.LabelFrame(left_col, text="Kiểm thử lỗi giao thức (Demo bảo vệ)", padding=8)
        inj_frm.pack(fill="x", pady=(0, 8))
        inj_row = ttk.Frame(inj_frm)
        inj_row.pack(fill="x")
        ttk.Button(inj_row, text="Sai CRC", command=self._inject_bad_crc).pack(side="left", expand=True, fill="x", padx=2)
        ttk.Button(inj_row, text="Sai hướng (3)", command=self._inject_bad_dir).pack(side="left", expand=True, fill="x", padx=2)
        ttk.Button(inj_row, text="Gói trùng Seq", command=self._inject_dup_seq).pack(side="left", expand=True, fill="x", padx=2)

        # --- Left 3: Live FPGA LEDs & State ---
        led_frm = ttk.LabelFrame(left_col, text="Trạng thái phần cứng FPGA (LD4..LD7)", padding=10)
        led_frm.pack(fill="both", expand=True)

        self.led_labels: dict[str, tk.Label] = {}
        led_grid = ttk.Frame(led_frm)
        led_grid.pack(fill="x")
        led_defs = [
            ("active", "LD4: Active"),
            ("in1", "LD5: IN1 (Fwd)"),
            ("in2", "LD6: IN2 (Rev)"),
            ("fault", "LD7: WDT Fault"),
            ("rev", "Nghỉ đảo chiều"),
        ]
        for idx, (key, title) in enumerate(led_defs):
            lbl = tk.Label(
                led_grid, text=title, bg="#424242", fg="white",
                font=("Segoe UI", 8, "bold"), padx=6, pady=4, relief="ridge"
            )
            lbl.grid(row=idx // 3, column=idx % 3, sticky="ew", padx=3, pady=3)
            led_grid.columnconfigure(idx % 3, weight=1)
            self.led_labels[key] = lbl

        self.fpga_state_var = tk.StringVar(value="FPGA: Chưa nhận dữ liệu | RX OK: 0 | RX Err: 0")
        ttk.Label(led_frm, textvariable=self.fpga_state_var, font=("Consolas", 9)).pack(anchor="w", pady=(8, 0))

        # --- Right 1: Statistics Bar ---
        stat_frm = ttk.LabelFrame(right_col, text="Thống kê truyền thông UDP / RTT", padding=8)
        stat_frm.grid(row=0, column=0, sticky="ew", pady=(0, 6))

        self.stat_var = tk.StringVar(value="TX: 0 | ACK: 0 | Loss: 0.0% | Last: - ms | Min: - | Avg: - | Max: -")
        ttk.Label(stat_frm, textvariable=self.stat_var, font=("Consolas", 10, "bold")).pack(side="left")
        ttk.Button(stat_frm, text="Reset thống kê", command=self._reset_stats).pack(side="right")

        # --- Right 2: Real-Time RTT Matplotlib Chart ---
        plot_frm = ttk.LabelFrame(right_col, text="Đồ thị độ trễ RTT thời gian thực (ms)", padding=4)
        plot_frm.grid(row=1, column=0, sticky="nsew", pady=(0, 6))

        self.fig = Figure(figsize=(6.2, 3.0), dpi=96)
        self.ax = self.fig.add_subplot(111)
        self.ax.set_xlabel("Gói tin #")
        self.ax.set_ylabel("RTT (ms)")
        self.ax.grid(True, linestyle="--", alpha=0.4)
        (self.rtt_line,) = self.ax.plot([], [], color="#1565c0", linewidth=1.6, marker="o", markersize=3)
        self.fig.tight_layout()

        self.canvas = FigureCanvasTkAgg(self.fig, master=plot_frm)
        self.canvas.get_tk_widget().pack(fill="both", expand=True)

        # --- Right 3: Event Log ---
        log_frm = ttk.LabelFrame(right_col, text="Nhật ký giao tiếp", padding=4)
        log_frm.grid(row=2, column=0, sticky="nsew")

        self.log_text = tk.Text(log_frm, height=10, font=("Consolas", 9), state="disabled", wrap="none")
        scroll_y = ttk.Scrollbar(log_frm, orient="vertical", command=self.log_text.yview)
        self.log_text.configure(yscrollcommand=scroll_y.set)
        self.log_text.pack(side="left", fill="both", expand=True)
        scroll_y.pack(side="right", fill="y")

    def _log(self, msg: str) -> None:
        ts = datetime.now().strftime("%H:%M:%S.%f")[:-3]
        self.log_text.configure(state="normal")
        self.log_text.insert("end", f"[{ts}] {msg}\n")
        self.log_text.see("end")
        self.log_text.configure(state="disabled")

    def _apply_connection(self) -> None:
        try:
            ip = self.ip_var.get().strip()
            cport = int(self.ctrl_port_var.get().strip())
            eport = int(self.echo_port_var.get().strip())
            self.client.connect(ip, cport, eport)
            self._log(f"Đã cấu hình đích {ip} (CTRL:{cport}, ECHO:{eport})")
        except ValueError:
            messagebox.showerror("Lỗi cổng", "Cổng UDP phải là số nguyên hợp lệ.")

    def _on_duty_slide(self, value: str) -> None:
        v = int(round(float(value)))
        self.duty_var.set(v)
        self.duty_lbl.configure(text=f"{v}%")

    def _apply_duty_preset(self, val: int) -> None:
        self.duty_scale.set(val)
        self.duty_var.set(val)
        self.duty_lbl.configure(text=f"{val}%")
        if self.target_dir != DIR_STOP:
            self._cmd_send_motor()

    def _set_direction(self, d: int) -> None:
        self.target_dir = d
        if d != DIR_STOP and self.duty_var.get() == 0:
            self._apply_duty_preset(25)
            return
        self._cmd_send_motor()

    def _send_motor_if_running(self) -> None:
        if self.target_dir != DIR_STOP:
            self._cmd_send_motor()

    def _current_flags(self) -> int:
        return CMD_FLAG_WDT_EN if self.wdt_en_var.get() else 0

    def _dispatch_async(self, fn: Callable[[], TxResult], on_done: Optional[Callable[[], None]] = None) -> None:
        def worker() -> None:
            try:
                res = fn()
                self.root.after(0, lambda r=res: self._handle_tx_result(r))
            finally:
                if on_done is not None:
                    self.root.after(0, on_done)

        threading.Thread(target=worker, daemon=True).start()

    def _cmd_ping(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_PING, flags=self._current_flags()))

    def _cmd_get_status(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_GET_STATUS, flags=self._current_flags()))

    def _cmd_stop(self) -> None:
        self._apply_connection_silent()
        self.target_dir = DIR_STOP
        self.duty_scale.set(0)
        self.duty_var.set(0)
        self.duty_lbl.configure(text="0%")
        self._dispatch_async(lambda: self.client.send_command(CMD_STOP, flags=self._current_flags()))

    def _cmd_send_motor(self) -> None:
        self._apply_connection_silent()
        d = self.target_dir
        duty = self.duty_var.get()
        flags = self._current_flags()
        self._dispatch_async(lambda: self.client.send_command(CMD_SET_MOTOR, direction=d, duty=duty, flags=flags))

    def _cmd_set_wdt(self) -> None:
        self._apply_connection_silent()
        try:
            ms = int(self.wdt_ms_var.get().strip())
        except ValueError:
            messagebox.showerror("Lỗi tham số", "WDT timeout phải là số nguyên (ms).")
            return
        if not (WDT_MIN_MS <= ms <= WDT_MAX_MS):
            messagebox.showwarning("Phạm vi", f"WDT timeout nằm trong {WDT_MIN_MS}..{WDT_MAX_MS} ms.")
            return
        flags = self._current_flags()
        self._dispatch_async(lambda: self.client.send_command(CMD_SET_WDT, flags=flags, wdt_ms=ms))

    def _cmd_clear_fault(self) -> None:
        self._apply_connection_silent()
        self.target_dir = DIR_STOP
        self._dispatch_async(lambda: self.client.send_command(CMD_CLEAR_FAULT, flags=self._current_flags()))

    def _cmd_heartbeat_once(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_HEARTBEAT, flags=self._current_flags()))

    def _cmd_echo(self) -> None:
        self._apply_connection_silent()
        msg = f"TTCS2_ECHO_{int(time.time() * 1000)}".encode("ascii")

        def worker() -> None:
            ok, rtt, data, err = self.client.send_raw_echo(msg)
            if ok:
                self.root.after(0, lambda: self._log(f"UDP ECHO (5006) OK | RTT={rtt:.3f} ms | '{data.decode('ascii', 'ignore')}'"))
            else:
                self.root.after(0, lambda: self._log(f"UDP ECHO (5006) FAIL | {err}"))

        threading.Thread(target=worker, daemon=True).start()

    def _inject_bad_crc(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_PING, corrupt_crc=True))

    def _inject_bad_dir(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_SET_MOTOR, direction=3, duty=50))

    def _inject_dup_seq(self) -> None:
        self._apply_connection_silent()
        self._dispatch_async(lambda: self.client.send_command(CMD_PING, reuse_last_seq=True))

    def _apply_connection_silent(self) -> None:
        try:
            ip = self.ip_var.get().strip()
            cport = int(self.ctrl_port_var.get().strip())
            eport = int(self.echo_port_var.get().strip())
            if (ip != self.client.target_ip) or (cport != self.client.ctrl_port) or (eport != self.client.echo_port):
                self.client.connect(ip, cport, eport)
        except ValueError:
            pass

    def _toggle_heartbeat(self) -> None:
        if self.heartbeat_running:
            self.heartbeat_running = False
            if self._hb_after_id is not None:
                self.root.after_cancel(self._hb_after_id)
                self._hb_after_id = None
            self.hb_btn_var.set("Bật Heartbeat")
            self._log("Đã tắt Auto-Heartbeat (nếu WDT bật, động cơ sẽ tự ngắt sau timeout).")
        else:
            try:
                period = int(self.hb_ms_var.get().strip())
                if period < 50:
                    raise ValueError
            except ValueError:
                messagebox.showerror("Lỗi", "Chu kỳ Heartbeat phải >= 50 ms.")
                return
            self.heartbeat_running = True
            self.hb_btn_var.set("Tắt Heartbeat")
            self._log(f"Đã bật Auto-Heartbeat mỗi {period} ms.")
            self._heartbeat_tick()

    def _heartbeat_tick(self) -> None:
        if not self.heartbeat_running:
            return
        if not self._hb_in_flight:
            self._hb_in_flight = True
            self._apply_connection_silent()
            self._dispatch_async(
                lambda: self.client.send_command(CMD_HEARTBEAT, flags=self._current_flags()),
                on_done=lambda: setattr(self, "_hb_in_flight", False),
            )
        try:
            period = max(50, int(self.hb_ms_var.get().strip()))
        except ValueError:
            period = 200
        self._hb_after_id = self.root.after(period, self._heartbeat_tick)

    def _handle_tx_result(self, res: TxResult) -> None:
        cmd_name = CMD_NAMES.get(res.cmd, f"0x{res.cmd:02X}")
        if res.ok and res.ack is not None:
            ack = res.ack
            assert res.rtt_ms is not None
            self._update_leds(ack)
            self._update_plot(res.rtt_ms)
            self._log(
                f"SEQ={res.seq:<5d} {cmd_name:<11s} -> {ack.status_name:<17s} | "
                f"RTT={res.rtt_ms:6.3f} ms | Dir={ack.dir_name} Duty={ack.cur_duty}% "
                f"WDT={ack.wdt_ms}ms Fault={int(ack.wdt_fault)}"
            )
            self._write_csv_row(res, ack)
        else:
            self._log(f"SEQ={res.seq:<5d} {cmd_name:<11s} -> FAIL ({res.error})")
            self._write_csv_row(res, None)

        self._update_stats()

    def _update_leds(self, ack: AckPacket) -> None:
        self.led_labels["active"].configure(bg="#2e7d32" if ack.motor_active else "#424242")
        self.led_labels["in1"].configure(bg="#1976d2" if ack.in1 else "#424242")
        self.led_labels["in2"].configure(bg="#7b1fa2" if ack.in2 else "#424242")
        self.led_labels["fault"].configure(bg="#d32f2f" if ack.wdt_fault else "#424242")
        self.led_labels["rev"].configure(bg="#ef6c00" if ack.reversing else "#424242")

        self.fpga_state_var.set(
            f"FPGA: Dir={ack.dir_name} | Duty={ack.cur_duty}% | WDT={'ON' if ack.wdt_en else 'OFF'}({ack.wdt_ms}ms) "
            f"| RX OK: {ack.rx_ok_cnt} | RX Err: {ack.rx_err_cnt}"
        )

    def _update_stats(self) -> None:
        tx = self.client.tx_count
        ack = self.client.ack_count
        loss = ((tx - ack) / tx * 100.0) if tx > 0 else 0.0
        rtts = list(self.client.rtt_history)
        if rtts:
            last_r = rtts[-1]
            min_r = min(rtts)
            avg_r = sum(rtts) / len(rtts)
            max_r = max(rtts)
            self.stat_var.set(
                f"TX: {tx} | ACK: {ack} | Loss: {loss:.1f}% | "
                f"Last: {last_r:.2f} ms | Min: {min_r:.2f} | Avg: {avg_r:.2f} | Max: {max_r:.2f}"
            )
        else:
            self.stat_var.set(f"TX: {tx} | ACK: {ack} | Loss: {loss:.1f}% | Last: - ms | Min: - | Avg: - | Max: -")

    def _update_plot(self, rtt_ms: float) -> None:
        self._plot_idx += 1
        self._rtt_x.append(self._plot_idx)
        self._rtt_y.append(rtt_ms)
        self.rtt_line.set_data(list(self._rtt_x), list(self._rtt_y))
        self.ax.relim()
        self.ax.autoscale_view()
        self.canvas.draw_idle()

    def _reset_stats(self) -> None:
        self.client.reset_stats()
        self._rtt_x.clear()
        self._rtt_y.clear()
        self._plot_idx = 0
        self.rtt_line.set_data([], [])
        self.ax.relim()
        self.ax.autoscale_view()
        self.canvas.draw_idle()
        self._update_stats()
        self._log("Đã đặt lại số liệu thống kê & đồ thị RTT.")

    def _toggle_csv(self) -> None:
        if self._csv_file is not None:
            self._csv_file.close()
            self._csv_file = None
            self._csv_writer = None
            self.csv_btn_var.set("Bắt đầu ghi CSV")
            self._log(f"Đã lưu file log CSV: {self._csv_path}")
        else:
            log_dir = Path(__file__).resolve().parent / "logs"
            log_dir.mkdir(parents=True, exist_ok=True)
            fname = datetime.now().strftime("motor_log_%Y%m%d_%H%M%S.csv")
            self._csv_path = log_dir / fname
            self._csv_file = open(self._csv_path, "w", newline="", encoding="utf-8")
            self._csv_writer = csv.writer(self._csv_file)
            self._csv_writer.writerow([
                "timestamp", "seq", "cmd", "ok", "status", "rtt_ms",
                "cur_dir", "cur_duty", "wdt_fault", "motor_active", "wdt_ms", "rx_ok_cnt", "rx_err_cnt"
            ])
            self.csv_btn_var.set("Dừng ghi CSV")
            self._log(f"Đang ghi nhật ký vào: {self._csv_path}")

    def _write_csv_row(self, res: TxResult, ack: Optional[AckPacket]) -> None:
        if self._csv_writer is None:
            return
        self._csv_writer.writerow([
            datetime.now().isoformat(timespec="milliseconds"),
            res.seq,
            CMD_NAMES.get(res.cmd, res.cmd),
            int(res.ok),
            ack.status_name if ack else res.error,
            f"{res.rtt_ms:.3f}" if res.rtt_ms is not None else "",
            ack.dir_name if ack else "",
            ack.cur_duty if ack else "",
            int(ack.wdt_fault) if ack else "",
            int(ack.motor_active) if ack else "",
            ack.wdt_ms if ack else "",
            ack.rx_ok_cnt if ack else "",
            ack.rx_err_cnt if ack else "",
        ])
        assert self._csv_file is not None
        self._csv_file.flush()

    def _on_close(self) -> None:
        self.heartbeat_running = False
        if self._hb_after_id is not None:
            self.root.after_cancel(self._hb_after_id)
        if self._csv_file is not None:
            self._csv_file.close()
        self.client.close()
        self.root.destroy()


def main() -> None:
    root = tk.Tk()
    MotorClientApp(root)
    root.mainloop()


if __name__ == "__main__":
    main()
