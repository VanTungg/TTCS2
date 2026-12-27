# Hệ thống Điều khiển Động cơ DC qua Giao thức UDP/Ethernet trên FPGA Arty A7-35T

Thiết kế và triển khai hệ thống điều khiển động cơ DC qua mạng Ethernet 100BASE-TX trên board **Digilent Arty A7-35T** mã linh kiện `xc7a35ticsg324-1L`, giao tiếp công suất với module cầu H **L298N** qua cổng Pmod JA. Toàn bộ luồng thu phát MII, chuyển miền xung nhịp, ngăn xếp giao thức mạng, điều chế PWM và giám sát an toàn được mô tả bằng ngôn ngữ Verilog-2001.

## Tính năng chính của hệ thống
- **Giao tiếp Ethernet MII 100BASE-TX & MDIO:**
  - `clk_rst_mgr`: Sinh xung `100,000 MHz` cho `clk_sys` và `25,000 MHz` xuất qua `ODDR` tới `eth_ref_clk` từ thạch anh 100 MHz bằng `MMCME2_BASE`; đồng bộ nhả reset ở từng miền và giữ reset PHY `eth_mii_rst_n >= 20 ms`.
  - `mdio_ctrl`: Giao tiếp MDIO Clause 22 với `MDC ≈ 1,56 MHz`, đọc định kỳ thanh ghi `BMSR` của chip PHY TI DP83848J để cập nhật cờ liên kết `phy_link_up` ra LED `LD0_G`.
  - `mii_mac_rx` / `mii_mac_tx`: Thu phát nibble 25 MHz sử dụng thanh ghi `IOB`, tính và kiểm tra FCS CRC-32 theo đa thức `0xEDB88320` với giá trị dư chuẩn `32'hDEBB20E3`, tự đệm khung dưới `60 byte` và giữ khoảng cách liên khung `IFG = 24 chu kỳ`.
- **Chuyển miền xung nhịp (CDC):**
  - `async_fifo`: Hai bộ đệm FIFO bất đồng bộ dùng con trỏ mã Gray 12-bit — gồm `2048 × 10 bit` cho kênh nhận trên `RAMB36E1` và `2048 × 9 bit` cho kênh phát trên `RAMB18E1` — kết hợp bộ đếm khung Gray 6-bit chống thiếu dữ liệu phát.
- **Ngăn xếp giao thức mạng tại IP tĩnh `192.168.1.10`, MAC `00:0A:35:00:01:02`:**
  - Hỗ trợ phân giải địa chỉ **ARP** (RFC 826), phản hồi **ICMP Echo / Ping** (RFC 792), **Raw UDP Echo** cổng `5006` (RFC 768) và tự động loại bỏ gói IPv4 phân mảnh.
  - `motor_proto_engine` trên cổng UDP `5005`: Giải mã khung lệnh 16 byte có header `0x4D43`, kiểm tra **CRC-16/CCITT-FALSE** với đa thức `0x1021`, lọc trùng số thứ tự `seq` và trả gói ACK 20 byte có header `0x4D41`.
- **Điều khiển PWM & bảo vệ an toàn phần cứng:**
  - `motor_ctrl_core`: Điều chế **PWM 20 kHz** ứng với 5.000 chu kỳ ở 100 MHz và độ phân giải `1% = 50 chu kỳ`, cập nhật qua thanh ghi đệm cuối chu kỳ kết hợp **dead-time 2,0 µs** bắt buộc trong FSM cầu H.
  - `motor_safety_wrapper`: Tự động nghỉ bảo vệ **150 ms** khi đảo chiều trực tiếp `FWD <-> REV`, **Hardware Watchdog** dải `50..10.000 ms` tự ngắt và chốt lỗi `LD7 + JA4` khi mất nhịp giữ sống, cùng nút dừng khẩn cục bộ **`BTN0`** tại chân `D9` chống dội 20 ms.
  - `uart_status_tx`: Bộ phát UART 8N1 tốc độ **115.200 bps** xuất tự động 5 thông điệp trạng thái gồm `Ready`, `Link UP`, `WDT FAULT STOP`, `WDT CLEARED` và `BTN ESTOP`.

## Kết quả triển khai và kiểm chứng
- **Tài nguyên & Định thời trên Vivado v2025.2 (`xc7a35ticsg324-1L`):** `2.121` LUT (`10,20%`), `2.623` FF (`6,31%`), `1,5` Block RAM (`3,00%`), `1` DSP48E1 (`1,11%`), `31` Bonded IOB (`14,76%`).
- **Công suất & Timing:** Tổng công suất chip `0,190 W` tại nhiệt độ `Tj = 25,9 °C`; toàn bộ `8.688` đường định thời đạt chuẩn với `WNS = +0,944 ns`, `WHS = +0,059 ns`, `WPWS = +3,000 ns` và `0` lỗi routing.
- **Mô phỏng XSim qua `tb_rtl_full_system.v`:** `56 PASSED, 0 FAILED`.
- **Kiểm chứng trên kit thực tế qua `hw_verify.py`, Wireshark, PC GUI và Oscilloscope:** `21/21` bài kiểm tra đạt, `200/200` ACK với `0%` mất gói, RTT trung bình `0,127 ms` (`min = 0,110 ms`, `max = 0,243 ms`), xung PWM `20 kHz` đo chính xác ở các mức `25%`, `50%` và `75%`.

## Video kiểm thử thực tế
- Video vận hành hệ thống trên kit Digilent Arty A7-35T + L298N: https://youtube.com/shorts/6-dGr7XWVW0 *(bản lưu cục bộ tại `report_images/Video_Demo_HeThong_Edited.mp4`)*

## Cấu trúc thư mục
- `rtl/`: 17 module Verilog-2001 tổng hợp được với khối đỉnh là `top_rtl_motor_eth.v`.
- `constrs/arty_a7_35t_rtl.xdc`: Tệp ràng buộc 31 chân vật lý `LVCMOS33`, 3 miền xung nhịp bất đồng bộ và `IOB`/MII.
- `sim/`: Testbench toàn hệ thống `tb_rtl_full_system.v` và cấu hình xuất dạng sóng `dump_vcd.tcl`.
- `scripts/`: Kịch bản tạo project, tổng hợp, sinh bitstream (`build_rtl_project.tcl`) và nạp bitstream (`program_rtl_arty35.bat`, `program_rtl_arty35.tcl`).
- `bitstream/`: Tệp bitstream tổng hợp sẵn `top_rtl_motor_eth.bit` dùng nạp trực tiếp lên Arty A7-35T mà không cần chạy lại quá trình tổng hợp Vivado.
- `pc_client/`: Bộ phần mềm điều khiển và kiểm chứng phía PC gồm `protocol.py`, `hw_verify.py` và `motor_client_gui.py`.
- `reports/`: Các báo cáo Vivado sau Implementation gồm `utilization.rpt`, `power.rpt`, `timing_summary.rpt`, `clock_interaction.rpt`, `drc.rpt` và log mô phỏng `xsim_56pass.log`.
- `report_images/`: Bộ 36 ảnh bằng chứng đo kiểm và video demo vận hành thực tế trên kit.
- `report_latex/`: Toàn bộ mã nguồn LaTeX chia theo `sections/`, `ref/`, `code_clean/`, `images_cropped/` cùng bản báo cáo PDF hoàn chỉnh `bao_cao_ttcs_rtl.pdf`.

## Hướng dẫn build, mô phỏng và nạp mạch
Thực thi từ thư mục gốc của dự án trong Windows PowerShell:

1. **Tạo project Vivado, tổng hợp, Implementation, sinh bitstream và báo cáo:**
   ```powershell
   vivado -mode batch -source .\scripts\build_rtl_project.tcl
   ```
2. **Chạy mô phỏng tự động trên Vivado XSim:**
   ```powershell
   xvlog -d SIM_FAST_CLK=1 .\rtl\*.v .\sim\tb_rtl_full_system.v
   xelab tb_rtl_full_system -s tb_rtl_sim
   xsim tb_rtl_sim -R
   ```
3. **Nạp bitstream lên kit Digilent Arty A7-35T, kiểm chứng và mở giao diện điều khiển** *(cài IP tĩnh PC là `192.168.1.100 / 255.255.255.0` trước khi chạy)*:
   ```powershell
   .\scripts\program_rtl_arty35.bat
   ping 192.168.1.10 -n 4
   python .\pc_client\hw_verify.py --ip 192.168.1.10 --duty 35 --bench-count 200
   python .\pc_client\motor_client_gui.py
   ```
