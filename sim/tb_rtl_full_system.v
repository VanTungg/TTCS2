`timescale 1ns / 1ps

module tb_rtl_full_system;

    reg        sys_clock      = 1'b0;
    reg        reset_n        = 1'b0;
    reg        btn0           = 1'b0;
    wire       usb_uart_txd;

    wire       eth_ref_clk;
    wire       eth_mii_rst_n;
    wire       eth_mdc;
    wire       eth_mdio;
    reg        eth_mii_rx_clk = 1'b0;
    reg        eth_mii_rx_dv  = 1'b0;
    reg        eth_mii_rx_er  = 1'b0;
    reg  [3:0] eth_mii_rxd    = 4'd0;
    reg        eth_mii_tx_clk = 1'b0;
    wire       eth_mii_tx_en;
    wire [3:0] eth_mii_txd;

    wire       motor_pwm_out, motor_in1, motor_in2, wdt_fault_led;
    wire [3:0] board_leds;
    wire       led0_g, led0_b;

    always #5  sys_clock      = ~sys_clock;
    always #20 eth_mii_rx_clk = ~eth_mii_rx_clk;
    always #20 eth_mii_tx_clk = ~eth_mii_tx_clk;

    top_rtl_motor_eth #(
        .PHY_RST_CYCLES    (32),
        .MDIO_POLL_CYCLES  (200),
        .REV_PAUSE_CYC     (4000),
        .WDT_CYCLES_PER_MS (200),
        .BTN_DEBOUNCE_CYC  (16),
        .UART_CLKS_PER_BIT (8)
    ) dut (
        .sys_clock      (sys_clock),
        .reset_n        (reset_n),
        .btn0           (btn0),
        .usb_uart_txd   (usb_uart_txd),
        .eth_ref_clk    (eth_ref_clk),
        .eth_mii_rst_n  (eth_mii_rst_n),
        .eth_mdc        (eth_mdc),
        .eth_mdio       (eth_mdio),
        .eth_mii_rx_clk (eth_mii_rx_clk),
        .eth_mii_rx_dv  (eth_mii_rx_dv),
        .eth_mii_rx_er  (eth_mii_rx_er),
        .eth_mii_rxd    (eth_mii_rxd),
        .eth_mii_tx_clk (eth_mii_tx_clk),
        .eth_mii_tx_en  (eth_mii_tx_en),
        .eth_mii_txd    (eth_mii_txd),
        .motor_pwm_out  (motor_pwm_out),
        .motor_in1      (motor_in1),
        .motor_in2      (motor_in2),
        .wdt_fault_led  (wdt_fault_led),
        .board_leds     (board_leds),
        .led0_g         (led0_g),
        .led0_b         (led0_b)
    );

    integer err_cnt = 0;
    integer pass_cnt = 0;

    task check_cond;
        input cond;
        input [639:0] msg;
        begin
            if (cond !== 1'b1) begin
                $display("[FAIL] @%0t ns: %0s", $time, msg);
                err_cnt = err_cnt + 1;
            end else begin
                $display("[PASS] @%0t ns: %0s", $time, msg);
                pass_cnt = pass_cnt + 1;
            end
        end
    endtask

    reg  [31:0] tb_crc32_in;
    reg  [7:0]  tb_crc32_d;
    wire [31:0] tb_crc32_out;
    eth_crc32_byte u_tb_crc32 (.crc_in(tb_crc32_in), .data_in(tb_crc32_d), .crc_out(tb_crc32_out));

    reg  [15:0] tb_crc16_in;
    reg  [7:0]  tb_crc16_d;
    wire [15:0] tb_crc16_out;
    crc16_ccitt_byte u_tb_crc16 (.crc_in(tb_crc16_in), .data_in(tb_crc16_d), .crc_out(tb_crc16_out));

    reg [7:0] tx_frame [0:255];
    reg [7:0] rx_cap   [0:255];
    integer   rx_cap_len;

    function [31:0] calc_crc32_buf;
        input integer start_idx;
        input integer len;
        reg [31:0] c;
        integer idx, b;
        begin
            c = 32'hFFFFFFFF;
            for (idx = 0; idx < len; idx = idx + 1) begin
                for (b = 0; b < 8; b = b + 1) begin
                    if ((c[0] ^ tx_frame[start_idx + idx][b]) == 1'b1)
                        c = {1'b0, c[31:1]} ^ 32'hEDB88320;
                    else
                        c = {1'b0, c[31:1]};
                end
            end
            calc_crc32_buf = ~c;
        end
    endfunction

    function [15:0] calc_crc16_buf;
        input integer start_idx;
        input integer len;
        reg [15:0] c;
        integer idx, b;
        begin
            c = 16'hFFFF;
            for (idx = 0; idx < len; idx = idx + 1) begin
                c = c ^ {tx_frame[start_idx + idx], 8'h00};
                for (b = 0; b < 8; b = b + 1) begin
                    if (c[15])
                        c = {c[14:0], 1'b0} ^ 16'h1021;
                    else
                        c = {c[14:0], 1'b0};
                end
            end
            calc_crc16_buf = c;
        end
    endfunction

    function [15:0] calc_ip_cksum;
        input integer eth_off;
        reg [31:0] s;
        integer idx;
        begin
            s = 32'd0;
            for (idx = 0; idx < 20; idx = idx + 2) begin
                if (idx != 10)
                    s = s + {tx_frame[eth_off + idx], tx_frame[eth_off + idx + 1]};
            end
            s = (s & 32'hFFFF) + (s >> 16);
            s = (s & 32'hFFFF) + (s >> 16);
            calc_ip_cksum = ~s[15:0];
        end
    endfunction

    task send_mii_frame;
        input integer frame_len;
        integer send_len, i;
        reg [31:0] fcs;
        begin
            send_len = (frame_len < 60) ? 60 : frame_len;
            for (i = frame_len; i < send_len; i = i + 1)
                tx_frame[i] = 8'h00;
            fcs = calc_crc32_buf(0, send_len);
            tx_frame[send_len + 0] = fcs[7:0];
            tx_frame[send_len + 1] = fcs[15:8];
            tx_frame[send_len + 2] = fcs[23:16];
            tx_frame[send_len + 3] = fcs[31:24];
            send_len = send_len + 4;

            for (i = 0; i < 7; i = i + 1) begin
                @(negedge eth_mii_rx_clk);
                eth_mii_rx_dv = 1'b1; eth_mii_rx_er = 1'b0; eth_mii_rxd = 4'h5;
                @(negedge eth_mii_rx_clk);
                eth_mii_rxd = 4'h5;
            end
            @(negedge eth_mii_rx_clk);
            eth_mii_rxd = 4'h5;
            @(negedge eth_mii_rx_clk);
            eth_mii_rxd = 4'hD;

            for (i = 0; i < send_len; i = i + 1) begin
                @(negedge eth_mii_rx_clk);
                eth_mii_rxd = tx_frame[i][3:0];
                @(negedge eth_mii_rx_clk);
                eth_mii_rxd = tx_frame[i][7:4];
            end
            @(negedge eth_mii_rx_clk);
            eth_mii_rx_dv = 1'b0;
            eth_mii_rxd   = 4'h0;
            repeat (12) @(posedge eth_mii_rx_clk);
        end
    endtask

    task recv_mii_frame;
        input integer timeout_cycles;
        integer t, sfd_found, hi, b_idx;
        reg [3:0] lo_nib;
        reg [7:0] cur_b;
        reg [31:0] crc_chk;
        integer i, bit_i;
        begin
            rx_cap_len = 0;
            t = 0;
            while (!eth_mii_tx_en && t < timeout_cycles) begin
                @(posedge eth_mii_tx_clk);
                t = t + 1;
            end
            if (!eth_mii_tx_en) begin
                $display("[WARN] recv_mii_frame timed out waiting for tx_en");
            end else begin

                sfd_found = 0;
                hi = 0;
                while (eth_mii_tx_en) begin
                    @(posedge eth_mii_tx_clk);
                    if (eth_mii_tx_en) begin
                        if (!sfd_found) begin
                            if (eth_mii_txd == 4'hD)
                                sfd_found = 1;
                        end else begin
                            if (!hi) begin
                                lo_nib = eth_mii_txd;
                                hi = 1;
                            end else begin
                                cur_b = {eth_mii_txd, lo_nib};
                                rx_cap[rx_cap_len] = cur_b;
                                rx_cap_len = rx_cap_len + 1;
                                hi = 0;
                            end
                        end
                    end
                end

                crc_chk = 32'hFFFFFFFF;
                for (i = 0; i < rx_cap_len; i = i + 1) begin
                    for (bit_i = 0; bit_i < 8; bit_i = bit_i + 1) begin
                        if ((crc_chk[0] ^ rx_cap[i][bit_i]) == 1'b1)
                            crc_chk = {1'b0, crc_chk[31:1]} ^ 32'hEDB88320;
                        else
                            crc_chk = {1'b0, crc_chk[31:1]};
                    end
                end
                check_cond((rx_cap_len >= 64) && (crc_chk == 32'hDEBB20E3),
                           "Captured TX frame has valid length (>=64B) & valid CRC-32 FCS");
            end
        end
    endtask

    task build_eth_ipv4_udp_hdr;
        input [15:0] src_port;
        input [15:0] dst_port;
        input [15:0] payload_len;
        reg [15:0] ip_tot, udp_len, cks;
        begin
            ip_tot  = 16'd28 + payload_len;
            udp_len = 16'd8 + payload_len;

            tx_frame[0]=8'h00; tx_frame[1]=8'h0A; tx_frame[2]=8'h35;
            tx_frame[3]=8'h00; tx_frame[4]=8'h01; tx_frame[5]=8'h02;

            tx_frame[6]=8'h08; tx_frame[7]=8'h8F; tx_frame[8]=8'hC3;
            tx_frame[9]=8'h55; tx_frame[10]=8'hAA; tx_frame[11]=8'hAF;

            tx_frame[12]=8'h08; tx_frame[13]=8'h00;

            tx_frame[14]=8'h45; tx_frame[15]=8'h00;
            tx_frame[16]=ip_tot[15:8]; tx_frame[17]=ip_tot[7:0];
            tx_frame[18]=8'h12; tx_frame[19]=8'h34;
            tx_frame[20]=8'h00; tx_frame[21]=8'h00;
            tx_frame[22]=8'h80; tx_frame[23]=8'h11;
            tx_frame[24]=8'h00; tx_frame[25]=8'h00;
            tx_frame[26]=8'd192; tx_frame[27]=8'd168; tx_frame[28]=8'd1; tx_frame[29]=8'd100;
            tx_frame[30]=8'd192; tx_frame[31]=8'd168; tx_frame[32]=8'd1; tx_frame[33]=8'd10;
            cks = calc_ip_cksum(14);
            tx_frame[24]=cks[15:8]; tx_frame[25]=cks[7:0];

            tx_frame[34]=src_port[15:8]; tx_frame[35]=src_port[7:0];
            tx_frame[36]=dst_port[15:8]; tx_frame[37]=dst_port[7:0];
            tx_frame[38]=udp_len[15:8];  tx_frame[39]=udp_len[7:0];
            tx_frame[40]=8'h00;          tx_frame[41]=8'h00;
        end
    endtask

    task send_motor_cmd_frame;
        input [7:0]  cmd;
        input [31:0] seq;
        input [7:0]  dir;
        input [7:0]  duty;
        input [7:0]  flags;
        input [15:0] wdt_ms;
        input        bad_crc;
        reg [15:0] crc16;
        begin
            build_eth_ipv4_udp_hdr(16'd50000, 16'd5005, 16'd16);
            tx_frame[42] = 8'h4D; tx_frame[43] = 8'h43;
            tx_frame[44] = 8'h01; tx_frame[45] = cmd;
            tx_frame[46] = seq[31:24]; tx_frame[47] = seq[23:16];
            tx_frame[48] = seq[15:8];  tx_frame[49] = seq[7:0];
            tx_frame[50] = dir;        tx_frame[51] = duty;
            tx_frame[52] = flags;      tx_frame[53] = 8'h00;
            tx_frame[54] = wdt_ms[15:8]; tx_frame[55] = wdt_ms[7:0];
            crc16 = calc_crc16_buf(42, 14);
            if (bad_crc) crc16 = crc16 ^ 16'hFFFF;
            tx_frame[56] = crc16[15:8]; tx_frame[57] = crc16[7:0];
            fork
                send_mii_frame(58);
                recv_mii_frame(4000);
            join
        end
    endtask

    wire [7:0]  ack_status  = rx_cap[45];
    wire [31:0] ack_seq     = {rx_cap[46],rx_cap[47],rx_cap[48],rx_cap[49]};
    wire [7:0]  ack_dir     = rx_cap[51];
    wire [7:0]  ack_duty    = rx_cap[52];
    wire [7:0]  ack_hw_stat = rx_cap[53];

    integer i, tmo;
    reg [8*9-1:0] vec_str;
    reg [31:0] c32;
    reg [15:0] c16;
    reg        saw_tx;

    initial begin
        vec_str = "123456789";

        c32 = 32'hFFFFFFFF;
        c16 = 16'hFFFF;
        for (i = 8; i >= 0; i = i - 1) begin
            tb_crc32_in = c32;
            tb_crc32_d  = vec_str[i*8 +: 8];
            tb_crc16_in = c16;
            tb_crc16_d  = vec_str[i*8 +: 8];
            #1;
            c32 = tb_crc32_out;
            c16 = tb_crc16_out;
        end
        check_cond((~c32) == 32'hCBF43926, "Test 1a: IEEE CRC-32(\"123456789\") == 0xCBF43926");
        check_cond(c16 == 16'h29B1,       "Test 1b: CRC-16/CCITT-FALSE(\"123456789\") == 0x29B1");

        reset_n = 1'b0;
        repeat (20) @(posedge sys_clock);
        reset_n = 1'b1;
        repeat (150) @(posedge sys_clock);
        check_cond(eth_mii_rst_n === 1'b1, "Test 2: Reset released and eth_mii_rst_n HIGH");
        check_cond(board_leds == 4'b0000 && !wdt_fault_led, "Test 2b: Safe boot state (WDT off, motor stopped)");

        tx_frame[0]=8'hFF; tx_frame[1]=8'hFF; tx_frame[2]=8'hFF;
        tx_frame[3]=8'hFF; tx_frame[4]=8'hFF; tx_frame[5]=8'hFF;
        tx_frame[6]=8'h08; tx_frame[7]=8'h8F; tx_frame[8]=8'hC3;
        tx_frame[9]=8'h55; tx_frame[10]=8'hAA; tx_frame[11]=8'hAF;
        tx_frame[12]=8'h08; tx_frame[13]=8'h06;
        tx_frame[14]=8'h00; tx_frame[15]=8'h01; tx_frame[16]=8'h08; tx_frame[17]=8'h00;
        tx_frame[18]=8'h06; tx_frame[19]=8'h04; tx_frame[20]=8'h00; tx_frame[21]=8'h01;
        tx_frame[22]=8'h08; tx_frame[23]=8'h8F; tx_frame[24]=8'hC3;
        tx_frame[25]=8'h55; tx_frame[26]=8'hAA; tx_frame[27]=8'hAF;
        tx_frame[28]=8'd192; tx_frame[29]=8'd168; tx_frame[30]=8'd1; tx_frame[31]=8'd100;
        for (i=32; i<38; i=i+1) tx_frame[i] = 8'h00;
        tx_frame[38]=8'd192; tx_frame[39]=8'd168; tx_frame[40]=8'd1; tx_frame[41]=8'd10;
        fork
            send_mii_frame(42);
            recv_mii_frame(4000);
        join
        check_cond(rx_cap[12]==8'h08 && rx_cap[13]==8'h06 && rx_cap[21]==8'h02 &&
                   rx_cap[28]==8'd192 && rx_cap[29]==8'd168 && rx_cap[30]==8'd1 && rx_cap[31]==8'd10,
                   "Test 3: ARP Reply returns FPGA MAC/IP 192.168.1.10");

        tx_frame[0]=8'h00; tx_frame[1]=8'h0A; tx_frame[2]=8'h35;
        tx_frame[3]=8'h00; tx_frame[4]=8'h01; tx_frame[5]=8'h02;
        tx_frame[6]=8'h08; tx_frame[7]=8'h8F; tx_frame[8]=8'hC3;
        tx_frame[9]=8'h55; tx_frame[10]=8'hAA; tx_frame[11]=8'hAF;
        tx_frame[12]=8'h08; tx_frame[13]=8'h00;
        tx_frame[14]=8'h45; tx_frame[15]=8'h00; tx_frame[16]=8'h00; tx_frame[17]=8'd36;
        tx_frame[18]=8'h00; tx_frame[19]=8'h01; tx_frame[20]=8'h00; tx_frame[21]=8'h00;
        tx_frame[22]=8'd64; tx_frame[23]=8'h01; tx_frame[24]=8'h00; tx_frame[25]=8'h00;
        tx_frame[26]=8'd192; tx_frame[27]=8'd168; tx_frame[28]=8'd1; tx_frame[29]=8'd100;
        tx_frame[30]=8'd192; tx_frame[31]=8'd168; tx_frame[32]=8'd1; tx_frame[33]=8'd10;
        c16 = calc_ip_cksum(14);
        tx_frame[24]=c16[15:8]; tx_frame[25]=c16[7:0];
        tx_frame[34]=8'h08; tx_frame[35]=8'h00; tx_frame[36]=8'h00; tx_frame[37]=8'h00;
        tx_frame[38]=8'hCA; tx_frame[39]=8'hFE; tx_frame[40]=8'h00; tx_frame[41]=8'h07;
        tx_frame[42]="T";   tx_frame[43]="T";   tx_frame[44]="C";   tx_frame[45]="S";
        tx_frame[46]="R";   tx_frame[47]="T";   tx_frame[48]="L";   tx_frame[49]="!";
        fork
            send_mii_frame(50);
            recv_mii_frame(4000);
        join
        check_cond(rx_cap[23]==8'h01 && rx_cap[34]==8'h00 && rx_cap[38]==8'hCA &&
                   rx_cap[39]==8'hFE && rx_cap[42]=="T" && rx_cap[49]=="!",
                   "Test 4: ICMP Ping Reply Type=0 preserves ID/Seq/Payload");

        build_eth_ipv4_udp_hdr(16'd54321, 16'd5006, 16'd9);
        tx_frame[42]="H"; tx_frame[43]="I"; tx_frame[44]="_"; tx_frame[45]="R";
        tx_frame[46]="T"; tx_frame[47]="L"; tx_frame[48]="5"; tx_frame[49]="0"; tx_frame[50]="6";
        fork
            send_mii_frame(51);
            recv_mii_frame(4000);
        join
        check_cond({rx_cap[34],rx_cap[35]}==16'd5006 && {rx_cap[36],rx_cap[37]}==16'd54321 &&
                   rx_cap[42]=="H" && rx_cap[50]=="6",
                   "Test 5: Raw UDP Echo (5006) echoes exact payload");

        build_eth_ipv4_udp_hdr(16'd50000, 16'd5005, 16'd4);
        tx_frame[42]=8'hAA; tx_frame[43]=8'hBB; tx_frame[44]=8'hCC; tx_frame[45]=8'hDD;
        fork send_mii_frame(46); recv_mii_frame(4000); join
        check_cond({rx_cap[42],rx_cap[43]}==16'h4D41 && ack_status==8'h01, "Test 6a: Reject BAD_LEN");

        send_motor_cmd_frame(8'h01, 32'd1, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_seq==32'd1, "Test 6b: CMD_PING ACK_OK (seq=1)");

        send_motor_cmd_frame(8'h01, 32'd1, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h07, "Test 6c: Reject DUPLICATE_SEQ");

        send_motor_cmd_frame(8'h01, 32'd1, 8'd0, 8'd0, 8'd2, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_seq==32'd1, "Test 6d: Accept duplicate seq with ALLOW_DUP flag");

        build_eth_ipv4_udp_hdr(16'd50000, 16'd5005, 16'd16);
        tx_frame[42]=8'hBE; tx_frame[43]=8'hEF; tx_frame[44]=8'h01; tx_frame[45]=8'h01;
        tx_frame[46]=8'h00; tx_frame[47]=8'h00; tx_frame[48]=8'h00; tx_frame[49]=8'h0A;
        for (i=50; i<56; i=i+1) tx_frame[i] = 8'h00;
        c16 = calc_crc16_buf(42, 14);
        tx_frame[56]=c16[15:8]; tx_frame[57]=c16[7:0];
        fork send_mii_frame(58); recv_mii_frame(4000); join
        check_cond(ack_status==8'h02, "Test 6e: Reject BAD_MAGIC");

        build_eth_ipv4_udp_hdr(16'd50000, 16'd5005, 16'd16);
        tx_frame[42]=8'h4D; tx_frame[43]=8'h43; tx_frame[44]=8'h09; tx_frame[45]=8'h01;
        tx_frame[46]=8'h00; tx_frame[47]=8'h00; tx_frame[48]=8'h00; tx_frame[49]=8'h0B;
        for (i=50; i<56; i=i+1) tx_frame[i] = 8'h00;
        c16 = calc_crc16_buf(42, 14);
        tx_frame[56]=c16[15:8]; tx_frame[57]=c16[7:0];
        fork send_mii_frame(58); recv_mii_frame(4000); join
        check_cond(ack_status==8'h03, "Test 6f: Reject BAD_VERSION");

        send_motor_cmd_frame(8'h01, 32'd2, 8'd0, 8'd0, 8'd0, 16'd0, 1'b1);
        check_cond(ack_status==8'h04, "Test 6g: Reject BAD_CRC");

        send_motor_cmd_frame(8'hFE, 32'd2, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h05, "Test 6h: Reject BAD_CMD");

        send_motor_cmd_frame(8'h02, 32'd3, 8'd3, 8'd50, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h06, "Test 6i: Reject BAD_PARAM (dir=3)");
        send_motor_cmd_frame(8'h02, 32'd3, 8'd1, 8'd120, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h06, "Test 6j: Reject BAD_PARAM (duty=120)");

        send_motor_cmd_frame(8'h02, 32'd4, 8'd1, 8'd50, 8'h00, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_dir==8'd1 && ack_duty==8'd50 &&
                   motor_in1===1'b1 && motor_in2===1'b0 && board_leds[1:0]==2'b11,
                   "Test 7a: SET_MOTOR FWD 50% activates IN1 & LD4+LD5");

        send_motor_cmd_frame(8'h02, 32'd5, 8'd2, 8'd50, 8'h00, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_dir==8'd0 && (ack_hw_stat & 8'h40)!=8'd0 &&
                   motor_in1===1'b0 && motor_in2===1'b0,
                   "Test 7b: Direct FWD->REV enters safe coast pause (reversing bit set)");

        send_motor_cmd_frame(8'h02, 32'd101, 8'd2, 8'd75, 8'h00, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_dir==8'd0 && (ack_hw_stat & 8'h40)!=8'd0 &&
                   motor_in2===1'b0,
                   "Test 7e: Mid-reversal SET_MOTOR preserves coast pause (stays stopped)");

        repeat (4500) @(posedge sys_clock);
        check_cond(motor_in1===1'b0 && motor_in2===1'b1 && board_leds[2]===1'b1 && board_leds[0]===1'b1,
                   "Test 7c: Completes reversal cleanly into REV (IN2 + LD4+LD6)");

        send_motor_cmd_frame(8'h07, 32'd102, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_dir==8'd2 && ack_duty==8'd75,
                   "Test 7f: Mid-reversal pending_duty updated to 75%");

        send_motor_cmd_frame(8'h03, 32'd100, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        repeat (300) @(posedge sys_clock);
        check_cond(ack_status==8'h00 && ack_dir==8'd0 && motor_in1===1'b0 && motor_in2===1'b0 && board_leds==4'b0000,
                   "Test 7d: CMD_STOP halts motor cleanly (LD4..LD6 OFF)");

        send_motor_cmd_frame(8'h02, 32'd6, 8'd1, 8'd50, 8'h01, 16'd100, 1'b0);
        check_cond(ack_status==8'h00 && (ack_hw_stat & 8'h80)!=8'd0, "Test 8a: Enable WDT=100ms");

        repeat (25000) @(posedge sys_clock);
        check_cond(wdt_fault_led===1'b1 && board_leds[3]===1'b1 && motor_in1===1'b0 && motor_in2===1'b0,
                   "Test 8b: Hardware WDT trips -> LD7 ON & motor stopped");

        send_motor_cmd_frame(8'h02, 32'd7, 8'd1, 8'd50, 8'h01, 16'd0, 1'b0);
        check_cond(ack_status==8'h08, "Test 8c: Drive command rejected with ERR_WDT_FAULT");

        send_motor_cmd_frame(8'h05, 32'd8, 8'd0, 8'd0, 8'h00, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && !wdt_fault_led && (ack_hw_stat & 8'h01)==8'd0,
                   "Test 8d: CMD_CLEAR_FAULT clears WDT fault (LD7 OFF)");

        send_motor_cmd_frame(8'h02, 32'd9, 8'd1, 8'd60, 8'h00, 16'd0, 1'b0);
        repeat (50) @(posedge sys_clock);
        check_cond(motor_in1===1'b1, "Test 9a: Motor FWD before BTN0 press");
        btn0 = 1'b1;
        repeat (40) @(posedge sys_clock);
        btn0 = 1'b0;
        repeat (300) @(posedge sys_clock);
        check_cond(motor_in1===1'b0 && motor_in2===1'b0 && board_leds==4'b0000,
                   "Test 9b: BTN0 emergency stop halts motor safely");

        btn0 = 1'b1;
        repeat (40) @(posedge sys_clock);
        send_motor_cmd_frame(8'h02, 32'd10, 8'd1, 8'd60, 8'h00, 16'd0, 1'b0);
        check_cond(ack_dir==8'd0 && motor_in1===1'b0 && motor_in2===1'b0,
                   "Test 9c: Held BTN0 blocks SET_MOTOR until released");
        btn0 = 1'b0;
        repeat (40) @(posedge sys_clock);

        build_eth_ipv4_udp_hdr(16'd50000, 16'd5005, 16'd16);
        tx_frame[20] = 8'h20;
        tx_frame[24] = 8'h00; tx_frame[25] = 8'h00;
        c16 = calc_ip_cksum(14);
        tx_frame[24] = c16[15:8]; tx_frame[25] = c16[7:0];
        tx_frame[42] = 8'h4D; tx_frame[43] = 8'h43; tx_frame[44] = 8'h01; tx_frame[45] = 8'h01;
        tx_frame[46] = 8'h00; tx_frame[47] = 8'h00; tx_frame[48] = 8'h00; tx_frame[49] = 8'h0B;
        for (i = 50; i < 56; i = i + 1) tx_frame[i] = 8'h00;
        c16 = calc_crc16_buf(42, 14);
        tx_frame[56] = c16[15:8]; tx_frame[57] = c16[7:0];
        saw_tx = 1'b0;
        fork
            send_mii_frame(58);
            begin
                for (tmo = 0; tmo < 3000; tmo = tmo + 1) begin
                    @(posedge eth_mii_tx_clk);
                    if (eth_mii_tx_en) saw_tx = 1'b1;
                end
            end
        join
        check_cond(!saw_tx, "Test 10a: Fragmented IPv4 packet (MF=1) dropped silently");
        send_motor_cmd_frame(8'h01, 32'd11, 8'd0, 8'd0, 8'd0, 16'd0, 1'b0);
        check_cond(ack_status==8'h00 && ack_seq==32'd11,
                   "Test 10b: Normal CMD_PING works cleanly after dropped fragment");

        $display("============================================================");
        $display(" SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, err_cnt);
        $display("============================================================");
        if (err_cnt == 0)
            $display("=== ALL TESTS PASSED (0 errors) ===");
        else
            $display("=== SIMULATION FAILED (%0d errors) ===", err_cnt);

        $finish;
    end

endmodule
