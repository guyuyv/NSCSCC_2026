`default_nettype none

module RecentStoreCache #(
    parameter integer STORE_CACHE_BITS = 16
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        read_enable,
    input  wire [31:0] read_addr,
    input  wire        probe_enable,
    input  wire [STORE_CACHE_BITS-1:0] probe_index,
    output reg         probe_valid,
    output wire        probe_entry_valid,
    output wire        probe_dirty,
    output wire [ 2:0] probe_reuse_count,
    output wire [STORE_CACHE_BITS-1:0] probe_index_q,
    output wire [19-STORE_CACHE_BITS-1:0] probe_tag,
    output wire [31:0] probe_data,
    input  wire        clear_write,
    input  wire [STORE_CACHE_BITS-1:0] clear_index,
    input  wire        store_write,
    input  wire [31:0] store_addr,
    input  wire [ 3:0] store_wstrb,
    input  wire [31:0] store_wdata,
    input  wire        store_dirty,
    input  wire [ 2:0] store_reuse_count,
    input  wire        hit_enable,
    input  wire [31:0] hit_addr,
    output wire        hit,
    output wire [31:0] rdata
);

localparam integer STORE_CACHE_COUNT = (1 << STORE_CACHE_BITS);
localparam integer STORE_CACHE_TAG_BITS = 19 - STORE_CACHE_BITS;
localparam integer STORE_CACHE_TAG_ENTRY_BITS = 5 + STORE_CACHE_TAG_BITS;
localparam integer TAG_VALID_BIT = STORE_CACHE_TAG_ENTRY_BITS - 1;
localparam integer TAG_DIRTY_BIT = STORE_CACHE_TAG_ENTRY_BITS - 2;
localparam integer TAG_REUSE_MSB = STORE_CACHE_TAG_ENTRY_BITS - 3;
localparam integer TAG_REUSE_LSB = STORE_CACHE_TAG_BITS;

(* ram_style = "block" *) reg [31:0]
    store_cache_data [0:STORE_CACHE_COUNT-1];
(* ram_style = "block" *) reg [STORE_CACHE_TAG_ENTRY_BITS-1:0]
    store_cache_tag [0:STORE_CACHE_COUNT-1];

reg [31:0] lookup_data;
reg [STORE_CACHE_TAG_ENTRY_BITS-1:0] lookup_tag;
reg [STORE_CACHE_TAG_ENTRY_BITS-1:0] probe_tag_entry;
reg [31:0] probe_data_entry;
reg [STORE_CACHE_BITS-1:0] probe_index_entry;

wire [STORE_CACHE_BITS-1:0] read_index
    = read_addr[STORE_CACHE_BITS+1:2];
wire store_region = (store_addr[31:21] == 11'b00011100010);
wire store_full_word = (store_wstrb == 4'b1111);
wire [STORE_CACHE_BITS-1:0] store_index
    = store_addr[STORE_CACHE_BITS+1:2];
wire [STORE_CACHE_BITS-1:0] write_index = clear_write
                                                    ? clear_index : store_index;
wire tag_write_enable = clear_write || (store_write && store_region);
wire data_write_enable = store_write && store_region && store_full_word;
wire backend_write_enable = tag_write_enable || data_write_enable;
wire [STORE_CACHE_BITS-1:0] backend_index = probe_enable
                                                  ? probe_index : write_index;
wire [STORE_CACHE_TAG_ENTRY_BITS-1:0] write_tag
    = (clear_write || !store_full_word)
        ? {STORE_CACHE_TAG_ENTRY_BITS{1'b0}}
        : {1'b1, store_dirty, store_reuse_count,
           store_addr[20:STORE_CACHE_BITS+2]};

assign hit = hit_enable
          && (hit_addr[31:21] == 11'b00011100010)
          && lookup_tag[TAG_VALID_BIT]
          && (lookup_tag[STORE_CACHE_TAG_BITS-1:0]
              == hit_addr[20:STORE_CACHE_BITS+2]);
assign rdata = lookup_data;
assign probe_entry_valid = probe_tag_entry[TAG_VALID_BIT];
assign probe_dirty = probe_tag_entry[TAG_DIRTY_BIT];
assign probe_reuse_count = probe_tag_entry[TAG_REUSE_MSB:TAG_REUSE_LSB];
assign probe_tag = probe_tag_entry[STORE_CACHE_TAG_BITS-1:0];
assign probe_data = probe_data_entry;
assign probe_index_q = probe_index_entry;

always @(posedge clk) begin
    if (reset) begin
        lookup_data <= 32'd0;
        lookup_tag <= {STORE_CACHE_TAG_ENTRY_BITS{1'b0}};
    end else if (read_enable) begin
        lookup_data <= store_cache_data[read_index];
        lookup_tag <= store_cache_tag[read_index];
    end
end

always @(posedge clk) begin
    if (reset) begin
        probe_valid <= 1'b0;
        probe_tag_entry <= {STORE_CACHE_TAG_ENTRY_BITS{1'b0}};
        probe_data_entry <= 32'd0;
        probe_index_entry <= {STORE_CACHE_BITS{1'b0}};
    end else begin
        probe_valid <= probe_enable;
        if (tag_write_enable)
            store_cache_tag[backend_index] <= write_tag;
        else if (probe_enable)
            probe_tag_entry <= store_cache_tag[backend_index];

        if (data_write_enable)
            store_cache_data[backend_index] <= store_wdata;
        else if (probe_enable)
            probe_data_entry <= store_cache_data[backend_index];

        if (probe_enable)
            probe_index_entry <= backend_index;
    end
end

`ifndef SYNTHESIS
always @(posedge clk) begin
    if (!reset && probe_enable && backend_write_enable)
        $fatal(1, "RecentStoreCache backend port read/write conflict");
end
`endif

endmodule

`default_nettype wire
