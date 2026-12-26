set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { sys_clock }];
create_clock -add -name sys_clk_pin -period 10.000 -waveform {0 5} [get_ports { sys_clock }];

set_property -dict { PACKAGE_PIN C2    IOSTANDARD LVCMOS33 } [get_ports { reset_n }];
set_property -dict { PACKAGE_PIN D9    IOSTANDARD LVCMOS33 } [get_ports { btn0 }];
set_property -dict { PACKAGE_PIN D10   IOSTANDARD LVCMOS33 } [get_ports { usb_uart_txd }];

set_property -dict { PACKAGE_PIN G18   IOSTANDARD LVCMOS33 } [get_ports { eth_ref_clk }];
set_property -dict { PACKAGE_PIN C16   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rst_n }];
set_property -dict { PACKAGE_PIN F16   IOSTANDARD LVCMOS33 } [get_ports { eth_mdc }];
set_property -dict { PACKAGE_PIN K13   IOSTANDARD LVCMOS33 } [get_ports { eth_mdio }];

set_property -dict { PACKAGE_PIN F15   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rx_clk }];
set_property -dict { PACKAGE_PIN G16   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rx_dv }];
set_property -dict { PACKAGE_PIN C17   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rx_er }];
set_property -dict { PACKAGE_PIN D18   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rxd[0] }];
set_property -dict { PACKAGE_PIN E17   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rxd[1] }];
set_property -dict { PACKAGE_PIN E18   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rxd[2] }];
set_property -dict { PACKAGE_PIN G17   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_rxd[3] }];

set_property -dict { PACKAGE_PIN H16   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_tx_clk }];
set_property -dict { PACKAGE_PIN H15   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_tx_en }];
set_property -dict { PACKAGE_PIN H14   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_txd[0] }];
set_property -dict { PACKAGE_PIN J14   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_txd[1] }];
set_property -dict { PACKAGE_PIN J13   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_txd[2] }];
set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { eth_mii_txd[3] }];

create_clock -add -name eth_rx_clk_pin -period 40.000 -waveform {0 20} [get_ports { eth_mii_rx_clk }];
create_clock -add -name eth_tx_clk_pin -period 40.000 -waveform {0 20} [get_ports { eth_mii_tx_clk }];

set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins u_clk_rst/u_mmcm/CLKOUT0]] \
    -group [get_clocks eth_rx_clk_pin] \
    -group [get_clocks eth_tx_clk_pin]

set_property -dict { PACKAGE_PIN G13   IOSTANDARD LVCMOS33 } [get_ports { motor_pwm_out }];
set_property -dict { PACKAGE_PIN B11   IOSTANDARD LVCMOS33 } [get_ports { motor_in1 }];
set_property -dict { PACKAGE_PIN A11   IOSTANDARD LVCMOS33 } [get_ports { motor_in2 }];
set_property -dict { PACKAGE_PIN D12   IOSTANDARD LVCMOS33 } [get_ports { wdt_fault_led }];

set_property -dict { PACKAGE_PIN H5    IOSTANDARD LVCMOS33 } [get_ports { board_leds[0] }];
set_property -dict { PACKAGE_PIN J5    IOSTANDARD LVCMOS33 } [get_ports { board_leds[1] }];
set_property -dict { PACKAGE_PIN T9    IOSTANDARD LVCMOS33 } [get_ports { board_leds[2] }];
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { board_leds[3] }];
set_property -dict { PACKAGE_PIN F6    IOSTANDARD LVCMOS33 } [get_ports { led0_g }];
set_property -dict { PACKAGE_PIN E1    IOSTANDARD LVCMOS33 } [get_ports { led0_b }];

set_property IOB TRUE [get_ports { eth_mii_rx_dv eth_mii_rx_er eth_mii_rxd[*] eth_mii_tx_en eth_mii_txd[*] }]
set_input_delay  -clock eth_rx_clk_pin -max 30.000 [get_ports { eth_mii_rx_dv eth_mii_rx_er eth_mii_rxd[*] }]
set_input_delay  -clock eth_rx_clk_pin -min 10.000 [get_ports { eth_mii_rx_dv eth_mii_rx_er eth_mii_rxd[*] }]
set_output_delay -clock eth_tx_clk_pin -max 12.000 [get_ports { eth_mii_tx_en eth_mii_txd[*] }]
set_output_delay -clock eth_tx_clk_pin -min  0.000 [get_ports { eth_mii_tx_en eth_mii_txd[*] }]

set_false_path -from [get_ports { reset_n btn0 eth_mdio }]
set_false_path -to   [get_ports { usb_uart_txd eth_mii_rst_n eth_mdc eth_mdio eth_ref_clk motor_pwm_out motor_in1 motor_in2 wdt_fault_led board_leds[*] led0_g led0_b }]
