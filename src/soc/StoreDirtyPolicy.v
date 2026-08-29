`default_nettype none

module StoreDirtyPolicy #(
    parameter integer WATCH_BITS = 4,
    parameter integer HOT_HIT_THRESHOLD = 256
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        sample_fire,
    input  wire [31:0] sample_addr,
    input  wire [ 3:0] sample_wstrb,
    output reg         dirty_mode_enabled
);

localparam integer WATCH_COUNT = (1 << WATCH_BITS);
localparam [10:0] STORE_REGION_TAG = 11'b00011100010;

reg [WATCH_COUNT-1:0] watch_valid;
reg [18:0] watch_word_tag [0:WATCH_COUNT-1];
reg [WATCH_BITS-1:0] next_watch_slot;
reg [15:0] hot_hit_count;

wire region_full_store = sample_fire
                      && (sample_addr[31:21] == STORE_REGION_TAG)
                      && (sample_wstrb == 4'b1111);
wire [18:0] sample_word_tag = sample_addr[20:2];

integer match_index;
reg watch_hit;
always @(*) begin
    watch_hit = 1'b0;
    for (match_index = 0; match_index < WATCH_COUNT;
            match_index = match_index + 1) begin
        if (watch_valid[match_index]
                && (watch_word_tag[match_index] == sample_word_tag))
            watch_hit = 1'b1;
    end
end

integer reset_index;
always @(posedge clk) begin
    if (reset) begin
        watch_valid <= {WATCH_COUNT{1'b0}};
        next_watch_slot <= {WATCH_BITS{1'b0}};
        hot_hit_count <= 16'd0;
        dirty_mode_enabled <= 1'b0;
        for (reset_index = 0; reset_index < WATCH_COUNT;
                reset_index = reset_index + 1)
            watch_word_tag[reset_index] <= 19'd0;
    end else if (region_full_store && !dirty_mode_enabled) begin
        if (watch_hit) begin
            if (hot_hit_count < HOT_HIT_THRESHOLD[15:0])
                hot_hit_count <= hot_hit_count + 16'd1;
            if (hot_hit_count >= (HOT_HIT_THRESHOLD - 1))
                dirty_mode_enabled <= 1'b1;
        end else if (!(&watch_valid)) begin
            watch_valid[next_watch_slot] <= 1'b1;
            watch_word_tag[next_watch_slot] <= sample_word_tag;
            next_watch_slot <= next_watch_slot + 1'b1;
        end
    end
end

`ifdef VERILATOR
reg [31:0] perf_samples;
reg [31:0] perf_hits;
always @(posedge clk) begin
    if (reset) begin
        perf_samples <= 32'd0;
        perf_hits <= 32'd0;
    end else if (region_full_store) begin
        perf_samples <= perf_samples + 32'd1;
        if (watch_hit)
            perf_hits <= perf_hits + 32'd1;
    end
end

final begin
    $display("[DIRTY_STORE_POLICY] samples=%0d hits=%0d enabled=%0d",
             perf_samples, perf_hits, dirty_mode_enabled);
end
`endif

endmodule

`default_nettype wire
