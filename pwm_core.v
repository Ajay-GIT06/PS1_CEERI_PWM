// pwm_core.v
// Simple PWM with shadow registers and dead-time generation

module pwm_core #(
    parameter CNT_WIDTH = 16,
    parameter DT_WIDTH  = 8
)(
    input  wire                 clk,
    input  wire                 rst_n,

    // AXI4-Lite shadow register inputs
    input  wire [CNT_WIDTH-1:0] s_period,
    input  wire [CNT_WIDTH-1:0] s_duty,
    input  wire [DT_WIDTH-1:0]  s_dead_time,
    input  wire                 s_we,

    // PWM outputs
    output reg                  pwm_h,
    output reg                  pwm_l,
    output wire                 period_sync
);

    // Shadow registers
    reg [CNT_WIDTH-1:0] shadow_period;
    reg [CNT_WIDTH-1:0] shadow_duty;
    reg [DT_WIDTH-1:0]  shadow_dead_time;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shadow_period    <= 16'd1000;
            shadow_duty      <= 16'd500;
            shadow_dead_time <= 8'd10;
        end else if (s_we) begin
            shadow_period    <= s_period;
            shadow_duty      <= s_duty;
            shadow_dead_time <= s_dead_time;
        end
    end

    // Live registers and counter
    reg [CNT_WIDTH-1:0] live_period;
    reg [CNT_WIDTH-1:0] live_duty;
    reg [DT_WIDTH-1:0]  live_dead_time;
    reg [CNT_WIDTH-1:0] cnt_reg;

    // Sync pulse at start of period
    assign period_sync = (cnt_reg == {CNT_WIDTH{1'b0}});

    // Main counter and atomic handoff
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_reg        <= {CNT_WIDTH{1'b0}};
            live_period    <= 16'd1000;
            live_duty      <= 16'd500;
            live_dead_time <= 8'd10;
        end else begin
            // Update live registers on wrap
            if (cnt_reg == {CNT_WIDTH{1'b0}}) begin
                live_period    <= shadow_period;
                live_duty      <= shadow_duty;
                live_dead_time <= shadow_dead_time;
            end

            // Counter increment
            if (cnt_reg >= live_period - 1)
                cnt_reg <= {CNT_WIDTH{1'b0}};
            else
                cnt_reg <= cnt_reg + 1'b1;
        end
    end

    // Raw PWM comparison
    wire raw_pwm;
    assign raw_pwm = (cnt_reg < live_duty);

    // Dead-time FSM states
    localparam [2:0]
        DT_IDLE      = 3'd0,
        DT_H_ACTIVE  = 3'd1,
        DT_H2L_BLANK = 3'd2,
        DT_L_ACTIVE  = 3'd3,
        DT_L2H_BLANK = 3'd4;

    reg [2:0]          dt_state;
    reg [DT_WIDTH-1:0] dt_cnt;
    reg                raw_pwm_prev;

    // Dead-time FSM logic
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dt_state     <= DT_IDLE;
            dt_cnt       <= {DT_WIDTH{1'b0}};
            raw_pwm_prev <= 1'b0;
            pwm_h        <= 1'b0;
            pwm_l        <= 1'b0;
        end else begin
            raw_pwm_prev <= raw_pwm;

            case (dt_state)
                DT_IDLE: begin
                    pwm_h <= 1'b0;
                    pwm_l <= 1'b0;
                    if (raw_pwm)
                        dt_state <= DT_H_ACTIVE;
                    else
                        dt_state <= DT_L_ACTIVE;
                end

                DT_H_ACTIVE: begin
                    pwm_h <= 1'b1;
                    pwm_l <= 1'b0;
                    if (!raw_pwm) begin
                        dt_cnt   <= live_dead_time - 1;
                        dt_state <= DT_H2L_BLANK;
                    end
                end

                DT_H2L_BLANK: begin
                    pwm_h <= 1'b0;
                    pwm_l <= 1'b0;
                    if (dt_cnt == {DT_WIDTH{1'b0}})
                        dt_state <= DT_L_ACTIVE;
                    else
                        dt_cnt <= dt_cnt - 1'b1;
                end

                DT_L_ACTIVE: begin
                    pwm_h <= 1'b0;
                    pwm_l <= 1'b1;
                    if (raw_pwm) begin
                        dt_cnt   <= live_dead_time - 1;
                        dt_state <= DT_L2H_BLANK;
                    end
                end

                DT_L2H_BLANK: begin
                    pwm_h <= 1'b0;
                    pwm_l <= 1'b0;
                    if (dt_cnt == {DT_WIDTH{1'b0}})
                        dt_state <= DT_H_ACTIVE;
                    else
                        dt_cnt <= dt_cnt - 1'b1;
                end

                default: dt_state <= DT_IDLE;
            endcase
        end
    end

endmodule