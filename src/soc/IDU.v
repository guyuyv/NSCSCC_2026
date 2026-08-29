`default_nettype none

module IDU(
    input  wire [31:0] instruction,
    output wire        instruction_known,
    output wire        uses_source_1,
    output wire        uses_source_2,
    output wire [ 4:0] source_1_index,
    output wire [ 4:0] source_2_index,
    output wire [ 4:0] destination_index,
    output wire [31:0] immediate,
    output wire [ 3:0] alu_operation,
    output wire [ 2:0] branch_operation,
    output wire        register_write,
    output wire        write_pc_plus_4,
    output wire        load,
    output wire        store,
    output wire        byte_access,
    output wire        use_immediate,
    output wire        serializing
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

localparam [2:0] BRANCH_NONE = 3'd0;
localparam [2:0] BRANCH_BEQ  = 3'd1;
localparam [2:0] BRANCH_BNE  = 3'd2;
localparam [2:0] BRANCH_B    = 3'd3;
localparam [2:0] BRANCH_JIRL = 3'd4;

wire [5:0] op_31_26 = instruction[31:26];
wire [3:0] op_25_22 = instruction[25:22];
wire [1:0] op_21_20 = instruction[21:20];
wire [4:0] op_19_15 = instruction[19:15];
wire [4:0] rd = instruction[4:0];
wire [4:0] rj = instruction[9:5];
wire [4:0] rk = instruction[14:10];

wire instruction_add_w = (op_31_26 == 6'h00)
                       && (op_25_22 == 4'h0)
                       && (op_21_20 == 2'h1)
                       && (op_19_15 == 5'h00);
wire instruction_sub_w = (op_31_26 == 6'h00)
                       && (op_25_22 == 4'h0)
                       && (op_21_20 == 2'h1)
                       && (op_19_15 == 5'h02);
wire instruction_slt = (op_31_26 == 6'h00)
                     && (op_25_22 == 4'h0)
                     && (op_21_20 == 2'h1)
                     && (op_19_15 == 5'h04);
wire instruction_and = (op_31_26 == 6'h00)
                     && (op_25_22 == 4'h0)
                     && (op_21_20 == 2'h1)
                     && (op_19_15 == 5'h09);
wire instruction_or = (op_31_26 == 6'h00)
                    && (op_25_22 == 4'h0)
                    && (op_21_20 == 2'h1)
                    && (op_19_15 == 5'h0a);
wire instruction_xor = (op_31_26 == 6'h00)
                     && (op_25_22 == 4'h0)
                     && (op_21_20 == 2'h1)
                     && (op_19_15 == 5'h0b);
wire instruction_sll_w = (op_31_26 == 6'h00)
                       && (op_25_22 == 4'h0)
                       && (op_21_20 == 2'h1)
                       && (op_19_15 == 5'h0e);
wire instruction_mul_w = (op_31_26 == 6'h00)
                       && (op_25_22 == 4'h0)
                       && (op_21_20 == 2'h1)
                       && (op_19_15 == 5'h18);
wire instruction_slli_w = (op_31_26 == 6'h00)
                        && (op_25_22 == 4'h1)
                        && (op_21_20 == 2'h0)
                        && (op_19_15 == 5'h01);
wire instruction_srli_w = (op_31_26 == 6'h00)
                        && (op_25_22 == 4'h1)
                        && (op_21_20 == 2'h0)
                        && (op_19_15 == 5'h09);
wire instruction_addi_w = (op_31_26 == 6'h00) && (op_25_22 == 4'ha);
wire instruction_andi = (op_31_26 == 6'h00) && (op_25_22 == 4'hd);
wire instruction_ori = (op_31_26 == 6'h00) && (op_25_22 == 4'he);
wire instruction_ld_b = (op_31_26 == 6'h0a) && (op_25_22 == 4'h0);
wire instruction_ld_w = (op_31_26 == 6'h0a) && (op_25_22 == 4'h2);
wire instruction_st_b = (op_31_26 == 6'h0a) && (op_25_22 == 4'h4);
wire instruction_st_w = (op_31_26 == 6'h0a) && (op_25_22 == 4'h6);
wire instruction_jirl = (op_31_26 == 6'h13);
wire instruction_b = (op_31_26 == 6'h14);
wire instruction_bl = (op_31_26 == 6'h15);
wire instruction_beq = (op_31_26 == 6'h16);
wire instruction_bne = (op_31_26 == 6'h17);
wire instruction_lu12i_w = (op_31_26 == 6'h05) && !instruction[25];
wire instruction_pcaddu12i = (op_31_26 == 6'h07) && !instruction[25];
wire instruction_cpucfg = (instruction[31:15] == 17'd0)
                       && (instruction[14:10] == 5'h1b);

wire instruction_register = instruction_add_w || instruction_sub_w
                          || instruction_slt || instruction_and
                          || instruction_or || instruction_xor
                          || instruction_sll_w || instruction_mul_w;
wire instruction_load = instruction_ld_b || instruction_ld_w;
wire instruction_store = instruction_st_b || instruction_st_w;
wire instruction_control = instruction_beq || instruction_bne
                         || instruction_b || instruction_bl || instruction_jirl;
wire uses_rj = instruction_register || instruction_slli_w
             || instruction_srli_w || instruction_addi_w
             || instruction_andi || instruction_ori
             || instruction_load || instruction_store
             || instruction_beq || instruction_bne || instruction_jirl;
wire uses_rk = instruction_register;
wire uses_rd = instruction_store || instruction_beq || instruction_bne;

wire [31:0] immediate_si12 = {{20{instruction[21]}}, instruction[21:10]};
wire [31:0] immediate_ui12 = {20'd0, instruction[21:10]};
wire [31:0] immediate_i20 = {instruction[24:5], 12'd0};
wire [31:0] immediate_si20 = {{12{instruction[24]}}, instruction[24:5]} << 12;
wire [31:0] branch_offset_16 = {{14{instruction[25]}}, instruction[25:10], 2'b00};
wire [25:0] immediate_i26 = {instruction[9:0], instruction[25:10]};
wire [31:0] branch_offset_26 = {{4{immediate_i26[25]}}, immediate_i26, 2'b00};

assign instruction_known = instruction_register || instruction_slli_w
                         || instruction_srli_w || instruction_addi_w
                         || instruction_andi || instruction_ori
                         || instruction_load || instruction_store
                         || instruction_control || instruction_lu12i_w
                         || instruction_pcaddu12i || instruction_cpucfg;
assign uses_source_1 = uses_rj;
assign uses_source_2 = uses_rk || uses_rd;
assign source_1_index = uses_rj ? rj : 5'd0;
assign source_2_index = uses_rk ? rk : (uses_rd ? rd : 5'd0);
assign destination_index = instruction_bl ? 5'd1 : rd;
assign immediate = (instruction_andi || instruction_ori) ? immediate_ui12 :
                   instruction_lu12i_w ? immediate_i20 :
                   instruction_pcaddu12i ? immediate_si20 :
                   (instruction_beq || instruction_bne || instruction_jirl) ? branch_offset_16 :
                   (instruction_b || instruction_bl) ? branch_offset_26 :
                   (instruction_slli_w || instruction_srli_w) ? {27'd0, rk} :
                   immediate_si12;
assign alu_operation = instruction_sub_w ? ALU_SUB :
                       instruction_slt ? ALU_SLT :
                       (instruction_and || instruction_andi) ? ALU_AND :
                       (instruction_or || instruction_ori) ? ALU_OR :
                       instruction_xor ? ALU_XOR :
                       (instruction_sll_w || instruction_slli_w) ? ALU_SLL :
                       instruction_srli_w ? ALU_SRL :
                       instruction_mul_w ? ALU_MUL :
                       instruction_lu12i_w ? ALU_LU12I :
                       instruction_pcaddu12i ? ALU_PCADDU12 :
                       instruction_cpucfg ? ALU_ZERO : ALU_ADD;
assign branch_operation = instruction_beq ? BRANCH_BEQ :
                          instruction_bne ? BRANCH_BNE :
                          (instruction_b || instruction_bl) ? BRANCH_B :
                          instruction_jirl ? BRANCH_JIRL : BRANCH_NONE;
assign register_write = instruction_register || instruction_slli_w
                     || instruction_srli_w || instruction_addi_w
                     || instruction_andi || instruction_ori
                     || instruction_load || instruction_lu12i_w
                     || instruction_pcaddu12i || instruction_cpucfg
                     || instruction_bl || instruction_jirl;
assign write_pc_plus_4 = instruction_bl || instruction_jirl;
assign load = instruction_load;
assign store = instruction_store;
assign byte_access = instruction_ld_b || instruction_st_b;
assign use_immediate = !instruction_register;
assign serializing = instruction_load || instruction_store || instruction_control;

endmodule

`default_nettype wire
