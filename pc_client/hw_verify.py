"""Automated Hardware-in-the-Loop (HIL) Verification & RTT Benchmark Tool.

Tests all scenarios required by BAN KE HOACH TTCS2 on the real Arty A7-35T kit
(default IP 192.168.1.10) or locally against fpga_mock_server.py (127.0.0.1):
  Stage A: Raw UDP Echo (port 5006) & Binary Ping / Status (port 5005)
  Stage B: Protocol validation (bad len, magic, version, CRC, cmd, param, dup seq)
  Stage C: Motor direction (FWD/REV/STOP), duty changes, safe 150ms reversal pause
  Stage D: Hardware Watchdog timeout -> fault latch -> rejection -> fault clear
  Stage E: High-speed RTT & ACK rate benchmark + CSV report export
"""

import argparse
import csv
from datetime import datetime
from pathlib import Path
import sys
import time
from typing import List

from motor_client_gui import MotorUDPClient
from protocol import (
    ACK_OK,
    CMD_CLEAR_FAULT,
    CMD_FLAG_ALLOW_DUP,
    CMD_FLAG_WDT_EN,
    CMD_GET_STATUS,
    CMD_HEARTBEAT,
    CMD_PING,
    CMD_SET_MOTOR,
    CMD_SET_WDT,
    CMD_STOP,
    DEFAULT_CTRL_PORT,
    DEFAULT_ECHO_PORT,
    DEFAULT_FPGA_IP,
    DIR_FWD,
    DIR_REV,
    DIR_STOP,
    ERR_BAD_CMD,
    ERR_BAD_CRC,
    ERR_BAD_LEN,
    ERR_BAD_MAGIC,
    ERR_BAD_PARAM,
    ERR_BAD_VERSION,
    ERR_DUPLICATE_SEQ,
    ERR_WDT_FAULT,
    WDT_DEFAULT_MS,
    CommandPacket,
)


def percentile(sorted_vals: List[float], pct: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = min(len(sorted_vals) - 1, max(0, int(round((pct / 100.0) * (len(sorted_vals) - 1)))))
    return sorted_vals[idx]


class Verifier:
    def __init__(self, ip: str, ctrl_port: int, echo_port: int, timeout_s: float) -> None:
        self.client = MotorUDPClient(ip, ctrl_port, echo_port, timeout_s=timeout_s)
        self.client.connect(ip, ctrl_port, echo_port)
        self.passed = 0
        self.failed = 0

    def check(self, cond: bool, name: str, detail: str = "") -> bool:
        if cond:
            self.passed += 1
            print(f"  [PASS] {name}" + (f" ({detail})" if detail else ""))
        else:
            self.failed += 1
            print(f"  [FAIL] {name}" + (f" ({detail})" if detail else ""))
        return cond

    def close(self) -> None:
        # Ensure motor is safely stopped and WDT restored before exit
        try:
            self.client.send_command(CMD_CLEAR_FAULT, flags=CMD_FLAG_WDT_EN)
            self.client.send_command(CMD_SET_WDT, flags=CMD_FLAG_WDT_EN, wdt_ms=WDT_DEFAULT_MS)
            self.client.send_command(CMD_STOP, flags=CMD_FLAG_WDT_EN)
        except Exception:
            pass
        self.client.close()

    def run_all(self, bench_count: int, safe_duty: int, skip_motor: bool) -> int:
        print("=" * 68)
        print(f" TTCS2 Arty A7-35T Hardware Verification -> {self.client.target_ip}:{self.client.ctrl_port}")
        print("=" * 68)

        # --- Stage A: Connectivity & Echo ---
        print("\n[Stage A] Network Connectivity & Raw UDP Echo")
        ok_echo, rtt_echo, _, err_echo = self.client.send_raw_echo(b"TTCS2_ARTY35_ECHO_CHECK")
        if not self.check(ok_echo, "Raw UDP Echo (port 5006)", f"RTT={rtt_echo:.3f} ms" if ok_echo and rtt_echo is not None else err_echo):
            print("\n[!] Khong ket noi duoc toi board FPGA. Hay kiem tra:")
            print("    1. Board da nap bitstream + ELF va dang chay (xem UART 115200).")
            print("    2. Cap Ethernet da cam va den Link tren cong RJ45 sang.")
            print("    3. Card Ethernet PC da dat IP tinh 192.168.1.100 / 255.255.255.0.")
            return 1

        r_ping = self.client.send_command(CMD_PING, flags=CMD_FLAG_WDT_EN)
        self.check(r_ping.ok and r_ping.ack is not None and r_ping.ack.status == ACK_OK,
                   "Binary CMD_PING (port 5005)",
                   f"RTT={r_ping.rtt_ms:.3f} ms" if r_ping.ok and r_ping.rtt_ms is not None else r_ping.error)

        # Clear any stale fault before starting tests
        self.client.send_command(CMD_CLEAR_FAULT, flags=CMD_FLAG_WDT_EN)
        self.client.send_command(CMD_SET_WDT, flags=CMD_FLAG_WDT_EN, wdt_ms=2000)

        # --- Stage B: Protocol Error Handling ---
        print("\n[Stage B] Protocol Validation & Duplicate Sequence Filter")
        r = self.client.send_command(CMD_PING, raw_override=b"\x4d\x43\x01\x01")
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_LEN, "Reject BAD_LEN (4 bytes)")

        r = self.client.send_command(CMD_PING, raw_override=CommandPacket(CMD_PING, 9001, magic=0xBEEF).pack())
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_MAGIC, "Reject BAD_MAGIC (0xBEEF)")

        r = self.client.send_command(CMD_PING, raw_override=CommandPacket(CMD_PING, 9002, version=0x09).pack())
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_VERSION, "Reject BAD_VERSION (v9)")

        r = self.client.send_command(CMD_PING, corrupt_crc=True)
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_CRC, "Reject BAD_CRC")

        r = self.client.send_command(0xFE)
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_CMD, "Reject BAD_CMD (0xFE)")

        r = self.client.send_command(CMD_SET_MOTOR, direction=3, duty=25)
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_PARAM, "Reject invalid dir=3")

        r = self.client.send_command(CMD_SET_MOTOR, direction=DIR_FWD, duty=120)
        self.check(r.ok and r.ack is not None and r.ack.status == ERR_BAD_PARAM, "Reject duty=120 (>100%)")

        r1 = self.client.send_command(CMD_HEARTBEAT, flags=CMD_FLAG_WDT_EN)
        r2 = self.client.send_command(CMD_HEARTBEAT, flags=CMD_FLAG_WDT_EN, reuse_last_seq=True)
        self.check(r1.ok and r2.ok and r2.ack is not None and r2.ack.status == ERR_DUPLICATE_SEQ,
                   "Reject DUPLICATE_SEQ")

        r3 = self.client.send_command(CMD_HEARTBEAT, flags=CMD_FLAG_WDT_EN | CMD_FLAG_ALLOW_DUP, reuse_last_seq=True)
        self.check(r3.ok and r3.ack is not None and r3.ack.status == ACK_OK,
                   "Accept duplicate seq when ALLOW_DUP flag is set")

        # --- Stage C: Motor Control & Safe Reversal ---
        if not skip_motor:
            print(f"\n[Stage C] Motor Control (Safe Duty={safe_duty}%) & 150 ms Reversal Pause")
            r_fwd = self.client.send_command(CMD_SET_MOTOR, direction=DIR_FWD, duty=safe_duty, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_fwd.ok and r_fwd.ack is not None and r_fwd.ack.status == ACK_OK
                and r_fwd.ack.cur_dir == DIR_FWD and r_fwd.ack.cur_duty == safe_duty and r_fwd.ack.in1,
                f"Start FWD {safe_duty}% (LD4+LD5 ON)",
                f"in1={r_fwd.ack.in1 if r_fwd.ack else '?'} active={r_fwd.ack.motor_active if r_fwd.ack else '?'}"
            )
            time.sleep(0.25)

            # Direct reversal FWD -> REV must trigger non-blocking 150ms coast pause
            r_rev = self.client.send_command(CMD_SET_MOTOR, direction=DIR_REV, duty=safe_duty, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_rev.ok and r_rev.ack is not None and r_rev.ack.status == ACK_OK and r_rev.ack.reversing,
                "Direct FWD->REV enters 150ms safe coast pause immediately",
                f"RTT={r_rev.rtt_ms:.3f} ms, reversing={r_rev.ack.reversing if r_rev.ack else '?'}"
            )

            time.sleep(0.22)
            r_stat = self.client.send_command(CMD_GET_STATUS, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_stat.ok and r_stat.ack is not None and (not r_stat.ack.reversing)
                and r_stat.ack.cur_dir == DIR_REV and r_stat.ack.in2,
                f"After 220ms motor transitions cleanly to REV {safe_duty}% (LD4+LD6 ON)",
                f"in2={r_stat.ack.in2 if r_stat.ack else '?'} duty={r_stat.ack.cur_duty if r_stat.ack else '?'}%"
            )

            r_stop = self.client.send_command(CMD_STOP, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_stop.ok and r_stop.ack is not None and r_stop.ack.cur_dir == DIR_STOP and not r_stop.ack.motor_active,
                "CMD_STOP halts motor cleanly (LD4..LD6 OFF)"
            )

            # --- Stage D: Hardware Watchdog Timeout & Recovery ---
            print("\n[Stage D] Hardware Watchdog Timeout & Latching Fault Recovery")
            r_wdt = self.client.send_command(CMD_SET_WDT, flags=CMD_FLAG_WDT_EN, wdt_ms=300)
            self.check(r_wdt.ok and r_wdt.ack is not None and r_wdt.ack.status == ACK_OK, "Set WDT timeout = 300 ms")

            r_go = self.client.send_command(CMD_SET_MOTOR, direction=DIR_FWD, duty=safe_duty, flags=CMD_FLAG_WDT_EN)
            self.check(r_go.ok and r_go.ack is not None and r_go.ack.motor_active, f"Run FWD {safe_duty}% then stop sending")

            time.sleep(0.45)  # Exceed 300 ms WDT timeout
            r_chk = self.client.send_command(CMD_GET_STATUS, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_chk.ok and r_chk.ack is not None and r_chk.ack.wdt_fault and not r_chk.ack.motor_active,
                "WDT trips after 450ms -> LD7 ON & motor stopped automatically"
            )

            r_rej = self.client.send_command(CMD_SET_MOTOR, direction=DIR_FWD, duty=safe_duty, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_rej.ok and r_rej.ack is not None and r_rej.ack.status == ERR_WDT_FAULT,
                "Drive command rejected with ERR_WDT_FAULT while latched"
            )

            r_clr = self.client.send_command(CMD_CLEAR_FAULT, flags=CMD_FLAG_WDT_EN)
            self.check(
                r_clr.ok and r_clr.ack is not None and r_clr.ack.status == ACK_OK and not r_clr.ack.wdt_fault,
                "CMD_CLEAR_FAULT clears latched fault (LD7 OFF)"
            )
            self.client.send_command(CMD_SET_WDT, flags=CMD_FLAG_WDT_EN, wdt_ms=WDT_DEFAULT_MS)

        # --- Stage E: RTT & ACK Rate Benchmark ---
        print(f"\n[Stage E] RTT & ACK Benchmark ({bench_count} UDP packets)")
        rtts: List[float] = []
        ok_cnt = 0
        rows = []
        for idx in range(1, bench_count + 1):
            res = self.client.send_command(CMD_HEARTBEAT, flags=CMD_FLAG_WDT_EN)
            if res.ok and res.ack is not None and res.ack.status == ACK_OK and res.rtt_ms is not None:
                ok_cnt += 1
                rtts.append(res.rtt_ms)
                rows.append((idx, res.seq, 1, f"{res.rtt_ms:.4f}", res.ack.status_name))
            else:
                rows.append((idx, res.seq, 0, "", res.error))

        ack_rate = (ok_cnt / bench_count * 100.0) if bench_count > 0 else 0.0
        sorted_rtts = sorted(rtts)
        min_r = sorted_rtts[0] if sorted_rtts else 0.0
        avg_r = (sum(sorted_rtts) / len(sorted_rtts)) if sorted_rtts else 0.0
        p50_r = percentile(sorted_rtts, 50)
        p95_r = percentile(sorted_rtts, 95)
        p99_r = percentile(sorted_rtts, 99)
        max_r = sorted_rtts[-1] if sorted_rtts else 0.0

        self.check(ack_rate >= 99.0, f"ACK delivery rate >= 99.0%", f"{ok_cnt}/{bench_count} = {ack_rate:.2f}%")
        print(
            f"  [STAT] RTT (ms): min={min_r:.3f} | avg={avg_r:.3f} | "
            f"p50={p50_r:.3f} | p95={p95_r:.3f} | p99={p99_r:.3f} | max={max_r:.3f}"
        )

        # Save benchmark CSV for TTCS2 report
        log_dir = Path(__file__).resolve().parent / "logs"
        log_dir.mkdir(parents=True, exist_ok=True)
        csv_path = log_dir / datetime.now().strftime("hw_benchmark_%Y%m%d_%H%M%S.csv")
        with open(csv_path, "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["pkt_index", "seq", "ack_ok", "rtt_ms", "status"])
            w.writerows(rows)
        print(f"  [LOG ] Saved benchmark CSV -> {csv_path}")

        print("\n" + "=" * 68)
        print(f" SUMMARY: {self.passed} PASSED, {self.failed} FAILED")
        print("=" * 68)
        return 0 if self.failed == 0 else 2


def main() -> None:
    parser = argparse.ArgumentParser(description="TTCS2 Arty A7-35T Hardware Verification & Benchmark")
    parser.add_argument("--ip", default=DEFAULT_FPGA_IP, help=f"FPGA IP (default: {DEFAULT_FPGA_IP})")
    parser.add_argument("--ctrl-port", type=int, default=DEFAULT_CTRL_PORT)
    parser.add_argument("--echo-port", type=int, default=DEFAULT_ECHO_PORT)
    parser.add_argument("--bench-count", type=int, default=200, help="Number of UDP packets for RTT benchmark")
    parser.add_argument("--duty", type=int, default=25, help="Safe low duty cycle (%%) for motor test")
    parser.add_argument("--timeout", type=float, default=0.5, help="UDP socket timeout (s)")
    parser.add_argument("--skip-motor", action="store_true", help="Skip motor/WDT tests (network & protocol only)")
    args = parser.parse_args()

    v = Verifier(args.ip, args.ctrl_port, args.echo_port, args.timeout)
    try:
        rc = v.run_all(args.bench_count, args.duty, args.skip_motor)
    finally:
        v.close()
    sys.exit(rc)


if __name__ == "__main__":
    main()
