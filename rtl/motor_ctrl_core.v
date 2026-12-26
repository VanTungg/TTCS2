`timescale 1ns / 1ps

module motor_ctrl_core #(
    parameter integer CLK_FREQ_HZ  = 100_000_000,
    parameter integer PWM_FREQ_HZ  = 20_000,
    parameter integer DEADTIME_CYC = 200
)(
    input  wire        clk,
    input  wire        rst_n,

    input  wire [1:0]  reg_dir,
    input  wire [7:0]  reg_duty,
    input  wire        reg_wdt_en,
    input  wire        reg_wdt_kick,
    input  wire        reg_fault_clr,
    input  wire [31:0] reg_wdt_timeout,

    output wire        stat_wdt_fault,
    output wire        stat_motor_active,

    output reg         pwm_out,
    output reg         in1,
    output reg         in2,
    output wire        fault_led,
    output wire [3:0]  board_leds
);

    localparam integer PWM_PERIOD       = CLK_FREQ_HZ / PWM_FREQ_HZ;
    localparam integer DUTY_STEP        = PWM_PERIOD / 100;
    localparam integer DEFAULT_WDT_CYC  = CLK_FREQ_HZ / 2;

    reg  [31:0] wdt_counter;
    reg         wdt_fault_reg;
    wire [31:0] timeout_val = (reg_wdt_timeout > 32'd0) ? reg_wdt_timeout : DEFAULT_WDT_CYC[31:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wdt_counter   <= DEFAULT_WDT_CYC[31:0];
            wdt_fault_reg <= 1'b0;
        end else begin
            if (reg_fault_clr) begin
                wdt_fault_reg <= 1'b0;
                wdt_counter   <= timeout_val;
            end else if (!reg_wdt_en) begin
                wdt_fault_reg <= 1'b0;
                wdt_counter   <= timeout_val;
            end else if (reg_wdt_kick) begin
                wdt_counter   <= timeout_val;
            end else if (wdt_counter > 32'd0) begin
                wdt_counter   <= wdt_counter - 32'd1;
            end else begin
                wdt_fault_reg <= 1'b1;
            end
        end
    end

    assign stat_wdt_fault = wdt_fault_reg;
    assign fault_led      = wdt_fault_reg;

    localparam [1:0] ST_STOP     = 2'b00,
                     ST_FWD      = 2'b01,
                     ST_REV      = 2'b10,
                     ST_DEADTIME = 2'b11;

    reg  [1:0]  state;
    reg  [15:0] dt_cnt;

    wire       dir_valid    = (reg_dir == 2'b01) || (reg_dir == 2'b10);
    wire [1:0] safe_req_dir = (wdt_fault_reg || (reg_duty == 8'd0) || !dir_valid) ? 2'b00 : reg_dir;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state  <= ST_STOP;
            dt_cnt <= 16'd0;
            in1    <= 1'b0;
            in2    <= 1'b0;
        end else begin
            case (state)
                ST_STOP: begin
                    if (safe_req_dir == 2'b01) begin
                        in1   <= 1'b1;
                        in2   <= 1'b0;
                        state <= ST_FWD;
                    end else if (safe_req_dir == 2'b10) begin
                        in1   <= 1'b0;
                        in2   <= 1'b1;
                        state <= ST_REV;
                    end else begin
                        in1   <= 1'b0;
                        in2   <= 1'b0;
                    end
                end

                ST_FWD: begin
                    if (safe_req_dir != 2'b01) begin
                        in1    <= 1'b0;
                        in2    <= 1'b0;
                        dt_cnt <= DEADTIME_CYC[15:0];
                        state  <= ST_DEADTIME;
                    end else begin
                        in1 <= 1'b1;
                        in2 <= 1'b0;
                    end
                end

                ST_REV: begin
                    if (safe_req_dir != 2'b10) begin
                        in1    <= 1'b0;
                        in2    <= 1'b0;
                        dt_cnt <= DEADTIME_CYC[15:0];
                        state  <= ST_DEADTIME;
                    end else begin
                        in1 <= 1'b0;
                        in2 <= 1'b1;
                    end
                end

                ST_DEADTIME: begin
                    if (dt_cnt > 16'd1) begin
                        in1    <= 1'b0;
                        in2    <= 1'b0;
                        dt_cnt <= dt_cnt - 16'd1;
                    end else begin
                        dt_cnt <= 16'd0;
                        if (safe_req_dir == 2'b01) begin
                            in1   <= 1'b1;
                            in2   <= 1'b0;
                            state <= ST_FWD;
                        end else if (safe_req_dir == 2'b10) begin
                            in1   <= 1'b0;
                            in2   <= 1'b1;
                            state <= ST_REV;
                        end else begin
                            in1   <= 1'b0;
                            in2   <= 1'b0;
                            state <= ST_STOP;
                        end
                    end
                end

                default: begin
                    in1    <= 1'b0;
                    in2    <= 1'b0;
                    dt_cnt <= 16'd0;
                    state  <= ST_STOP;
                end
            endcase
        end
    end

    assign stat_motor_active = (state == ST_FWD) || (state == ST_REV);

    reg  [15:0] pwm_cnt;
    reg  [7:0]  active_duty;
    wire [7:0]  clamped_duty = (reg_duty > 8'd100) ? 8'd100 : reg_duty;
    wire [15:0] pwm_thresh   = (active_duty >= 8'd100) ? PWM_PERIOD[15:0]
                                                       : (active_duty * DUTY_STEP[15:0]);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pwm_cnt     <= 16'd0;
            active_duty <= 8'd0;
            pwm_out     <= 1'b0;
        end else begin
            if (!stat_motor_active) begin
                pwm_cnt     <= 16'd0;
                active_duty <= clamped_duty;
                pwm_out     <= 1'b0;
            end else begin
                if (pwm_cnt >= PWM_PERIOD[15:0] - 16'd1) begin
                    pwm_cnt     <= 16'd0;
                    active_duty <= clamped_duty;
                end else begin
                    pwm_cnt     <= pwm_cnt + 16'd1;
                end

                if (safe_req_dir == state)
                    pwm_out <= (pwm_cnt < pwm_thresh) ? 1'b1 : 1'b0;
                else
                    pwm_out <= 1'b0;
            end
        end
    end

    assign board_leds = {wdt_fault_reg, in2, in1, stat_motor_active};

endmodule
