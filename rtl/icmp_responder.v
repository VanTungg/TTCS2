`timescale 1ns / 1ps

module icmp_responder (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        rx_start,
    input  wire        rx_byte_valid,
    input  wire [7:0]  rx_byte,
    input  wire [15:0] rx_body_idx,
    input  wire        rx_commit,
    input  wire [15:0] rx_body_len,
    input  wire [47:0] rx_src_mac,
    input  wire [31:0] rx_src_ip,

    output reg         icmp_tx_valid,
    output reg  [47:0] icmp_dst_mac,
    output reg  [31:0] icmp_dst_ip,
    output reg  [15:0] icmp_tx_body_len,
    output reg  [15:0] icmp_tx_cksum,
    input  wire [7:0]  icmp_rd_addr,
    output wire [7:0]  icmp_rd_data,
    input  wire        icmp_tx_done
);

    (* ram_style = "distributed" *) reg [7:0] buf_mem [0:255];
    assign icmp_rd_data = buf_mem[icmp_rd_addr];

    always @(posedge clk) begin
        if ((!icmp_tx_valid || icmp_tx_done) &&
            rx_byte_valid && (rx_body_idx < 16'd256)) begin
            buf_mem[rx_body_idx[7:0]] <= rx_byte;
        end
    end

    reg [7:0]  hi_byte;
    reg [23:0] sum_acc;

    wire [23:0] final_sum_with_odd = rx_body_len[0] ? (sum_acc + {8'd0, hi_byte, 8'h00}) : sum_acc;
    wire [16:0] fold1 = final_sum_with_odd[15:0] + final_sum_with_odd[23:16];
    wire [15:0] fold2 = fold1[15:0] + fold1[16];
    wire [15:0] computed_cksum = ~fold2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            icmp_tx_valid    <= 1'b0;
            icmp_dst_mac     <= 48'd0;
            icmp_dst_ip      <= 32'd0;
            icmp_tx_body_len <= 16'd0;
            icmp_tx_cksum    <= 16'd0;
            hi_byte          <= 8'd0;
            sum_acc          <= 24'd0;
        end else begin
            if (icmp_tx_done)
                icmp_tx_valid <= 1'b0;

            if (!icmp_tx_valid || icmp_tx_done) begin
                if (rx_start) begin
                    sum_acc <= 24'd0;
                    hi_byte <= 8'd0;
                end
                if (rx_byte_valid && (rx_body_idx < 16'd256)) begin
                    if (!rx_body_idx[0])
                        hi_byte <= rx_byte;
                    else
                        sum_acc <= sum_acc + {8'd0, hi_byte, rx_byte};
                end
                if (rx_commit && (rx_body_len >= 16'd4) && (rx_body_len <= 16'd256)) begin
                    icmp_tx_valid    <= 1'b1;
                    icmp_dst_mac     <= rx_src_mac;
                    icmp_dst_ip      <= rx_src_ip;
                    icmp_tx_body_len <= rx_body_len;
                    icmp_tx_cksum    <= computed_cksum;
                end
            end
        end
    end

endmodule
