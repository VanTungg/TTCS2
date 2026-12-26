`timescale 1ns / 1ps

module eth_tx_builder #(
    parameter [47:0] OUR_MAC   = 48'h00_0A_35_00_01_02,
    parameter [31:0] OUR_IP    = 32'hC0_A8_01_0A,
    parameter [15:0] CTRL_PORT = 16'd5005,
    parameter [15:0] ECHO_PORT = 16'd5006
)(
    input  wire        clk,
    input  wire        rst_n,

    input  wire        ack_tx_valid,
    input  wire [47:0] ack_dst_mac,
    input  wire [31:0] ack_dst_ip,
    input  wire [15:0] ack_dst_port,
    output wire [4:0]  ack_rd_addr,
    input  wire [7:0]  ack_rd_data,
    output reg         ack_tx_done,

    input  wire        arp_tx_valid,
    input  wire [47:0] arp_dst_mac,
    input  wire [31:0] arp_dst_ip,
    output reg         arp_tx_done,

    input  wire        icmp_tx_valid,
    input  wire [47:0] icmp_dst_mac,
    input  wire [31:0] icmp_dst_ip,
    input  wire [15:0] icmp_tx_body_len,
    input  wire [15:0] icmp_tx_cksum,
    output wire [7:0]  icmp_rd_addr,
    input  wire [7:0]  icmp_rd_data,
    output reg         icmp_tx_done,

    input  wire        echo_tx_valid,
    input  wire [47:0] echo_dst_mac,
    input  wire [31:0] echo_dst_ip,
    input  wire [15:0] echo_dst_port,
    input  wire [15:0] echo_tx_len,
    output wire [8:0]  echo_rd_addr,
    input  wire [7:0]  echo_rd_data,
    output reg         echo_tx_done,

    input  wire       fifo_full,
    output reg        fifo_wr_en,
    output reg  [8:0] fifo_wr_data,
    output wire [5:0] frame_wr_gray
);

    localparam [2:0] TYPE_IDLE   = 3'd0,
                     TYPE_ACK    = 3'd1,
                     TYPE_ARP    = 3'd2,
                     TYPE_ICMP   = 3'd3,
                     TYPE_ECHO   = 3'd4,
                     TYPE_EOF    = 3'd5,
                     TYPE_COMMIT = 3'd6;

    reg [2:0]  tstate;
    reg [15:0] byte_idx;
    reg [15:0] total_frame_bytes;
    reg [47:0] cur_dst_mac;
    reg [31:0] cur_dst_ip;
    reg [15:0] cur_src_port;
    reg [15:0] cur_dst_port;
    reg [15:0] cur_ip_id;
    reg [15:0] cur_ip_tot_len;
    reg [7:0]  cur_ip_proto;
    reg [15:0] cur_udp_len;
    reg [15:0] cur_icmp_cksum;

    reg [5:0]  frame_wr_bin;
    assign frame_wr_gray = frame_wr_bin ^ {1'b0, frame_wr_bin[5:1]};

    wire [15:0] udp_pay_off  = (byte_idx >= 16'd42) ? (byte_idx - 16'd42) : 16'd0;
    wire [15:0] icmp_pay_off = (byte_idx >= 16'd38) ? (byte_idx - 16'd38) : 16'd0;
    assign ack_rd_addr  = udp_pay_off[4:0];
    assign echo_rd_addr = udp_pay_off[8:0];
    assign icmp_rd_addr = icmp_pay_off[7:0];

    localparam [19:0] IPV4_HDR_CONST = 20'h04500
                                     + 20'h04000
                                     + {4'd0, OUR_IP[31:16]}
                                     + {4'd0, OUR_IP[15:0]};

    reg [19:0] ip_sum_a;
    reg [19:0] ip_sum_b;
    reg [19:0] ip_sum_w;
    reg [16:0] ip_fold1;
    reg [15:0] ip_hdr_cksum;

    reg [7:0] out_byte;
    always @(*) begin
        out_byte = 8'h00;
        case (byte_idx)
            16'd0:  out_byte = cur_dst_mac[47:40];
            16'd1:  out_byte = cur_dst_mac[39:32];
            16'd2:  out_byte = cur_dst_mac[31:24];
            16'd3:  out_byte = cur_dst_mac[23:16];
            16'd4:  out_byte = cur_dst_mac[15:8];
            16'd5:  out_byte = cur_dst_mac[7:0];
            16'd6:  out_byte = OUR_MAC[47:40];
            16'd7:  out_byte = OUR_MAC[39:32];
            16'd8:  out_byte = OUR_MAC[31:24];
            16'd9:  out_byte = OUR_MAC[23:16];
            16'd10: out_byte = OUR_MAC[15:8];
            16'd11: out_byte = OUR_MAC[7:0];
            16'd12: out_byte = (tstate == TYPE_ARP) ? 8'h08 : 8'h08;
            16'd13: out_byte = (tstate == TYPE_ARP) ? 8'h06 : 8'h00;
            default: begin
                if (tstate == TYPE_ARP) begin
                    case (byte_idx)
                        16'd14: out_byte = 8'h00;
                        16'd15: out_byte = 8'h01;
                        16'd16: out_byte = 8'h08;
                        16'd17: out_byte = 8'h00;
                        16'd18: out_byte = 8'h06;
                        16'd19: out_byte = 8'h04;
                        16'd20: out_byte = 8'h00;
                        16'd21: out_byte = 8'h02;
                        16'd22: out_byte = OUR_MAC[47:40];
                        16'd23: out_byte = OUR_MAC[39:32];
                        16'd24: out_byte = OUR_MAC[31:24];
                        16'd25: out_byte = OUR_MAC[23:16];
                        16'd26: out_byte = OUR_MAC[15:8];
                        16'd27: out_byte = OUR_MAC[7:0];
                        16'd28: out_byte = OUR_IP[31:24];
                        16'd29: out_byte = OUR_IP[23:16];
                        16'd30: out_byte = OUR_IP[15:8];
                        16'd31: out_byte = OUR_IP[7:0];
                        16'd32: out_byte = cur_dst_mac[47:40];
                        16'd33: out_byte = cur_dst_mac[39:32];
                        16'd34: out_byte = cur_dst_mac[31:24];
                        16'd35: out_byte = cur_dst_mac[23:16];
                        16'd36: out_byte = cur_dst_mac[15:8];
                        16'd37: out_byte = cur_dst_mac[7:0];
                        16'd38: out_byte = cur_dst_ip[31:24];
                        16'd39: out_byte = cur_dst_ip[23:16];
                        16'd40: out_byte = cur_dst_ip[15:8];
                        16'd41: out_byte = cur_dst_ip[7:0];
                        default: out_byte = 8'h00;
                    endcase
                end else if (byte_idx < 16'd34) begin

                    case (byte_idx)
                        16'd14: out_byte = 8'h45;
                        16'd15: out_byte = 8'h00;
                        16'd16: out_byte = cur_ip_tot_len[15:8];
                        16'd17: out_byte = cur_ip_tot_len[7:0];
                        16'd18: out_byte = cur_ip_id[15:8];
                        16'd19: out_byte = cur_ip_id[7:0];
                        16'd20: out_byte = 8'h40;
                        16'd21: out_byte = 8'h00;
                        16'd22: out_byte = 8'h40;
                        16'd23: out_byte = cur_ip_proto;
                        16'd24: out_byte = ip_hdr_cksum[15:8];
                        16'd25: out_byte = ip_hdr_cksum[7:0];
                        16'd26: out_byte = OUR_IP[31:24];
                        16'd27: out_byte = OUR_IP[23:16];
                        16'd28: out_byte = OUR_IP[15:8];
                        16'd29: out_byte = OUR_IP[7:0];
                        16'd30: out_byte = cur_dst_ip[31:24];
                        16'd31: out_byte = cur_dst_ip[23:16];
                        16'd32: out_byte = cur_dst_ip[15:8];
                        16'd33: out_byte = cur_dst_ip[7:0];
                        default: out_byte = 8'h00;
                    endcase
                end else if (tstate == TYPE_ICMP) begin
                    case (byte_idx)
                        16'd34: out_byte = 8'h00;
                        16'd35: out_byte = 8'h00;
                        16'd36: out_byte = cur_icmp_cksum[15:8];
                        16'd37: out_byte = cur_icmp_cksum[7:0];
                        default: out_byte = icmp_rd_data;
                    endcase
                end else begin

                    case (byte_idx)
                        16'd34: out_byte = cur_src_port[15:8];
                        16'd35: out_byte = cur_src_port[7:0];
                        16'd36: out_byte = cur_dst_port[15:8];
                        16'd37: out_byte = cur_dst_port[7:0];
                        16'd38: out_byte = cur_udp_len[15:8];
                        16'd39: out_byte = cur_udp_len[7:0];
                        16'd40: out_byte = 8'h00;
                        16'd41: out_byte = 8'h00;
                        default: out_byte = (tstate == TYPE_ACK) ? ack_rd_data : echo_rd_data;
                    endcase
                end
            end
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tstate            <= TYPE_IDLE;
            byte_idx          <= 16'd0;
            total_frame_bytes <= 16'd0;
            cur_dst_mac       <= 48'd0;
            cur_dst_ip        <= 32'd0;
            cur_src_port      <= 16'd0;
            cur_dst_port      <= 16'd0;
            cur_ip_id         <= 16'd1;
            cur_ip_tot_len    <= 16'd0;
            cur_ip_proto      <= 8'd0;
            cur_udp_len       <= 16'd0;
            cur_icmp_cksum    <= 16'd0;
            ip_sum_a          <= 20'd0;
            ip_sum_b          <= 20'd0;
            ip_sum_w          <= 20'd0;
            ip_fold1          <= 17'd0;
            ip_hdr_cksum      <= 16'd0;
            frame_wr_bin      <= 6'd0;
            fifo_wr_en        <= 1'b0;
            fifo_wr_data      <= 9'd0;
            ack_tx_done       <= 1'b0;
            arp_tx_done       <= 1'b0;
            icmp_tx_done      <= 1'b0;
            echo_tx_done      <= 1'b0;
        end else begin
            fifo_wr_en   <= 1'b0;
            ack_tx_done  <= 1'b0;
            arp_tx_done  <= 1'b0;
            icmp_tx_done <= 1'b0;
            echo_tx_done <= 1'b0;

            case (tstate)
                TYPE_IDLE: begin
                    byte_idx <= 16'd0;
                    if (ack_tx_valid) begin
                        cur_dst_mac       <= ack_dst_mac;
                        cur_dst_ip        <= ack_dst_ip;
                        cur_src_port      <= CTRL_PORT;
                        cur_dst_port      <= ack_dst_port;
                        cur_ip_proto      <= 8'h11;
                        cur_udp_len       <= 16'd28;
                        cur_ip_tot_len    <= 16'd48;
                        total_frame_bytes <= 16'd62;
                        tstate            <= TYPE_ACK;
                    end else if (arp_tx_valid) begin
                        cur_dst_mac       <= arp_dst_mac;
                        cur_dst_ip        <= arp_dst_ip;
                        total_frame_bytes <= 16'd42;
                        tstate            <= TYPE_ARP;
                    end else if (icmp_tx_valid) begin
                        cur_dst_mac       <= icmp_dst_mac;
                        cur_dst_ip        <= icmp_dst_ip;
                        cur_ip_proto      <= 8'h01;
                        cur_icmp_cksum    <= icmp_tx_cksum;
                        cur_ip_tot_len    <= 16'd24 + icmp_tx_body_len;
                        total_frame_bytes <= 16'd38 + icmp_tx_body_len;
                        tstate            <= TYPE_ICMP;
                    end else if (echo_tx_valid) begin
                        cur_dst_mac       <= echo_dst_mac;
                        cur_dst_ip        <= echo_dst_ip;
                        cur_src_port      <= ECHO_PORT;
                        cur_dst_port      <= echo_dst_port;
                        cur_ip_proto      <= 8'h11;
                        cur_udp_len       <= 16'd8 + echo_tx_len;
                        cur_ip_tot_len    <= 16'd28 + echo_tx_len;
                        total_frame_bytes <= 16'd42 + echo_tx_len;
                        tstate            <= TYPE_ECHO;
                    end
                end

                TYPE_ACK, TYPE_ARP, TYPE_ICMP, TYPE_ECHO: begin
                    if (!fifo_full) begin

                        if (byte_idx == 16'd0) begin
                            ip_sum_a <= IPV4_HDR_CONST + {4'd0, cur_ip_tot_len} + {4'd0, cur_ip_id};
                            ip_sum_b <= {4'd0, 8'h40, cur_ip_proto} + {4'd0, cur_dst_ip[31:16]} + {4'd0, cur_dst_ip[15:0]};
                        end else if (byte_idx == 16'd1) begin
                            ip_sum_w <= ip_sum_a + ip_sum_b;
                        end else if (byte_idx == 16'd2) begin
                            ip_fold1 <= ip_sum_w[15:0] + ip_sum_w[19:16];
                        end else if (byte_idx == 16'd3) begin
                            ip_hdr_cksum <= ~(ip_fold1[15:0] + ip_fold1[16]);
                        end

                        fifo_wr_en   <= 1'b1;
                        fifo_wr_data <= {1'b0, out_byte};
                        if (byte_idx + 16'd1 >= total_frame_bytes) begin
                            if (tstate == TYPE_ACK)  ack_tx_done  <= 1'b1;
                            if (tstate == TYPE_ARP)  arp_tx_done  <= 1'b1;
                            if (tstate == TYPE_ICMP) icmp_tx_done <= 1'b1;
                            if (tstate == TYPE_ECHO) echo_tx_done <= 1'b1;
                            if (tstate != TYPE_ARP)  cur_ip_id    <= cur_ip_id + 16'd1;
                            tstate <= TYPE_EOF;
                        end else begin
                            byte_idx <= byte_idx + 16'd1;
                        end
                    end
                end

                TYPE_EOF: begin
                    if (!fifo_full) begin
                        fifo_wr_en   <= 1'b1;
                        fifo_wr_data <= {1'b1, 8'h00};
                        tstate       <= TYPE_COMMIT;
                    end
                end

                TYPE_COMMIT: begin

                    frame_wr_bin <= frame_wr_bin + 6'd1;
                    tstate       <= TYPE_IDLE;
                end

                default: tstate <= TYPE_IDLE;
            endcase
        end
    end

endmodule
