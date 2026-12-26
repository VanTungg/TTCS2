`timescale 1ns / 1ps

module uart_status_tx #(
    parameter integer CLKS_PER_BIT = 868
)(
    input  wire clk,
    input  wire rst_n,
    input  wire phy_link_up,
    input  wire ev_wdt_trip,
    input  wire ev_wdt_clr,
    input  wire ev_btn_estop,
    output reg  uart_txd
);

    reg       pend_boot, pend_link, pend_trip, pend_clr, pend_btn;
    reg       prev_link;
    reg [2:0] active_msg;

    function [7:0] msg_char;
        input [2:0] msg_id;
        input [5:0] idx;
        begin
            case (msg_id)

                3'd0: case (idx)
                    6'd0:  msg_char = "[";  6'd1:  msg_char = "R";  6'd2:  msg_char = "T";  6'd3:  msg_char = "L";
                    6'd4:  msg_char = "]";  6'd5:  msg_char = " ";  6'd6:  msg_char = "R";  6'd7:  msg_char = "e";
                    6'd8:  msg_char = "a";  6'd9:  msg_char = "d";  6'd10: msg_char = "y";  6'd11: msg_char = " ";
                    6'd12: msg_char = "I";  6'd13: msg_char = "P";  6'd14: msg_char = "=";  6'd15: msg_char = "1";
                    6'd16: msg_char = "9";  6'd17: msg_char = "2";  6'd18: msg_char = ".";  6'd19: msg_char = "1";
                    6'd20: msg_char = "6";  6'd21: msg_char = "8";  6'd22: msg_char = ".";  6'd23: msg_char = "1";
                    6'd24: msg_char = ".";  6'd25: msg_char = "1";  6'd26: msg_char = "0";  6'd27: msg_char = " ";
                    6'd28: msg_char = "U";  6'd29: msg_char = "D";  6'd30: msg_char = "P";  6'd31: msg_char = "=";
                    6'd32: msg_char = "5";  6'd33: msg_char = "0";  6'd34: msg_char = "0";  6'd35: msg_char = "5";
                    6'd36: msg_char = "/";  6'd37: msg_char = "5";  6'd38: msg_char = "0";  6'd39: msg_char = "0";
                    6'd40: msg_char = "6";  6'd41: msg_char = 8'h0D; 6'd42: msg_char = 8'h0A;
                    default: msg_char = 8'h00;
                endcase

                3'd1: case (idx)
                    6'd0:  msg_char = "[";  6'd1:  msg_char = "P";  6'd2:  msg_char = "H";  6'd3:  msg_char = "Y";
                    6'd4:  msg_char = "]";  6'd5:  msg_char = " ";  6'd6:  msg_char = "L";  6'd7:  msg_char = "i";
                    6'd8:  msg_char = "n";  6'd9:  msg_char = "k";  6'd10: msg_char = " ";  6'd11: msg_char = "U";
                    6'd12: msg_char = "P";  6'd13: msg_char = " ";  6'd14: msg_char = "1";  6'd15: msg_char = "0";
                    6'd16: msg_char = "0";  6'd17: msg_char = "M";  6'd18: msg_char = 8'h0D; 6'd19: msg_char = 8'h0A;
                    default: msg_char = 8'h00;
                endcase

                3'd2: case (idx)
                    6'd0:  msg_char = "[";  6'd1:  msg_char = "W";  6'd2:  msg_char = "D";  6'd3:  msg_char = "T";
                    6'd4:  msg_char = "]";  6'd5:  msg_char = " ";  6'd6:  msg_char = "F";  6'd7:  msg_char = "A";
                    6'd8:  msg_char = "U";  6'd9:  msg_char = "L";  6'd10: msg_char = "T";  6'd11: msg_char = " ";
                    6'd12: msg_char = "S";  6'd13: msg_char = "T";  6'd14: msg_char = "O";  6'd15: msg_char = "P";
                    6'd16: msg_char = 8'h0D; 6'd17: msg_char = 8'h0A;
                    default: msg_char = 8'h00;
                endcase

                3'd3: case (idx)
                    6'd0:  msg_char = "[";  6'd1:  msg_char = "W";  6'd2:  msg_char = "D";  6'd3:  msg_char = "T";
                    6'd4:  msg_char = "]";  6'd5:  msg_char = " ";  6'd6:  msg_char = "C";  6'd7:  msg_char = "L";
                    6'd8:  msg_char = "E";  6'd9:  msg_char = "A";  6'd10: msg_char = "R";  6'd11: msg_char = "E";
                    6'd12: msg_char = "D";  6'd13: msg_char = 8'h0D; 6'd14: msg_char = 8'h0A;
                    default: msg_char = 8'h00;
                endcase

                default: case (idx)
                    6'd0:  msg_char = "[";  6'd1:  msg_char = "B";  6'd2:  msg_char = "T";  6'd3:  msg_char = "N";
                    6'd4:  msg_char = "]";  6'd5:  msg_char = " ";  6'd6:  msg_char = "E";  6'd7:  msg_char = "S";
                    6'd8:  msg_char = "T";  6'd9:  msg_char = "O";  6'd10: msg_char = "P";
                    6'd11: msg_char = 8'h0D; 6'd12: msg_char = 8'h0A;
                    default: msg_char = 8'h00;
                endcase
            endcase
        end
    endfunction

    localparam [1:0] U_IDLE  = 2'd0,
                     U_START = 2'd1,
                     U_DATA  = 2'd2,
                     U_STOP  = 2'd3;

    reg [1:0]  ustate;
    reg [5:0]  char_idx;
    reg [7:0]  tx_shift;
    reg [2:0]  bit_idx;
    reg [10:0] baud_cnt;
    reg        printing;

    wire [7:0] cur_char = msg_char(active_msg, char_idx);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pend_boot  <= 1'b1;
            pend_link  <= 1'b0;
            pend_trip  <= 1'b0;
            pend_clr   <= 1'b0;
            pend_btn   <= 1'b0;
            prev_link  <= 1'b0;
            active_msg <= 3'd0;
            ustate     <= U_IDLE;
            char_idx   <= 6'd0;
            tx_shift   <= 8'd0;
            bit_idx    <= 3'd0;
            baud_cnt   <= 11'd0;
            printing   <= 1'b0;
            uart_txd   <= 1'b1;
        end else begin
            prev_link <= phy_link_up;
            if (phy_link_up && !prev_link) pend_link <= 1'b1;
            if (ev_wdt_trip)               pend_trip <= 1'b1;
            if (ev_wdt_clr)                pend_clr  <= 1'b1;
            if (ev_btn_estop)              pend_btn  <= 1'b1;

            if (!printing) begin
                uart_txd <= 1'b1;
                if (pend_boot) begin
                    pend_boot  <= 1'b0;
                    active_msg <= 3'd0;
                    char_idx   <= 6'd0;
                    printing   <= 1'b1;
                    ustate     <= U_IDLE;
                end else if (pend_link) begin
                    pend_link  <= 1'b0;
                    active_msg <= 3'd1;
                    char_idx   <= 6'd0;
                    printing   <= 1'b1;
                    ustate     <= U_IDLE;
                end else if (pend_trip) begin
                    pend_trip  <= 1'b0;
                    active_msg <= 3'd2;
                    char_idx   <= 6'd0;
                    printing   <= 1'b1;
                    ustate     <= U_IDLE;
                end else if (pend_clr) begin
                    pend_clr   <= 1'b0;
                    active_msg <= 3'd3;
                    char_idx   <= 6'd0;
                    printing   <= 1'b1;
                    ustate     <= U_IDLE;
                end else if (pend_btn) begin
                    pend_btn   <= 1'b0;
                    active_msg <= 3'd4;
                    char_idx   <= 6'd0;
                    printing   <= 1'b1;
                    ustate     <= U_IDLE;
                end
            end else begin
                case (ustate)
                    U_IDLE: begin
                        if (cur_char == 8'h00) begin
                            printing <= 1'b0;
                        end else begin
                            tx_shift <= cur_char;
                            baud_cnt <= 11'd0;
                            uart_txd <= 1'b0;
                            ustate   <= U_START;
                        end
                    end

                    U_START: begin
                        if (baud_cnt >= CLKS_PER_BIT[10:0] - 11'd1) begin
                            baud_cnt <= 11'd0;
                            bit_idx  <= 3'd0;
                            uart_txd <= tx_shift[0];
                            tx_shift <= {1'b0, tx_shift[7:1]};
                            ustate   <= U_DATA;
                        end else begin
                            baud_cnt <= baud_cnt + 11'd1;
                        end
                    end

                    U_DATA: begin
                        if (baud_cnt >= CLKS_PER_BIT[10:0] - 11'd1) begin
                            baud_cnt <= 11'd0;
                            if (bit_idx == 3'd7) begin
                                uart_txd <= 1'b1;
                                ustate   <= U_STOP;
                            end else begin
                                bit_idx  <= bit_idx + 3'd1;
                                uart_txd <= tx_shift[0];
                                tx_shift <= {1'b0, tx_shift[7:1]};
                            end
                        end else begin
                            baud_cnt <= baud_cnt + 11'd1;
                        end
                    end

                    U_STOP: begin
                        if (baud_cnt >= CLKS_PER_BIT[10:0] - 11'd1) begin
                            baud_cnt <= 11'd0;
                            char_idx <= char_idx + 6'd1;
                            ustate   <= U_IDLE;
                        end else begin
                            baud_cnt <= baud_cnt + 11'd1;
                        end
                    end

                    default: ustate <= U_IDLE;
                endcase
            end
        end
    end

endmodule
