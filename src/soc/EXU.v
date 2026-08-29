`default_nettype none

module EXU(
    input  wire [ 3:0] operation,
    input  wire        use_immediate,
    input  wire        write_pc_plus_4,
    input  wire [31:0] pc,
    input  wire [31:0] source_1,
    input  wire [31:0] source_2,
    input  wire [31:0] immediate,
    output reg  [31:0] result
);

localparam [3:0] ALU_ADD      = 4'd0;
localparam [3:0] ALU_SUB      = 4'd1;
localparam [3:0] ALU_SLT      = 4'd2;
localparam [3:0] ALU_AND      = 4'd3;
localparam [3:0] ALU_OR       = 4'd4;
localparam [3:0] ALU_XOR      = 4'd5;
localparam [3:0] ALU_SLL      = 4'd6;
localparam [3:0] ALU_SRL      = 4'd7;
localparam [3:0] ALU_MUL      = 4'd8;
localparam [3:0] ALU_LU12I    = 4'd9;
localparam [3:0] ALU_PCADDU12 = 4'd10;
localparam [3:0] ALU_ZERO     = 4'd11;

wire [31:0] operand_2 = use_immediate ? immediate : source_2;
(* keep = "true" *) wire [31:0] addition_result = source_1 + operand_2;
wire [31:0] subtraction_result = source_1 - source_2;
wire signed_less_than = (source_1[31] != source_2[31])
                      ? source_1[31]
                      : (source_1[30:0] < source_2[30:0]);

always @(*) begin
    if (write_pc_plus_4) begin
        result = pc + 32'd4;
    end else begin
        case (operation)
            ALU_SUB:      result = subtraction_result;
            ALU_SLT:      result = {31'd0, signed_less_than};
            ALU_AND:      result = source_1 & operand_2;
            ALU_OR:       result = source_1 | operand_2;
            ALU_XOR:      result = source_1 ^ source_2;
            ALU_SLL:      result = source_1 << operand_2[4:0];
            ALU_SRL:      result = source_1 >> immediate[4:0];
            ALU_MUL:      result = 32'd0;
            ALU_LU12I:    result = immediate;
            ALU_PCADDU12: result = pc + immediate;
            ALU_ZERO:     result = 32'd0;
            default:      result = addition_result;
        endcase
    end
end

endmodule

`default_nettype wire
