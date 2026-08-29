`default_nettype none

module DCacheStoreBackend #(
    parameter integer STORE_CACHE_BITS = 16,
    parameter integer DIRTY_LIST_BITS = 14,
    parameter integer PROMOTE_REUSE_THRESHOLD = 3,
    parameter integer POLLUTION_DISABLE_THRESHOLD = 8,
    parameter integer TRACK_CLEAN_STORE_CACHE = 1
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        cache_clear_active,
    input  wire        flush_req,
    output wire        flush_done,
    input  wire        store_req,
    input  wire [ 3:0] store_wstrb,
    input  wire [31:0] store_addr,
    input  wire [31:0] store_wdata,
    input  wire        store_dirty_allowed,
    output wire        store_accept,
    output wire        store_complete,
    output wire        recent_store_write,
    output wire [ 3:0] recent_store_wstrb,
    output wire [31:0] recent_store_addr,
    output wire [31:0] recent_store_wdata,
    output wire        recent_store_dirty,
    output wire [ 2:0] recent_store_reuse_count,
    output wire        recent_probe_enable,
    output wire [STORE_CACHE_BITS-1:0] recent_probe_index,
    input  wire        recent_probe_valid,
    input  wire        recent_probe_entry_valid,
    input  wire        recent_probe_dirty,
    input  wire [ 2:0] recent_probe_reuse_count,
    input  wire [STORE_CACHE_BITS-1:0] recent_probe_index_q,
    input  wire [19-STORE_CACHE_BITS-1:0] recent_probe_tag,
    input  wire [31:0] recent_probe_data,
    output wire        mem_store_req,
    output wire [ 3:0] mem_store_wstrb,
    output wire [31:0] mem_store_addr,
    output wire [31:0] mem_store_wdata,
    input  wire        mem_store_accept,
    input  wire        mem_store_ready
);

localparam [3:0] STATE_IDLE = 4'd0;
localparam [3:0] STATE_STORE_PROBE = 4'd1;
localparam [3:0] STATE_STORE_DECIDE = 4'd2;
localparam [3:0] STATE_STORE_APPLY = 4'd3;
localparam [3:0] STATE_STORE_WRITEBACK = 4'd4;
localparam [3:0] STATE_FLUSH_INDEX = 4'd5;
localparam [3:0] STATE_FLUSH_PROBE = 4'd6;
localparam [3:0] STATE_FLUSH_DECIDE = 4'd7;
localparam [3:0] STATE_FLUSH_WRITEBACK = 4'd8;
localparam integer DIRTY_LIST_COUNT = (1 << DIRTY_LIST_BITS);
localparam [10:0] STORE_REGION_TAG = 11'b00011100010;

reg [3:0] state;
reg command_valid;
reg [3:0] command_wstrb;
reg [31:0] command_addr;
reg [31:0] command_wdata;
reg clean_tail_valid;
reg [3:0] clean_tail_wstrb;
reg [31:0] clean_tail_addr;
reg [31:0] clean_tail_wdata;
reg active_valid;
reg [31:0] active_addr;
reg [31:0] active_wdata;
reg [3:0] active_wstrb;
reg active_allocate_dirty;
reg active_capacity_wait;
reg external_accepted;
(* ram_style = "block" *) reg [STORE_CACHE_BITS-1:0]
    dirty_index_list [0:DIRTY_LIST_COUNT-1];
reg [DIRTY_LIST_BITS:0] dirty_count;
reg [STORE_CACHE_BITS-1:0] dirty_index_q;
reg flush_pending;
reg flush_done_reg;

wire store_region = (store_addr[31:21] == STORE_REGION_TAG);
wire store_full_word = (store_wstrb == 4'b1111);
wire dirty_store_request = store_req
                         && store_dirty_allowed
                         && store_region
                         && store_full_word;
wire flush_request = flush_req || flush_pending;
wire dirty_store_accept = (state == STATE_IDLE)
                        && !command_valid
                        && !external_accepted
                        && !cache_clear_active
                        && dirty_store_request;
wire clean_live_command = (state == STATE_IDLE)
                       && !command_valid
                       && !external_accepted
                       && store_req
                       && !dirty_store_request
                       && (dirty_count == 0)
                       && !cache_clear_active;
wire clean_tail_live_command = (state == STATE_IDLE)
                            && command_valid
                            && external_accepted
                            && !clean_tail_valid
                            && store_req
                            && !dirty_store_request
                            && (dirty_count == 0)
                            && !cache_clear_active;
wire [3:0] clean_command_wstrb = command_valid
                               ? command_wstrb : store_wstrb;
wire [31:0] clean_command_addr = command_valid
                               ? command_addr : store_addr;
wire [31:0] clean_command_wdata = command_valid
                                ? command_wdata : store_wdata;

wire active_store_same_entry = recent_probe_entry_valid
                            && (recent_probe_tag
                                == active_addr[20:STORE_CACHE_BITS+2]);
wire active_store_old_dirty = recent_probe_entry_valid
                           && recent_probe_dirty;
wire active_store_needs_writeback = active_store_old_dirty
                                 && !active_store_same_entry;
wire dirty_list_full = (dirty_count == DIRTY_LIST_COUNT);
wire active_store_needs_capacity_drain = !active_store_old_dirty
                                       && dirty_list_full;
wire [STORE_CACHE_BITS-1:0] active_store_index
    = active_addr[STORE_CACHE_BITS+1:2];
wire [31:0] probed_store_addr = {
    STORE_REGION_TAG,
    recent_probe_tag,
    recent_probe_index_q,
    2'b00
};

wire store_local_complete = (state == STATE_STORE_APPLY);
wire store_writeback_active = (state == STATE_STORE_WRITEBACK);
wire flush_writeback_active = (state == STATE_FLUSH_WRITEBACK);
wire external_request_active = clean_live_command
                            || store_writeback_active
                            || flush_writeback_active;
wire external_accept_fire = external_request_active
                          && !external_accepted
                          && mem_store_accept;
wire clean_tail_accept = clean_tail_live_command && mem_store_accept;
wire external_complete_fire = mem_store_ready
                            && (external_accepted
                             || external_accept_fire);
wire clean_command_accept = clean_live_command && external_accept_fire;
wire clean_command_complete = (command_valid || clean_command_accept)
                            && external_complete_fire;
wire clean_tail_promote = clean_command_complete
                        && (clean_tail_valid || clean_tail_accept);
wire store_writeback_complete = store_writeback_active
                              && external_complete_fire;
wire flush_writeback_complete = flush_writeback_active
                              && external_complete_fire;
wire flush_entry_invalid = (state == STATE_FLUSH_DECIDE)
                        && recent_probe_valid
                        && (!recent_probe_entry_valid
                         || !recent_probe_dirty);
wire dirty_push_fire = store_local_complete && active_allocate_dirty;
wire flush_complete = flush_request
                   && (state == STATE_IDLE)
                   && !command_valid
                   && !clean_tail_valid
                   && !external_accepted
                   && !active_valid
                   && !store_req
                   && (dirty_count == 0)
                   && !cache_clear_active;

assign recent_probe_enable = (state == STATE_STORE_PROBE)
                          || (state == STATE_FLUSH_PROBE);
assign recent_probe_index = (state == STATE_STORE_PROBE)
                          ? active_store_index : dirty_index_q;

assign mem_store_req = (external_request_active && !external_accepted)
                    || clean_tail_live_command;
assign mem_store_wstrb = clean_tail_live_command ? store_wstrb
                       : (store_writeback_active
                       || flush_writeback_active)
                       ? 4'b1111 : clean_command_wstrb;
assign mem_store_addr = clean_tail_live_command ? store_addr
                      : store_writeback_active
                      ? probed_store_addr
                      : flush_writeback_active
                      ? probed_store_addr
                      : clean_command_addr;
assign mem_store_wdata = clean_tail_live_command ? store_wdata
                       : (store_writeback_active
                       || flush_writeback_active)
                       ? recent_probe_data : clean_command_wdata;

assign store_accept = clean_command_accept || clean_tail_accept
                   || dirty_store_accept;
assign store_complete = clean_command_complete
                     || store_local_complete
                     || store_writeback_complete;
assign flush_done = flush_done_reg;

assign recent_store_write = ((TRACK_CLEAN_STORE_CACHE != 0)
                          && clean_command_complete)
                         || store_local_complete
                         || store_writeback_complete
                         || flush_writeback_complete;
assign recent_store_wstrb = (store_local_complete
                          || store_writeback_active
                          || flush_writeback_active)
                          ? 4'b1111 : clean_command_wstrb;
assign recent_store_addr = (store_local_complete
                         || store_writeback_active)
                         ? active_addr
                         : flush_writeback_active
                         ? probed_store_addr
                         : clean_command_addr;
assign recent_store_wdata = (store_local_complete
                          || store_writeback_active)
                          ? active_wdata
                          : flush_writeback_active
                          ? recent_probe_data
                          : clean_command_wdata;
assign recent_store_dirty = store_local_complete
                         || store_writeback_active;
assign recent_store_reuse_count = 3'd0;

wire unused_policy_parameters = ^recent_probe_reuse_count
                              ^ PROMOTE_REUSE_THRESHOLD[0]
                              ^ POLLUTION_DISABLE_THRESHOLD[0];

always @(posedge clk) begin
    if (reset) begin
        state <= STATE_IDLE;
        command_valid <= 1'b0;
        command_wstrb <= 4'b0000;
        command_addr <= 32'd0;
        command_wdata <= 32'd0;
        clean_tail_valid <= 1'b0;
        clean_tail_wstrb <= 4'b0000;
        clean_tail_addr <= 32'd0;
        clean_tail_wdata <= 32'd0;
        active_valid <= 1'b0;
        active_addr <= 32'd0;
        active_wdata <= 32'd0;
        active_wstrb <= 4'b0000;
        active_allocate_dirty <= 1'b0;
        active_capacity_wait <= 1'b0;
        external_accepted <= 1'b0;
        dirty_count <= {(DIRTY_LIST_BITS + 1){1'b0}};
        dirty_index_q <= {STORE_CACHE_BITS{1'b0}};
        flush_pending <= 1'b0;
        flush_done_reg <= 1'b0;
    end else begin
        flush_done_reg <= 1'b0;

        if (flush_req)
            flush_pending <= 1'b1;
        if (flush_complete) begin
            flush_pending <= 1'b0;
            flush_done_reg <= 1'b1;
        end

        if (external_complete_fire)
            external_accepted <= clean_tail_promote;
        else if (external_accept_fire)
            external_accepted <= 1'b1;

        if (clean_command_complete) begin
            clean_tail_valid <= 1'b0;
            if (clean_tail_valid) begin
                command_valid <= 1'b1;
                command_wstrb <= clean_tail_wstrb;
                command_addr <= clean_tail_addr;
                command_wdata <= clean_tail_wdata;
            end else if (clean_tail_accept) begin
                command_valid <= 1'b1;
                command_wstrb <= store_wstrb;
                command_addr <= store_addr;
                command_wdata <= store_wdata;
            end else begin
                command_valid <= 1'b0;
            end
        end else if (clean_command_accept) begin
            command_valid <= 1'b1;
            command_wstrb <= store_wstrb;
            command_addr <= store_addr;
            command_wdata <= store_wdata;
        end else if (clean_tail_accept) begin
            clean_tail_valid <= 1'b1;
            clean_tail_wstrb <= store_wstrb;
            clean_tail_addr <= store_addr;
            clean_tail_wdata <= store_wdata;
        end

        case (state)
            STATE_IDLE: begin
                if (!command_valid && !external_accepted
                        && !cache_clear_active) begin
                    if (dirty_store_accept) begin
                        active_valid <= 1'b1;
                        active_addr <= store_addr;
                        active_wdata <= store_wdata;
                        active_wstrb <= store_wstrb;
                        active_allocate_dirty <= 1'b0;
                        active_capacity_wait <= 1'b0;
                        state <= STATE_STORE_PROBE;
                    end else if (store_req && (dirty_count != 0)) begin
                        state <= STATE_FLUSH_INDEX;
                    end else if (!store_req && flush_request
                            && (dirty_count != 0)) begin
                        state <= STATE_FLUSH_INDEX;
                    end
                end
            end

            STATE_STORE_PROBE: begin
                state <= STATE_STORE_DECIDE;
            end

            STATE_STORE_DECIDE: begin
                if (recent_probe_valid) begin
                    if (active_store_needs_writeback) begin
                        state <= STATE_STORE_WRITEBACK;
                    end else if (active_store_needs_capacity_drain) begin
                        active_allocate_dirty <= 1'b0;
                        active_capacity_wait <= 1'b1;
                        state <= STATE_FLUSH_INDEX;
                    end else begin
                        active_allocate_dirty <= !active_store_old_dirty;
                        state <= STATE_STORE_APPLY;
                    end
                end
            end

            STATE_STORE_APPLY: begin
                if (active_allocate_dirty) begin
                    dirty_index_list[dirty_count[DIRTY_LIST_BITS-1:0]]
                        <= active_store_index;
                    dirty_count <= dirty_count + 1'b1;
                end
                active_valid <= 1'b0;
                active_allocate_dirty <= 1'b0;
                active_capacity_wait <= 1'b0;
                state <= STATE_IDLE;
            end

            STATE_STORE_WRITEBACK: begin
                if (store_writeback_complete) begin
                    active_valid <= 1'b0;
                    active_allocate_dirty <= 1'b0;
                    active_capacity_wait <= 1'b0;
                    state <= STATE_IDLE;
                end
            end

            STATE_FLUSH_INDEX: begin
                if (dirty_count == 0) begin
                    if (active_capacity_wait) begin
                        active_capacity_wait <= 1'b0;
                        state <= STATE_STORE_PROBE;
                    end else begin
                        state <= STATE_IDLE;
                    end
                end else begin
                    dirty_index_q
                        <= dirty_index_list[
                            dirty_count[DIRTY_LIST_BITS-1:0] - 1'b1];
                    state <= STATE_FLUSH_PROBE;
                end
            end

            STATE_FLUSH_PROBE: begin
                state <= STATE_FLUSH_DECIDE;
            end

            STATE_FLUSH_DECIDE: begin
                if (recent_probe_valid) begin
                    if (recent_probe_entry_valid && recent_probe_dirty) begin
                        state <= STATE_FLUSH_WRITEBACK;
                    end else begin
                        dirty_count <= dirty_count - 1'b1;
                        if (active_capacity_wait)
                            state <= STATE_FLUSH_INDEX;
                        else
                            state <= (dirty_count == 1)
                                   ? STATE_IDLE : STATE_FLUSH_INDEX;
                    end
                end
            end

            STATE_FLUSH_WRITEBACK: begin
                if (flush_writeback_complete) begin
                    dirty_count <= dirty_count - 1'b1;
                    if (active_capacity_wait)
                        state <= STATE_FLUSH_INDEX;
                    else
                        state <= (dirty_count == 1)
                               ? STATE_IDLE : STATE_FLUSH_INDEX;
                end
            end

            default: begin
                state <= STATE_IDLE;
                command_valid <= 1'b0;
                clean_tail_valid <= 1'b0;
                active_valid <= 1'b0;
                active_allocate_dirty <= 1'b0;
                active_capacity_wait <= 1'b0;
                external_accepted <= 1'b0;
            end
        endcase
    end
end

`ifndef SYNTHESIS
reg [31:0] accept_count;
reg [31:0] complete_count;
reg [31:0] perf_capacity_drain_count;
always @(posedge clk) begin
    if (reset) begin
        accept_count <= 32'd0;
        complete_count <= 32'd0;
        perf_capacity_drain_count <= 32'd0;
    end else begin
        if (store_accept)
            accept_count <= accept_count + 32'd1;
        if (store_complete)
            complete_count <= complete_count + 32'd1;
        if ((state == STATE_STORE_DECIDE) && recent_probe_valid
                && active_store_needs_capacity_drain)
            perf_capacity_drain_count
                <= perf_capacity_drain_count + 32'd1;
        if (store_complete && !command_valid && !active_valid
                && !clean_command_accept)
            $fatal(1, "DCache store completed without an owner");
        if (dirty_push_fire && dirty_list_full)
            $fatal(1, "DCache dirty list overflow");
        if (dirty_count > DIRTY_LIST_COUNT)
            $fatal(1, "DCache dirty count exceeded capacity");
        if (external_accepted && mem_store_req
                && !clean_tail_live_command)
            $fatal(1, "DCache accepted external store was reissued");
        if (clean_tail_valid && (!command_valid || !external_accepted))
            $fatal(1, "DCache clean tail lost its accepted head owner");
        if (flush_done_reg
                && (command_valid || clean_tail_valid || active_valid
                 || external_accepted || (dirty_count != 0)))
            $fatal(1, "DCache flush completed with a live owner");
        if (complete_count > accept_count)
            $fatal(1, "DCache completed more stores than accepted");
    end
end
`endif

`ifdef VERILATOR
final begin
    $display("[STORE_BACKEND] accepts=%0d completes=%0d dirty=%0d",
             accept_count, complete_count, dirty_count);
end
`endif

endmodule

`default_nettype wire
