`default_nettype none

module CPUClock #(
    parameter BYPASS = 1'b1,
    parameter real FEEDBACK_MULTIPLY = 20.000,
    parameter real OUTPUT_DIVIDE = 15.000
) (
    input  wire clk_in,
    input  wire reset,
    output wire clk_out,
    output wire locked
);

generate
    if (BYPASS) begin : generate_bypass
        assign clk_out = clk_in;
        assign locked = !reset;
    end else begin : generate_mmcm
`ifdef SYNTHESIS
        wire clk_feedback;
        wire clk_feedback_buffered;
        wire clk_unbuffered;

        MMCME2_BASE #(
            .BANDWIDTH          ("OPTIMIZED"),
            .CLKFBOUT_MULT_F    (FEEDBACK_MULTIPLY),
            .CLKIN1_PERIOD      (20.000),
            .CLKOUT0_DIVIDE_F   (OUTPUT_DIVIDE),
            .DIVCLK_DIVIDE      (1),
            .STARTUP_WAIT       ("FALSE")
        ) cpu_mmcm (
            .CLKFBOUT  (clk_feedback),
            .CLKFBOUTB (),
            .CLKOUT0   (clk_unbuffered),
            .CLKOUT0B  (),
            .CLKOUT1   (),
            .CLKOUT1B  (),
            .CLKOUT2   (),
            .CLKOUT2B  (),
            .CLKOUT3   (),
            .CLKOUT3B  (),
            .CLKOUT4   (),
            .CLKOUT5   (),
            .CLKOUT6   (),
            .LOCKED    (locked),
            .CLKFBIN   (clk_feedback_buffered),
            .CLKIN1    (clk_in),
            .PWRDWN    (1'b0),
            .RST       (reset)
        );

        BUFG feedback_buffer (
            .I(clk_feedback),
            .O(clk_feedback_buffered)
        );

        BUFG output_buffer (
            .I(clk_unbuffered),
            .O(clk_out)
        );
`else
        assign clk_out = clk_in;
        assign locked = !reset;
`endif
    end
endgenerate

endmodule

`default_nettype wire
