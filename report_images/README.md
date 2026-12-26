# Danh mục Ảnh Bằng Chứng Báo Cáo — Hệ thống Pure RTL (`TTCS_RTL`)

Thư mục này chứa trọn bộ **36 ảnh bằng chứng đã lọc và đánh số chuẩn (`01`..`36`)** phục vụ báo cáo đề tài thiết kế thuần phần cứng (**Pure RTL — Arty A7-35T**), hoàn toàn không dùng CPU/MicroBlaze hay thư viện mạng phần mềm. Các ảnh trùng lặp, lỗi thao tác hoặc bản nháp đã được chuyển vào `_duplicates/`.

## 1. Thiết kế RTL, Thực thi Vivado & Mô phỏng XSim (`01` .. `14`)

| STT | File | Công cụ / Góc chụp | Nội dung chứng minh trong báo cáo |
|---:|---|---|---|
| **01** | `01_vivado_rtl_schematic.png` | Vivado Elaborated Design | Sơ đồ khối RTL toàn mạch (`top_rtl_motor_eth`: `42 Cells, 31 I/O Ports, 1002 Nets`). |
| **02** | `02_vivado_io_package_ports.png` | Vivado I/O Planning | Sơ đồ chân chip Package & bảng 31 chân `I/O Ports` (`LVCMOS33`, Bank 14/15/35). |
| **03** | `03_vivado_impl_device.png` | Implemented Design → Device | Bản đồ bố trí vật lý trên die `xc7a35ticsg324-1L` (chiếm diện tích nhỏ gọn vùng `X0Y0/X0Y1/X1Y1`). |
| **04** | `04_vivado_summary_design_runs.png` | Project Summary + Design Runs | Tổng quan tài nguyên (`2,121 LUT / 10%`, `2,623 FF / 6%`, `1.5 BRAM / 3%`, `1 DSP / 1%`), `0.190 W`, `WNS +0.944 ns`, `0 Failed Nets`. |
| **05** | `05_vivado_utilization_hierarchy.png` | Implemented → Utilization | Chi tiết tài nguyên từng module (`u_rx_parser`, `u_tx_builder`, `u_motor_proto`, `u_motor_safety`, `async_fifo`). |
| **06** | `06_vivado_power_report.png` | Implemented → Power | Phân rã công suất tiêu thụ (`Total = 0.190 W`, Dynamic `0.128 W`, Static `0.062 W`, `Tj = 25.9°C`). |
| **07** | `07_vivado_timing_summary.png` | Implemented → Timing Summary | Đóng timing toàn mạch (`WNS = +0.944 ns`, `WHS = +0.059 ns`, `WPWS = +3.000 ns`, `0 / 8688` endpoints lỗi). |
| **08** | `08_vivado_clock_summary.png` | Implemented → Clock Summary | 3 miền xung nhịp (`sys_clk_pin 100 MHz`, `eth_rx_clk_pin 25 MHz`, `eth_tx_clk_pin 25 MHz`). |
| **09** | `09_vivado_clock_interaction.png` | Implemented → Clock Interaction | Ma trận kiểm chứng CDC sạch: nội miền `Clean/Timed` (MII RX `+6.842 ns`, MII TX `+18.737 ns`), liên miền `Async Groups`. |
| **10** | `10_vivado_wave_full_overview.png` | XSim Waveform (Overview) | Dạng sóng tổng quan `0 .. 732.46 µs` (`pass_cnt = 56`, `err_cnt = 0`). |
| **11** | `11_vivado_wave_arp_icmp_echo.png` | XSim Waveform (`0..62 µs`) | Bắt tay MII RX/TX cho gói **ARP**, **ICMP Ping** và **UDP Echo (5006)**. |
| **12** | `12_vivado_wave_proto_errors_6a_6j.png` | XSim Waveform (`35..165 µs`) | Giải mã cổng `5005` lọc đầy đủ mã lỗi `01..07` (`BAD_LEN`, `DUPLICATE_SEQ`, `BAD_MAGIC`, `BAD_VERSION`, `BAD_CRC`, `BAD_CMD`, `BAD_PARAM`). |
| **13** | `13_vivado_wave_reversal_150ms_deadtime.png` | XSim Waveform (`165..290 µs`) | `FWD 50%` → đảo chiều trực tiếp `REV` bật `stat_reversing=1` giữ nghỉ bảo vệ → cập nhật `REV 75%` → `STOP`. |
| **14** | `14_vivado_wave_wdt_btn0_frag.png` | XSim Waveform (`475..732 µs`) | Watchdog ngắt `wdt_fault_led=1` (`ack_status=08`), `CLEAR_FAULT`, giữ `btn0=1` chặn `SET_MOTOR`, và thả gói IPv4 phân mảnh `MF=1`. |

## 2. Cấu hình mạng PC, Nạp mạch & Kiểm chứng giao thức trên kit (`15` .. `23`)

| STT | File | Công cụ / Nguồn | Nội dung chứng minh trong báo cáo |
|---:|---|---|---|
| **15** | `15_pc_static_ip_config.png` | Windows Network Adapter | Cấu hình IP tĩnh phía PC (`192.168.1.100 / 255.255.255.0`) giao tiếp trực tiếp với FPGA (`192.168.1.10`). |
| **16** | `16_program_bitstream_rtl.png` | PowerShell (`program_rtl_arty35.bat`) | Nạp 1-click file `top_rtl_motor_eth.bit` qua Vivado `hw_server` thành công, phần cứng chạy tức thì. |
| **17** | `17_ping_and_arp_verify.png` | PowerShell (`ping`, `arp -a`) | `ping 192.168.1.10 -n 4` đạt `0% loss` (`TTL=64`), bảng ARP ghi nhận MAC `00-0a-35-00-01-02`. |
| **18** | `18_uart_teraterm_status_log.png` | Tera Term (`COM17`, `115200 bps`) | Log trạng thái thuần RTL (`[RTL] Ready`, `[PHY] Link UP 100M`, `[WDT] FAULT STOP`, `[WDT] CLEARED`, `[BTN] ESTOP`). |
| **19** | `19_hw_verify_21_pass_benchmark.png` | `hw_verify.py` (200 packets) | **21 PASSED, 0 FAILED**; tỷ lệ ACK **200/200 (100.00%)**; **RTT `min=0.110 / avg=0.127 / p99=0.230 / max=0.243 ms`**. |
| **20** | `20_wireshark_arp_icmp_reply.png` | Wireshark (`eth.addr == 00:0a:35:00:01:02`) | Bắt gói **ARP Reply** (`192.168.1.10 is at 00:0a:35:00:01:02`) và **ICMP Echo Reply** (`ttl=64`). |
| **21** | `21_wireshark_udp_5005_cmd_ack.png` | Wireshark (`udp.port == 5005`) | Cặp gói UDP điều khiển (`Len=16` cổng `50950 → 5005`) và ACK phần cứng (`Len=20` cổng `5005 → 50950`, delta `1.03 ms`). |
| **22** | `22_wireshark_udp_5005_cmd_hex.png` | Wireshark Packet 137 (Hex) | Chi tiết khung gói lệnh `16 bytes` với header `4D 43` (`"MC"`), CRC-16 ở 2 byte cuối. |
| **23** | `23_wireshark_udp_5005_ack_hex.png` | Wireshark Packet 138 (Hex) | Chi tiết khung gói phản hồi `20 bytes` từ FPGA với header `4D 41` (`"MA"`), `TTL=64`, `UDP Checksum=0x0000`. |

## 3. Giao diện điều khiển PC GUI & Thực nghiệm trên kit Arty A7-35T + L298N (`24` .. `36`)

| STT | File | Góc chụp / Thiết bị | Nội dung chứng minh trong báo cáo |
|---:|---|---|---|
| **24** | `24_gui_ping_udp_echo_5006.png` | `motor_client_gui.py` | Kiểm tra kết nối `CMD_PING (5005)` và `UDP ECHO (5006)` (`TTCS2_ECHO_...`, `Loss: 0.0%`). |
| **25** | `25_gui_fwd_25pct_rtt.png` | `motor_client_gui.py` | Chạy thuận `FWD 25%` (`LD4: Active`, `LD5: IN1 (Fwd)` sáng), `TX=424 / ACK=424 (0.0% loss)`, `Avg=1.23 ms`. |
| **26** | `26_gui_fwd_75pct_rtt.png` | `motor_client_gui.py` | Chạy thuận `FWD 75%` (`LD4+LD5`), `TX=755 / ACK=755 (0.0% loss)`, `Min=0.30 ms / Avg=1.20 ms`. |
| **27** | `27_gui_rev_50pct_rtt.png` | `motor_client_gui.py` | Chạy nghịch `REV 50%` (`LD4: Active`, `LD6: IN2 (Rev)` sáng), `TX=864 / ACK=864 (0.0% loss)`, `Avg=1.18 ms`. |
| **28** | `28_gui_proto_errors_and_wdt_fault.png` | `motor_client_gui.py` | Tiêm lỗi giao thức nhận `ERR_BAD_CRC` & `ERR_BAD_PARAM`, tắt Heartbeat kích `LD7: WDT Fault` khóa an toàn (`Fault=1`). |
| **29** | `29_gui_clear_fault_recovery.png` | `motor_client_gui.py` | Gửi `CLEAR_FAULT -> ACK_OK` xóa khóa lỗi Watchdog, đưa hệ thống về trạng thái an toàn `Dir=STOP, Fault=0`. |
| **30** | `30_hw_kit_fwd_ld4_ld5.jpg` | Arty A7-35T + L298N + DC Motor | Thực nghiệm chạy thuận: `LD0_G` (PHY Link UP) sáng xanh lá cùng `LD4` + `LD5` sáng, động cơ quay thuận. |
| **31** | `31_hw_kit_rev_ld4_ld6.jpg` | Arty A7-35T + L298N + DC Motor | Thực nghiệm chạy nghịch: `LD0_G` sáng xanh lá cùng `LD4` + `LD6` sáng, động cơ quay nghịch. |
| **32** | `32_hw_kit_wdt_fault_ld7.jpg` | Arty A7-35T + L298N + DC Motor | Thực nghiệm Watchdog ngắt an toàn: `LD0_G` giữ Link UP, `LD7` sáng đỏ báo `WDT Fault`, `LD4..LD6` tắt và động cơ dừng. |
| **33** | `33_hw_kit_stop_estop_all_off.jpg` | Arty A7-35T + L298N + DC Motor | Trạng thái dừng / `CLEAR_FAULT` / `BTN0 E-Stop`: `LD0_G` sáng, toàn bộ `LD4..LD7` tắt, động cơ ngắt hoàn toàn. |
| **34** | `34_scope_pwm_20khz_25pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM thực tế chân ENA (`f ≈ 20 kHz`, `Duty = 25%`) từ lõi `motor_ctrl_core.v`. |
| **35** | `35_scope_pwm_20khz_50pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM thực tế chân ENA (`f ≈ 20 kHz`, `Duty = 50%`) từ lõi `motor_ctrl_core.v`. |
| **36** | `36_scope_pwm_20khz_75pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM thực tế chân ENA (`f ≈ 20 kHz`, `Duty = 75%`) từ lõi `motor_ctrl_core.v`. |

---

## 4. Các ảnh đã chuyển vào `_duplicates/` (không dùng trong báo cáo)
- `Ảnh chụp màn hình 2026-12-24 173214.png`: Cửa sổ PowerShell lỗi `arp -d` thiếu quyền Administrator.
- `1798108451679_...jpg`: Ảnh chụp kit trạng thái `LD7` trùng góc với ảnh `32`.
- `Ảnh chụp màn hình 2026-12-24 171154.png`: Ảnh GUI FWD 50% có 1 đỉnh trễ `8.08 ms` do hệ điều hành Windows (đã có `25` và `26` đại diện FWD gọn hơn).
- `Ảnh chụp màn hình 2026-12-24 164900.png` & `Ảnh chụp màn hình 2026-12-24 172741.png`: Hai ảnh Tera Term rời rạc 2 dòng, đã được gộp thành ảnh chuẩn 5 dòng `18_uart_teraterm_status_log.png`.
