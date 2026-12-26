`timescale 1ns / 1ps

module clk_rst_mgr #(
    parameter integer PHY_RST_CYCLES = 2_000_000
)(
    input  wire sys_clock,
    input  wire ext_rst_n,
    output wire clk_sys,
    output wire sys_rst_n,
    output wire eth_ref_clk,
    output reg  eth_mii_rst_n
);

    wire mmcm_locked;

`ifdef SIM_FAST_CLK

    assign clk_sys     = sys_clock;
    assign mmcm_locked = 1'b1;

    reg [1:0] sim_div_cnt;
    always @(posedge sys_clock or negedge ext_rst_n) begin
        if (!ext_rst_n)
            sim_div_cnt <= 2'd0;
        else
            sim_div_cnt <= sim_div_cnt + 2'd1;
    end
    assign eth_ref_clk = sim_div_cnt[1];
`else
    wire sys_clk_bufg;
    wire clkfb_unbuf;
    wire clkfb_bufg;
    wire clk_sys_unbuf;
    wire clk_ref_unbuf;
    wire clk_ref_bufg;

    IBUF u_ibuf_clk (
        .I(sys_clock),
        .O(sys_clk_bufg)
    );

    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKFBOUT_MULT_F    (10.0),
        .CLKFBOUT_PHASE     (0.0),
        .CLKIN1_PERIOD      (10.0),
        .DIVCLK_DIVIDE      (1),
        .CLKOUT0_DIVIDE_F   (10.0),
        .CLKOUT0_DUTY_CYCLE (0.5),
        .CLKOUT0_PHASE      (0.0),
        .CLKOUT1_DIVIDE     (40),
        .CLKOUT1_DUTY_CYCLE (0.5),
        .CLKOUT1_PHASE      (0.0),
        .STARTUP_WAIT       ("FALSE")
    ) u_mmcm (
        .CLKOUT0   (clk_sys_unbuf),
        .CLKOUT0B  (),
        .CLKOUT1   (clk_ref_unbuf),
        .CLKOUT1B  (),
        .CLKOUT2   (),
        .CLKOUT2B  (),
        .CLKOUT3   (),
        .CLKOUT3B  (),
        .CLKOUT4   (),
        .CLKOUT5   (),
        .CLKOUT6   (),
        .CLKFBOUT  (clkfb_unbuf),
        .CLKFBOUTB (),
        .LOCKED    (mmcm_locked),
        .CLKIN1    (sys_clk_bufg),
        .PWRDWN    (1'b0),
        .RST       (~ext_rst_n),
        .CLKFBIN   (clkfb_bufg)
    );

    BUFG u_bufg_fb  (.I(clkfb_unbuf),   .O(clkfb_bufg));
    BUFG u_bufg_sys (.I(clk_sys_unbuf), .O(clk_sys));
    BUFG u_bufg_ref (.I(clk_ref_unbuf), .O(clk_ref_bufg));

    ODDR #(
        .DDR_CLK_EDGE ("OPPOSITE_EDGE"),
        .INIT         (1'b0),
        .SRTYPE       ("SYNC")
    ) u_oddr_eth_ref (
        .Q  (eth_ref_clk),
        .C  (clk_ref_bufg),
        .CE (1'b1),
        .D1 (1'b1),
        .D2 (1'b0),
        .R  (1'b0),
        .S  (1'b0)
    );
`endif

    (* ASYNC_REG = "TRUE" *) reg rst_sync1;
    (* ASYNC_REG = "TRUE" *) reg rst_sync2;
    wire raw_rst_n = ext_rst_n & mmcm_locked;

    always @(posedge clk_sys or negedge raw_rst_n) begin
        if (!raw_rst_n) begin
            rst_sync1 <= 1'b0;
            rst_sync2 <= 1'b0;
        end else begin
            rst_sync1 <= 1'b1;
            rst_sync2 <= rst_sync1;
        end
    end
    assign sys_rst_n = rst_sync2;

    reg [23:0] phy_rst_cnt;
    always @(posedge clk_sys or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            phy_rst_cnt   <= 24'd0;
            eth_mii_rst_n <= 1'b0;
        end else if (phy_rst_cnt < PHY_RST_CYCLES[23:0]) begin
            phy_rst_cnt   <= phy_rst_cnt + 24'd1;
            eth_mii_rst_n <= 1'b0;
        end else begin
            eth_mii_rst_n <= 1'b1;
        end
    end

endmodule
