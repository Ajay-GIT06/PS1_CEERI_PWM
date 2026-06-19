// pwm_hw_test.v
// Hardcoded PL-only wrapper for visual LED testing

module pwm_hw_test (
    input  wire clk,      // System clock (assuming 100 MHz)
    input  wire btn_rst,  // Physical button for reset
    output wire led_h,    // Map to LED 0
    output wire led_l     // Map to LED 1
);

    // Assuming a 100 MHz clock on the Artix-7
    localparam SYS_FREQ = 32'd100_000_000; 
    
    // Hardcode parameters for visual verification
    localparam PERIOD   = SYS_FREQ;            // 1 second total period
    localparam DUTY     = SYS_FREQ / 4;        // 0.25 seconds HIGH (25% duty)
    localparam DEADTIME = SYS_FREQ / 10;       // 0.1 seconds dead-time

    wire pwm_h_out, pwm_l_out;
    
    // Invert button if your board's buttons are active-high 
    // (pwm_core expects active-low rst_n)
    wire rst_n = ~btn_rst; 

    // Instantiate the core with 32-bit widths
    pwm_core #(
        .CNT_WIDTH(32),
        .DT_WIDTH(32)
    ) u_pwm_core (
        .clk        (clk),
        .rst_n      (rst_n),
        .s_period   (PERIOD),
        .s_duty     (DUTY),
        .s_dead_time(DEADTIME),
        .s_we       (1'b1),        // Constantly assert Write Enable
        .pwm_h      (pwm_h_out),
        .pwm_l      (pwm_l_out),
        .period_sync()             // Leave unconnected for this test
    );

    // Drive the LEDs
    assign led_h = pwm_h_out;
    assign led_l = pwm_l_out;

endmodule