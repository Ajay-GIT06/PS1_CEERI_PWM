
// AXI4-Lite slave wrapper for pwm_core

module pwm_axi_top #(
    parameter C_S_AXI_DATA_WIDTH = 32,
    parameter C_S_AXI_ADDR_WIDTH = 4,
    parameter CNT_WIDTH  = 16,
    parameter DT_WIDTH   = 8
)(
    // AXI4-Lite slave signals
    input  wire                                S_AXI_ACLK,
    input  wire                                S_AXI_ARESETN,

    // Write address channel
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_AWADDR,
    input  wire [2:0]                          S_AXI_AWPROT,
    input  wire                                S_AXI_AWVALID,
    output reg                                 S_AXI_AWREADY,

    // Write data channel
    input  wire [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]   S_AXI_WSTRB,
    input  wire                                S_AXI_WVALID,
    output reg                                 S_AXI_WREADY,

    // Write response channel
    output reg  [1:0]                          S_AXI_BRESP,
    output reg                                 S_AXI_BVALID,
    input  wire                                S_AXI_BREADY,

    // Read address channel
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_ARADDR,
    input  wire [2:0]                          S_AXI_ARPROT,
    input  wire                                S_AXI_ARVALID,
    output reg                                 S_AXI_ARREADY,

    // Read data channel
    output reg  [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_RDATA,
    output reg  [1:0]                          S_AXI_RRESP,
    output reg                                 S_AXI_RVALID,
    input  wire                                S_AXI_RREADY,

    // PWM outputs
    output wire pwm_h,
    output wire pwm_l,
    output wire period_sync
);

    // Internal shadow registers
    // Register map:
    // 0x00: PERIOD
    // 0x04: DUTY
    // 0x08: DEADTIME
    // 0x0C: CONTROL (bit[0] = soft reset)
    reg [C_S_AXI_DATA_WIDTH-1:0] reg_period;
    reg [C_S_AXI_DATA_WIDTH-1:0] reg_duty;
    reg [C_S_AXI_DATA_WIDTH-1:0] reg_deadtime;
    reg [C_S_AXI_DATA_WIDTH-1:0] reg_control;

    // Latch addresses
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr_lat;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr_lat;

    wire pwm_core_rst_n = S_AXI_ARESETN & ~reg_control[0];
    wire shadow_we;

    // AXI4-Lite Write FSM
    reg aw_done, w_done;
    reg [C_S_AXI_DATA_WIDTH-1:0] wdata_lat;

    always @(posedge S_AXI_ACLK or negedge S_AXI_ARESETN) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_AWREADY  <= 1'b0;
            S_AXI_WREADY   <= 1'b0;
            S_AXI_BVALID   <= 1'b0;
            S_AXI_BRESP    <= 2'b00;
            aw_done        <= 1'b0;
            w_done         <= 1'b0;
            axi_awaddr_lat <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            wdata_lat      <= {C_S_AXI_DATA_WIDTH{1'b0}};
        end else begin

            // Accept write address
            if (S_AXI_AWVALID && !S_AXI_AWREADY && !aw_done) begin
                S_AXI_AWREADY  <= 1'b1;
                axi_awaddr_lat <= S_AXI_AWADDR;
            end else begin
                S_AXI_AWREADY <= 1'b0;
                if (S_AXI_AWVALID && S_AXI_AWREADY)
                    aw_done <= 1'b1;
            end

            // Accept write data
            if (S_AXI_WVALID && !S_AXI_WREADY && !w_done) begin
                S_AXI_WREADY <= 1'b1;
                wdata_lat    <= S_AXI_WDATA;
            end else begin
                S_AXI_WREADY <= 1'b0;
                if (S_AXI_WVALID && S_AXI_WREADY)
                    w_done <= 1'b1;
            end

            // Issue B response when AW and W are done
            if ((aw_done || (S_AXI_AWVALID && S_AXI_AWREADY)) &&
                (w_done  || (S_AXI_WVALID  && S_AXI_WREADY))) begin
                S_AXI_BVALID <= 1'b1;
                S_AXI_BRESP  <= 2'b00;
                aw_done      <= 1'b0;
                w_done       <= 1'b0;
            end else if (S_AXI_BVALID && S_AXI_BREADY) begin
                S_AXI_BVALID <= 1'b0;
            end
        end
    end

    // Trigger register write on B response
    assign shadow_we = S_AXI_BVALID && !S_AXI_BREADY;

    // Register write decode
    always @(posedge S_AXI_ACLK or negedge S_AXI_ARESETN) begin
        if (!S_AXI_ARESETN) begin
            reg_period   <= 32'd1000;
            reg_duty     <= 32'd500;
            reg_deadtime <= 32'd10;
            reg_control  <= 32'd0;
        end else if (shadow_we) begin
            // Address mapping (word-aligned)
            case (axi_awaddr_lat[3:2])
                2'h0: reg_period   <= wdata_lat;
                2'h1: reg_duty     <= wdata_lat;
                2'h2: reg_deadtime <= wdata_lat;
                2'h3: reg_control  <= wdata_lat;
            endcase
        end
    end

    // AXI4-Lite Read FSM
    always @(posedge S_AXI_ACLK or negedge S_AXI_ARESETN) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_ARREADY  <= 1'b0;
            S_AXI_RVALID   <= 1'b0;
            S_AXI_RRESP    <= 2'b00;
            S_AXI_RDATA    <= {C_S_AXI_DATA_WIDTH{1'b0}};
            axi_araddr_lat <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            // Accept read address
            if (S_AXI_ARVALID && !S_AXI_ARREADY) begin
                S_AXI_ARREADY  <= 1'b1;
                axi_araddr_lat <= S_AXI_ARADDR;
            end else
                S_AXI_ARREADY <= 1'b0;

            // Output read data
            if (S_AXI_ARVALID && S_AXI_ARREADY && !S_AXI_RVALID) begin
                S_AXI_RVALID <= 1'b1;
                S_AXI_RRESP  <= 2'b00;
                case (axi_araddr_lat[3:2])
                    2'h0: S_AXI_RDATA <= reg_period;
                    2'h1: S_AXI_RDATA <= reg_duty;
                    2'h2: S_AXI_RDATA <= reg_deadtime;
                    2'h3: S_AXI_RDATA <= reg_control;
                    default: S_AXI_RDATA <= 32'hDEADBEEF;
                endcase
            end else if (S_AXI_RVALID && S_AXI_RREADY)
                S_AXI_RVALID <= 1'b0;
        end
    end

    // PWM Core Instance
    pwm_core #(
        .CNT_WIDTH(CNT_WIDTH),
        .DT_WIDTH(DT_WIDTH)
    ) u_pwm_core (
        .clk        (S_AXI_ACLK),
        .rst_n      (pwm_core_rst_n),
        .s_period   (reg_period[CNT_WIDTH-1:0]),
        .s_duty     (reg_duty[CNT_WIDTH-1:0]),
        .s_dead_time(reg_deadtime[DT_WIDTH-1:0]),
        .s_we       (shadow_we),
        .pwm_h      (pwm_h),
        .pwm_l      (pwm_l),
        .period_sync(period_sync)
    );

endmodule