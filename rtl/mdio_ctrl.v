`timescale 1ns / 1ps

module mdio_ctrl #(
    parameter [4:0]   PHY_ADDR      = 5'd1,
    parameter integer POLL_INTERVAL = 5_000_000
)(
    input  wire clk,
    input  wire rst_n,
    output reg  mdc,
    input  wire mdio_i,
    output reg  mdio_o,
    output reg  mdio_oe,
    output reg  phy_link_up
);

    reg [4:0] mdc_div;
    wire      mdc_rise = (mdc_div == 5'd31) && (mdc == 1'b0);
    wire      mdc_fall = (mdc_div == 5'd31) && (mdc == 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mdc_div <= 5'd0;
            mdc     <= 1'b0;
        end else begin
            if (mdc_div == 5'd31) begin
                mdc_div <= 5'd0;
                mdc     <= ~mdc;
            end else begin
                mdc_div <= mdc_div + 5'd1;
            end
        end
    end

    (* ASYNC_REG = "TRUE" *) reg mdio_i_s1;
    (* ASYNC_REG = "TRUE" *) reg mdio_i_s2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mdio_i_s1 <= 1'b1;
            mdio_i_s2 <= 1'b1;
        end else begin
            mdio_i_s1 <= mdio_i;
            mdio_i_s2 <= mdio_i_s1;
        end
    end

    localparam [1:0] S_WAIT_POLL = 2'd0,
                     S_SHIFT     = 2'd1;

    reg [1:0]  state;
    reg [23:0] poll_cnt;
    reg [5:0]  bit_idx;
    reg [15:0] rx_reg;
    wire [13:0] cmd_header = {2'b01, 2'b10, PHY_ADDR, 5'd1};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_WAIT_POLL;
            poll_cnt    <= 24'd0;
            bit_idx     <= 6'd0;
            rx_reg      <= 16'd0;
            mdio_o      <= 1'b1;
            mdio_oe     <= 1'b0;
            phy_link_up <= 1'b0;
        end else begin
            case (state)
                S_WAIT_POLL: begin
                    mdio_oe <= 1'b0;
                    mdio_o  <= 1'b1;
                    if (poll_cnt >= POLL_INTERVAL[23:0]) begin
                        if (mdc_fall) begin
                            poll_cnt <= 24'd0;
                            bit_idx  <= 6'd0;
                            mdio_oe  <= 1'b1;
                            mdio_o   <= 1'b1;
                            state    <= S_SHIFT;
                        end
                    end else begin
                        poll_cnt <= poll_cnt + 24'd1;
                    end
                end

                S_SHIFT: begin
                    if (mdc_fall) begin

                        if (bit_idx < 6'd32) begin
                            mdio_oe <= 1'b1;
                            mdio_o  <= 1'b1;
                        end else if (bit_idx < 6'd46) begin
                            mdio_oe <= 1'b1;
                            mdio_o  <= cmd_header[6'd45 - bit_idx];
                        end else begin

                            mdio_oe <= 1'b0;
                            mdio_o  <= 1'b1;
                        end
                    end else if (mdc_rise) begin
                        if (bit_idx >= 6'd48) begin
                            rx_reg <= {rx_reg[14:0], mdio_i_s2};
                        end
                        if (bit_idx == 6'd63) begin

                            phy_link_up <= rx_reg[1];
                            state       <= S_WAIT_POLL;
                        end else begin
                            bit_idx <= bit_idx + 6'd1;
                        end
                    end
                end

                default: state <= S_WAIT_POLL;
            endcase
        end
    end

endmodule
