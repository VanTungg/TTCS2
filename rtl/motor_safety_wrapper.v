`timescale 1ns / 1ps

module motor_safety_wrapper #(
    parameter integer CLK_FREQ_HZ       = 100_000_000,
    parameter integer PWM_FREQ_HZ       = 20_000,
    parameter integer DEADTIME_CYC      = 200,
    parameter integer REV_PAUSE_CYC     = 15_000_000,
    parameter integer WDT_CYCLES_PER_MS = 100_000,
    parameter integer BTN_DEBOUNCE_CYC  = 2_000_000
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        btn0_estop,

    input  wire        cmd_apply_en,
    input  wire [7:0]  cmd_code,
    input  wire [1:0]  cmd_dir,
    input  wire [7:0]  cmd_duty,
    input  wire [7:0]  cmd_flags,
    input  wire [15:0] cmd_wdt_ms,

    output reg  [1:0]  cur_dir,
    output reg  [7:0]  cur_duty,
    output reg         cfg_wdt_en,
    output reg  [15:0] cfg_wdt_ms,
    output wire        stat_wdt_fault,
    output wire        stat_motor_active,
    output reg         stat_reversing,
    output wire [7:0]  hw_status_byte,

    output reg         ev_wdt_trip,
    output reg         ev_wdt_clr,
    output reg         ev_btn_estop,

    output wire        motor_pwm_out,
    output wire        motor_in1,
    output wire        motor_in2,
    output wire        wdt_fault_led,
    output wire [3:0]  board_leds
);

    localparam [7:0] CMD_PING        = 8'h01,
                     CMD_SET_MOTOR   = 8'h02,
                     CMD_STOP        = 8'h03,
                     CMD_HEARTBEAT   = 8'h04,
                     CMD_CLEAR_FAULT = 8'h05,
                     CMD_SET_WDT     = 8'h06,
                     CMD_GET_STATUS  = 8'h07;

    (* ASYNC_REG = "TRUE" *) reg btn_s1, btn_s2;
    reg [23:0] btn_cnt;
    reg        btn_stable, btn_prev;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            btn_s1     <= 1'b0;
            btn_s2     <= 1'b0;
            btn_cnt    <= 24'd0;
            btn_stable <= 1'b0;
            btn_prev   <= 1'b0;
        end else begin
            btn_s1   <= btn0_estop;
            btn_s2   <= btn_s1;
            btn_prev <= btn_stable;
            if (btn_s2 == btn_stable) begin
                btn_cnt <= 24'd0;
            end else if (btn_cnt >= BTN_DEBOUNCE_CYC[23:0]) begin
                btn_stable <= btn_s2;
                btn_cnt    <= 24'd0;
            end else begin
                btn_cnt <= btn_cnt + 24'd1;
            end
        end
    end

    wire btn_estop_rise = btn_stable && !btn_prev;

    reg [1:0]  pending_dir;
    reg [7:0]  pending_duty;
    reg [23:0] rev_cnt;
    reg        core_wdt_kick;
    reg        core_wdt_kick_d1;
    reg        core_wdt_kick_d2;
    reg        core_fault_clr;
    reg [31:0] wdt_mul_p1;
    reg [31:0] wdt_timeout_cyc;
    reg        prev_wdt_fault;

    wire is_reversal = (((cur_dir == 2'd1) && (cmd_dir == 2'd2)) ||
                        ((cur_dir == 2'd2) && (cmd_dir == 2'd1))) &&
                       (cur_duty != 8'd0) && (cmd_duty != 8'd0);

    always @(posedge clk) begin
        if (!rst_n) begin
            wdt_mul_p1      <= 32'd1000 * WDT_CYCLES_PER_MS[31:0];
            wdt_timeout_cyc <= 32'd1000 * WDT_CYCLES_PER_MS[31:0];
        end else begin
            wdt_mul_p1      <= cfg_wdt_ms * WDT_CYCLES_PER_MS[31:0];
            wdt_timeout_cyc <= wdt_mul_p1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cur_dir          <= 2'd0;
            cur_duty         <= 8'd0;
            cfg_wdt_en       <= 1'b0;
            cfg_wdt_ms       <= 16'd1000;
            stat_reversing   <= 1'b0;
            pending_dir      <= 2'd0;
            pending_duty     <= 8'd0;
            rev_cnt          <= 24'd0;
            core_wdt_kick    <= 1'b0;
            core_wdt_kick_d1 <= 1'b0;
            core_wdt_kick_d2 <= 1'b0;
            core_fault_clr   <= 1'b0;
            prev_wdt_fault   <= 1'b0;
            ev_wdt_trip      <= 1'b0;
            ev_wdt_clr       <= 1'b0;
            ev_btn_estop     <= 1'b0;
        end else begin
            core_wdt_kick    <= 1'b0;
            core_wdt_kick_d1 <= core_wdt_kick;
            core_wdt_kick_d2 <= core_wdt_kick_d1;
            core_fault_clr   <= 1'b0;
            ev_wdt_trip      <= 1'b0;
            ev_wdt_clr       <= 1'b0;
            ev_btn_estop     <= 1'b0;
            prev_wdt_fault   <= stat_wdt_fault;

            if (stat_wdt_fault && !prev_wdt_fault) begin
                cur_dir        <= 2'd0;
                cur_duty       <= 8'd0;
                stat_reversing <= 1'b0;
                ev_wdt_trip    <= 1'b1;
            end

            if (btn_estop_rise) begin
                core_wdt_kick <= 1'b1;
                ev_btn_estop  <= 1'b1;
            end

            if (btn_stable) begin
                cur_dir        <= 2'd0;
                cur_duty       <= 8'd0;
                stat_reversing <= 1'b0;
                if (cmd_apply_en) begin
                    if (cmd_code == CMD_HEARTBEAT) begin
                        core_wdt_kick <= 1'b1;
                    end else if (cmd_code == CMD_CLEAR_FAULT) begin
                        core_fault_clr <= 1'b1;
                        core_wdt_kick  <= 1'b1;
                        ev_wdt_clr     <= 1'b1;
                    end
                end
            end else begin
                if (cmd_apply_en) begin
                    case (cmd_code)
                        CMD_HEARTBEAT: begin
                            core_wdt_kick <= 1'b1;
                        end

                        CMD_STOP: begin
                            stat_reversing <= 1'b0;
                            cur_dir        <= 2'd0;
                            cur_duty       <= 8'd0;
                            core_wdt_kick  <= 1'b1;
                        end

                        CMD_CLEAR_FAULT: begin
                            stat_reversing <= 1'b0;
                            cur_dir        <= 2'd0;
                            cur_duty       <= 8'd0;
                            core_fault_clr <= 1'b1;
                            core_wdt_kick  <= 1'b1;
                            ev_wdt_clr     <= 1'b1;
                        end

                        CMD_SET_WDT: begin
                            cfg_wdt_en    <= cmd_flags[0];
                            cfg_wdt_ms    <= cmd_wdt_ms;
                            core_wdt_kick <= 1'b1;
                        end

                        CMD_SET_MOTOR: begin
                            cfg_wdt_en <= cmd_flags[0];
                            if (cmd_wdt_ms != 16'd0)
                                cfg_wdt_ms <= cmd_wdt_ms;
                            core_wdt_kick <= 1'b1;

                            if ((cmd_dir == 2'd0) || (cmd_duty == 8'd0)) begin
                                stat_reversing <= 1'b0;
                                cur_dir        <= 2'd0;
                                cur_duty       <= 8'd0;
                            end else if (stat_reversing) begin

                                if (cmd_dir == pending_dir) begin
                                    pending_duty <= cmd_duty;
                                    if (rev_cnt > 24'd1) begin
                                        rev_cnt <= rev_cnt - 24'd1;
                                    end else begin
                                        rev_cnt        <= 24'd0;
                                        stat_reversing <= 1'b0;
                                        cur_dir        <= pending_dir;
                                        cur_duty       <= cmd_duty;
                                    end
                                end else begin
                                    pending_dir  <= cmd_dir;
                                    pending_duty <= cmd_duty;
                                    rev_cnt      <= REV_PAUSE_CYC[23:0];
                                end
                            end else if (is_reversal) begin
                                cur_dir        <= 2'd0;
                                cur_duty       <= 8'd0;
                                stat_reversing <= 1'b1;
                                pending_dir    <= cmd_dir;
                                pending_duty   <= cmd_duty;
                                rev_cnt        <= REV_PAUSE_CYC[23:0];
                            end else begin
                                stat_reversing <= 1'b0;
                                cur_dir        <= cmd_dir;
                                cur_duty       <= cmd_duty;
                            end
                        end

                        default: begin

                        end
                    endcase
                end

                if (stat_reversing && !stat_wdt_fault &&
                    !(cmd_apply_en && ((cmd_code == CMD_STOP) || (cmd_code == CMD_CLEAR_FAULT) || (cmd_code == CMD_SET_MOTOR)))) begin
                    if (rev_cnt > 24'd1) begin
                        rev_cnt <= rev_cnt - 24'd1;
                    end else begin
                        rev_cnt        <= 24'd0;
                        stat_reversing <= 1'b0;
                        cur_dir        <= pending_dir;
                        cur_duty       <= pending_duty;
                    end
                end
            end
        end
    end

    motor_ctrl_core #(
        .CLK_FREQ_HZ  (CLK_FREQ_HZ),
        .PWM_FREQ_HZ  (PWM_FREQ_HZ),
        .DEADTIME_CYC (DEADTIME_CYC)
    ) u_motor_core (
        .clk               (clk),
        .rst_n             (rst_n),
        .reg_dir           (cur_dir),
        .reg_duty          (cur_duty),
        .reg_wdt_en        (cfg_wdt_en),
        .reg_wdt_kick      (core_wdt_kick | core_wdt_kick_d1 | core_wdt_kick_d2),
        .reg_fault_clr     (core_fault_clr),
        .reg_wdt_timeout   (wdt_timeout_cyc),
        .stat_wdt_fault    (stat_wdt_fault),
        .stat_motor_active (stat_motor_active),
        .pwm_out           (motor_pwm_out),
        .in1               (motor_in1),
        .in2               (motor_in2),
        .fault_led         (wdt_fault_led),
        .board_leds        (board_leds)
    );

    assign hw_status_byte = {
        cfg_wdt_en,
        stat_reversing,
        1'b0,
        motor_pwm_out,
        motor_in2,
        motor_in1,
        stat_motor_active,
        stat_wdt_fault
    };

endmodule
