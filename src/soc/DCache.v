`default_nettype none

module DCache #(
    parameter integer SET_BITS = 9,
    parameter integer ENABLE_INDEX_PERMUTE = 0,
    parameter integer STORE_CACHE_BITS = 16,
    parameter integer DIRTY_STORE_CACHE_BITS = 14,
    parameter integer ENABLE_ORDERED_STORE = 1
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        flush_req,
    output wire        flush_done,

    input  wire        lookup_req,
    input  wire [31:0] lookup_addr,
    input  wire        invalidate,
    input  wire [31:0] invalidate_addr,
    input  wire [ 3:0] invalidate_wstrb,
    input  wire [31:0] invalidate_wdata,

    input  wire        cpu_req,
    input  wire        cpu_we,
    input  wire [ 3:0] cpu_wstrb,
    input  wire [31:0] cpu_addr,
    input  wire [31:0] cpu_wdata,
    output wire [31:0] cpu_rdata,
    output wire        cpu_ready,

    input  wire        store_req,
    input  wire [ 3:0] store_wstrb,
    input  wire [31:0] store_addr,
    input  wire [31:0] store_wdata,
    input  wire        store_dirty_allowed,
    output wire        store_accept,
    output wire        store_complete,

    output wire        mem_req,
    output wire        mem_we,
    output wire [ 3:0] mem_wstrb,
    output wire [31:0] mem_addr,
    output wire [31:0] mem_wdata,
    input  wire [31:0] mem_rdata,
    input  wire        mem_ready,

    output wire        mem_store_req,
    output wire [ 3:0] mem_store_wstrb,
    output wire [31:0] mem_store_addr,
    output wire [31:0] mem_store_wdata,
    input  wire        mem_store_accept,
    input  wire        mem_store_ready
);

localparam integer SET_COUNT = (1 << SET_BITS);
localparam integer TAG_BITS = 21 - SET_BITS;
localparam integer STORE_CACHE_COUNT = (1 << STORE_CACHE_BITS);
localparam integer STORE_CACHE_TAG_BITS = 19 - STORE_CACHE_BITS;
localparam integer STORE_CACHE_TAG_ENTRY_BITS = 1 + STORE_CACHE_TAG_BITS;
localparam [1:0] STATE_CLEAR = 2'd0;
localparam [1:0] STATE_IDLE = 2'd1;
localparam [1:0] STATE_FILL = 2'd2;

(* ram_style = "block" *) reg [31:0] data_way0 [0:SET_COUNT-1];
(* ram_style = "block" *) reg [31:0] data_way1 [0:SET_COUNT-1];
(* ram_style = "distributed" *) reg [TAG_BITS-1:0] tag_way0 [0:SET_COUNT-1];
(* ram_style = "distributed" *) reg [TAG_BITS-1:0] tag_way1 [0:SET_COUNT-1];
(* ram_style = "block" *) reg [2:0] metadata [0:SET_COUNT-1];
(* ram_style = "block" *) reg [31:0]
    store_cache_data [0:STORE_CACHE_COUNT-1];
(* ram_style = "block" *) reg [STORE_CACHE_TAG_ENTRY_BITS-1:0]
    store_cache_tag [0:STORE_CACHE_COUNT-1];

reg [1:0] state;
reg [SET_BITS-1:0] clear_index;
reg [STORE_CACHE_BITS-1:0] store_cache_clear_index;
reg lookup_valid;
reg [31:0] lookup_addr_reg;
reg [31:0] lookup_data0;
reg [31:0] lookup_data1;
reg lookup_valid0;
reg lookup_valid1;
reg lookup_lru;
reg [TAG_BITS-1:0] lookup_tag0;
reg [TAG_BITS-1:0] lookup_tag1;
reg [31:0] store_cache_lookup_data;
reg [STORE_CACHE_TAG_ENTRY_BITS-1:0] store_cache_lookup_tag;
reg fallback_pending;
reg [31:0] fallback_addr;
reg [31:0] miss_addr;
reg miss_way;
reg [1:0] miss_valid_bits;
reg flush_done_reg;

wire [SET_BITS-1:0] lookup_index;
wire [SET_BITS-1:0] cpu_index;
wire [SET_BITS-1:0] miss_index;
wire [SET_BITS-1:0] invalidate_index;
wire [SET_BITS-1:0] registered_lookup_index;
wire [SET_BITS-1:0] fallback_index;
wire [TAG_BITS-1:0] miss_tag;
wire [TAG_BITS-1:0] registered_lookup_tag;

generate
    if ((ENABLE_INDEX_PERMUTE != 0) && (SET_BITS == 11)) begin
        assign lookup_index = {lookup_addr[16], lookup_addr[11:2]};
        assign cpu_index = {cpu_addr[16], cpu_addr[11:2]};
        assign miss_index = {miss_addr[16], miss_addr[11:2]};
        assign invalidate_index
            = {invalidate_addr[16], invalidate_addr[11:2]};
        assign registered_lookup_index
            = {lookup_addr_reg[16], lookup_addr_reg[11:2]};
        assign fallback_index = {fallback_addr[16], fallback_addr[11:2]};
        assign miss_tag = {miss_addr[22:17], miss_addr[15:12]};
        assign registered_lookup_tag
            = {lookup_addr_reg[22:17], lookup_addr_reg[15:12]};
    end else begin
        assign lookup_index = lookup_addr[SET_BITS+1:2];
        assign cpu_index = cpu_addr[SET_BITS+1:2];
        assign miss_index = miss_addr[SET_BITS+1:2];
        assign invalidate_index = invalidate_addr[SET_BITS+1:2];
        assign registered_lookup_index
            = lookup_addr_reg[SET_BITS+1:2];
        assign fallback_index = fallback_addr[SET_BITS+1:2];
        assign miss_tag = miss_addr[22:SET_BITS+2];
        assign registered_lookup_tag
            = lookup_addr_reg[22:SET_BITS+2];
    end
endgenerate

wire [STORE_CACHE_BITS-1:0] store_cache_invalidate_index
    = invalidate_addr[STORE_CACHE_BITS+1:2];
wire lookup_matches_cpu = lookup_valid
                       && (registered_lookup_index == cpu_index);
wire hit_way0 = lookup_valid0
             && (lookup_tag0 == registered_lookup_tag);
wire hit_way1 = lookup_valid1
             && (lookup_tag1 == registered_lookup_tag);
wire primary_hit = hit_way0 || hit_way1;
wire store_cache_lookup_region
    = (lookup_addr_reg[31:21] == 11'b00011100010);
wire legacy_store_cache_hit = store_cache_lookup_region
                           && store_cache_lookup_tag[
                                STORE_CACHE_TAG_ENTRY_BITS-1]
                           && (store_cache_lookup_tag[
                                STORE_CACHE_TAG_ENTRY_BITS-2:0]
                               == lookup_addr_reg[20:STORE_CACHE_BITS+2]);
wire store_cache_hit = legacy_store_cache_hit;
wire lookup_hit = primary_hit || store_cache_hit;
wire hit_ready = (state == STATE_IDLE) && lookup_matches_cpu && lookup_hit;
wire fill_ready = (state == STATE_FILL) && cpu_req && !cpu_we
               && mem_ready;
wire miss_start = (state == STATE_IDLE) && cpu_req && !cpu_we
               && lookup_matches_cpu && !lookup_hit;
wire chosen_victim = !lookup_valid0 ? 1'b0
                   : !lookup_valid1 ? 1'b1 : lookup_lru;
wire cpu_lookup_fallback = (state == STATE_IDLE) && cpu_req
                         && !lookup_matches_cpu;
wire fallback_read = (state == STATE_IDLE) && fallback_pending;
wire cache_read_enable = fallback_read
                      || ((state == STATE_IDLE) && lookup_req)
                      || ((state == STATE_FILL) && mem_ready && lookup_req);
wire [SET_BITS-1:0] cache_read_index = fallback_read
                                            ? fallback_index : lookup_index;
wire [31:0] cache_read_addr = fallback_read ? fallback_addr : lookup_addr;
wire [STORE_CACHE_BITS-1:0] store_cache_read_index
    = cache_read_addr[STORE_CACHE_BITS+1:2];
wire store_cache_invalidate_region
    = (invalidate_addr[31:21] == 11'b00011100010);
wire store_cache_tag_write_enable = (state == STATE_CLEAR)
                                 || (invalidate
                                     && store_cache_invalidate_region);
wire store_cache_data_write_enable = invalidate
                                  && store_cache_invalidate_region
                                  && (invalidate_wstrb == 4'b1111);
wire [STORE_CACHE_BITS-1:0] store_cache_write_index
    = (state == STATE_CLEAR) ? store_cache_clear_index
                             : store_cache_invalidate_index;
wire [STORE_CACHE_TAG_ENTRY_BITS-1:0] store_cache_write_tag
    = ((state == STATE_CLEAR) || (invalidate_wstrb != 4'b1111))
        ? {STORE_CACHE_TAG_ENTRY_BITS{1'b0}}
        : {1'b1, invalidate_addr[20:STORE_CACHE_BITS+2]};

assign cpu_rdata = fill_ready ? mem_rdata
                 : primary_hit ? (hit_way1 ? lookup_data1 : lookup_data0)
                 : store_cache_lookup_data;
assign cpu_ready = hit_ready || fill_ready;

assign mem_req = miss_start || (state == STATE_FILL);
assign mem_we = 1'b0;
assign mem_wstrb = 4'b0000;
assign mem_addr = (state == STATE_FILL) ? miss_addr
                                       : {cpu_addr[31:2], 2'b00};
assign mem_wdata = 32'd0;

wire ordered_recent_store_write;
wire [3:0] ordered_recent_store_wstrb;
wire [31:0] ordered_recent_store_addr;
wire [31:0] ordered_recent_store_wdata;
wire ordered_recent_store_dirty;
wire [2:0] ordered_recent_store_reuse_count;
wire ordered_recent_probe_enable;
wire [DIRTY_STORE_CACHE_BITS-1:0] ordered_recent_probe_index;
wire ordered_recent_probe_valid;
wire ordered_recent_probe_entry_valid;
wire ordered_recent_probe_dirty;
wire [2:0] ordered_recent_probe_reuse_count;
wire [DIRTY_STORE_CACHE_BITS-1:0] ordered_recent_probe_index_q;
wire [19-DIRTY_STORE_CACHE_BITS-1:0] ordered_recent_probe_tag;
wire [31:0] ordered_recent_probe_data;

generate
    if (ENABLE_ORDERED_STORE != 0) begin : generate_ordered_store
        DirtyStoreCache #(
            .STORE_CACHE_BITS(DIRTY_STORE_CACHE_BITS)
        ) dirty_store_cache (
            .clk              (clk),
            .reset            (reset),
            .probe_enable     (ordered_recent_probe_enable),
            .probe_index      (ordered_recent_probe_index),
            .probe_valid      (ordered_recent_probe_valid),
            .probe_entry_valid(ordered_recent_probe_entry_valid),
            .probe_dirty      (ordered_recent_probe_dirty),
            .probe_reuse_count(ordered_recent_probe_reuse_count),
            .probe_index_q    (ordered_recent_probe_index_q),
            .probe_tag        (ordered_recent_probe_tag),
            .probe_data       (ordered_recent_probe_data),
            .clear_write      (state == STATE_CLEAR),
            .clear_index      (store_cache_clear_index[
                                DIRTY_STORE_CACHE_BITS-1:0]),
            .store_write      (ordered_recent_store_write),
            .store_addr       (ordered_recent_store_addr),
            .store_wdata      (ordered_recent_store_wdata),
            .store_dirty      (ordered_recent_store_dirty),
            .store_reuse_count(ordered_recent_store_reuse_count)
        );

        DCacheStoreBackend #(
            .STORE_CACHE_BITS(DIRTY_STORE_CACHE_BITS),
            .TRACK_CLEAN_STORE_CACHE(0)
        ) store_backend (
            .clk                     (clk),
            .reset                   (reset),
            .cache_clear_active      (state == STATE_CLEAR),
            .flush_req               (flush_req),
            .flush_done              (flush_done),
            .store_req               (store_req),
            .store_wstrb             (store_wstrb),
            .store_addr              (store_addr),
            .store_wdata             (store_wdata),
            .store_dirty_allowed     (store_dirty_allowed),
            .store_accept            (store_accept),
            .store_complete          (store_complete),
            .recent_store_write      (ordered_recent_store_write),
            .recent_store_wstrb      (ordered_recent_store_wstrb),
            .recent_store_addr       (ordered_recent_store_addr),
            .recent_store_wdata      (ordered_recent_store_wdata),
            .recent_store_dirty      (ordered_recent_store_dirty),
            .recent_store_reuse_count(ordered_recent_store_reuse_count),
            .recent_probe_enable     (ordered_recent_probe_enable),
            .recent_probe_index      (ordered_recent_probe_index),
            .recent_probe_valid      (ordered_recent_probe_valid),
            .recent_probe_entry_valid(ordered_recent_probe_entry_valid),
            .recent_probe_dirty      (ordered_recent_probe_dirty),
            .recent_probe_reuse_count(ordered_recent_probe_reuse_count),
            .recent_probe_index_q    (ordered_recent_probe_index_q),
            .recent_probe_tag        (ordered_recent_probe_tag),
            .recent_probe_data       (ordered_recent_probe_data),
            .mem_store_req           (mem_store_req),
            .mem_store_wstrb         (mem_store_wstrb),
            .mem_store_addr          (mem_store_addr),
            .mem_store_wdata         (mem_store_wdata),
            .mem_store_accept        (mem_store_accept),
            .mem_store_ready         (mem_store_ready)
        );
    end else begin : generate_legacy_store
        assign ordered_recent_store_write = 1'b0;
        assign ordered_recent_store_wstrb = 4'b0000;
        assign ordered_recent_store_addr = 32'd0;
        assign ordered_recent_store_wdata = 32'd0;
        assign ordered_recent_store_dirty = 1'b0;
        assign ordered_recent_store_reuse_count = 3'd0;
        assign ordered_recent_probe_enable = 1'b0;
        assign ordered_recent_probe_index
            = {DIRTY_STORE_CACHE_BITS{1'b0}};
        assign ordered_recent_probe_valid = 1'b0;
        assign ordered_recent_probe_entry_valid = 1'b0;
        assign ordered_recent_probe_dirty = 1'b0;
        assign ordered_recent_probe_reuse_count = 3'd0;
        assign ordered_recent_probe_index_q
            = {DIRTY_STORE_CACHE_BITS{1'b0}};
        assign ordered_recent_probe_tag
            = {(19-DIRTY_STORE_CACHE_BITS){1'b0}};
        assign ordered_recent_probe_data = 32'd0;
        assign flush_done = flush_done_reg;
        assign mem_store_req = store_req;
        assign mem_store_wstrb = store_wstrb;
        assign mem_store_addr = store_addr;
        assign mem_store_wdata = store_wdata;
        assign store_accept = mem_store_ready;
        assign store_complete = mem_store_ready;
    end
endgenerate

wire unused_cpu_write = ^cpu_wstrb ^ ^cpu_wdata;

`ifndef SYNTHESIS
wire perf_cpu_load_accept = cpu_req && !cpu_we && cpu_ready;
reg [31:0] perf_cycle_count;
reg [31:0] perf_cpu_load_accept_count;
reg [31:0] perf_primary_hit_count;
reg [31:0] perf_recent_store_hit_count;
reg [31:0] perf_fill_count;
reg [31:0] perf_unknown_source_count;
reg [31:0] perf_miss_start_count;
reg [31:0] perf_miss_complete_count;
reg [31:0] perf_miss_start_cycle;
reg [31:0] perf_miss_latency_sum;
reg [31:0] perf_miss_latency_min;
reg [31:0] perf_miss_latency_max;
reg [31:0] perf_miss_latency_1;
reg [31:0] perf_miss_latency_2;
reg [31:0] perf_miss_latency_3;
reg [31:0] perf_miss_latency_4;
reg [31:0] perf_miss_latency_5;
reg [31:0] perf_miss_latency_6;
reg [31:0] perf_miss_latency_7;
reg [31:0] perf_miss_latency_8;
reg [31:0] perf_miss_latency_other;
reg        perf_miss_active;

always @(posedge clk) begin
    if (reset) begin
        perf_cycle_count <= 32'd0;
        perf_cpu_load_accept_count <= 32'd0;
        perf_primary_hit_count <= 32'd0;
        perf_recent_store_hit_count <= 32'd0;
        perf_fill_count <= 32'd0;
        perf_unknown_source_count <= 32'd0;
        perf_miss_start_count <= 32'd0;
        perf_miss_complete_count <= 32'd0;
        perf_miss_start_cycle <= 32'd0;
        perf_miss_latency_sum <= 32'd0;
        perf_miss_latency_min <= 32'hffffffff;
        perf_miss_latency_max <= 32'd0;
        perf_miss_latency_1 <= 32'd0;
        perf_miss_latency_2 <= 32'd0;
        perf_miss_latency_3 <= 32'd0;
        perf_miss_latency_4 <= 32'd0;
        perf_miss_latency_5 <= 32'd0;
        perf_miss_latency_6 <= 32'd0;
        perf_miss_latency_7 <= 32'd0;
        perf_miss_latency_8 <= 32'd0;
        perf_miss_latency_other <= 32'd0;
        perf_miss_active <= 1'b0;
    end else begin
        perf_cycle_count <= perf_cycle_count + 32'd1;
        if (perf_cpu_load_accept) begin
            perf_cpu_load_accept_count <= perf_cpu_load_accept_count + 32'd1;
            if (hit_ready && primary_hit)
                perf_primary_hit_count <= perf_primary_hit_count + 32'd1;
            else if (hit_ready && store_cache_hit)
                perf_recent_store_hit_count
                    <= perf_recent_store_hit_count + 32'd1;
            else if (fill_ready)
                perf_fill_count <= perf_fill_count + 32'd1;
            else
                perf_unknown_source_count
                    <= perf_unknown_source_count + 32'd1;
        end
        if (miss_start) begin
            perf_miss_start_count <= perf_miss_start_count + 32'd1;
            perf_miss_start_cycle <= perf_cycle_count;
            perf_miss_active <= 1'b1;
        end
        if (fill_ready) begin
            perf_miss_complete_count <= perf_miss_complete_count + 32'd1;
            perf_miss_active <= 1'b0;
            if (perf_miss_active) begin
                perf_miss_latency_sum <= perf_miss_latency_sum
                                       + (perf_cycle_count
                                          - perf_miss_start_cycle);
                if ((perf_cycle_count - perf_miss_start_cycle)
                        < perf_miss_latency_min)
                    perf_miss_latency_min <= perf_cycle_count
                                           - perf_miss_start_cycle;
                if ((perf_cycle_count - perf_miss_start_cycle)
                        > perf_miss_latency_max)
                    perf_miss_latency_max <= perf_cycle_count
                                           - perf_miss_start_cycle;
                case (perf_cycle_count - perf_miss_start_cycle)
                    32'd1: perf_miss_latency_1 <= perf_miss_latency_1 + 32'd1;
                    32'd2: perf_miss_latency_2 <= perf_miss_latency_2 + 32'd1;
                    32'd3: perf_miss_latency_3 <= perf_miss_latency_3 + 32'd1;
                    32'd4: perf_miss_latency_4 <= perf_miss_latency_4 + 32'd1;
                    32'd5: perf_miss_latency_5 <= perf_miss_latency_5 + 32'd1;
                    32'd6: perf_miss_latency_6 <= perf_miss_latency_6 + 32'd1;
                    32'd7: perf_miss_latency_7 <= perf_miss_latency_7 + 32'd1;
                    32'd8: perf_miss_latency_8 <= perf_miss_latency_8 + 32'd1;
                    default: perf_miss_latency_other
                        <= perf_miss_latency_other + 32'd1;
                endcase
            end
        end
    end
end

final begin
    $display("[LOAD_SOURCE] dcache_accepts=%0d primary=%0d recent_store=%0d fill=%0d unknown=%0d",
             perf_cpu_load_accept_count, perf_primary_hit_count,
             perf_recent_store_hit_count, perf_fill_count,
             perf_unknown_source_count);
    $display("[LOAD_LATENCY] starts=%0d completes=%0d sum=%0d min=%0d max=%0d active=%0d latency_1=%0d latency_2=%0d latency_3=%0d latency_4=%0d latency_5=%0d latency_6=%0d latency_7=%0d latency_8=%0d latency_other=%0d",
             perf_miss_start_count, perf_miss_complete_count,
             perf_miss_latency_sum,
             perf_miss_complete_count == 0 ? 0 : perf_miss_latency_min,
             perf_miss_latency_max, perf_miss_active,
             perf_miss_latency_1, perf_miss_latency_2,
             perf_miss_latency_3, perf_miss_latency_4,
             perf_miss_latency_5, perf_miss_latency_6,
             perf_miss_latency_7, perf_miss_latency_8,
             perf_miss_latency_other);
end
`endif

always @(posedge clk) begin
    if (reset) begin
        state <= STATE_CLEAR;
        clear_index <= {SET_BITS{1'b0}};
        store_cache_clear_index <= {STORE_CACHE_BITS{1'b0}};
        lookup_valid <= 1'b0;
        lookup_addr_reg <= 32'd0;
        fallback_pending <= 1'b0;
        fallback_addr <= 32'd0;
        miss_addr <= 32'd0;
        miss_way <= 1'b0;
        miss_valid_bits <= 2'b00;
        flush_done_reg <= 1'b0;
    end else begin
        flush_done_reg <= flush_req;
        lookup_addr_reg <= cache_read_addr;
        lookup_valid <= cache_read_enable;
        if (fallback_read) begin
            fallback_pending <= 1'b0;
        end else if (cpu_lookup_fallback) begin
            fallback_pending <= 1'b1;
            fallback_addr <= cpu_addr;
        end

        case (state)
            STATE_CLEAR: begin
                if (&store_cache_clear_index) begin
                    clear_index <= {SET_BITS{1'b0}};
                    store_cache_clear_index
                        <= {STORE_CACHE_BITS{1'b0}};
                    state <= STATE_IDLE;
                end else begin
                    store_cache_clear_index
                        <= store_cache_clear_index + 1'b1;
                    if (!(&clear_index))
                        clear_index <= clear_index + 1'b1;
                end
            end

            STATE_IDLE: begin
                if (miss_start) begin
                    miss_addr <= {cpu_addr[31:2], 2'b00};
                    miss_way <= chosen_victim;
                    miss_valid_bits <= {lookup_valid1, lookup_valid0};
                    state <= STATE_FILL;
                end
            end

            STATE_FILL: begin
                if (mem_ready) begin
                    state <= STATE_IDLE;
                end
            end

            default: state <= STATE_CLEAR;
        endcase

        if (invalidate && (state != STATE_CLEAR)) begin
            if ((state == STATE_FILL) && (miss_index == invalidate_index))
                miss_valid_bits <= 2'b00;
            if (registered_lookup_index == invalidate_index)
                lookup_valid <= 1'b0;
        end
    end
end

always @(posedge clk) begin
    if (reset) begin
        lookup_data0 <= 32'd0;
        lookup_data1 <= 32'd0;
        lookup_valid0 <= 1'b0;
        lookup_valid1 <= 1'b0;
        lookup_lru <= 1'b0;
        lookup_tag0 <= {TAG_BITS{1'b0}};
        lookup_tag1 <= {TAG_BITS{1'b0}};
        store_cache_lookup_data <= 32'd0;
        store_cache_lookup_tag
            <= {STORE_CACHE_TAG_ENTRY_BITS{1'b0}};
    end else begin
        lookup_data0 <= data_way0[cache_read_index];
        lookup_data1 <= data_way1[cache_read_index];
        lookup_valid0 <= metadata[cache_read_index][0];
        lookup_valid1 <= metadata[cache_read_index][1];
        lookup_lru <= metadata[cache_read_index][2];
        lookup_tag0 <= tag_way0[cache_read_index];
        lookup_tag1 <= tag_way1[cache_read_index];
        store_cache_lookup_data
            <= store_cache_data[store_cache_read_index];
        store_cache_lookup_tag
            <= store_cache_tag[store_cache_read_index];

        if (state == STATE_CLEAR) begin
            metadata[clear_index] <= 3'b000;
        end else if (invalidate) begin
            metadata[invalidate_index] <= 3'b000;
        end else if ((state == STATE_IDLE) && hit_ready
                && primary_hit) begin
            metadata[cpu_index] <= {!hit_way1, lookup_valid1, lookup_valid0};
        end else if ((state == STATE_FILL) && mem_ready) begin
            if (miss_way)
                metadata[miss_index] <= {1'b0, 1'b1, miss_valid_bits[0]};
            else
                metadata[miss_index] <= {1'b1, miss_valid_bits[1], 1'b1};
        end

        if ((state == STATE_FILL) && mem_ready) begin
            if (miss_way) begin
                data_way1[miss_index] <= mem_rdata;
                tag_way1[miss_index] <= miss_tag;
            end else begin
                data_way0[miss_index] <= mem_rdata;
                tag_way0[miss_index] <= miss_tag;
            end
        end

        if (store_cache_tag_write_enable)
            store_cache_tag[store_cache_write_index]
                <= store_cache_write_tag;
        if (store_cache_data_write_enable)
            store_cache_data[store_cache_write_index]
                <= invalidate_wdata;
    end
end

endmodule

`default_nettype wire
