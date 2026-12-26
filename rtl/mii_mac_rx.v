`timescale 1ns / 1ps

module mii_mac_rx (
    input  wire       sys_rst_n,
    input  wire       eth_mii_rx_clk,
    input  wire       eth_mii_rx_dv,
    input  wire       eth_mii_rx_er,
    input  wire [3:0] eth_mii_rxd,

    output wire       rx_rst_n_out,
    input  wire       fifo_full,
    output reg        fifo_wr_en,
    output reg  [9:0] fifo_wr_data
);

    (* ASYNC_REG = "TRUE" *) reg rst_s1, rst_s2;
    always @(posedge eth_mii_rx_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rst_s1 <= 1'b0;
            rst_s2 <= 1'b0;
        end else begin
            rst_s1 <= 1'b1;
            rst_s2 <= rst_s1;
        end
    end
    assign rx_rst_n_out = rst_s2;

    (* IOB = "TRUE" *) reg       rx_dv_r, rx_er_r;
    (* IOB = "TRUE" *) reg [3:0] rxd_r;
    always @(posedge eth_mii_rx_clk or negedge rst_s2) begin
        if (!rst_s2) begin
            rx_dv_r <= 1'b0;
            rx_er_r <= 1'b0;
            rxd_r   <= 4'd0;
        end else begin
            rx_dv_r <= eth_mii_rx_dv;
            rx_er_r <= eth_mii_rx_er;
            rxd_r   <= eth_mii_rxd;
        end
    end

    localparam [2:0] S_IDLE     = 3'd0,
                     S_PREAMBLE = 3'd1,
                     S_DATA_LO  = 3'd2,
                     S_DATA_HI  = 3'd3,
                     S_DROP     = 3'd4,
                     S_WAIT_EOF = 3'd5;

    reg [2:0]  state;
    reg        seen_pre_5;
    reg [3:0]  low_nib;
    reg [31:0] crc_reg;
    reg [15:0] byte_cnt;
    reg        err_seen;
    reg        eof_fcs_ok_r;

    wire [7:0]  assembled_byte = {rxd_r, low_nib};
    wire [31:0] crc_next;
    eth_crc32_byte u_rx_crc32 (
        .crc_in  (crc_reg),
        .data_in (assembled_byte),
        .crc_out (crc_next)
    );

    wire fcs_valid_now = (!err_seen) &&
                         (crc_reg == 32'hDEBB20E3) &&
                         (byte_cnt >= 16'd64) &&
                         (byte_cnt <= 16'd1522);

    always @(posedge eth_mii_rx_clk or negedge rst_s2) begin
        if (!rst_s2) begin
            state        <= S_IDLE;
            seen_pre_5   <= 1'b0;
            low_nib      <= 4'd0;
            crc_reg      <= 32'hFFFFFFFF;
            byte_cnt     <= 16'd0;
            err_seen     <= 1'b0;
            eof_fcs_ok_r <= 1'b0;
            fifo_wr_en   <= 1'b0;
            fifo_wr_data <= 10'd0;
        end else begin
            fifo_wr_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    crc_reg  <= 32'hFFFFFFFF;
                    byte_cnt <= 16'd0;
                    err_seen <= 1'b0;
                    if (rx_dv_r) begin
                        if (rxd_r == 4'h5 && !rx_er_r) begin
                            seen_pre_5 <= 1'b1;
                            state      <= S_PREAMBLE;
                        end else begin
                            seen_pre_5 <= 1'b0;
                            state      <= S_DROP;
                        end
                    end else begin
                        seen_pre_5 <= 1'b0;
                    end
                end

                S_PREAMBLE: begin
                    if (!rx_dv_r) begin
                        state <= S_IDLE;
                    end else if (rx_er_r) begin
                        state <= S_DROP;
                    end else if (rxd_r == 4'h5) begin
                        seen_pre_5 <= 1'b1;
                    end else if (rxd_r == 4'hD && seen_pre_5) begin
                        crc_reg  <= 32'hFFFFFFFF;
                        byte_cnt <= 16'd0;
                        err_seen <= 1'b0;
                        state    <= S_DATA_LO;
                    end else begin
                        state <= S_DROP;
                    end
                end

                S_DATA_LO: begin
                    if (!rx_dv_r) begin

                        if (!fifo_full) begin
                            fifo_wr_en   <= 1'b1;
                            fifo_wr_data <= {1'b1, fcs_valid_now, 8'h00};
                            state        <= S_IDLE;
                        end else begin
                            eof_fcs_ok_r <= fcs_valid_now;
                            state        <= S_WAIT_EOF;
                        end
                    end else begin
                        low_nib <= rxd_r;
                        if (rx_er_r)
                            err_seen <= 1'b1;
                        state <= S_DATA_HI;
                    end
                end

                S_DATA_HI: begin
                    if (!rx_dv_r) begin

                        if (!fifo_full) begin
                            fifo_wr_en   <= 1'b1;
                            fifo_wr_data <= {1'b1, 1'b0, 8'h00};
                            state        <= S_IDLE;
                        end else begin
                            eof_fcs_ok_r <= 1'b0;
                            state        <= S_WAIT_EOF;
                        end
                    end else begin
                        if (rx_er_r || fifo_full || byte_cnt >= 16'd1522)
                            err_seen <= 1'b1;
                        if (!fifo_full && byte_cnt < 16'd1522) begin
                            fifo_wr_en   <= 1'b1;
                            fifo_wr_data <= {1'b0, 1'b0, assembled_byte};
                        end
                        crc_reg  <= crc_next;
                        byte_cnt <= byte_cnt + 16'd1;
                        state    <= S_DATA_LO;
                    end
                end

                S_WAIT_EOF: begin
                    if (!fifo_full) begin
                        fifo_wr_en   <= 1'b1;
                        fifo_wr_data <= {1'b1, eof_fcs_ok_r, 8'h00};
                        state        <= rx_dv_r ? S_DROP : S_IDLE;
                    end
                end

                S_DROP: begin
                    if (!rx_dv_r)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
