`default_nettype none

module CPU #(
    parameter integer ENABLE_ORDERED_STORE = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [ 7:0] rf_reset,

    output wire        inst_req,
    output wire [31:0] inst_addr,
    input  wire [31:0] inst_rdata,
    input  wire        inst_ready,

    output wire        data_req,
    output wire        data_we,
    output wire [ 3:0] data_wstrb,
    output wire [ 2:0] data_size,
    output wire [31:0] data_addr,
    output wire [31:0] data_wdata,
    input  wire [31:0] data_rdata,
    input  wire        data_ready,
    output wire        data_lookup_req,
    output wire [31:0] data_lookup_addr,

    output wire        store_req,
    output wire [ 3:0] store_wstrb,
    output wire [ 2:0] store_size,
    output wire [31:0] store_addr,
    output wire [31:0] store_wdata,
    output wire        store_dirty_allowed,
    input  wire        store_accept,
    input  wire        store_complete,

    output wire        store_buffer_invalidate,
    output wire [31:0] store_buffer_invalidate_addr,
    output wire [ 3:0] store_buffer_invalidate_wstrb,
    output wire [31:0] store_buffer_invalidate_wdata,

    output wire [31:0] debug_pc,
    output wire [ 2:0] debug_state,
    output reg  [31:0] perf_cycle_count,
    output reg  [31:0] perf_retired_count,
    output reg  [31:0] perf_fetch_wait_count,
    output reg  [31:0] perf_load_wait_count,
    output reg  [31:0] perf_store_wait_count,
    output reg  [31:0] perf_load_use_count,
    output reg  [31:0] perf_control_flush_count,
    output reg  [31:0] perf_multiply_count,
    output reg  [31:0] perf_store_buffer_busy_count
);

localparam [2:0] BRANCH_NONE = 3'd0;
localparam [2:0] BRANCH_BEQ  = 3'd1;
localparam [2:0] BRANCH_BNE  = 3'd2;
localparam [2:0] BRANCH_B    = 3'd3;
localparam [2:0] BRANCH_JIRL = 3'd4;

localparam [1:0] FORWARD_REGISTER  = 2'd0;
localparam [1:0] FORWARD_MEMORY    = 2'd1;
localparam [1:0] FORWARD_WRITEBACK = 2'd2;

localparam [3:0] ALU_MUL = 4'd8;

localparam [2:0] DEBUG_RUN   = 3'd0;
localparam [2:0] DEBUG_LOAD  = 3'd2;
localparam [2:0] DEBUG_STORE = 3'd3;
localparam [2:0] DEBUG_ERROR = 3'd4;

reg [31:0] fetch_pc;
reg        fetch_pending;
reg        fetch_discard;
reg        fetch_response_valid;
(* EXTRACT_ENABLE = "NO" *) reg [31:0] fetch_response_pc;
(* EXTRACT_ENABLE = "NO" *) reg [31:0] fetch_response_instruction;
(* EXTRACT_ENABLE = "NO" *) reg        fetch_response_predicted_taken;
(* EXTRACT_ENABLE = "NO" *) reg [31:0] fetch_response_predicted_target;
reg        pipeline_error;
reg [31:0] error_pc;
reg        multiply_active;
reg [ 4:0] multiply_destination_index;
reg        multiply_register_write;
reg        multiply_wb_pending_valid;
reg [31:0] multiply_wb_pending_result;
reg [ 4:0] multiply_wb_pending_index;

wire       if_id_valid;
wire [31:0] if_id_pc;
wire [31:0] if_id_instruction;
wire       if_id_predicted_taken;
wire [31:0] if_id_predicted_target;

reg        decode_stage_valid;
reg [31:0] decode_stage_pc;
reg [ 4:0] decode_stage_source_1_index;
reg [ 4:0] decode_stage_source_2_index;
reg        decode_stage_uses_source_1;
reg        decode_stage_uses_source_2;
reg [31:0] decode_stage_immediate;
reg [ 4:0] decode_stage_destination_index;
reg [ 3:0] decode_stage_alu_operation;
reg [ 2:0] decode_stage_branch_operation;
reg        decode_stage_register_write;
reg        decode_stage_write_pc_plus_4;
reg        decode_stage_load;
reg        decode_stage_store;
reg        decode_stage_byte_access;
reg        decode_stage_use_immediate;
reg        decode_stage_illegal;
reg        decode_stage_predicted_taken;
reg [31:0] decode_stage_predicted_target;

reg        id_ex_valid;
reg [31:0] id_ex_pc;
reg [31:0] id_ex_source_1;
reg [31:0] id_ex_source_2;
reg [31:0] id_ex_immediate;
reg [ 4:0] id_ex_source_1_index;
reg [ 4:0] id_ex_source_2_index;
reg        id_ex_uses_source_1;
reg        id_ex_uses_source_2;
(* max_fanout = 16 *) reg id_ex_memory_source_1_match;
(* max_fanout = 16 *) reg id_ex_memory_source_2_match;
(* max_fanout = 16 *) reg id_ex_writeback_source_1_match;
(* max_fanout = 16 *) reg id_ex_writeback_source_2_match;
reg [ 4:0] id_ex_destination_index;
reg [ 3:0] id_ex_alu_operation;
reg [ 2:0] id_ex_branch_operation;
reg        id_ex_register_write;
reg        id_ex_write_pc_plus_4;
reg        id_ex_load;
reg        id_ex_store;
reg        id_ex_byte_access;
reg        id_ex_use_immediate;
reg        id_ex_illegal;
reg        id_ex_predicted_taken;
reg [31:0] id_ex_predicted_target;

reg        ex_mem_valid;
reg [31:0] ex_mem_result;
reg [31:0] ex_mem_memory_addr;
reg [31:0] ex_mem_store_data;
reg [ 4:0] ex_mem_destination_index;
reg        ex_mem_register_write;
reg        ex_mem_load;
reg        ex_mem_store;
reg        ex_mem_byte_access;
reg        ex_mem_store_conflict;
reg [ 3:0] ex_mem_pending_store_covered;
reg        ex_mem_current_store_match;
reg [ 3:0] ex_mem_current_store_wstrb;
reg [31:0] ex_mem_store_forward_data;
reg        ex_mem_branch;
reg        ex_mem_branch_taken;
reg [31:0] ex_mem_branch_pc;
reg [31:0] ex_mem_branch_target;
reg        ex_mem_predicted_taken;
reg        ex_mem_redirect;
reg [31:0] ex_mem_redirect_target;
reg        ex_mem_predicted_nonbranch;
reg        store_acknowledged;
reg        store_head_active;
reg [ 7:0] store_drain_age;
reg        store_drain_age_due;

reg        mem_wb_valid;
reg [31:0] mem_wb_result;
reg [ 4:0] mem_wb_destination_index;

wire [31:0] instruction = if_id_instruction;
wire        decode_instruction_known;
wire        decode_uses_source_1;
wire        decode_uses_source_2;
wire [ 4:0] decode_source_1_index;
wire [ 4:0] decode_source_2_index;
wire [ 4:0] decode_destination_index;
wire [31:0] decode_immediate;
wire [ 3:0] decode_alu_operation;
wire [ 2:0] decode_branch_operation;
wire        decode_register_write;
wire        decode_write_pc_plus_4;
wire        decode_load;
wire        decode_store;
wire        decode_byte_access;
wire        decode_use_immediate;
wire        decode_serializing;

IDU decoder(
    .instruction       (instruction),
    .instruction_known (decode_instruction_known),
    .uses_source_1     (decode_uses_source_1),
    .uses_source_2     (decode_uses_source_2),
    .source_1_index    (decode_source_1_index),
    .source_2_index    (decode_source_2_index),
    .destination_index (decode_destination_index),
    .immediate         (decode_immediate),
    .alu_operation     (decode_alu_operation),
    .branch_operation  (decode_branch_operation),
    .register_write    (decode_register_write),
    .write_pc_plus_4   (decode_write_pc_plus_4),
    .load              (decode_load),
    .store             (decode_store),
    .byte_access       (decode_byte_access),
    .use_immediate     (decode_use_immediate),
    .serializing       (decode_serializing)
);

wire [31:0] decode_source_1_data;
wire [31:0] decode_source_2_data;

wire [31:0] multiply_result;

RF register_file(
    .clk          (clk),
    .reset        (rf_reset),
    .write_enable (multiply_wb_pending_valid || mem_wb_valid),
    .write_index  (multiply_wb_pending_valid
                 ? multiply_wb_pending_index
                 : mem_wb_destination_index),
    .write_data   (multiply_wb_pending_valid
                 ? multiply_wb_pending_result : mem_wb_result),
    .read_index_1 (decode_stage_source_1_index),
    .read_index_2 (decode_stage_source_2_index),
    .read_data_1  (decode_source_1_data),
    .read_data_2  (decode_source_2_data)
);

wire        load_use_stall;
wire [ 1:0] forward_source_1;
wire [ 1:0] forward_source_2;
wire execute_multiply = id_ex_valid && (id_ex_alu_operation == ALU_MUL);
wire multiply_dependency = multiply_register_write
                        && (multiply_destination_index != 5'd0)
                        && ((id_ex_uses_source_1
                          && (multiply_destination_index == id_ex_source_1_index))
                         || (id_ex_uses_source_2
                          && (multiply_destination_index == id_ex_source_2_index)));
wire multiply_alu_overlap_safe = multiply_active && id_ex_valid
                              && !execute_multiply && !multiply_dependency
                              && !ex_mem_valid && id_ex_register_write
                              && !id_ex_load && !id_ex_store
                              && (id_ex_branch_operation == BRANCH_NONE)
                              && !id_ex_illegal;
wire multiply_decode_forward_valid = multiply_wb_pending_valid
                                   || (multiply_alu_overlap_safe
                                    && multiply_register_write);
wire [ 4:0] multiply_decode_forward_index = multiply_wb_pending_valid
                                              ? multiply_wb_pending_index
                                              : multiply_destination_index;
wire [31:0] multiply_decode_forward_data = multiply_wb_pending_valid
                                             ? multiply_wb_pending_result
                                             : multiply_result;
wire        next_memory_forward_valid = multiply_alu_overlap_safe
                                      ? id_ex_register_write
                                      : multiply_active
                                      ? multiply_register_write
                                      : (id_ex_alu_operation != ALU_MUL)
                                     && id_ex_valid && id_ex_register_write
                                     && !id_ex_load;
wire [ 4:0] next_memory_forward_index = multiply_alu_overlap_safe
                                      ? id_ex_destination_index
                                      : multiply_active
                                      ? multiply_destination_index
                                      : id_ex_destination_index;
wire next_writeback_forward_valid = ex_mem_valid
                                  && ex_mem_register_write;
wire [4:0] next_writeback_forward_index = ex_mem_destination_index;
wire decode_source_1_from_execute = (!multiply_active
                                  || multiply_alu_overlap_safe)
                                  && next_memory_forward_valid
                                  && (next_memory_forward_index != 5'd0)
                                  && (decode_stage_load || decode_stage_store)
                                  && decode_stage_uses_source_1
                                  && (next_memory_forward_index
                                   == decode_stage_source_1_index);
wire decode_source_1_from_multiply = multiply_decode_forward_valid
                                  && decode_stage_uses_source_1
                                  && (multiply_decode_forward_index
                                   == decode_stage_source_1_index);
wire decode_source_2_from_multiply = multiply_decode_forward_valid
                                  && decode_stage_uses_source_2
                                  && (multiply_decode_forward_index
                                   == decode_stage_source_2_index);
Hazard hazard_unit(
    .decode_valid                (decode_stage_valid),
    .decode_uses_source_1        (decode_stage_uses_source_1),
    .decode_uses_source_2        (decode_stage_uses_source_2),
    .decode_source_1_index       (decode_stage_source_1_index),
    .decode_source_2_index       (decode_stage_source_2_index),
    .execute_load                (id_ex_valid && id_ex_load),
    .execute_destination_index   (id_ex_destination_index),
    .memory_source_1_match       (id_ex_memory_source_1_match),
    .memory_source_2_match       (id_ex_memory_source_2_match),
    .writeback_source_1_match    (id_ex_writeback_source_1_match),
    .writeback_source_2_match    (id_ex_writeback_source_2_match),
    .load_use_stall              (load_use_stall),
    .forward_source_1            (forward_source_1),
    .forward_source_2            (forward_source_2)
);

wire [31:0] execute_source_1 = (forward_source_1 == FORWARD_MEMORY) ? ex_mem_result :
                               (forward_source_1 == FORWARD_WRITEBACK) ? mem_wb_result :
                               id_ex_source_1;
wire [31:0] execute_source_2 = (forward_source_2 == FORWARD_MEMORY) ? ex_mem_result :
                               (forward_source_2 == FORWARD_WRITEBACK) ? mem_wb_result :
                               id_ex_source_2;
wire [31:0] alu_result;
wire        multiply_start;

EXU integer_alu(
    .operation       (id_ex_alu_operation),
    .use_immediate   (id_ex_use_immediate),
    .write_pc_plus_4 (id_ex_write_pc_plus_4),
    .pc              (id_ex_pc),
    .source_1        (execute_source_1),
    .source_2        (execute_source_2),
    .immediate       (id_ex_immediate),
    .result          (alu_result)
);

Multiplier multiplier(
    .clk      (clk),
    .reset    (reset),
    .start    (multiply_start),
    .source_1 (execute_source_1),
    .source_2 (execute_source_2),
    .result   (multiply_result)
);

wire [31:0] execute_result = alu_result;
wire [31:0] execute_memory_addr = execute_source_1 + id_ex_immediate;
wire multiply_order_stall = multiply_active && id_ex_valid
                         && (!execute_multiply || multiply_dependency)
                         && !multiply_alu_overlap_safe;

wire execute_branch_taken = id_ex_valid
                         && (((id_ex_branch_operation == BRANCH_BEQ)
                           && (execute_source_1 == execute_source_2))
                          || ((id_ex_branch_operation == BRANCH_BNE)
                           && (execute_source_1 != execute_source_2))
                          || (id_ex_branch_operation == BRANCH_B)
                          || (id_ex_branch_operation == BRANCH_JIRL));
wire [31:0] execute_branch_target = (id_ex_branch_operation == BRANCH_JIRL)
                                  ? execute_source_1 + id_ex_immediate
                                  : id_ex_pc + id_ex_immediate;
wire execute_is_branch = id_ex_branch_operation != BRANCH_NONE;
wire execute_direction_wrong = id_ex_valid
                            && (id_ex_predicted_taken != execute_branch_taken);
wire execute_target_wrong = id_ex_valid && execute_branch_taken
                         && id_ex_predicted_taken
                         && (id_ex_predicted_target != execute_branch_target);
wire execute_prediction_wrong = execute_direction_wrong
                             || execute_target_wrong;
wire execute_predicted_nonbranch = id_ex_valid && !execute_is_branch
                                 && id_ex_predicted_taken;
wire execute_redirect = execute_prediction_wrong
                     || execute_predicted_nonbranch;
wire [31:0] execute_redirect_target = execute_is_branch
                                    ? (execute_branch_taken
                                      ? execute_branch_target
                                      : id_ex_pc + 32'd4)
                                    : id_ex_pc + 32'd4;
wire pipeline_stall;
wire branch_resolve = ex_mem_valid && ex_mem_branch;
wire predicted_nonbranch = ex_mem_valid && ex_mem_predicted_nonbranch;
wire redirect = ex_mem_valid && ex_mem_redirect;
wire [31:0] redirect_target = ex_mem_redirect_target;

// StoreFIFO lookup uses only the low SRAM word address in EX.  The final
// region check is made from the registered effective address in MEM so the
// full 32-bit address carry chain does not feed the forwarding-data register.
wire ex_mem_sram_hit = (ex_mem_memory_addr[31:23] == 9'h038);
wire ex_mem_current_store_covers = ex_mem_current_store_match
    && (ex_mem_byte_access
      ? ex_mem_current_store_wstrb[ex_mem_memory_addr[1:0]]
      : &ex_mem_current_store_wstrb);
wire ex_mem_pending_store_forward_valid = ex_mem_byte_access
    ? ex_mem_pending_store_covered[ex_mem_memory_addr[1:0]]
    : &ex_mem_pending_store_covered;
wire ex_mem_store_forward_valid = ex_mem_current_store_covers
                                || (!ex_mem_current_store_match
                                 && ex_mem_pending_store_forward_valid);
wire ex_mem_store_forward_hit = ex_mem_sram_hit
                             && ex_mem_store_forward_valid;
wire [31:0] load_source_data = ex_mem_store_forward_hit
                             ? ex_mem_store_forward_data : data_rdata;
wire [31:0] load_byte_value = (ex_mem_memory_addr[1:0] == 2'd0) ? {{24{load_source_data[7]}}, load_source_data[7:0]} :
                              (ex_mem_memory_addr[1:0] == 2'd1) ? {{24{load_source_data[15]}}, load_source_data[15:8]} :
                              (ex_mem_memory_addr[1:0] == 2'd2) ? {{24{load_source_data[23]}}, load_source_data[23:16]} :
                                                            {{24{load_source_data[31]}}, load_source_data[31:24]};
wire [31:0] load_result = ex_mem_byte_access ? load_byte_value : load_source_data;

wire ordinary_sram_store = ex_mem_valid && ex_mem_store && ex_mem_sram_hit;
wire direct_store = ex_mem_valid && ex_mem_store && !ex_mem_sram_hit;
wire        store_fifo_enqueue_ready;
wire        store_fifo_head_valid;
wire [31:0] store_fifo_head_addr;
wire [31:0] store_fifo_head_wdata;
wire [ 3:0] store_fifo_head_wstrb;
wire [ 2:0] store_fifo_head_size;
wire        store_fifo_query_conflict;
wire        store_fifo_query_forward_valid;
wire [31:0] store_fifo_query_forward_data;
wire [ 3:0] store_fifo_query_covered;
wire        store_fifo_selected;
wire [ 3:0] ex_mem_wstrb = ex_mem_byte_access
                         ? (4'b0001 << ex_mem_memory_addr[1:0]) : 4'b1111;
wire [ 2:0] ex_mem_size = ex_mem_byte_access ? 3'd0 : 3'd2;
wire [31:0] ex_mem_wdata = ex_mem_byte_access
                         ? {4{ex_mem_store_data[7:0]}} : ex_mem_store_data;
wire store_fifo_enqueue = ordinary_sram_store && store_fifo_enqueue_ready;
wire store_fifo_dequeue = store_fifo_selected && store_accept;

reg        posted_store_valid;
reg [31:0] posted_store_addr;
reg [31:0] posted_store_wdata;
reg [ 3:0] posted_store_wstrb;
reg [ 2:0] posted_store_size;
reg        posted_store_tail_valid;
reg [31:0] posted_store_tail_addr;
reg [31:0] posted_store_tail_wdata;
reg [ 3:0] posted_store_tail_wstrb;
reg [ 2:0] posted_store_tail_size;
wire [1:0] posted_store_count = {1'b0, posted_store_valid}
                             + {1'b0, posted_store_tail_valid};
wire pending_store_valid = store_fifo_head_valid || posted_store_valid
                        || posted_store_tail_valid;

StoreFIFO store_fifo(
    .clk           (clk),
    .reset         (reset),
    .enqueue       (ordinary_sram_store),
    .enqueue_ready (store_fifo_enqueue_ready),
    .enqueue_addr  (ex_mem_memory_addr),
    .enqueue_wdata (ex_mem_wdata),
    .enqueue_wstrb (ex_mem_wstrb),
    .enqueue_size  (ex_mem_size),
    .head_valid    (store_fifo_head_valid),
    .dequeue       (store_fifo_dequeue),
    .head_addr     (store_fifo_head_addr),
    .head_wdata    (store_fifo_head_wdata),
    .head_wstrb    (store_fifo_head_wstrb),
    .head_size     (store_fifo_head_size),
    .query_addr    (execute_memory_addr),
    .query_byte_access(id_ex_byte_access),
    .query_enable  (id_ex_valid && id_ex_load),
    .query_conflict(store_fifo_query_conflict),
    .query_forward_valid(store_fifo_query_forward_valid),
    .query_forward_data(store_fifo_query_forward_data),
    .query_covered(store_fifo_query_covered)
);

wire posted_query_match = posted_store_valid
                       && (posted_store_addr[22:2]
                           == execute_memory_addr[22:2]);
wire posted_tail_query_match = posted_store_tail_valid
                            && (posted_store_tail_addr[22:2]
                                == execute_memory_addr[22:2]);
wire [3:0] posted_query_covered = posted_query_match
                                ? posted_store_wstrb : 4'b0000;
wire [3:0] posted_tail_query_covered = posted_tail_query_match
                                     ? posted_store_tail_wstrb : 4'b0000;
wire [3:0] combined_pending_covered = store_fifo_query_covered
                                    | posted_tail_query_covered
                                    | posted_query_covered;
wire [31:0] combined_pending_forward_data = {
    store_fifo_query_covered[3] ? store_fifo_query_forward_data[31:24]
    : posted_tail_query_covered[3] ? posted_store_tail_wdata[31:24]
                                     : posted_store_wdata[31:24],
    store_fifo_query_covered[2] ? store_fifo_query_forward_data[23:16]
    : posted_tail_query_covered[2] ? posted_store_tail_wdata[23:16]
                                     : posted_store_wdata[23:16],
    store_fifo_query_covered[1] ? store_fifo_query_forward_data[15:8]
    : posted_tail_query_covered[1] ? posted_store_tail_wdata[15:8]
                                     : posted_store_wdata[15:8],
    store_fifo_query_covered[0] ? store_fifo_query_forward_data[7:0]
    : posted_tail_query_covered[0] ? posted_store_tail_wdata[7:0]
                                     : posted_store_wdata[7:0]
};
wire execute_store_conflict = store_fifo_query_conflict
                           || posted_tail_query_match
                           || posted_query_match;
// Kept as the EX-stage semantic view for directed checking; the MEM stage
// reconstructs the same decision from registered coverage metadata.
wire execute_store_forward_valid = id_ex_byte_access
    ? combined_pending_covered[execute_memory_addr[1:0]]
    : &combined_pending_covered;
wire [31:0] execute_store_forward_data
    = combined_pending_forward_data;

wire dirty_mode_enabled;
StoreDirtyPolicy store_dirty_policy(
    .clk               (clk),
    .reset             (reset),
    .sample_fire       (store_fifo_enqueue),
    .sample_addr       (ex_mem_memory_addr),
    .sample_wstrb      (ex_mem_wstrb),
    .dirty_mode_enabled(dirty_mode_enabled)
);

assign store_dirty_allowed = (ENABLE_ORDERED_STORE != 0)
                          && store_req && dirty_mode_enabled
                          && (store_addr[31:21] == 11'b00011100010)
                          && (store_wstrb == 4'b1111);

wire execute_current_store_match = ordinary_sram_store
                                && (ex_mem_memory_addr[22:2]
                                 == execute_memory_addr[22:2]);
wire execute_current_store_covers = execute_current_store_match
                                 && (id_ex_byte_access
                                   ? ex_mem_wstrb[execute_memory_addr[1:0]]
                                   : (ex_mem_wstrb == 4'b1111));
wire execute_combined_store_conflict = execute_current_store_match
                                    || execute_store_conflict;
wire [31:0] execute_combined_store_forward_data = execute_current_store_covers
                                                ? ex_mem_wdata
                                                : execute_store_forward_data;

wire load_needs_memory = ex_mem_valid && ex_mem_load
                      && !ex_mem_store_forward_hit;
wire load_order_stall = load_needs_memory && ex_mem_sram_hit
                     && ex_mem_store_conflict && pending_store_valid;
wire load_memory_request = load_needs_memory && !load_order_stall;
wire load_memory_stall = load_order_stall
                      || (load_memory_request && !data_ready);
wire sram_store_stall = ordinary_sram_store
                     && !store_fifo_enqueue_ready;
wire direct_store_stall = direct_store
                       && (pending_store_valid || !store_acknowledged);
wire memory_stall = load_memory_stall || sram_store_stall || direct_store_stall;
assign pipeline_stall = memory_stall;
wire retire_event = !pipeline_error && ex_mem_valid && !pipeline_stall;
wire fetch_wait = (fetch_pending || inst_req) && !inst_ready;
wire fetch_fifo_enqueue_ready;
wire decode_accept = !pipeline_error && !pipeline_stall && !multiply_order_stall
                  && !load_use_stall && !redirect
                  && !(id_ex_valid && id_ex_illegal);
wire fetch_fifo_flush = redirect || (id_ex_valid && id_ex_illegal);
wire fetch_response_dequeue = fetch_response_valid
                            && fetch_fifo_enqueue_ready
                            && !fetch_fifo_flush;
wire fetch_response_ready = !fetch_response_valid || fetch_response_dequeue;
wire fetch_response_accept = inst_req && inst_ready
                           && !fetch_discard && !redirect;
wire fetch_fifo_enqueue = fetch_response_valid && !fetch_fifo_flush;
wire fetch_fifo_enqueue_write = fetch_response_dequeue;
wire predictor_taken;
wire [31:0] predictor_target;

FetchFIFO fetch_fifo(
    .clk                     (clk),
    .reset                   (reset),
    .flush                   (fetch_fifo_flush),
    .enqueue                 (fetch_fifo_enqueue),
    .enqueue_write           (fetch_fifo_enqueue_write),
    .enqueue_ready           (fetch_fifo_enqueue_ready),
    .enqueue_pc              (fetch_response_pc),
    .enqueue_instruction     (fetch_response_instruction),
    .enqueue_predicted_taken (fetch_response_predicted_taken),
    .enqueue_predicted_target(fetch_response_predicted_target),
    .head_valid              (if_id_valid),
    .dequeue                 (decode_accept),
    .head_pc                 (if_id_pc),
    .head_instruction        (if_id_instruction),
    .head_predicted_taken    (if_id_predicted_taken),
    .head_predicted_target   (if_id_predicted_target)
);

assign multiply_start = execute_multiply && !pipeline_stall
                     && !multiply_order_stall && !redirect;

assign inst_req = !reset && !pipeline_error && fetch_fifo_enqueue_ready
               && !fetch_discard && !redirect;
assign inst_addr = fetch_pc;

BranchPredictor branch_predictor(
    .clk             (clk),
    .reset           (reset),
    .lookup_pc       (inst_addr),
    .predicted_taken (predictor_taken),
    .predicted_target(predictor_target),
    .update          (branch_resolve),
    .update_pc       (ex_mem_branch_pc),
    .update_taken    (ex_mem_branch_taken),
    .update_target   (ex_mem_branch_target),
    .invalidate      (predicted_nonbranch),
    .invalidate_pc   (ex_mem_branch_pc)
);

wire direct_store_req = !pending_store_valid && direct_store
                     && !store_acknowledged;
wire store_fifo_opposite_load_bank = load_memory_request
                                  && (store_fifo_head_addr[22]
                                   != ex_mem_memory_addr[22]);
wire store_fifo_drain_due = !store_fifo_enqueue_ready
                          || direct_store
                          || store_drain_age_due;
assign store_fifo_selected = store_fifo_head_valid
                          && !posted_store_tail_valid
                          && (store_head_active
                           || store_fifo_drain_due
                           || store_fifo_opposite_load_bank);
wire direct_data_req = load_memory_request || direct_store_req;

assign data_req = direct_data_req;
assign data_we = direct_store_req;
assign data_wstrb = ex_mem_wstrb;
assign data_size = ex_mem_size;
assign data_addr = ex_mem_memory_addr;
assign data_wdata = ex_mem_wdata;
assign data_lookup_req = id_ex_valid && id_ex_load;
assign data_lookup_addr = execute_memory_addr;

assign store_req = store_fifo_selected;
assign store_wstrb = store_fifo_head_wstrb;
assign store_size = store_fifo_head_size;
assign store_addr = store_fifo_head_addr;
assign store_wdata = store_fifo_head_wdata;

assign store_buffer_invalidate = store_fifo_enqueue;
assign store_buffer_invalidate_addr = ex_mem_memory_addr;
assign store_buffer_invalidate_wstrb = ex_mem_wstrb;
assign store_buffer_invalidate_wdata = ex_mem_wdata;

wire [31:0] memory_addr = data_addr;
wire [31:0] memory_wdata = data_wdata;

`ifdef VERILATOR
wire sram_load_commit = retire_event && ex_mem_load && ex_mem_sram_hit;
wire sram_store_commit = retire_event && ordinary_sram_store;
reg [31:0] perf_branch_count;
reg [31:0] perf_branch_mispredict_count;
reg [31:0] perf_branch_direction_mispredict_count;
reg [31:0] perf_branch_target_mispredict_count;
reg [31:0] perf_predicted_nonbranch_count;
reg [31:0] perf_predicted_taken_count;
reg [31:0] perf_store_enqueue_count;
reg [31:0] perf_store_dequeue_count;
reg [31:0] perf_store_fifo_full_cycles;
reg [31:0] perf_store_cross_bank_drain_count;
reg [31:0] perf_base_load_ext_store_overlap_count;
reg [ 2:0] perf_store_occupancy;
reg [31:0] perf_store_occupancy_0_cycles;
reg [31:0] perf_store_occupancy_1_cycles;
reg [31:0] perf_store_occupancy_2_cycles;
reg [31:0] perf_store_occupancy_3_cycles;
reg [31:0] perf_store_occupancy_4_cycles;
reg [31:0] perf_store_drain_start_count;
reg [31:0] perf_store_drain_full_count;
reg [31:0] perf_store_drain_direct_count;
reg [31:0] perf_store_drain_age_count;
reg [31:0] perf_store_drain_cross_bank_count;
reg [31:0] perf_store_head_deferred_cycles;
reg [31:0] perf_store_base_active_cycles;
reg [31:0] perf_store_ext_active_cycles;
reg [31:0] perf_store_base_start_count;
reg [31:0] perf_store_ext_start_count;
reg [31:0] perf_store_base_interval_sum;
reg [31:0] perf_store_ext_interval_sum;
reg [31:0] perf_store_base_interval_min;
reg [31:0] perf_store_ext_interval_min;
reg [31:0] perf_store_base_interval_max;
reg [31:0] perf_store_ext_interval_max;
reg [31:0] perf_store_base_last_start_cycle;
reg [31:0] perf_store_ext_last_start_cycle;
reg        perf_store_base_start_seen;
reg        perf_store_ext_start_seen;
reg [31:0] perf_direct_store_count;
reg [31:0] perf_direct_store_cycles;
reg [31:0] perf_memory_load_count;
reg [31:0] perf_sram_load_count;
reg [31:0] perf_sram_store_count;
reg [31:0] perf_load_cache_16_hit_count;
reg [31:0] perf_load_cache_64_hit_count;
reg [31:0] perf_store_accept_count;
reg [31:0] perf_store_complete_count;
reg [31:0] perf_posted_store_cycles;
reg [31:0] perf_forwarded_load_count;
reg [31:0] perf_memory_response_load_count;
reg [31:0] perf_multiply_order_stall_cycles;
reg [31:0] perf_multiply_overlap_count;
reg [31:0] perf_multiply_dependency_cycles;
reg [31:0] perf_multiply_independent_alu_cycles;
reg [31:0] perf_multiply_independent_load_cycles;
reg [31:0] perf_multiply_independent_store_cycles;
reg [31:0] perf_load_order_stall_cycles;
reg [31:0] perf_load_response_wait_cycles;
reg [15:0] perf_load_cache_16_valid;
reg [63:0] perf_load_cache_64_valid;
reg [25:0] perf_load_cache_16_tag [0:15];
reg [23:0] perf_load_cache_64_tag [0:63];
integer perf_cache_index;
integer memory_trace_fd;
reg [1023:0] memory_trace_file;

initial begin
    memory_trace_fd = 0;
    if ($value$plusargs("memory_trace_file=%s", memory_trace_file)) begin
        memory_trace_fd = $fopen(memory_trace_file, "w");
        if (memory_trace_fd == 0)
            $fatal(1, "Cannot open memory trace file: %0s", memory_trace_file);
        $fdisplay(memory_trace_fd, "# loongarch-cup memory trace v1");
        $fdisplay(memory_trace_fd, "# cycle operation address byte_enable");
    end
end
`endif

assign debug_pc = pipeline_error ? error_pc : fetch_pc;
assign debug_state = pipeline_error ? DEBUG_ERROR :
                     (ex_mem_valid && ex_mem_load) ? DEBUG_LOAD :
                     (ex_mem_valid && ex_mem_store) ? DEBUG_STORE : DEBUG_RUN;

always @(posedge clk) begin
    if (reset) begin
        fetch_pc                    <= 32'h1c000000;
        fetch_pending               <= 1'b0;
        fetch_discard               <= 1'b0;
        fetch_response_valid        <= 1'b0;
        fetch_response_pc           <= 32'd0;
        fetch_response_instruction  <= 32'd0;
        fetch_response_predicted_taken  <= 1'b0;
        fetch_response_predicted_target <= 32'd0;
        pipeline_error              <= 1'b0;
        error_pc                    <= 32'd0;
        multiply_active             <= 1'b0;
        multiply_destination_index  <= 5'd0;
        multiply_register_write     <= 1'b0;
        multiply_wb_pending_valid   <= 1'b0;
        multiply_wb_pending_result  <= 32'd0;
        multiply_wb_pending_index   <= 5'd0;
        decode_stage_valid          <= 1'b0;
        decode_stage_pc             <= 32'd0;
        decode_stage_source_1_index <= 5'd0;
        decode_stage_source_2_index <= 5'd0;
        decode_stage_uses_source_1  <= 1'b0;
        decode_stage_uses_source_2  <= 1'b0;
        decode_stage_immediate      <= 32'd0;
        decode_stage_destination_index <= 5'd0;
        decode_stage_alu_operation  <= 4'd0;
        decode_stage_branch_operation <= BRANCH_NONE;
        decode_stage_register_write <= 1'b0;
        decode_stage_write_pc_plus_4 <= 1'b0;
        decode_stage_load           <= 1'b0;
        decode_stage_store          <= 1'b0;
        decode_stage_byte_access    <= 1'b0;
        decode_stage_use_immediate  <= 1'b0;
        decode_stage_illegal        <= 1'b0;
        decode_stage_predicted_taken <= 1'b0;
        decode_stage_predicted_target <= 32'd0;
        id_ex_valid                 <= 1'b0;
        id_ex_pc                    <= 32'd0;
        id_ex_source_1              <= 32'd0;
        id_ex_source_2              <= 32'd0;
        id_ex_immediate             <= 32'd0;
        id_ex_source_1_index        <= 5'd0;
        id_ex_source_2_index        <= 5'd0;
        id_ex_uses_source_1         <= 1'b0;
        id_ex_uses_source_2         <= 1'b0;
        id_ex_memory_source_1_match <= 1'b0;
        id_ex_memory_source_2_match <= 1'b0;
        id_ex_writeback_source_1_match <= 1'b0;
        id_ex_writeback_source_2_match <= 1'b0;
        id_ex_destination_index     <= 5'd0;
        id_ex_alu_operation         <= 4'd0;
        id_ex_branch_operation      <= BRANCH_NONE;
        id_ex_register_write        <= 1'b0;
        id_ex_write_pc_plus_4       <= 1'b0;
        id_ex_load                  <= 1'b0;
        id_ex_store                 <= 1'b0;
        id_ex_byte_access           <= 1'b0;
        id_ex_use_immediate         <= 1'b0;
        id_ex_illegal               <= 1'b0;
        id_ex_predicted_taken       <= 1'b0;
        id_ex_predicted_target      <= 32'd0;
        ex_mem_valid                <= 1'b0;
        ex_mem_result               <= 32'd0;
        ex_mem_memory_addr          <= 32'd0;
        ex_mem_store_data           <= 32'd0;
        ex_mem_destination_index    <= 5'd0;
        ex_mem_register_write       <= 1'b0;
        ex_mem_load                 <= 1'b0;
        ex_mem_store                <= 1'b0;
        ex_mem_byte_access          <= 1'b0;
        ex_mem_store_conflict       <= 1'b0;
        ex_mem_pending_store_covered <= 4'b0000;
        ex_mem_current_store_match   <= 1'b0;
        ex_mem_current_store_wstrb   <= 4'b0000;
        ex_mem_store_forward_data    <= 32'd0;
        ex_mem_branch               <= 1'b0;
        ex_mem_branch_taken         <= 1'b0;
        ex_mem_branch_pc            <= 32'd0;
        ex_mem_branch_target        <= 32'd0;
        ex_mem_predicted_taken      <= 1'b0;
        ex_mem_redirect             <= 1'b0;
        ex_mem_redirect_target      <= 32'd0;
        ex_mem_predicted_nonbranch  <= 1'b0;
        store_acknowledged          <= 1'b0;
        store_head_active           <= 1'b0;
        store_drain_age             <= 8'd0;
        store_drain_age_due         <= 1'b0;
        posted_store_valid          <= 1'b0;
        posted_store_addr           <= 32'd0;
        posted_store_wdata          <= 32'd0;
        posted_store_wstrb          <= 4'b0000;
        posted_store_size           <= 3'd0;
        posted_store_tail_valid     <= 1'b0;
        posted_store_tail_addr      <= 32'd0;
        posted_store_tail_wdata     <= 32'd0;
        posted_store_tail_wstrb     <= 4'b0000;
        posted_store_tail_size      <= 3'd0;
        mem_wb_valid                <= 1'b0;
        mem_wb_result               <= 32'd0;
        mem_wb_destination_index    <= 5'd0;
        perf_cycle_count             <= 32'd0;
        perf_retired_count           <= 32'd0;
        perf_fetch_wait_count        <= 32'd0;
        perf_load_wait_count         <= 32'd0;
        perf_store_wait_count        <= 32'd0;
        perf_load_use_count          <= 32'd0;
        perf_control_flush_count     <= 32'd0;
        perf_multiply_count          <= 32'd0;
        perf_store_buffer_busy_count <= 32'd0;
`ifdef VERILATOR
        perf_branch_count            <= 32'd0;
        perf_branch_mispredict_count <= 32'd0;
        perf_branch_direction_mispredict_count <= 32'd0;
        perf_branch_target_mispredict_count <= 32'd0;
        perf_predicted_nonbranch_count <= 32'd0;
        perf_predicted_taken_count   <= 32'd0;
        perf_store_enqueue_count     <= 32'd0;
        perf_store_dequeue_count     <= 32'd0;
        perf_store_fifo_full_cycles  <= 32'd0;
        perf_store_cross_bank_drain_count <= 32'd0;
        perf_base_load_ext_store_overlap_count <= 32'd0;
        perf_store_occupancy         <= 3'd0;
        perf_store_occupancy_0_cycles <= 32'd0;
        perf_store_occupancy_1_cycles <= 32'd0;
        perf_store_occupancy_2_cycles <= 32'd0;
        perf_store_occupancy_3_cycles <= 32'd0;
        perf_store_occupancy_4_cycles <= 32'd0;
        perf_store_drain_start_count <= 32'd0;
        perf_store_drain_full_count  <= 32'd0;
        perf_store_drain_direct_count <= 32'd0;
        perf_store_drain_age_count   <= 32'd0;
        perf_store_drain_cross_bank_count <= 32'd0;
        perf_store_head_deferred_cycles <= 32'd0;
        perf_store_base_active_cycles <= 32'd0;
        perf_store_ext_active_cycles <= 32'd0;
        perf_store_base_start_count  <= 32'd0;
        perf_store_ext_start_count   <= 32'd0;
        perf_store_base_interval_sum <= 32'd0;
        perf_store_ext_interval_sum  <= 32'd0;
        perf_store_base_interval_min <= 32'hffffffff;
        perf_store_ext_interval_min  <= 32'hffffffff;
        perf_store_base_interval_max <= 32'd0;
        perf_store_ext_interval_max  <= 32'd0;
        perf_store_base_last_start_cycle <= 32'd0;
        perf_store_ext_last_start_cycle <= 32'd0;
        perf_store_base_start_seen   <= 1'b0;
        perf_store_ext_start_seen    <= 1'b0;
        perf_direct_store_count      <= 32'd0;
        perf_direct_store_cycles     <= 32'd0;
        perf_memory_load_count       <= 32'd0;
        perf_sram_load_count         <= 32'd0;
        perf_sram_store_count        <= 32'd0;
        perf_load_cache_16_hit_count <= 32'd0;
        perf_load_cache_64_hit_count <= 32'd0;
        perf_store_accept_count  <= 32'd0;
        perf_store_complete_count <= 32'd0;
        perf_posted_store_cycles <= 32'd0;
        perf_forwarded_load_count  <= 32'd0;
        perf_memory_response_load_count   <= 32'd0;
        perf_multiply_order_stall_cycles <= 32'd0;
        perf_multiply_overlap_count <= 32'd0;
        perf_multiply_dependency_cycles <= 32'd0;
        perf_multiply_independent_alu_cycles <= 32'd0;
        perf_multiply_independent_load_cycles <= 32'd0;
        perf_multiply_independent_store_cycles <= 32'd0;
        perf_load_order_stall_cycles <= 32'd0;
        perf_load_response_wait_cycles <= 32'd0;
        perf_load_cache_16_valid     <= 16'd0;
        perf_load_cache_64_valid     <= 64'd0;
        for (perf_cache_index = 0; perf_cache_index < 16;
                perf_cache_index = perf_cache_index + 1)
            perf_load_cache_16_tag[perf_cache_index] <= 26'd0;
        for (perf_cache_index = 0; perf_cache_index < 64;
                perf_cache_index = perf_cache_index + 1)
            perf_load_cache_64_tag[perf_cache_index] <= 24'd0;
`endif
    end else begin
        perf_cycle_count <= perf_cycle_count + 32'd1;
        if (retire_event || multiply_alu_overlap_safe)
            perf_retired_count <= perf_retired_count + 32'd1;
        if (fetch_wait)
            perf_fetch_wait_count <= perf_fetch_wait_count + 32'd1;
        if (load_memory_stall)
            perf_load_wait_count <= perf_load_wait_count + 32'd1;
        if (sram_store_stall || direct_store_stall)
            perf_store_wait_count <= perf_store_wait_count + 32'd1;
        if (load_use_stall && !pipeline_stall && !multiply_order_stall)
            perf_load_use_count <= perf_load_use_count + 32'd1;
        if (redirect)
            perf_control_flush_count <= perf_control_flush_count + 32'd1;
        if (multiply_start)
            perf_multiply_count <= perf_multiply_count + 32'd1;
        if (pending_store_valid)
            perf_store_buffer_busy_count <= perf_store_buffer_busy_count + 32'd1;
`ifdef VERILATOR
        if (store_fifo_dequeue)
            perf_store_accept_count
                <= perf_store_accept_count + 32'd1;
        if (store_complete)
            perf_store_complete_count
                <= perf_store_complete_count + 32'd1;
        if (posted_store_valid)
            perf_posted_store_cycles
                <= perf_posted_store_cycles + 32'd1;
        if (sram_load_commit) begin
            if (ex_mem_store_forward_hit)
                perf_forwarded_load_count
                    <= perf_forwarded_load_count + 32'd1;
            else
                perf_memory_response_load_count
                    <= perf_memory_response_load_count + 32'd1;
        end
        if (multiply_alu_overlap_safe)
            perf_multiply_overlap_count
                <= perf_multiply_overlap_count + 32'd1;
        if (multiply_order_stall) begin
            perf_multiply_order_stall_cycles
                <= perf_multiply_order_stall_cycles + 32'd1;
            if (multiply_dependency)
                perf_multiply_dependency_cycles
                    <= perf_multiply_dependency_cycles + 32'd1;
            else if (id_ex_load)
                perf_multiply_independent_load_cycles
                    <= perf_multiply_independent_load_cycles + 32'd1;
            else if (id_ex_store)
                perf_multiply_independent_store_cycles
                    <= perf_multiply_independent_store_cycles + 32'd1;
            else
                perf_multiply_independent_alu_cycles
                    <= perf_multiply_independent_alu_cycles + 32'd1;
        end
        if (load_order_stall)
            perf_load_order_stall_cycles
                <= perf_load_order_stall_cycles + 32'd1;
        if (load_memory_request && !data_ready)
            perf_load_response_wait_cycles
                <= perf_load_response_wait_cycles + 32'd1;
        if (branch_resolve) begin
            perf_branch_count <= perf_branch_count + 32'd1;
            if (ex_mem_redirect)
                perf_branch_mispredict_count
                    <= perf_branch_mispredict_count + 32'd1;
            if (ex_mem_predicted_taken != ex_mem_branch_taken)
                perf_branch_direction_mispredict_count
                    <= perf_branch_direction_mispredict_count + 32'd1;
            else if (ex_mem_redirect)
                perf_branch_target_mispredict_count
                    <= perf_branch_target_mispredict_count + 32'd1;
            if (ex_mem_predicted_taken)
                perf_predicted_taken_count
                    <= perf_predicted_taken_count + 32'd1;
        end
        if (predicted_nonbranch)
            perf_predicted_nonbranch_count
                <= perf_predicted_nonbranch_count + 32'd1;
        if (store_fifo_enqueue)
            perf_store_enqueue_count <= perf_store_enqueue_count + 32'd1;
        if (store_fifo_dequeue)
            perf_store_dequeue_count <= perf_store_dequeue_count + 32'd1;
        if (!store_fifo_enqueue_ready)
            perf_store_fifo_full_cycles
                <= perf_store_fifo_full_cycles + 32'd1;
        case (perf_store_occupancy)
            3'd0: perf_store_occupancy_0_cycles
                    <= perf_store_occupancy_0_cycles + 32'd1;
            3'd1: perf_store_occupancy_1_cycles
                    <= perf_store_occupancy_1_cycles + 32'd1;
            3'd2: perf_store_occupancy_2_cycles
                    <= perf_store_occupancy_2_cycles + 32'd1;
            3'd3: perf_store_occupancy_3_cycles
                    <= perf_store_occupancy_3_cycles + 32'd1;
            3'd4: perf_store_occupancy_4_cycles
                    <= perf_store_occupancy_4_cycles + 32'd1;
            default: $fatal(1, "StoreFIFO occupancy shadow overflow");
        endcase
        case ({store_fifo_enqueue, store_fifo_dequeue})
            2'b10: perf_store_occupancy <= perf_store_occupancy + 3'd1;
            2'b01: perf_store_occupancy <= perf_store_occupancy - 3'd1;
            default: perf_store_occupancy <= perf_store_occupancy;
        endcase
        if (store_fifo_head_valid && !store_fifo_selected)
            perf_store_head_deferred_cycles
                <= perf_store_head_deferred_cycles + 32'd1;
        if (store_fifo_selected && !store_accept) begin
            if (store_fifo_head_addr[22])
                perf_store_ext_active_cycles
                    <= perf_store_ext_active_cycles + 32'd1;
            else
                perf_store_base_active_cycles
                    <= perf_store_base_active_cycles + 32'd1;
        end
        if (store_fifo_selected && !store_head_active) begin
            perf_store_drain_start_count
                <= perf_store_drain_start_count + 32'd1;
            if (!store_fifo_enqueue_ready)
                perf_store_drain_full_count
                    <= perf_store_drain_full_count + 32'd1;
            else if (direct_store)
                perf_store_drain_direct_count
                    <= perf_store_drain_direct_count + 32'd1;
            else if (store_drain_age_due)
                perf_store_drain_age_count
                    <= perf_store_drain_age_count + 32'd1;
            else if (store_fifo_opposite_load_bank)
                perf_store_drain_cross_bank_count
                    <= perf_store_drain_cross_bank_count + 32'd1;
            else
                $fatal(1, "StoreFIFO drain start without a trigger");

            if (store_fifo_head_addr[22]) begin
                perf_store_ext_start_count
                    <= perf_store_ext_start_count + 32'd1;
                if (perf_store_ext_start_seen) begin
                    perf_store_ext_interval_sum
                        <= perf_store_ext_interval_sum
                         + (perf_cycle_count
                          - perf_store_ext_last_start_cycle);
                    if ((perf_cycle_count
                            - perf_store_ext_last_start_cycle)
                            < perf_store_ext_interval_min)
                        perf_store_ext_interval_min
                            <= perf_cycle_count
                             - perf_store_ext_last_start_cycle;
                    if ((perf_cycle_count
                            - perf_store_ext_last_start_cycle)
                            > perf_store_ext_interval_max)
                        perf_store_ext_interval_max
                            <= perf_cycle_count
                             - perf_store_ext_last_start_cycle;
                end
                perf_store_ext_last_start_cycle <= perf_cycle_count;
                perf_store_ext_start_seen <= 1'b1;
            end else begin
                perf_store_base_start_count
                    <= perf_store_base_start_count + 32'd1;
                if (perf_store_base_start_seen) begin
                    perf_store_base_interval_sum
                        <= perf_store_base_interval_sum
                         + (perf_cycle_count
                          - perf_store_base_last_start_cycle);
                    if ((perf_cycle_count
                            - perf_store_base_last_start_cycle)
                            < perf_store_base_interval_min)
                        perf_store_base_interval_min
                            <= perf_cycle_count
                             - perf_store_base_last_start_cycle;
                    if ((perf_cycle_count
                            - perf_store_base_last_start_cycle)
                            > perf_store_base_interval_max)
                        perf_store_base_interval_max
                            <= perf_cycle_count
                             - perf_store_base_last_start_cycle;
                end
                perf_store_base_last_start_cycle <= perf_cycle_count;
                perf_store_base_start_seen <= 1'b1;
            end
        end
        if (direct_store)
            perf_direct_store_cycles <= perf_direct_store_cycles + 32'd1;
        if (retire_event && direct_store)
            perf_direct_store_count <= perf_direct_store_count + 32'd1;
        if (store_fifo_selected && !store_head_active
                && store_fifo_opposite_load_bank) begin
            perf_store_cross_bank_drain_count
                <= perf_store_cross_bank_drain_count + 32'd1;
            if (!ex_mem_result[22] && store_fifo_head_addr[22])
                perf_base_load_ext_store_overlap_count
                    <= perf_base_load_ext_store_overlap_count + 32'd1;
        end
        if (sram_load_commit) begin
            perf_sram_load_count <= perf_sram_load_count + 32'd1;
            if (memory_trace_fd != 0)
                $fdisplay(memory_trace_fd, "%0d L %08x %x",
                          perf_cycle_count, ex_mem_result,
                          ex_mem_byte_access
                              ? (4'b0001 << ex_mem_result[1:0]) : 4'b1111);
        end
        if (sram_store_commit) begin
            perf_sram_store_count <= perf_sram_store_count + 32'd1;
            if (memory_trace_fd != 0)
                $fdisplay(memory_trace_fd, "%0d S %08x %x",
                          perf_cycle_count, ex_mem_result, ex_mem_wstrb);
        end
        if (load_memory_request && data_ready) begin
            perf_memory_load_count <= perf_memory_load_count + 32'd1;
            if (perf_load_cache_16_valid[ex_mem_result[5:2]]
                    && (perf_load_cache_16_tag[ex_mem_result[5:2]]
                        == ex_mem_result[31:6]))
                perf_load_cache_16_hit_count
                    <= perf_load_cache_16_hit_count + 32'd1;
            if (perf_load_cache_64_valid[ex_mem_result[7:2]]
                    && (perf_load_cache_64_tag[ex_mem_result[7:2]]
                        == ex_mem_result[31:8]))
                perf_load_cache_64_hit_count
                    <= perf_load_cache_64_hit_count + 32'd1;
            perf_load_cache_16_valid[ex_mem_result[5:2]] <= 1'b1;
            perf_load_cache_16_tag[ex_mem_result[5:2]]
                <= ex_mem_result[31:6];
            perf_load_cache_64_valid[ex_mem_result[7:2]] <= 1'b1;
            perf_load_cache_64_tag[ex_mem_result[7:2]]
                <= ex_mem_result[31:8];
        end
        if (store_fifo_enqueue) begin
            if (perf_load_cache_16_tag[ex_mem_result[5:2]]
                    == ex_mem_result[31:6])
                perf_load_cache_16_valid[ex_mem_result[5:2]] <= 1'b0;
            if (perf_load_cache_64_tag[ex_mem_result[7:2]]
                    == ex_mem_result[31:8])
                perf_load_cache_64_valid[ex_mem_result[7:2]] <= 1'b0;
        end
`endif

        if (direct_data_req && direct_store && data_ready)
            store_acknowledged <= 1'b1;
        else if (!direct_store || !direct_store_stall)
            store_acknowledged <= 1'b0;

        if (!store_fifo_head_valid)
            store_head_active <= 1'b0;
        else if (store_fifo_selected)
            store_head_active <= 1'b1;

        if (!store_fifo_head_valid || store_fifo_selected) begin
            store_drain_age <= 8'd0;
            store_drain_age_due <= 1'b0;
        end else if (store_drain_age != 8'hff) begin
            store_drain_age <= store_drain_age + 8'd1;
            if (store_drain_age == 8'hfe)
                store_drain_age_due <= 1'b1;
        end

        case ({store_fifo_dequeue, store_complete})
            2'b10: begin
                if (posted_store_valid) begin
                    posted_store_tail_valid <= 1'b1;
                    posted_store_tail_addr <= store_fifo_head_addr;
                    posted_store_tail_wdata <= store_fifo_head_wdata;
                    posted_store_tail_wstrb <= store_fifo_head_wstrb;
                    posted_store_tail_size <= store_fifo_head_size;
                end else begin
                    posted_store_valid <= 1'b1;
                    posted_store_addr <= store_fifo_head_addr;
                    posted_store_wdata <= store_fifo_head_wdata;
                    posted_store_wstrb <= store_fifo_head_wstrb;
                    posted_store_size <= store_fifo_head_size;
                    posted_store_tail_valid <= 1'b0;
                end
            end
            2'b01: begin
                if (posted_store_tail_valid) begin
                    posted_store_valid <= 1'b1;
                    posted_store_addr <= posted_store_tail_addr;
                    posted_store_wdata <= posted_store_tail_wdata;
                    posted_store_wstrb <= posted_store_tail_wstrb;
                    posted_store_size <= posted_store_tail_size;
                    posted_store_tail_valid <= 1'b0;
                end else begin
                    posted_store_valid <= 1'b0;
                end
            end
            2'b11: begin
                if (posted_store_valid) begin
                    if (posted_store_tail_valid) begin
                        posted_store_addr <= posted_store_tail_addr;
                        posted_store_wdata <= posted_store_tail_wdata;
                        posted_store_wstrb <= posted_store_tail_wstrb;
                        posted_store_size <= posted_store_tail_size;
                        posted_store_tail_valid <= 1'b1;
                        posted_store_tail_addr <= store_fifo_head_addr;
                        posted_store_tail_wdata <= store_fifo_head_wdata;
                        posted_store_tail_wstrb <= store_fifo_head_wstrb;
                        posted_store_tail_size <= store_fifo_head_size;
                    end else begin
                        posted_store_valid <= 1'b1;
                        posted_store_addr <= store_fifo_head_addr;
                        posted_store_wdata <= store_fifo_head_wdata;
                        posted_store_wstrb <= store_fifo_head_wstrb;
                        posted_store_size <= store_fifo_head_size;
                        posted_store_tail_valid <= 1'b0;
                    end
                end else begin
                    posted_store_valid <= 1'b0;
                    posted_store_tail_valid <= 1'b0;
                end
            end
            default: begin
                posted_store_valid <= posted_store_valid;
                posted_store_tail_valid <= posted_store_tail_valid;
            end
        endcase

        if (multiply_wb_pending_valid)
            multiply_wb_pending_valid <= 1'b0;
        if (!pipeline_error && !pipeline_stall
                && multiply_alu_overlap_safe) begin
            multiply_wb_pending_valid <= multiply_register_write;
            multiply_wb_pending_result <= multiply_result;
            multiply_wb_pending_index <= multiply_destination_index;
        end

        if (!pipeline_stall) begin
            multiply_active <= !redirect
                            && execute_multiply && !multiply_order_stall;
            if (!redirect && execute_multiply && !multiply_order_stall) begin
                multiply_destination_index <= id_ex_destination_index;
                multiply_register_write <= id_ex_register_write;
            end
        end

        if (fetch_fifo_flush) begin
            fetch_response_valid <= 1'b0;
        end else begin
            case ({fetch_response_accept, fetch_response_dequeue})
                2'b10, 2'b11: fetch_response_valid <= 1'b1;
                2'b01:        fetch_response_valid <= 1'b0;
                default:      fetch_response_valid <= fetch_response_valid;
            endcase

            if (fetch_response_accept) begin
                fetch_response_pc               <= inst_addr;
                fetch_response_instruction      <= inst_rdata;
                fetch_response_predicted_taken  <= predictor_taken;
                fetch_response_predicted_target <= predictor_target;
            end
        end

        if (redirect) begin
            fetch_pc <= redirect_target;
            if (fetch_pending && !inst_ready)
                fetch_discard <= 1'b1;
            else begin
                fetch_discard <= 1'b0;
                fetch_pending <= 1'b0;
            end
        end else if (fetch_discard && inst_ready) begin
            fetch_discard <= 1'b0;
            fetch_pending <= 1'b0;
        end else begin
            if (inst_req && !inst_ready && !fetch_pending) begin
                fetch_pending <= 1'b1;
            end
            if (fetch_response_accept) begin
                fetch_pc <= predictor_taken ? predictor_target
                          : inst_addr + 32'd4;
                fetch_pending <= 1'b0;
            end
        end

        if (!pipeline_error && !pipeline_stall) begin
            mem_wb_valid             <= ex_mem_valid
                                     && ex_mem_register_write;
            mem_wb_result            <= ex_mem_load
                                     ? load_result : ex_mem_result;
            mem_wb_destination_index <= ex_mem_destination_index;

            if (redirect) begin
                ex_mem_valid <= 1'b0;
            end else if (multiply_active && !multiply_alu_overlap_safe) begin
                ex_mem_valid                <= 1'b1;
                ex_mem_result               <= multiply_result;
                ex_mem_memory_addr          <= 32'd0;
                ex_mem_store_data           <= 32'd0;
                ex_mem_destination_index    <= multiply_destination_index;
                ex_mem_register_write       <= multiply_register_write;
                ex_mem_load                 <= 1'b0;
                ex_mem_store                <= 1'b0;
                ex_mem_byte_access          <= 1'b0;
                ex_mem_store_conflict        <= 1'b0;
                ex_mem_pending_store_covered <= 4'b0000;
                ex_mem_current_store_match   <= 1'b0;
                ex_mem_current_store_wstrb   <= 4'b0000;
                ex_mem_store_forward_data    <= 32'd0;
                ex_mem_branch               <= 1'b0;
                ex_mem_branch_taken         <= 1'b0;
                ex_mem_branch_pc            <= 32'd0;
                ex_mem_branch_target        <= 32'd0;
                ex_mem_predicted_taken      <= 1'b0;
                ex_mem_redirect             <= 1'b0;
                ex_mem_redirect_target      <= 32'd0;
                ex_mem_predicted_nonbranch  <= 1'b0;
            end else if (execute_multiply) begin
                ex_mem_valid <= 1'b0;
            end else begin
                ex_mem_valid             <= id_ex_valid && !id_ex_illegal;
                ex_mem_result            <= execute_result;
                ex_mem_memory_addr       <= execute_result;
                ex_mem_store_data        <= execute_source_2;
                ex_mem_destination_index <= id_ex_destination_index;
                ex_mem_register_write    <= id_ex_register_write;
                ex_mem_load              <= id_ex_load;
                ex_mem_store             <= id_ex_store;
                ex_mem_byte_access       <= id_ex_byte_access;
                ex_mem_store_conflict        <= execute_combined_store_conflict;
                ex_mem_pending_store_covered <= combined_pending_covered;
                ex_mem_current_store_match   <= execute_current_store_match;
                ex_mem_current_store_wstrb   <= ex_mem_wstrb;
                ex_mem_store_forward_data    <= execute_combined_store_forward_data;
                ex_mem_branch              <= execute_is_branch;
                ex_mem_branch_taken        <= execute_branch_taken;
                ex_mem_branch_pc           <= id_ex_pc;
                ex_mem_branch_target       <= execute_branch_target;
                ex_mem_predicted_taken     <= id_ex_predicted_taken;
                ex_mem_redirect            <= execute_redirect;
                ex_mem_redirect_target     <= execute_redirect_target;
                ex_mem_predicted_nonbranch <= execute_predicted_nonbranch;
            end

            if (redirect) begin
                decode_stage_valid <= 1'b0;
            end else if (decode_accept) begin
                decode_stage_valid          <= if_id_valid;
                decode_stage_pc             <= if_id_pc;
                decode_stage_source_1_index <= decode_source_1_index;
                decode_stage_source_2_index <= decode_source_2_index;
                decode_stage_uses_source_1  <= decode_uses_source_1;
                decode_stage_uses_source_2  <= decode_uses_source_2;
                decode_stage_immediate      <= decode_immediate;
                decode_stage_destination_index <= decode_destination_index;
                decode_stage_alu_operation  <= decode_alu_operation;
                decode_stage_branch_operation <= decode_branch_operation;
                decode_stage_register_write <= decode_register_write;
                decode_stage_write_pc_plus_4 <= decode_write_pc_plus_4;
                decode_stage_load           <= decode_load;
                decode_stage_store          <= decode_store;
                decode_stage_byte_access    <= decode_byte_access;
                decode_stage_use_immediate  <= decode_use_immediate;
                decode_stage_illegal        <= if_id_valid
                                            && !decode_instruction_known;
                decode_stage_predicted_taken <= if_id_predicted_taken;
                decode_stage_predicted_target <= if_id_predicted_target;
            end

            if (!multiply_order_stall) begin
                id_ex_pc                <= decode_stage_pc;
                id_ex_source_1          <= decode_source_1_from_execute
                                         ? execute_result
                                         : decode_source_1_from_multiply
                                         ? multiply_decode_forward_data
                                         : decode_source_1_data;
                id_ex_source_2          <= decode_source_2_from_multiply
                                         ? multiply_decode_forward_data
                                         : decode_source_2_data;
                id_ex_immediate         <= decode_stage_immediate;
                id_ex_source_1_index    <= decode_stage_source_1_index;
                id_ex_source_2_index    <= decode_stage_source_2_index;
                id_ex_uses_source_1     <= decode_stage_uses_source_1;
                id_ex_uses_source_2     <= decode_stage_uses_source_2;
                id_ex_memory_source_1_match <= next_memory_forward_valid
                    && (next_memory_forward_index != 5'd0)
                    && decode_stage_uses_source_1
                    && (next_memory_forward_index
                        == decode_stage_source_1_index)
                    && !decode_source_1_from_execute;
                id_ex_memory_source_2_match <= next_memory_forward_valid
                    && (next_memory_forward_index != 5'd0)
                    && decode_stage_uses_source_2
                    && (next_memory_forward_index
                        == decode_stage_source_2_index);
                id_ex_writeback_source_1_match <= next_writeback_forward_valid
                    && (next_writeback_forward_index != 5'd0)
                    && decode_stage_uses_source_1
                    && (next_writeback_forward_index
                        == decode_stage_source_1_index)
                    && !decode_source_1_from_execute;
                id_ex_writeback_source_2_match <= next_writeback_forward_valid
                    && (next_writeback_forward_index != 5'd0)
                    && decode_stage_uses_source_2
                    && (next_writeback_forward_index
                        == decode_stage_source_2_index);
                id_ex_destination_index <= decode_stage_destination_index;
                id_ex_alu_operation     <= decode_stage_alu_operation;
                id_ex_branch_operation  <= decode_stage_branch_operation;
                id_ex_register_write    <= decode_stage_register_write;
                id_ex_write_pc_plus_4   <= decode_stage_write_pc_plus_4;
                id_ex_load              <= decode_stage_load;
                id_ex_store             <= decode_stage_store;
                id_ex_byte_access       <= decode_stage_byte_access;
                id_ex_use_immediate     <= decode_stage_use_immediate;
                id_ex_illegal           <= decode_stage_illegal;
                id_ex_predicted_taken   <= decode_stage_predicted_taken;
                id_ex_predicted_target  <= decode_stage_predicted_target;
            end

            if (redirect) begin
                id_ex_valid <= 1'b0;
            end else if (multiply_order_stall) begin
                id_ex_valid                    <= id_ex_valid;
                id_ex_source_1                 <= execute_source_1;
                id_ex_source_2                 <= execute_source_2;
                id_ex_memory_source_1_match    <= 1'b0;
                id_ex_memory_source_2_match    <= 1'b0;
                id_ex_writeback_source_1_match <= 1'b0;
                id_ex_writeback_source_2_match <= 1'b0;
            end else if (id_ex_valid && id_ex_illegal) begin
                pipeline_error <= 1'b1;
                error_pc       <= id_ex_pc;
                id_ex_valid    <= 1'b0;
            end else if (load_use_stall) begin
                id_ex_valid <= 1'b0;
            end else begin
                id_ex_valid <= decode_stage_valid;
            end
        end
    end
end

`ifdef VERILATOR
final begin
    $display("[PERF] cycles=%0d retired=%0d fetch_wait=%0d load_wait=%0d store_wait=%0d load_use=%0d control_flush=%0d multiply=%0d store_buffer_busy=%0d",
             perf_cycle_count, perf_retired_count, perf_fetch_wait_count,
             perf_load_wait_count, perf_store_wait_count, perf_load_use_count,
             perf_control_flush_count, perf_multiply_count,
             perf_store_buffer_busy_count);
    $display("[PERF_BRANCH] branches=%0d mispredicts=%0d predicted_taken=%0d",
             perf_branch_count, perf_branch_mispredict_count,
             perf_predicted_taken_count);
    $display("[PERF_BRANCH_CLASS] direction=%0d target=%0d predicted_nonbranch=%0d",
             perf_branch_direction_mispredict_count,
             perf_branch_target_mispredict_count,
             perf_predicted_nonbranch_count);
    $display("[PERF_STORE] enqueues=%0d dequeues=%0d full_cycles=%0d",
             perf_store_enqueue_count, perf_store_dequeue_count,
             perf_store_fifo_full_cycles);
    $display("[PERF_STORE_BANK] cross_bank_drains=%0d base_load_ext_store_overlaps=%0d",
             perf_store_cross_bank_drain_count,
             perf_base_load_ext_store_overlap_count);
    $display("[PERF_STORE_OCCUPANCY] cycles_0=%0d cycles_1=%0d cycles_2=%0d cycles_3=%0d cycles_4=%0d",
             perf_store_occupancy_0_cycles,
             perf_store_occupancy_1_cycles,
             perf_store_occupancy_2_cycles,
             perf_store_occupancy_3_cycles,
             perf_store_occupancy_4_cycles);
    $display("[PERF_STORE_DRAIN] starts=%0d full=%0d direct=%0d age=%0d cross_bank=%0d deferred_cycles=%0d base_active_cycles=%0d ext_active_cycles=%0d",
             perf_store_drain_start_count, perf_store_drain_full_count,
             perf_store_drain_direct_count, perf_store_drain_age_count,
             perf_store_drain_cross_bank_count,
             perf_store_head_deferred_cycles,
             perf_store_base_active_cycles, perf_store_ext_active_cycles);
    $display("[PERF_STORE_INTERVAL] base_starts=%0d base_samples=%0d base_sum=%0d base_min=%0d base_max=%0d ext_starts=%0d ext_samples=%0d ext_sum=%0d ext_min=%0d ext_max=%0d",
             perf_store_base_start_count,
             perf_store_base_start_count == 0
                 ? 0 : perf_store_base_start_count - 1,
             perf_store_base_interval_sum,
             perf_store_base_start_count < 2
                 ? 0 : perf_store_base_interval_min,
             perf_store_base_interval_max,
             perf_store_ext_start_count,
             perf_store_ext_start_count == 0
                 ? 0 : perf_store_ext_start_count - 1,
             perf_store_ext_interval_sum,
             perf_store_ext_start_count < 2
                 ? 0 : perf_store_ext_interval_min,
             perf_store_ext_interval_max);
    $display("[PERF_DIRECT_STORE] commits=%0d cycles=%0d",
             perf_direct_store_count, perf_direct_store_cycles);
    $display("[PERF_LOAD_CACHE] memory_loads=%0d direct_16_hits=%0d direct_64_hits=%0d",
             perf_memory_load_count, perf_load_cache_16_hit_count,
             perf_load_cache_64_hit_count);
    $display("[PERF_MEMORY_TRACE] sram_loads=%0d sram_stores=%0d",
             perf_sram_load_count, perf_sram_store_count);
    $display("[STORE_STATS] accepts=%0d completes=%0d posted_cycles=%0d pending=%0d",
             perf_store_accept_count,
             perf_store_complete_count,
             perf_posted_store_cycles, posted_store_count);
    $display("[LOAD_STATS] sram_loads=%0d forwarded=%0d memory=%0d multiply_order_stall=%0d load_order_stall=%0d response_wait=%0d",
             perf_sram_load_count, perf_forwarded_load_count,
             perf_memory_response_load_count,
             perf_multiply_order_stall_cycles,
             perf_load_order_stall_cycles,
             perf_load_response_wait_cycles);
    $display("[MULTIPLIER_STATS] overlap=%0d dependency=%0d independent_alu=%0d independent_load=%0d independent_store=%0d",
             perf_multiply_overlap_count,
             perf_multiply_dependency_cycles,
             perf_multiply_independent_alu_cycles,
             perf_multiply_independent_load_cycles,
             perf_multiply_independent_store_cycles);
    if (memory_trace_fd != 0)
        $fclose(memory_trace_fd);
end
`endif

`ifndef SYNTHESIS
reg [31:0] store_accept_shadow;
reg [31:0] store_complete_shadow;
always @(posedge clk) begin
    if (reset) begin
        store_accept_shadow <= 32'd0;
        store_complete_shadow <= 32'd0;
    end else begin
        if (store_fifo_dequeue)
            store_accept_shadow <= store_accept_shadow + 32'd1;
        if (store_complete)
            store_complete_shadow <= store_complete_shadow + 32'd1;
        if (store_accept && !store_req)
            $fatal(1, "Store backend accepted without a request");
        if (store_complete && !posted_store_valid && !store_fifo_dequeue)
            $fatal(1, "Store completed without an owner");
        if (posted_store_tail_valid && !posted_store_valid)
            $fatal(1, "Tail store lost its older posted owner");
        if (posted_store_tail_valid && store_req)
            $fatal(1, "Store issued while the posted-store queue was full");
        if (multiply_alu_overlap_safe && ex_mem_valid)
            $fatal(1, "Multiply overlap found a non-empty MEM slot");
        if (store_complete_shadow > store_accept_shadow)
            $fatal(1, "Completed more stores than accepted");
        if ((store_accept_shadow - store_complete_shadow)
                != posted_store_count)
            $fatal(1, "Posted store ownership mismatch");
    end
end
`endif

endmodule

`default_nettype wire
