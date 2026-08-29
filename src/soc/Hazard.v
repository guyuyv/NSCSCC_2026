`default_nettype none

module Hazard(
    input  wire        decode_valid,
    input  wire        decode_uses_source_1,
    input  wire        decode_uses_source_2,
    input  wire [ 4:0] decode_source_1_index,
    input  wire [ 4:0] decode_source_2_index,
    input  wire        execute_load,
    input  wire [ 4:0] execute_destination_index,
    input  wire        memory_source_1_match,
    input  wire        memory_source_2_match,
    input  wire        writeback_source_1_match,
    input  wire        writeback_source_2_match,
    output wire        load_use_stall,
    output wire [ 1:0] forward_source_1,
    output wire [ 1:0] forward_source_2
);

localparam [1:0] FORWARD_REGISTER  = 2'd0;
localparam [1:0] FORWARD_MEMORY    = 2'd1;
localparam [1:0] FORWARD_WRITEBACK = 2'd2;

wire source_1_from_writeback = writeback_source_1_match && !memory_source_1_match;
wire source_2_from_writeback = writeback_source_2_match && !memory_source_2_match;

assign load_use_stall = execute_load && (execute_destination_index != 5'd0)
                     && decode_valid
                     && ((decode_uses_source_1
                       && (execute_destination_index == decode_source_1_index))
                      || (decode_uses_source_2
                       && (execute_destination_index == decode_source_2_index)));
assign forward_source_1 = memory_source_1_match ? FORWARD_MEMORY :
                          source_1_from_writeback ? FORWARD_WRITEBACK : FORWARD_REGISTER;
assign forward_source_2 = memory_source_2_match ? FORWARD_MEMORY :
                          source_2_from_writeback ? FORWARD_WRITEBACK : FORWARD_REGISTER;

endmodule

`default_nettype wire
