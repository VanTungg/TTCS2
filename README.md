# Hệ thống Điều khiển Động cơ DC qua Ethernet/UDP Thuần Phần Cứng (Pure RTL - TTCS_RTL)

Dự án thiết kế **100% thuần phần cứng (Pure RTL Verilog)** trên board **Digilent Arty A7-35T (`xc7a35ticsg324-1L`)**, thực hiện đầy đủ chức năng tương đương hệ thống MicroBlaze SoC cũ nhưng **không dùng CPU (MicroBlaze), không dùng DDR3L/MIG và không dùng code C / lwIP**.

## Điểm nổi bật so với bản SoC MicroBlaze (`../TTCS`)
- **Toàn bộ ngăn xếp Ethernet/ARP/IPv4/ICMP/UDP được viết bằng FSM phần cứng**: xử lý MII 100BASE-TX, kiểm tra/tạo FCS CRC-32, CDC Gray Async FIFO, trả lời ARP, trả lời ICMP Ping, Raw UDP Echo (cổng `5006`), và giải mã giao thức nhị phân CRC-16/CCITT-FALSE + ACK 20 byte (cổng `5005`).
- **Chức năng an toàn & điều khiển động cơ tích hợp trong RTL**:
  - PWM 20 kHz shadow-buffered (`0..100%`), dead-time phần cứng `2.0 µs`.
  - FSM tự động ngắt nghỉ **150 ms** bảo vệ cầu H L298N khi đảo chiều trực tiếp `FWD <-> REV`.
  - Hardware Watchdog tự ngắt khóa lỗi `LD7 + JA4` khi mất heartbeat.
  - Nút dừng khẩn phần cứng cục bộ **`BTN0`** (`D9`) có chống dội 20 ms.
  - Bộ giám sát `MDIO` hiển thị Link 100M (`LD0_G`), nháy báo nhận gói (`LD0_B`) và UART Logger 115200 bps thuần Verilog.
- **Chỉ cần 1 file `.bit` duy nhất**: không cần Vitis hay nạp `.elf`; nạp xong là chạy tức thì.

## Cấu trúc thư mục
- `rtl/`: 17 module Verilog tổng hợp được (`top_rtl_motor_eth.v` là top-level).
- `constrs/arty_a7_35t_rtl.xdc`: Gán chân Arty A7-35T (MII/MDIO, Pmod JA, LEDs, BTN0, UART TX, clock/CDC constraints).
- `sim/tb_rtl_full_system.v`: Testbench toàn hệ thống mô phỏng trực tiếp qua bus MII (47 kiểm tra tự động PASS).
- `scripts/`: Script tạo project Vivado (`build_rtl_project.tcl`) và nạp bitstream 1-click (`program_rtl_arty35.bat`).
- `reports/`: Báo cáo tài nguyên, timing, xung nhịp và công suất sau Implementation.

## Chạy thực nghiệm nhanh
1. Đặt IP tĩnh card mạng PC là `192.168.1.100 / 255.255.255.0`.
2. Nạp bitstream duy nhất bằng 1 lệnh:
   ```powershell
   .\scripts\program_rtl_arty35.bat
   ```
3. Dùng nguyên bộ PC Client của dự án cũ (tương thích 100%):
   ```powershell
   ping 192.168.1.10
   python ..\TTCS\pc_client\hw_verify.py --ip 192.168.1.10 --duty 35 --bench-count 200
   python ..\TTCS\pc_client\motor_client_gui.py
   ```
