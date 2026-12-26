`timescale 1ns / 1ps

module arp_responder (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        arp_req_commit,
    input  wire [47:0] arp_req_mac,
    input  wire [31:0] arp_req_ip,

    output reg         arp_tx_valid,
    output reg  [47:0] arp_dst_mac,
    output reg  [31:0] arp_dst_ip,
    input  wire        arp_tx_done
);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            arp_tx_valid <= 1'b0;
            arp_dst_mac  <= 48'd0;
            arp_dst_ip   <= 32'd0;
        end else begin
            if (arp_tx_done) begin
                arp_tx_valid <= 1'b0;
            end
            if (arp_req_commit && (!arp_tx_valid || arp_tx_done)) begin
                arp_tx_valid <= 1'b1;
                arp_dst_mac  <= arp_req_mac;
                arp_dst_ip   <= arp_req_ip;
            end
        end
    end

endmodule
