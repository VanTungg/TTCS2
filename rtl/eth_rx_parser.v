`timescale 1ns / 1ps

module eth_rx_parser #(
    parameter [47:0] OUR_MAC   = 48'h00_0A_35_00_01_02,
    parameter [31:0] OUR_IP    = 32'hC0_A8_01_0A,
    parameter [15:0] CTRL_PORT = 16'd5005,
    parameter [15:0] ECHO_PORT = 16'd5006
)(
    input  wire        clk,
    input  wire        rst_n,

    input  wire        fifo_empty,
    output reg         fifo_rd_en,
    input  wire [9:0]  fifo_rd_data,

    output reg         rx_pkt_ok_pulse,

    output reg         arp_req_commit,
    output reg  [47:0] arp_req_mac,
    output reg  [31:0] arp_req_ip,

    output reg         icmp_rx_start,
    output reg         icmp_rx_byte_valid,
    output reg  [7:0]  icmp_rx_byte,
    output reg  [15:0] icmp_rx_body_idx,
    output reg         icmp_rx_commit,
    output reg  [15:0] icmp_rx_body_len,

    output reg         motor_rx_start,
    output reg         motor_rx_byte_valid,
    output reg  [7:0]  motor_rx_byte,
    output reg  [15:0] motor_rx_byte_idx,
    output reg         motor_rx_commit,
    output reg  [15:0] motor_rx_len,

    output reg         echo_rx_start,
    output reg         echo_rx_byte_valid,
    output reg  [7:0]  echo_rx_byte,
    output reg  [15:0] echo_rx_byte_idx,
    output reg         echo_rx_commit,
    output reg  [15:0] echo_rx_len,

    output reg  [47:0] pkt_src_mac,
    output reg  [31:0] pkt_src_ip,
    output reg  [15:0] pkt_src_port
);

    localparam [2:0] F_IDLE     = 3'd0,
                     F_WAIT     = 3'd1,
                     F_LATCH    = 3'd2,
                     F_CONSUME  = 3'd3,
                     F_IPV4_CHK = 3'd4;

    localparam [2:0] P_ETH  = 3'd0,
                     P_ARP  = 3'd1,
                     P_IPV4 = 3'd2,
                     P_ICMP = 3'd3,
                     P_UDP  = 3'd4,
                     P_DROP = 3'd5;

    reg [2:0]  fstate;
    reg [2:0]  pstate;
    reg [15:0] idx;
    reg [9:0]  rx_beat_r;

    reg [47:0] dst_mac;
    reg [15:0] eth_type;

    reg        arp_hdr_ok;
    reg [47:0] arp_sha_tmp;
    reg [31:0] arp_spa_tmp;
    reg [31:0] arp_tpa_tmp;

    reg        ip_hdr_ok;
    reg [15:0] ip_total_len;
    reg [15:0] ip_end_idx;
    reg [15:0] ip_fcs_min_idx;
    reg [7:0]  ip_proto;
    reg [31:0] ip_dst_tmp;
    reg [7:0]  ip_hi_byte;
    reg [19:0] ip_cksum_sum;

    reg [15:0] udp_dst_port;
    reg [15:0] udp_len;
    reg [15:0] udp_end_idx;
    reg [15:0] udp_fcs_min_idx;
    wire [15:0] udp_payload_len = udp_len - 16'd8;

    reg        icmp_hdr_ok;
    wire [15:0] icmp_body_len = ip_total_len - 16'd24;

    wire       is_eof   = rx_beat_r[9];
    wire       fcs_ok   = rx_beat_r[8];
    wire [7:0] rx_b     = rx_beat_r[7:0];

    wire [16:0] ip_fold1_chk      = ip_cksum_sum[15:0] + ip_cksum_sum[19:16];
    wire        ip_cksum_valid_chk = (ip_fold1_chk == 17'h0FFFF) || (ip_fold1_chk == 17'h1FFFE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fstate              <= F_IDLE;
            pstate              <= P_ETH;
            fifo_rd_en          <= 1'b0;
            idx                 <= 16'd0;
            rx_beat_r           <= 10'd0;
            dst_mac             <= 48'd0;
            eth_type            <= 16'd0;
            arp_hdr_ok          <= 1'b0;
            arp_sha_tmp         <= 48'd0;
            arp_spa_tmp         <= 32'd0;
            arp_tpa_tmp         <= 32'd0;
            ip_hdr_ok           <= 1'b0;
            ip_total_len        <= 16'd0;
            ip_end_idx          <= 16'd0;
            ip_fcs_min_idx      <= 16'd0;
            ip_proto            <= 8'd0;
            ip_dst_tmp          <= 32'd0;
            ip_hi_byte          <= 8'd0;
            ip_cksum_sum        <= 20'd0;
            udp_dst_port        <= 16'd0;
            udp_len             <= 16'd0;
            udp_end_idx         <= 16'd0;
            udp_fcs_min_idx     <= 16'd0;
            icmp_hdr_ok         <= 1'b0;
            rx_pkt_ok_pulse     <= 1'b0;
            arp_req_commit      <= 1'b0;
            arp_req_mac         <= 48'd0;
            arp_req_ip          <= 32'd0;
            icmp_rx_start       <= 1'b0;
            icmp_rx_byte_valid  <= 1'b0;
            icmp_rx_byte        <= 8'd0;
            icmp_rx_body_idx    <= 16'd0;
            icmp_rx_commit      <= 1'b0;
            icmp_rx_body_len    <= 16'd0;
            motor_rx_start      <= 1'b0;
            motor_rx_byte_valid <= 1'b0;
            motor_rx_byte       <= 8'd0;
            motor_rx_byte_idx   <= 16'd0;
            motor_rx_commit     <= 1'b0;
            motor_rx_len        <= 16'd0;
            echo_rx_start       <= 1'b0;
            echo_rx_byte_valid  <= 1'b0;
            echo_rx_byte        <= 8'd0;
            echo_rx_byte_idx    <= 16'd0;
            echo_rx_commit      <= 1'b0;
            echo_rx_len         <= 16'd0;
            pkt_src_mac         <= 48'd0;
            pkt_src_ip          <= 32'd0;
            pkt_src_port        <= 16'd0;
        end else begin
            fifo_rd_en          <= 1'b0;
            rx_pkt_ok_pulse     <= 1'b0;
            arp_req_commit      <= 1'b0;
            icmp_rx_start       <= 1'b0;
            icmp_rx_byte_valid  <= 1'b0;
            icmp_rx_commit      <= 1'b0;
            motor_rx_start      <= 1'b0;
            motor_rx_byte_valid <= 1'b0;
            motor_rx_commit     <= 1'b0;
            echo_rx_start       <= 1'b0;
            echo_rx_byte_valid  <= 1'b0;
            echo_rx_commit      <= 1'b0;

            if (fstate == F_IDLE) begin
                if (!fifo_empty) begin
                    fifo_rd_en <= 1'b1;
                    fstate     <= F_WAIT;
                end
            end else if (fstate == F_WAIT) begin

                fstate <= F_LATCH;
            end else if (fstate == F_LATCH) begin

                rx_beat_r <= fifo_rd_data;
                fstate    <= F_CONSUME;
            end else if (fstate == F_IPV4_CHK) begin

                fstate <= F_IDLE;
                if (!ip_hdr_ok || !ip_cksum_valid_chk ||
                    (ip_dst_tmp != OUR_IP) || (dst_mac != OUR_MAC)) begin
                    pstate <= P_DROP;
                end else if (ip_proto == 8'h01) begin
                    icmp_hdr_ok   <= 1'b1;
                    icmp_rx_start <= 1'b1;
                    pstate        <= P_ICMP;
                end else if (ip_proto == 8'h11) begin
                    pstate <= P_UDP;
                end else begin
                    pstate <= P_DROP;
                end
            end else begin

                fstate <= F_IDLE;

                if (is_eof) begin
                    if (fcs_ok) begin
                        case (pstate)
                            P_ARP: begin

                                if ((idx >= 16'd42) && arp_hdr_ok && (arp_tpa_tmp == OUR_IP)) begin
                                    arp_req_commit  <= 1'b1;
                                    arp_req_mac     <= arp_sha_tmp;
                                    arp_req_ip      <= arp_spa_tmp;
                                    rx_pkt_ok_pulse <= 1'b1;
                                end
                            end

                            P_ICMP: begin
                                if (icmp_hdr_ok && (ip_total_len >= 16'd28) &&
                                    (idx >= ip_fcs_min_idx)) begin
                                    icmp_rx_commit   <= 1'b1;
                                    icmp_rx_body_len <= icmp_body_len;
                                    rx_pkt_ok_pulse  <= 1'b1;
                                end
                            end

                            P_UDP: begin
                                if ((udp_len >= 16'd8) && (udp_len <= 16'd1480) &&
                                    (ip_end_idx == udp_end_idx) &&
                                    (idx >= udp_fcs_min_idx)) begin
                                    if (udp_dst_port == CTRL_PORT) begin
                                        motor_rx_commit <= 1'b1;
                                        motor_rx_len    <= udp_payload_len;
                                        rx_pkt_ok_pulse <= 1'b1;
                                    end else if (udp_dst_port == ECHO_PORT) begin
                                        echo_rx_commit  <= 1'b1;
                                        echo_rx_len     <= udp_payload_len;
                                        rx_pkt_ok_pulse <= 1'b1;
                                    end
                                end
                            end

                            default: begin end
                        endcase
                    end

                    idx    <= 16'd0;
                    pstate <= P_ETH;
                end else begin

                    idx <= idx + 16'd1;

                    case (pstate)
                        P_ETH: begin
                            if (idx < 16'd6) begin
                                dst_mac <= {dst_mac[39:0], rx_b};
                            end else if (idx < 16'd12) begin
                                pkt_src_mac <= {pkt_src_mac[39:0], rx_b};
                            end else if (idx == 16'd12) begin
                                eth_type <= {rx_b, 8'h00};
                            end else if (idx == 16'd13) begin
                                eth_type <= {eth_type[15:8], rx_b};
                                if ((dst_mac != OUR_MAC) && (dst_mac != 48'hFF_FF_FF_FF_FF_FF)) begin
                                    pstate <= P_DROP;
                                end else if ({eth_type[15:8], rx_b} == 16'h0806) begin
                                    arp_hdr_ok <= 1'b1;
                                    pstate     <= P_ARP;
                                end else if ({eth_type[15:8], rx_b} == 16'h0800) begin
                                    ip_hdr_ok       <= 1'b1;
                                    ip_cksum_sum    <= 20'd0;
                                    ip_total_len    <= 16'd0;
                                    ip_end_idx      <= 16'd0;
                                    ip_fcs_min_idx  <= 16'd0;
                                    udp_len         <= 16'd0;
                                    udp_end_idx     <= 16'd0;
                                    udp_fcs_min_idx <= 16'd0;
                                    pstate          <= P_IPV4;
                                end else begin
                                    pstate <= P_DROP;
                                end
                            end
                        end

                        P_ARP: begin
                            case (idx)
                                16'd14: if (rx_b != 8'h00) arp_hdr_ok <= 1'b0;
                                16'd15: if (rx_b != 8'h01) arp_hdr_ok <= 1'b0;
                                16'd16: if (rx_b != 8'h08) arp_hdr_ok <= 1'b0;
                                16'd17: if (rx_b != 8'h00) arp_hdr_ok <= 1'b0;
                                16'd18: if (rx_b != 8'h06) arp_hdr_ok <= 1'b0;
                                16'd19: if (rx_b != 8'h04) arp_hdr_ok <= 1'b0;
                                16'd20: if (rx_b != 8'h00) arp_hdr_ok <= 1'b0;
                                16'd21: if (rx_b != 8'h01) arp_hdr_ok <= 1'b0;
                                default: begin end
                            endcase
                            if (idx >= 16'd22 && idx <= 16'd27)
                                arp_sha_tmp <= {arp_sha_tmp[39:0], rx_b};
                            if (idx >= 16'd28 && idx <= 16'd31)
                                arp_spa_tmp <= {arp_spa_tmp[23:0], rx_b};
                            if (idx >= 16'd38 && idx <= 16'd41)
                                arp_tpa_tmp <= {arp_tpa_tmp[23:0], rx_b};
                        end

                        P_IPV4: begin

                            if (!idx[0])
                                ip_hi_byte <= rx_b;
                            else
                                ip_cksum_sum <= ip_cksum_sum + {4'd0, ip_hi_byte, rx_b};

                            if (idx == 16'd14 && rx_b != 8'h45)
                                ip_hdr_ok <= 1'b0;
                            if (idx == 16'd16)
                                ip_total_len[15:8] <= rx_b;
                            if (idx == 16'd17) begin
                                ip_total_len[7:0] <= rx_b;
                                ip_end_idx        <= 16'd14 + {ip_total_len[15:8], rx_b};
                                ip_fcs_min_idx    <= 16'd18 + {ip_total_len[15:8], rx_b};
                                if ({ip_total_len[15:8], rx_b} > 16'd1500)
                                    ip_hdr_ok <= 1'b0;
                            end

                            if (idx == 16'd20 && (rx_b[5:0] != 6'd0))
                                ip_hdr_ok <= 1'b0;
                            if (idx == 16'd21 && (rx_b != 8'h00))
                                ip_hdr_ok <= 1'b0;
                            if (idx == 16'd23)
                                ip_proto <= rx_b;
                            if (idx >= 16'd26 && idx <= 16'd29)
                                pkt_src_ip <= {pkt_src_ip[23:0], rx_b};
                            if (idx >= 16'd30 && idx <= 16'd33)
                                ip_dst_tmp <= {ip_dst_tmp[23:0], rx_b};

                            if (idx == 16'd33) begin

                                fstate <= F_IPV4_CHK;
                            end
                        end

                        P_ICMP: begin
                            if (idx == 16'd34 && rx_b != 8'h08) icmp_hdr_ok <= 1'b0;
                            if (idx == 16'd35 && rx_b != 8'h00) icmp_hdr_ok <= 1'b0;
                            if ((idx >= 16'd38) && (idx < ip_end_idx)) begin
                                icmp_rx_byte_valid <= 1'b1;
                                icmp_rx_byte       <= rx_b;
                                icmp_rx_body_idx   <= idx - 16'd38;
                            end
                        end

                        P_UDP: begin
                            if (idx == 16'd34) pkt_src_port[15:8] <= rx_b;
                            if (idx == 16'd35) pkt_src_port[7:0]  <= rx_b;
                            if (idx == 16'd36) udp_dst_port[15:8] <= rx_b;
                            if (idx == 16'd37) udp_dst_port[7:0]  <= rx_b;
                            if (idx == 16'd38) udp_len[15:8]      <= rx_b;
                            if (idx == 16'd39) begin
                                udp_len[7:0]    <= rx_b;
                                udp_end_idx     <= 16'd34 + {udp_len[15:8], rx_b};
                                udp_fcs_min_idx <= 16'd38 + {udp_len[15:8], rx_b};
                            end
                            if (idx == 16'd41) begin
                                if (udp_dst_port == CTRL_PORT)
                                    motor_rx_start <= 1'b1;
                                else if (udp_dst_port == ECHO_PORT)
                                    echo_rx_start <= 1'b1;
                            end
                            if ((idx >= 16'd42) && (idx < udp_end_idx)) begin
                                if (udp_dst_port == CTRL_PORT) begin
                                    motor_rx_byte_valid <= 1'b1;
                                    motor_rx_byte       <= rx_b;
                                    motor_rx_byte_idx   <= idx - 16'd42;
                                end else if (udp_dst_port == ECHO_PORT) begin
                                    echo_rx_byte_valid <= 1'b1;
                                    echo_rx_byte       <= rx_b;
                                    echo_rx_byte_idx   <= idx - 16'd42;
                                end
                            end
                        end

                        P_DROP: begin

                        end

                        default: pstate <= P_DROP;
                    endcase
                end
            end
        end
    end

endmodule
