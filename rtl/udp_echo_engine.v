`timescale 1ns / 1ps

module udp_echo_engine (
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

    output reg         echo_tx_valid,
    output reg  [47:0] echo_dst_mac,
    output reg  [31:0] echo_dst_ip,
    output reg  [15:0] echo_dst_port,
    output reg  [15:0] echo_tx_len,
    input  wire [8:0]  echo_rd_addr,
    output wire [7:0]  echo_rd_data,
    input  wire        echo_tx_done
);

    (* ram_style = "distributed" *) reg [7:0] echo_mem [0:511];
    assign echo_rd_data = echo_mem[echo_rd_addr];

    always @(posedge clk) begin
        if ((!echo_tx_valid || echo_tx_done) &&
            rx_byte_valid && (rx_byte_idx < 16'd512)) begin
            echo_mem[rx_byte_idx[8:0]] <= rx_byte;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            echo_tx_valid <= 1'b0;
            echo_dst_mac  <= 48'd0;
            echo_dst_ip   <= 32'd0;
            echo_dst_port <= 16'd0;
            echo_tx_len   <= 16'd0;
        end else begin
            if (echo_tx_done)
                echo_tx_valid <= 1'b0;

            if (!echo_tx_valid || echo_tx_done) begin
                if (rx_commit && (rx_udp_len <= 16'd512)) begin
                    echo_tx_valid <= 1'b1;
                    echo_dst_mac  <= rx_src_mac;
                    echo_dst_ip   <= rx_src_ip;
                    echo_dst_port <= rx_src_port;
                    echo_tx_len   <= rx_udp_len;
                end
            end
        end
    end

endmodule
