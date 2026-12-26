`timescale 1ns / 1ps

module top_rtl_motor_eth #(
    parameter integer PHY_RST_CYCLES    = 2_000_000,
    parameter integer MDIO_POLL_CYCLES  = 5_000_000,
    parameter integer REV_PAUSE_CYC     = 15_000_000,
    parameter integer WDT_CYCLES_PER_MS = 100_000,
    parameter integer BTN_DEBOUNCE_CYC  = 2_000_000,
    parameter integer UART_CLKS_PER_BIT = 868
)(
    input  wire        sys_clock,
    input  wire        reset_n,
    input  wire        btn0,
    output wire        usb_uart_txd,

    output wire        eth_ref_clk,
    output wire        eth_mii_rst_n,
    output wire        eth_mdc,
    inout  wire        eth_mdio,
    input  wire        eth_mii_rx_clk,
    input  wire        eth_mii_rx_dv,
    input  wire        eth_mii_rx_er,
    input  wire [3:0]  eth_mii_rxd,
    input  wire        eth_mii_tx_clk,
    output wire        eth_mii_tx_en,
    output wire [3:0]  eth_mii_txd,

    output wire        motor_pwm_out,
    output wire        motor_in1,
    output wire        motor_in2,
    output wire        wdt_fault_led,
    output wire [3:0]  board_leds,
    output wire        led0_g,
    output wire        led0_b
);

    localparam [47:0] OUR_MAC   = 48'h00_0A_35_00_01_02;
    localparam [31:0] OUR_IP    = 32'hC0_A8_01_0A;
    localparam [15:0] CTRL_PORT = 16'd5005;
    localparam [15:0] ECHO_PORT = 16'd5006;

    wire clk_sys;
    wire sys_rst_n;

    clk_rst_mgr #(
        .PHY_RST_CYCLES (PHY_RST_CYCLES)
    ) u_clk_rst (
        .sys_clock     (sys_clock),
        .ext_rst_n     (reset_n),
        .clk_sys       (clk_sys),
        .sys_rst_n     (sys_rst_n),
        .eth_ref_clk   (eth_ref_clk),
        .eth_mii_rst_n (eth_mii_rst_n)
    );

    wire mdio_i, mdio_o, mdio_oe, phy_link_up;

`ifdef SIM_FAST_CLK
    assign mdio_i   = mdio_oe ? mdio_o : 1'b1;
    assign eth_mdio = mdio_oe ? mdio_o : 1'bz;
`else
    IOBUF u_mdio_iobuf (
        .I  (mdio_o),
        .IO (eth_mdio),
        .O  (mdio_i),
        .T  (~mdio_oe)
    );
`endif

    mdio_ctrl #(
        .PHY_ADDR      (5'd1),
        .POLL_INTERVAL (MDIO_POLL_CYCLES)
    ) u_mdio (
        .clk         (clk_sys),
        .rst_n       (sys_rst_n),
        .mdc         (eth_mdc),
        .mdio_i      (mdio_i),
        .mdio_o      (mdio_o),
        .mdio_oe     (mdio_oe),
        .phy_link_up (phy_link_up)
    );

    wire       rx_rst_n;
    wire       rx_fifo_full, rx_fifo_wr_en, rx_fifo_rd_en, rx_fifo_empty;
    wire [9:0] rx_fifo_wr_data, rx_fifo_rd_data;

    mii_mac_rx u_mac_rx (
        .sys_rst_n      (sys_rst_n),
        .eth_mii_rx_clk (eth_mii_rx_clk),
        .eth_mii_rx_dv  (eth_mii_rx_dv),
        .eth_mii_rx_er  (eth_mii_rx_er),
        .eth_mii_rxd    (eth_mii_rxd),
        .rx_rst_n_out   (rx_rst_n),
        .fifo_full      (rx_fifo_full),
        .fifo_wr_en     (rx_fifo_wr_en),
        .fifo_wr_data   (rx_fifo_wr_data)
    );

    async_fifo #(
        .DATA_WIDTH (10),
        .ADDR_WIDTH (11)
    ) u_rx_fifo (
        .wr_clk   (eth_mii_rx_clk),
        .wr_rst_n (rx_rst_n),
        .wr_en    (rx_fifo_wr_en),
        .wr_data  (rx_fifo_wr_data),
        .wr_full  (rx_fifo_full),
        .rd_clk   (clk_sys),
        .rd_rst_n (sys_rst_n),
        .rd_en    (rx_fifo_rd_en),
        .rd_data  (rx_fifo_rd_data),
        .rd_empty (rx_fifo_empty)
    );

    wire       tx_rst_n;
    wire       tx_fifo_full, tx_fifo_wr_en, tx_fifo_rd_en, tx_fifo_empty;
    wire [8:0] tx_fifo_wr_data, tx_fifo_rd_data;
    wire [5:0] frame_wr_gray_sys;

    async_fifo #(
        .DATA_WIDTH (9),
        .ADDR_WIDTH (11)
    ) u_tx_fifo (
        .wr_clk   (clk_sys),
        .wr_rst_n (sys_rst_n),
        .wr_en    (tx_fifo_wr_en),
        .wr_data  (tx_fifo_wr_data),
        .wr_full  (tx_fifo_full),
        .rd_clk   (eth_mii_tx_clk),
        .rd_rst_n (tx_rst_n),
        .rd_en    (tx_fifo_rd_en),
        .rd_data  (tx_fifo_rd_data),
        .rd_empty (tx_fifo_empty)
    );

    mii_mac_tx u_mac_tx (
        .sys_rst_n         (sys_rst_n),
        .eth_mii_tx_clk    (eth_mii_tx_clk),
        .eth_mii_tx_en     (eth_mii_tx_en),
        .eth_mii_txd       (eth_mii_txd),
        .tx_rst_n_out      (tx_rst_n),
        .frame_wr_gray_sys (frame_wr_gray_sys),
        .fifo_rd_en        (tx_fifo_rd_en),
        .fifo_rd_data      (tx_fifo_rd_data),
        .fifo_rd_empty     (tx_fifo_empty)
    );

    wire        rx_pkt_ok_pulse;
    wire        arp_req_commit;
    wire [47:0] arp_req_mac;
    wire [31:0] arp_req_ip;

    wire        icmp_rx_start, icmp_rx_byte_valid, icmp_rx_commit;
    wire [7:0]  icmp_rx_byte;
    wire [15:0] icmp_rx_body_idx, icmp_rx_body_len;

    wire        motor_rx_start, motor_rx_byte_valid, motor_rx_commit;
    wire [7:0]  motor_rx_byte;
    wire [15:0] motor_rx_byte_idx, motor_rx_len;

    wire        echo_rx_start, echo_rx_byte_valid, echo_rx_commit;
    wire [7:0]  echo_rx_byte;
    wire [15:0] echo_rx_byte_idx, echo_rx_len;

    wire [47:0] pkt_src_mac;
    wire [31:0] pkt_src_ip;
    wire [15:0] pkt_src_port;

    eth_rx_parser #(
        .OUR_MAC   (OUR_MAC),
        .OUR_IP    (OUR_IP),
        .CTRL_PORT (CTRL_PORT),
        .ECHO_PORT (ECHO_PORT)
    ) u_rx_parser (
        .clk                 (clk_sys),
        .rst_n               (sys_rst_n),
        .fifo_empty          (rx_fifo_empty),
        .fifo_rd_en          (rx_fifo_rd_en),
        .fifo_rd_data        (rx_fifo_rd_data),
        .rx_pkt_ok_pulse     (rx_pkt_ok_pulse),
        .arp_req_commit      (arp_req_commit),
        .arp_req_mac         (arp_req_mac),
        .arp_req_ip          (arp_req_ip),
        .icmp_rx_start       (icmp_rx_start),
        .icmp_rx_byte_valid  (icmp_rx_byte_valid),
        .icmp_rx_byte        (icmp_rx_byte),
        .icmp_rx_body_idx    (icmp_rx_body_idx),
        .icmp_rx_commit      (icmp_rx_commit),
        .icmp_rx_body_len    (icmp_rx_body_len),
        .motor_rx_start      (motor_rx_start),
        .motor_rx_byte_valid (motor_rx_byte_valid),
        .motor_rx_byte       (motor_rx_byte),
        .motor_rx_byte_idx   (motor_rx_byte_idx),
        .motor_rx_commit     (motor_rx_commit),
        .motor_rx_len        (motor_rx_len),
        .echo_rx_start       (echo_rx_start),
        .echo_rx_byte_valid  (echo_rx_byte_valid),
        .echo_rx_byte        (echo_rx_byte),
        .echo_rx_byte_idx    (echo_rx_byte_idx),
        .echo_rx_commit      (echo_rx_commit),
        .echo_rx_len         (echo_rx_len),
        .pkt_src_mac         (pkt_src_mac),
        .pkt_src_ip          (pkt_src_ip),
        .pkt_src_port        (pkt_src_port)
    );

    wire        arp_tx_valid, arp_tx_done;
    wire [47:0] arp_dst_mac;
    wire [31:0] arp_dst_ip;

    arp_responder u_arp (
        .clk            (clk_sys),
        .rst_n          (sys_rst_n),
        .arp_req_commit (arp_req_commit),
        .arp_req_mac    (arp_req_mac),
        .arp_req_ip     (arp_req_ip),
        .arp_tx_valid   (arp_tx_valid),
        .arp_dst_mac    (arp_dst_mac),
        .arp_dst_ip     (arp_dst_ip),
        .arp_tx_done    (arp_tx_done)
    );

    wire        icmp_tx_valid, icmp_tx_done;
    wire [47:0] icmp_dst_mac;
    wire [31:0] icmp_dst_ip;
    wire [15:0] icmp_tx_body_len, icmp_tx_cksum;
    wire [7:0]  icmp_rd_addr, icmp_rd_data;

    icmp_responder u_icmp (
        .clk              (clk_sys),
        .rst_n            (sys_rst_n),
        .rx_start         (icmp_rx_start),
        .rx_byte_valid    (icmp_rx_byte_valid),
        .rx_byte          (icmp_rx_byte),
        .rx_body_idx      (icmp_rx_body_idx),
        .rx_commit        (icmp_rx_commit),
        .rx_body_len      (icmp_rx_body_len),
        .rx_src_mac       (pkt_src_mac),
        .rx_src_ip        (pkt_src_ip),
        .icmp_tx_valid    (icmp_tx_valid),
        .icmp_dst_mac     (icmp_dst_mac),
        .icmp_dst_ip      (icmp_dst_ip),
        .icmp_tx_body_len (icmp_tx_body_len),
        .icmp_tx_cksum    (icmp_tx_cksum),
        .icmp_rd_addr     (icmp_rd_addr),
        .icmp_rd_data     (icmp_rd_data),
        .icmp_tx_done     (icmp_tx_done)
    );

    wire        echo_tx_valid, echo_tx_done;
    wire [47:0] echo_dst_mac;
    wire [31:0] echo_dst_ip;
    wire [15:0] echo_dst_port, echo_tx_len;
    wire [8:0]  echo_rd_addr;
    wire [7:0]  echo_rd_data;

    udp_echo_engine u_udp_echo (
        .clk           (clk_sys),
        .rst_n         (sys_rst_n),
        .rx_start      (echo_rx_start),
        .rx_byte_valid (echo_rx_byte_valid),
        .rx_byte       (echo_rx_byte),
        .rx_byte_idx   (echo_rx_byte_idx),
        .rx_commit     (echo_rx_commit),
        .rx_udp_len    (echo_rx_len),
        .rx_src_mac    (pkt_src_mac),
        .rx_src_ip     (pkt_src_ip),
        .rx_src_port   (pkt_src_port),
        .echo_tx_valid (echo_tx_valid),
        .echo_dst_mac  (echo_dst_mac),
        .echo_dst_ip   (echo_dst_ip),
        .echo_dst_port (echo_dst_port),
        .echo_tx_len   (echo_tx_len),
        .echo_rd_addr  (echo_rd_addr),
        .echo_rd_data  (echo_rd_data),
        .echo_tx_done  (echo_tx_done)
    );

    wire        cmd_apply_en;
    wire [7:0]  cmd_code, cmd_duty, cmd_flags;
    wire [1:0]  cmd_dir;
    wire [15:0] cmd_wdt_ms;

    wire [1:0]  cur_dir;
    wire [7:0]  cur_duty, hw_status_byte;
    wire [15:0] cfg_wdt_ms;
    wire        cfg_wdt_en, stat_wdt_fault, stat_motor_active, stat_reversing;
    wire        ev_wdt_trip, ev_wdt_clr, ev_btn_estop;

    wire        ack_tx_valid, ack_tx_done;
    wire [47:0] ack_dst_mac;
    wire [31:0] ack_dst_ip;
    wire [15:0] ack_dst_port;
    wire [4:0]  ack_rd_addr;
    wire [7:0]  ack_rd_data;

    motor_proto_engine u_motor_proto (
        .clk           (clk_sys),
        .rst_n         (sys_rst_n),
        .rx_start      (motor_rx_start),
        .rx_byte_valid (motor_rx_byte_valid),
        .rx_byte       (motor_rx_byte),
        .rx_byte_idx   (motor_rx_byte_idx),
        .rx_commit     (motor_rx_commit),
        .rx_udp_len    (motor_rx_len),
        .rx_src_mac    (pkt_src_mac),
        .rx_src_ip     (pkt_src_ip),
        .rx_src_port   (pkt_src_port),
        .cmd_apply_en  (cmd_apply_en),
        .cmd_code      (cmd_code),
        .cmd_dir       (cmd_dir),
        .cmd_duty      (cmd_duty),
        .cmd_flags     (cmd_flags),
        .cmd_wdt_ms    (cmd_wdt_ms),
        .cur_dir       (cur_dir),
        .cur_duty      (cur_duty),
        .cfg_wdt_ms    (cfg_wdt_ms),
        .stat_wdt_fault(stat_wdt_fault),
        .hw_status_byte(hw_status_byte),
        .ack_tx_valid  (ack_tx_valid),
        .ack_dst_mac   (ack_dst_mac),
        .ack_dst_ip    (ack_dst_ip),
        .ack_dst_port  (ack_dst_port),
        .ack_rd_addr   (ack_rd_addr),
        .ack_rd_data   (ack_rd_data),
        .ack_tx_done   (ack_tx_done)
    );

    motor_safety_wrapper #(
        .CLK_FREQ_HZ       (100_000_000),
        .PWM_FREQ_HZ       (20_000),
        .DEADTIME_CYC      (200),
        .REV_PAUSE_CYC     (REV_PAUSE_CYC),
        .WDT_CYCLES_PER_MS (WDT_CYCLES_PER_MS),
        .BTN_DEBOUNCE_CYC  (BTN_DEBOUNCE_CYC)
    ) u_motor_safety (
        .clk               (clk_sys),
        .rst_n             (sys_rst_n),
        .btn0_estop        (btn0),
        .cmd_apply_en      (cmd_apply_en),
        .cmd_code          (cmd_code),
        .cmd_dir           (cmd_dir),
        .cmd_duty          (cmd_duty),
        .cmd_flags         (cmd_flags),
        .cmd_wdt_ms        (cmd_wdt_ms),
        .cur_dir           (cur_dir),
        .cur_duty          (cur_duty),
        .cfg_wdt_en        (cfg_wdt_en),
        .cfg_wdt_ms        (cfg_wdt_ms),
        .stat_wdt_fault    (stat_wdt_fault),
        .stat_motor_active (stat_motor_active),
        .stat_reversing    (stat_reversing),
        .hw_status_byte    (hw_status_byte),
        .ev_wdt_trip       (ev_wdt_trip),
        .ev_wdt_clr        (ev_wdt_clr),
        .ev_btn_estop      (ev_btn_estop),
        .motor_pwm_out     (motor_pwm_out),
        .motor_in1         (motor_in1),
        .motor_in2         (motor_in2),
        .wdt_fault_led     (wdt_fault_led),
        .board_leds        (board_leds)
    );

    eth_tx_builder #(
        .OUR_MAC   (OUR_MAC),
        .OUR_IP    (OUR_IP),
        .CTRL_PORT (CTRL_PORT),
        .ECHO_PORT (ECHO_PORT)
    ) u_tx_builder (
        .clk              (clk_sys),
        .rst_n            (sys_rst_n),
        .ack_tx_valid     (ack_tx_valid),
        .ack_dst_mac      (ack_dst_mac),
        .ack_dst_ip       (ack_dst_ip),
        .ack_dst_port     (ack_dst_port),
        .ack_rd_addr      (ack_rd_addr),
        .ack_rd_data      (ack_rd_data),
        .ack_tx_done      (ack_tx_done),
        .arp_tx_valid     (arp_tx_valid),
        .arp_dst_mac      (arp_dst_mac),
        .arp_dst_ip       (arp_dst_ip),
        .arp_tx_done      (arp_tx_done),
        .icmp_tx_valid    (icmp_tx_valid),
        .icmp_dst_mac     (icmp_dst_mac),
        .icmp_dst_ip      (icmp_dst_ip),
        .icmp_tx_body_len (icmp_tx_body_len),
        .icmp_tx_cksum    (icmp_tx_cksum),
        .icmp_rd_addr     (icmp_rd_addr),
        .icmp_rd_data     (icmp_rd_data),
        .icmp_tx_done     (icmp_tx_done),
        .echo_tx_valid    (echo_tx_valid),
        .echo_dst_mac     (echo_dst_mac),
        .echo_dst_ip      (echo_dst_ip),
        .echo_dst_port    (echo_dst_port),
        .echo_tx_len      (echo_tx_len),
        .echo_rd_addr     (echo_rd_addr),
        .echo_rd_data     (echo_rd_data),
        .echo_tx_done     (echo_tx_done),
        .fifo_full        (tx_fifo_full),
        .fifo_wr_en       (tx_fifo_wr_en),
        .fifo_wr_data     (tx_fifo_wr_data),
        .frame_wr_gray    (frame_wr_gray_sys)
    );

    uart_status_tx #(
        .CLKS_PER_BIT (UART_CLKS_PER_BIT)
    ) u_uart_tx (
        .clk          (clk_sys),
        .rst_n        (sys_rst_n),
        .phy_link_up  (phy_link_up),
        .ev_wdt_trip  (ev_wdt_trip),
        .ev_wdt_clr   (ev_wdt_clr),
        .ev_btn_estop (ev_btn_estop),
        .uart_txd     (usb_uart_txd)
    );

    reg [21:0] act_cnt;
    always @(posedge clk_sys or negedge sys_rst_n) begin
        if (!sys_rst_n)
            act_cnt <= 22'd0;
        else if (rx_pkt_ok_pulse)
            act_cnt <= 22'd4_000_000;
        else if (act_cnt > 22'd0)
            act_cnt <= act_cnt - 22'd1;
    end

    assign led0_g = phy_link_up;
    assign led0_b = (act_cnt > 22'd0);

endmodule
