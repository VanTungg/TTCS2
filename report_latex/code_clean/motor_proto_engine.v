`timescale 1ns / 1ps

module motor_proto_engine (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        rx_start,
    input  wire        rx_byte_valid,
    input  wire [7:0]  rx_byte,
    input  wire [15:0] rx_byte_idx,
    input  wire        rx_commit,
    input  wire [15:0] rx_udp_len,
    input  wire [47:0] rx_src_mac,
    input  wire [31:0] rx_src_ip,
    input  wire [15:0] rx_src_port,

    output reg         cmd_apply_en,
    output reg  [7:0]  cmd_code,
    output reg  [1:0]  cmd_dir,
    output reg  [7:0]  cmd_duty,
    output reg  [7:0]  cmd_flags,
    output reg  [15:0] cmd_wdt_ms,

    input  wire [1:0]  cur_dir,
    input  wire [7:0]  cur_duty,
    input  wire [15:0] cfg_wdt_ms,
    input  wire        stat_wdt_fault,
    input  wire [7:0]  hw_status_byte,

    output reg         ack_tx_valid,
    output reg  [47:0] ack_dst_mac,
    output reg  [31:0] ack_dst_ip,
    output reg  [15:0] ack_dst_port,
    input  wire [4:0]  ack_rd_addr,
    output wire [7:0]  ack_rd_data,
    input  wire        ack_tx_done
);

    localparam [7:0] ERR_ACK_OK        = 8'h00,
                     ERR_BAD_LEN       = 8'h01,
                     ERR_BAD_MAGIC     = 8'h02,
                     ERR_BAD_VERSION   = 8'h03,
                     ERR_BAD_CRC       = 8'h04,
                     ERR_BAD_CMD       = 8'h05,
                     ERR_BAD_PARAM     = 8'h06,
                     ERR_DUPLICATE_SEQ = 8'h07,
                     ERR_WDT_FAULT     = 8'h08;

    localparam [7:0] CMD_PING        = 8'h01,
                     CMD_SET_MOTOR   = 8'h02,
                     CMD_STOP        = 8'h03,
                     CMD_HEARTBEAT   = 8'h04,
                     CMD_CLEAR_FAULT = 8'h05,
                     CMD_SET_WDT     = 8'h06,
                     CMD_GET_STATUS  = 8'h07;

    localparam integer CMD_PACKET_LEN = 16;
    localparam integer ACK_PACKET_LEN = 20;
    localparam [15:0]  WDT_MIN_MS     = 16'd50,
                       WDT_MAX_MS     = 16'd10000;

    reg [7:0]  rx_buf [0:15];
    reg [7:0]  ack_buf [0:19];
    assign ack_rd_data = (ack_rd_addr < 5'd20) ? ack_buf[ack_rd_addr] : 8'h00;

    reg  [15:0] rx_crc_reg;
    wire [15:0] rx_crc_next;
    crc16_ccitt_byte u_rx_crc16 (
        .crc_in  (rx_crc_reg),
        .data_in (rx_byte),
        .crc_out (rx_crc_next)
    );

    reg  [4:0]  tx_crc_idx;
    reg  [15:0] tx_crc_reg;
    wire [7:0]  tx_crc_byte = ack_buf[tx_crc_idx];
    wire [15:0] tx_crc_next;
    crc16_ccitt_byte u_tx_crc16 (
        .crc_in  (tx_crc_reg),
        .data_in (tx_crc_byte),
        .crc_out (tx_crc_next)
    );

    reg        has_last_seq;
    reg [31:0] last_seq;
    reg [15:0] rx_ok_cnt;
    reg [15:0] rx_err_cnt;

    wire [15:0] pkt_magic   = {rx_buf[0], rx_buf[1]};
    wire [7:0]  pkt_version = rx_buf[2];
    wire [7:0]  pkt_cmd     = rx_buf[3];
    wire [31:0] pkt_seq     = {rx_buf[4], rx_buf[5], rx_buf[6], rx_buf[7]};
    wire [7:0]  pkt_dir     = rx_buf[8];
    wire [7:0]  pkt_duty    = rx_buf[9];
    wire [7:0]  pkt_flags   = rx_buf[10];
    wire [15:0] pkt_wdt_ms  = {rx_buf[12], rx_buf[13]};
    wire [15:0] pkt_crc16   = {rx_buf[14], rx_buf[15]};

    wire cmd_valid_op = (pkt_cmd >= CMD_PING) && (pkt_cmd <= CMD_GET_STATUS);
    wire motor_params_bad = (pkt_dir > 8'd2) || (pkt_duty > 8'd100) ||
                            ((pkt_wdt_ms != 16'd0) && ((pkt_wdt_ms < WDT_MIN_MS) || (pkt_wdt_ms > WDT_MAX_MS)));
    wire wdt_params_bad   = (pkt_wdt_ms < WDT_MIN_MS) || (pkt_wdt_ms > WDT_MAX_MS);
    wire bad_param_now    = ((pkt_cmd == CMD_SET_MOTOR) && motor_params_bad) ||
                            ((pkt_cmd == CMD_SET_WDT) && wdt_params_bad);

    localparam [2:0] P_IDLE      = 3'd0,
                     P_WAIT1     = 3'd1,
                     P_WAIT2     = 3'd2,
                     P_WAIT3     = 3'd3,
                     P_BUILD_ACK = 3'd4,
                     P_CALC_CRC  = 3'd5,
                     P_WAIT_TX   = 3'd6;

    reg [2:0]  pstate;
    reg [7:0]  ack_status_r;
    reg [31:0] ack_seq_r;
    reg [7:0]  ack_cmd_echo_r;
    integer    k;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pstate         <= P_IDLE;
            rx_crc_reg     <= 16'hFFFF;
            tx_crc_idx     <= 5'd0;
            tx_crc_reg     <= 16'hFFFF;
            has_last_seq   <= 1'b0;
            last_seq       <= 32'd0;
            rx_ok_cnt      <= 16'd0;
            rx_err_cnt     <= 16'd0;
            cmd_apply_en   <= 1'b0;
            cmd_code       <= 8'd0;
            cmd_dir        <= 2'd0;
            cmd_duty       <= 8'd0;
            cmd_flags      <= 8'd0;
            cmd_wdt_ms     <= 16'd0;
            ack_tx_valid   <= 1'b0;
            ack_dst_mac    <= 48'd0;
            ack_dst_ip     <= 32'd0;
            ack_dst_port   <= 16'd0;
            ack_status_r   <= 8'd0;
            ack_seq_r      <= 32'd0;
            ack_cmd_echo_r <= 8'd0;
            for (k = 0; k < 16; k = k + 1) rx_buf[k]  <= 8'd0;
            for (k = 0; k < 20; k = k + 1) ack_buf[k] <= 8'd0;
        end else begin
            cmd_apply_en <= 1'b0;

            if (pstate == P_IDLE) begin
                if (rx_start) begin
                    rx_crc_reg <= 16'hFFFF;
                    for (k = 0; k < 16; k = k + 1)
                        rx_buf[k] <= 8'd0;
                end
                if (rx_byte_valid && (rx_byte_idx < 16'd16)) begin
                    rx_buf[rx_byte_idx[3:0]] <= rx_byte;
                    if (rx_byte_idx < 16'd14)
                        rx_crc_reg <= rx_crc_next;
                end
            end

            case (pstate)
                P_IDLE: begin
                    ack_tx_valid <= 1'b0;
                    if (rx_commit) begin
                        ack_dst_mac  <= rx_src_mac;
                        ack_dst_ip   <= rx_src_ip;
                        ack_dst_port <= rx_src_port;

                        if (rx_udp_len != CMD_PACKET_LEN[15:0]) begin
                            ack_status_r   <= ERR_BAD_LEN;
                            ack_seq_r      <= 32'd0;
                            ack_cmd_echo_r <= 8'd0;
                            rx_err_cnt     <= rx_err_cnt + 16'd1;
                            pstate         <= P_BUILD_ACK;
                        end else begin
                            ack_seq_r      <= pkt_seq;
                            ack_cmd_echo_r <= pkt_cmd;

                            if (pkt_magic != 16'h4D43) begin
                                ack_status_r <= ERR_BAD_MAGIC;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else if (pkt_version != 8'h01) begin
                                ack_status_r <= ERR_BAD_VERSION;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else if (rx_crc_reg != pkt_crc16) begin
                                ack_status_r <= ERR_BAD_CRC;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else if (!cmd_valid_op) begin
                                ack_status_r <= ERR_BAD_CMD;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else if (bad_param_now) begin
                                ack_status_r <= ERR_BAD_PARAM;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else if (!pkt_flags[1] && has_last_seq && (pkt_seq == last_seq)) begin
                                ack_status_r <= ERR_DUPLICATE_SEQ;
                                rx_err_cnt   <= rx_err_cnt + 16'd1;
                                pstate       <= P_BUILD_ACK;
                            end else begin
                                if (!pkt_flags[1]) begin
                                    has_last_seq <= 1'b1;
                                    last_seq     <= pkt_seq;
                                end
                                if ((pkt_cmd == CMD_SET_MOTOR) && stat_wdt_fault) begin
                                    ack_status_r <= ERR_WDT_FAULT;
                                    rx_err_cnt   <= rx_err_cnt + 16'd1;
                                    pstate       <= P_BUILD_ACK;
                                end else begin
                                    ack_status_r <= ERR_ACK_OK;
                                    rx_ok_cnt    <= rx_ok_cnt + 16'd1;
                                    cmd_apply_en <= 1'b1;
                                    cmd_code     <= pkt_cmd;
                                    cmd_dir      <= pkt_dir[1:0];
                                    cmd_duty     <= pkt_duty;
                                    cmd_flags    <= pkt_flags;
                                    cmd_wdt_ms   <= pkt_wdt_ms;
                                    pstate       <= P_WAIT1;
                                end
                            end
                        end
                    end
                end

                P_WAIT1: pstate <= P_WAIT2;
                P_WAIT2: pstate <= P_WAIT3;
                P_WAIT3: pstate <= P_BUILD_ACK;

                P_BUILD_ACK: begin
                    ack_buf[0]  <= 8'h4D;
                    ack_buf[1]  <= 8'h41;
                    ack_buf[2]  <= 8'h01;
                    ack_buf[3]  <= ack_status_r;
                    ack_buf[4]  <= ack_seq_r[31:24];
                    ack_buf[5]  <= ack_seq_r[23:16];
                    ack_buf[6]  <= ack_seq_r[15:8];
                    ack_buf[7]  <= ack_seq_r[7:0];
                    ack_buf[8]  <= ack_cmd_echo_r;
                    ack_buf[9]  <= {6'd0, cur_dir};
                    ack_buf[10] <= cur_duty;
                    ack_buf[11] <= hw_status_byte;
                    ack_buf[12] <= cfg_wdt_ms[15:8];
                    ack_buf[13] <= cfg_wdt_ms[7:0];
                    ack_buf[14] <= rx_ok_cnt[15:8];
                    ack_buf[15] <= rx_ok_cnt[7:0];
                    ack_buf[16] <= rx_err_cnt[15:8];
                    ack_buf[17] <= rx_err_cnt[7:0];
                    tx_crc_idx  <= 5'd0;
                    tx_crc_reg  <= 16'hFFFF;
                    pstate      <= P_CALC_CRC;
                end

                P_CALC_CRC: begin
                    tx_crc_reg <= tx_crc_next;
                    if (tx_crc_idx == 5'd17) begin
                        ack_buf[18]  <= tx_crc_next[15:8];
                        ack_buf[19]  <= tx_crc_next[7:0];
                        ack_tx_valid <= 1'b1;
                        pstate       <= P_WAIT_TX;
                    end else begin
                        tx_crc_idx <= tx_crc_idx + 5'd1;
                    end
                end

                P_WAIT_TX: begin
                    if (ack_tx_done) begin
                        ack_tx_valid <= 1'b0;
                        pstate       <= P_IDLE;
                    end
                end

                default: pstate <= P_IDLE;
            endcase
        end
    end

endmodule
