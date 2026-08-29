`default_nettype none

module Multiplier(
    input  wire        clk,
    input  wire        reset,
    input  wire        start,
    input  wire [31:0] source_1,
    input  wire [31:0] source_2,
    output wire [31:0] result
);

reg [31:0] operand_1;
reg [31:0] operand_2;

always @(posedge clk) begin
    if (reset) begin
        operand_1 <= 32'd0;
        operand_2 <= 32'd0;
    end else if (start) begin
        operand_1 <= source_1;
        operand_2 <= source_2;
    end
end

(* use_dsp = "yes" *) wire [63:0] product = operand_1 * operand_2;

assign result = product[31:0];

endmodule

`default_nettype wire
