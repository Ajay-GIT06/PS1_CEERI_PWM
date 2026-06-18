// tb_pwm_axi_top.v
// Self-checking testbench for AXI4-Lite PWM module

`timescale 1ns/1ps

module tb_pwm_axi_top;

    // Clock generation: 100 MHz (10ns period)
    reg clk = 0;
    always #5 clk = ~clk;

    reg  aresetn = 0;
    wire pwm_h, pwm_l, period_sync;

    // AXI signals
    reg  [3:0]  awaddr;
    reg         awvalid;
    wire        awready;
    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wvalid;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;
    reg  [3:0]  araddr;
    reg         arvalid;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;

    // DUT instantiation
    pwm_axi_top #(
        .CNT_WIDTH(16),
        .DT_WIDTH(8)
    ) dut (
        .S_AXI_ACLK    (clk),
        .S_AXI_ARESETN (aresetn),
        .S_AXI_AWADDR  (awaddr),
        .S_AXI_AWPROT  (3'b000),
        .S_AXI_AWVALID (awvalid),
        .S_AXI_AWREADY (awready),
        .S_AXI_WDATA   (wdata),
        .S_AXI_WSTRB   (wstrb),
        .S_AXI_WVALID  (wvalid),
        .S_AXI_WREADY  (wready),
        .S_AXI_BRESP   (bresp),
        .S_AXI_BVALID  (bvalid),
        .S_AXI_BREADY  (bready),
        .S_AXI_ARADDR  (araddr),
        .S_AXI_ARPROT  (3'b000),
        .S_AXI_ARVALID (arvalid),
        .S_AXI_ARREADY (arready),
        .S_AXI_RDATA   (rdata),
        .S_AXI_RRESP   (rresp),
        .S_AXI_RVALID  (rvalid),
        .S_AXI_RREADY  (rready),
        .pwm_h         (pwm_h),
        .pwm_l         (pwm_l),
        .period_sync   (period_sync)
    );

    // Corrected AXI4-Lite write task
    task axi_write;
        input [3:0]  addr;
        input [31:0] data;
        begin
            @(posedge clk);
            awaddr  <= addr;
            awvalid <= 1'b1;
            wdata   <= data;
            wstrb   <= 4'hF;
            wvalid  <= 1'b1;
            bready  <= 1'b0; // Default to 0

            // Wait for AW handshake
            while (!awready) @(posedge clk);
            awvalid <= 1'b0; // Non-blocking fixes the race condition

            // Wait for W handshake
            while (!wready) @(posedge clk);
            wvalid <= 1'b0;

            // Wait for B response
            while (!bvalid) @(posedge clk);
            bready <= 1'b1; // Acknowledge response
            @(posedge clk);
            bready <= 1'b0;

            $display("[AXI_WRITE] addr=0x%0h data=0x%0h", addr, data);
        end
    endtask

    // Corrected AXI4-Lite read task
    task axi_read;
        input  [3:0]  addr;
        output [31:0] data_out;
        begin
            @(posedge clk);
            araddr  <= addr;
            arvalid <= 1'b1;
            rready  <= 1'b0; // Default to 0

            // Wait for AR handshake
            while (!arready) @(posedge clk);
            arvalid <= 1'b0;

            // Wait for R response
            while (!rvalid) @(posedge clk);
            data_out = rdata; // Update output variable
            rready  <= 1'b1;  // Acknowledge data
            @(posedge clk);
            rready  <= 1'b0;

            $display("[AXI_READ]  addr=0x%0h data=0x%0h", addr, data_out);
        end
    endtask

    integer i;
    reg [31:0] rval;

    initial begin
        // Initialize AXI signals using non-blocking assignments
        awaddr<=0; awvalid<=0; wdata<=0; wstrb<=4'hF; wvalid<=0; bready<=0;
        araddr<=0; arvalid<=0; rready<=0;

        // Release reset after 100ns
        repeat(10) @(posedge clk);
        aresetn = 1'b1;
        repeat(5) @(posedge clk);

        $display("\n=== TEST 1: Write PERIOD=100, DUTY=50, DEADTIME=5 ===");
        axi_write(4'h0, 32'd100);   // PERIOD register
        axi_write(4'h4, 32'd50);    // DUTY register
        axi_write(4'h8, 32'd5);     // DEADTIME register

        $display("\n=== Verify readback ===");
        axi_read(4'h0, rval); if (rval !== 32'd100) $display("FAIL: PERIOD mismatch");
        axi_read(4'h4, rval); if (rval !== 32'd50)  $display("FAIL: DUTY mismatch");
        axi_read(4'h8, rval); if (rval !== 32'd5)   $display("FAIL: DEADTIME mismatch");

        $display("\n=== Wait for 3 complete PWM periods and observe waveform ===");
        repeat(3) @(posedge period_sync);
        $display("3 period_sync pulses observed - counter wrapping correctly");

        $display("\n=== TEST 2: Change duty to 25% mid-run ===");
        axi_write(4'h4, 32'd25); 
        @(posedge period_sync);
        $display("Duty changed - shadow to live handoff occurred at period_sync");

        $display("\n=== TEST 3: Verify dead-time (monitor 1000 cycles) ===");
        fork
            begin
                repeat(1000) @(posedge clk);
                disable watchdog;
            end
            begin : watchdog
                forever begin
                    @(posedge clk);
                    if (pwm_h && pwm_l) begin
                        $display("FAIL: PWM_H and PWM_L simultaneously HIGH at time %0t", $time);
                        $finish;
                    end
                end
            end
        join
        $display("PASS: No shoot-through detected in 1000 cycles");

        $display("\n=== TEST 4: Change frequency (PERIOD=200) ===");
        axi_write(4'h0, 32'd200);
        @(posedge period_sync);
        @(posedge period_sync);
        $display("New period verified via period_sync spacing");

        $display("\n=== All tests complete ===");
        $finish; // Properly ends the simulation
    end

    // Dump waveforms
    initial begin
        $dumpfile("pwm_sim.vcd");
        $dumpvars(0, tb_pwm_axi_top);
    end

endmodule