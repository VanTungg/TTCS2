# Danh mục Bằng chứng Mô phỏng và Thực nghiệm

Thư mục này lưu trữ **36 ảnh bằng chứng (`01`..`36`)** cùng video vận hành thực tế trên kit FPGA Digilent Arty A7-35T + module cầu H L298N.

## 1. Thiết kế RTL, Thực thi Vivado & Mô phỏng XSim (`01` .. `14`)

| STT | Tệp | Công cụ / Góc chụp | Nội dung xác minh |
|---:|---|---|---|
| **01** | `01_vivado_rtl_schematic.png` | Vivado Elaborated Design | Sơ đồ khối RTL toàn mạch (`top_rtl_motor_eth`: 42 Cells, 31 I/O Ports, 1.002 Nets). |
| **02** | `02_vivado_io_package_ports.png` | Vivado I/O Planning | Sơ đồ gán 31 chân vật lý trên vỏ `csg324` (`LVCMOS33`, Bank 14/15/35). |
| **03** | `03_vivado_impl_device.png` | Implemented Design → Device | Phân bố vật lý trên die `xc7a35ticsg324-1L` (vùng `X0Y0/X0Y1/X1Y1`). |
| **04** | `04_vivado_summary_design_runs.png` | Project Summary + Design Runs | Tổng quan tài nguyên (`2.121 LUT / 10%`, `2.623 FF / 6%`, `1,5 BRAM / 3%`, `1 DSP / 1%`), `0,190 W`, `WNS +0,944 ns`, `0` lỗi routing. |
| **05** | `05_vivado_utilization_hierarchy.png` | Implemented → Utilization | Phân rã tài nguyên theo từng module (`u_rx_parser`, `u_tx_builder`, `u_motor_proto`, `u_motor_safety`, `async_fifo`). |
| **06** | `06_vivado_power_report.png` | Implemented → Power | Báo cáo công suất (`Total = 0,190 W`, Dynamic `0,128 W`, Static `0,062 W`, $T_j = 25,9\,^\circ\text{C}$). |
| **07** | `07_vivado_timing_summary.png` | Implemented → Timing Summary | Tổng hợp định thời (`WNS = +0,944 ns`, `WHS = +0,059 ns`, `WPWS = +3,000 ns`, `0 / 8.688` endpoints lỗi). |
| **08** | `08_vivado_clock_summary.png` | Implemented → Clock Summary | Thông số 3 miền xung nhịp (`sys_clk_pin` 100 MHz, `eth_rx_clk_pin` 25 MHz, `eth_tx_clk_pin` 25 MHz). |
| **09** | `09_vivado_clock_interaction.png` | Implemented → Clock Interaction | Ma trận kiểm chứng CDC: nội miền `Clean/Timed` (MII RX `+6,842 ns`, MII TX `+18,737 ns`), liên miền `Async`. |
| **10** | `10_vivado_wave_full_overview.png` | XSim Waveform (Overview) | Dạng sóng tổng quan `0 .. 732,46 µs` (`pass_cnt = 56`, `err_cnt = 0`). |
| **11** | `11_vivado_wave_arp_icmp_echo.png` | XSim Waveform (`0..62 µs`) | Bắt tay MII RX/TX cho gói **ARP**, **ICMP Ping** và **UDP Echo (5006)**. |
| **12** | `12_vivado_wave_proto_errors_6a_6j.png` | XSim Waveform (`35..165 µs`) | Giải mã cổng `5005` lọc đầy đủ mã lỗi `01..07` và cờ `ALLOW_DUP`. |
| **13** | `13_vivado_wave_reversal_150ms_deadtime.png` | XSim Waveform (`165..290 µs`) | Đảo chiều trực tiếp `FWD -> REV` bật `stat_reversing=1` giữ nghỉ bảo vệ và cập nhật `pending_duty`. |
| **14** | `14_vivado_wave_wdt_btn0_frag.png` | XSim Waveform (`475..732 µs`) | Watchdog ngắt `wdt_fault_led=1`, `CLEAR_FAULT`, giữ `btn0=1` chặn `SET_MOTOR` và thả gói `MF=1`. |

## 2. Cấu hình mạng PC, Nạp mạch & Kiểm chứng giao thức (`15` .. `23`)

| STT | Tệp | Công cụ / Nguồn | Nội dung xác minh |
|---:|---|---|---|
| **15** | `15_pc_static_ip_config.png` | Windows Network Adapter | Cấu hình IP tĩnh phía PC (`192.168.1.100 / 255.255.255.0`) giao tiếp với FPGA (`192.168.1.10`). |
| **16** | `16_program_bitstream_rtl.png` | PowerShell (`program_rtl_arty35.bat`) | Nạp tệp `top_rtl_motor_eth.bit` qua `hw_server` lên FPGA Arty A7-35T thành công. |
| **17** | `17_ping_and_arp_verify.png` | PowerShell (`ping`, `arp -a`) | `ping 192.168.1.10 -n 4` đạt `0%` mất gói (`TTL=64`), bảng ARP ghi nhận MAC `00-0a-35-00-01-02`. |
| **18** | `18_uart_teraterm_status_log.png` | Tera Term (`COM17`, `115200 bps`) | Log trạng thái UART gồm 5 bản tin (`Ready`, `Link UP 100M`, `WDT FAULT STOP`, `WDT CLEARED`, `BTN ESTOP`). |
| **19** | `19_hw_verify_21_pass_benchmark.png` | `hw_verify.py` (200 gói) | `21 PASSED, 0 FAILED`; tỉ lệ ACK `200/200 (100,00%)`; RTT `min=0,110 / avg=0,127 / p99=0,230 / max=0,243 ms`. |
| **20** | `20_wireshark_arp_icmp_reply.png` | Wireshark | Bắt gói **ARP Reply** (`192.168.1.10 is at 00:0a:35:00:01:02`) và **ICMP Echo Reply** (`ttl=64`). |
| **21** | `21_wireshark_udp_5005_cmd_ack.png` | Wireshark (`udp.port == 5005`) | Cặp gói UDP điều khiển (`Len=16`) và phản hồi ACK (`Len=20`). |
| **22** | `22_wireshark_udp_5005_cmd_hex.png` | Wireshark Packet 137 (Hex) | Chi tiết hex gói lệnh 16 byte với header `4D 43` (`"MC"`), CRC-16 ở 2 byte cuối. |
| **23** | `23_wireshark_udp_5005_ack_hex.png` | Wireshark Packet 138 (Hex) | Chi tiết hex gói phản hồi ACK 20 byte với header `4D 41` (`"MA"`), `TTL=64`, `UDP Checksum=0x0000`. |

## 3. Giao diện PC GUI, Kit Arty A7-35T + L298N & Oscilloscope (`24` .. `36` & Video)

| STT | Tệp | Thiết bị / Góc chụp | Nội dung xác minh |
|---:|---|---|---|
| **24** | `24_gui_ping_udp_echo_5006.png` | `motor_client_gui.py` | Kiểm tra kết nối `CMD_PING (5005)` và `UDP ECHO (5006)` (`Loss: 0.0%`). |
| **25** | `25_gui_fwd_25pct_rtt.png` | `motor_client_gui.py` | Chạy thuận `FWD 25%` (`LD4 + LD5` sáng), `TX=424 / ACK=424`, `Avg=1,23 ms`. |
| **26** | `26_gui_fwd_75pct_rtt.png` | `motor_client_gui.py` | Chạy thuận `FWD 75%` (`LD4 + LD5`), `TX=755 / ACK=755`, `Avg=1,20 ms`. |
| **27** | `27_gui_rev_50pct_rtt.png` | `motor_client_gui.py` | Chạy nghịch `REV 50%` (`LD4 + LD6` sáng), `TX=864 / ACK=864`, `Avg=1,18 ms`. |
| **28** | `28_gui_proto_errors_and_wdt_fault.png` | `motor_client_gui.py` | Tiêm lỗi giao thức (`ERR_BAD_CRC`, `ERR_BAD_PARAM`) và tắt Heartbeat kích lỗi `LD7: WDT Fault`. |
| **29** | `29_gui_clear_fault_recovery.png` | `motor_client_gui.py` | Gửi `CLEAR_FAULT -> ACK_OK` xóa khóa lỗi Watchdog, đưa hệ thống về `STOP` an toàn. |
| **30** | `30_hw_kit_fwd_ld4_ld5.jpg` | Arty A7-35T + L298N | Thực nghiệm chạy thuận: `LD0_G` sáng xanh lá, `LD4 + LD5` sáng, động cơ quay thuận. |
| **31** | `31_hw_kit_rev_ld4_ld6.jpg` | Arty A7-35T + L298N | Thực nghiệm chạy nghịch: `LD0_G` sáng xanh lá, `LD4 + LD6` sáng, động cơ quay nghịch. |
| **32** | `32_hw_kit_wdt_fault_ld7.jpg` | Arty A7-35T + L298N | Thực nghiệm Watchdog ngắt an toàn: `LD7` sáng đỏ báo `WDT Fault`, `LD4..LD6` tắt, động cơ dừng. |
| **33** | `33_hw_kit_stop_estop_all_off.jpg` | Arty A7-35T + L298N | Trạng thái dừng / `CLEAR_FAULT` / `BTN0 E-Stop`: `LD0_G` sáng, toàn bộ `LD4..LD7` tắt. |
| **34** | `34_scope_pwm_20khz_25pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM chân ENA (`f ≈ 20 kHz`, `Duty = 25%`). |
| **35** | `35_scope_pwm_20khz_50pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM chân ENA (`f ≈ 20 kHz`, `Duty = 50%`). |
| **36** | `36_scope_pwm_20khz_75pct.jpg` | Oscilloscope (`JA1 / G13`) | Dạng sóng PWM chân ENA (`f ≈ 20 kHz`, `Duty = 75%`). |
| **Video** | `Video_Demo_HeThong_Edited.mp4` | Thực nghiệm trên kit | Video quay trực tiếp quá trình điều khiển thuận, nghịch, dừng và trạng thái LED trên kit — Xem trực tuyến: https://youtube.com/shorts/6-dGr7XWVW0 |
