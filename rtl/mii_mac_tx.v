`timescale 1ns / 1ps

module mii_mac_tx (
    input  wire                   sys_rst_n,
    input  wire                   eth_mii_tx_clk,
    (* IOB = "TRUE" *) output reg eth_mii_tx_en,
    (* IOB = "TRUE" *) output reg [3:0] eth_mii_txd,

    output wire       tx_rst_n_out,
    input  wire [5:0] frame_wr_gray_sys,
    output reg        fifo_rd_en,
    input  wire [8:0] fifo_rd_data,
    input  wire       fifo_rd_empty
);

    (* ASYNC_REG = "TRUE" *) reg rst_s1, rst_s2;
    always @(posedge eth_mii_tx_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rst_s1 <= 1'b0;
            rst_s2 <= 1'b0;
        end else begin
            rst_s1 <= 1'b1;
            rst_s2 <= rst_s1;
        end
    end
    assign tx_rst_n_out = rst_s2;

    (* ASYNC_REG = "TRUE" *) reg [5:0] wr_gray_s1, wr_gray_s2;
    always @(posedge eth_mii_tx_clk or negedge rst_s2) begin
        if (!rst_s2) begin
            wr_gray_s1 <= 6'd0;
            wr_gray_s2 <= 6'd0;
        end else begin
            wr_gray_s1 <= frame_wr_gray_sys;
            wr_gray_s2 <= wr_gray_s1;
        end
    end

    function [5:0] bin2gray6;
        input [5:0] bin;
        begin
            bin2gray6 = bin ^ {1'b0, bin[5:1]};
        end
    endfunction

    reg  [5:0] frame_rd_bin;
    wire [5:0] frame_rd_gray = bin2gray6(frame_rd_bin);
    wire       frame_avail   = (wr_gray_s2 != frame_rd_gray) && !fifo_rd_empty;

    localparam [2:0] TX_IDLE        = 3'd0,
                     TX_PREAMBLE    = 3'd1,
                     TX_DATA_DECIDE = 3'd2,
                     TX_DATA_HI     = 3'd3,
                     TX_PAD_LO      = 3'd4,
                     TX_PAD_HI      = 3'd5,
                     TX_FCS         = 3'd6,
                     TX_IFG         = 3'd7;

    reg [2:0]  state;
    reg [4:0]  cnt;
    reg [7:0]  cur_byte;
    reg [15:0] tx_byte_cnt;
    reg [31:0] crc_reg;
    reg [31:0] fcs_latched;

    wire [7:0]  crc_feed_byte = (state == TX_DATA_HI) ? cur_byte : 8'h00;
    wire [31:0] crc_next;
    eth_crc32_byte u_tx_crc32 (
        .crc_in  (crc_reg),
        .data_in (crc_feed_byte),
        .crc_out (crc_next)
    );

    wire [31:0] fcs_val_now  = ~crc_reg;
    wire [31:0] fcs_val_next = ~crc_next;

    always @(posedge eth_mii_tx_clk or negedge rst_s2) begin
        if (!rst_s2) begin
            state         <= TX_IDLE;
            cnt           <= 5'd0;
            cur_byte      <= 8'd0;
            tx_byte_cnt   <= 16'd0;
            crc_reg       <= 32'hFFFFFFFF;
            fcs_latched   <= 32'd0;
            frame_rd_bin  <= 6'd0;
            fifo_rd_en    <= 1'b0;
            eth_mii_tx_en <= 1'b0;
            eth_mii_txd   <= 4'd0;
        end else begin
            fifo_rd_en <= 1'b0;

            case (state)
                TX_IDLE: begin
                    eth_mii_tx_en <= 1'b0;
                    eth_mii_txd   <= 4'd0;
                    crc_reg       <= 32'hFFFFFFFF;
                    tx_byte_cnt   <= 16'd0;
                    if (frame_avail) begin
                        cnt   <= 5'd0;
                        state <= TX_PREAMBLE;
                    end
                end

                TX_PREAMBLE: begin

                    eth_mii_tx_en <= 1'b1;
                    eth_mii_txd   <= (cnt == 5'd15) ? 4'hD : 4'h5;
                    if (cnt == 5'd13)
                        fifo_rd_en <= 1'b1;
                    if (cnt == 5'd15)
                        state <= TX_DATA_DECIDE;
                    else
                        cnt <= cnt + 5'd1;
                end

                TX_DATA_DECIDE: begin
                    if (!fifo_rd_data[8]) begin
                        cur_byte    <= fifo_rd_data[7:0];
                        eth_mii_txd <= fifo_rd_data[3:0];
                        fifo_rd_en  <= 1'b1;
                        state       <= TX_DATA_HI;
                    end else begin

                        frame_rd_bin <= frame_rd_bin + 6'd1;
                        if (tx_byte_cnt < 16'd60) begin
                            eth_mii_txd <= 4'h0;
                            state       <= TX_PAD_HI;
                        end else begin
                            fcs_latched <= {4'h0, fcs_val_now[31:4]};
                            eth_mii_txd <= fcs_val_now[3:0];
                            cnt         <= 5'd1;
                            state       <= TX_FCS;
                        end
                    end
                end

                TX_DATA_HI: begin
                    eth_mii_txd <= cur_byte[7:4];
                    crc_reg     <= crc_next;
                    tx_byte_cnt <= tx_byte_cnt + 16'd1;
                    state       <= TX_DATA_DECIDE;
                end

                TX_PAD_LO: begin
                    eth_mii_txd <= 4'h0;
                    state       <= TX_PAD_HI;
                end

                TX_PAD_HI: begin
                    eth_mii_txd <= 4'h0;
                    crc_reg     <= crc_next;
                    tx_byte_cnt <= tx_byte_cnt + 16'd1;
                    if (tx_byte_cnt + 16'd1 < 16'd60) begin
                        state <= TX_PAD_LO;
                    end else begin
                        fcs_latched <= fcs_val_next;
                        cnt         <= 5'd0;
                        state       <= TX_FCS;
                    end
                end

                TX_FCS: begin
                    eth_mii_txd <= fcs_latched[3:0];
                    fcs_latched <= {4'h0, fcs_latched[31:4]};
                    if (cnt == 5'd7) begin
                        cnt   <= 5'd0;
                        state <= TX_IFG;
                    end else begin
                        cnt <= cnt + 5'd1;
                    end
                end

                TX_IFG: begin
                    eth_mii_tx_en <= 1'b0;
                    eth_mii_txd   <= 4'd0;
                    if (cnt == 5'd23)
                        state <= TX_IDLE;
                    else
                        cnt <= cnt + 5'd1;
                end

                default: state <= TX_IDLE;
            endcase
        end
    end

endmodule
