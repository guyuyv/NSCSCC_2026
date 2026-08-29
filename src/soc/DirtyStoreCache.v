`default_nettype none

module DirtyStoreCache #(
    parameter integer STORE_CACHE_BITS = 14
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        probe_enable,
    input  wire [STORE_CACHE_BITS-1:0] probe_index,
    output reg         probe_valid,
    output wire        probe_entry_valid,
    output wire        probe_dirty,
    output wire [ 2:0] probe_reuse_count,
    output reg  [STORE_CACHE_BITS-1:0] probe_index_q,
    output wire [19-STORE_CACHE_BITS-1:0] probe_tag,
    output wire [31:0] probe_data,
    input  wire        clear_write,
    input  wire [STORE_CACHE_BITS-1:0] clear_index,
    input  wire        store_write,
    input  wire [31:0] store_addr,
    input  wire [31:0] store_wdata,
    input  wire        store_dirty,
    input  wire [ 2:0] store_reuse_count
);

localparam integer STORE_CACHE_COUNT = (1 << STORE_CACHE_BITS);
localparam integer STORE_CACHE_TAG_BITS = 19 - STORE_CACHE_BITS;
localparam integer STORE_CACHE_TAG_ENTRY_BITS = 5 + STORE_CACHE_TAG_BITS;
localparam integer STORE_CACHE_ENTRY_BITS = 32 + STORE_CACHE_TAG_ENTRY_BITS;
localparam integer TAG_VALID_BIT = STORE_CACHE_ENTRY_BITS - 1;
localparam integer TAG_DIRTY_BIT = STORE_CACHE_ENTRY_BITS - 2;
localparam integer TAG_REUSE_MSB = STORE_CACHE_ENTRY_BITS - 3;
localparam integer TAG_REUSE_LSB = 32 + STORE_CACHE_TAG_BITS;

wire store_region = (store_addr[31:21] == 11'b00011100010);
wire store_write_enable = store_write;
wire [STORE_CACHE_BITS-1:0] store_index
    = store_addr[STORE_CACHE_BITS+1:2];
wire [STORE_CACHE_TAG_ENTRY_BITS-1:0] store_tag = {
    1'b1,
    store_dirty,
    store_reuse_count,
    store_addr[20:STORE_CACHE_BITS+2]
};
wire memory_write_enable = clear_write || store_write_enable;
wire [STORE_CACHE_BITS-1:0] memory_write_index
    = clear_write ? clear_index : store_index;
wire [STORE_CACHE_ENTRY_BITS-1:0] memory_write_data
    = clear_write ? {STORE_CACHE_ENTRY_BITS{1'b0}}
                  : {store_tag, store_wdata};
wire [STORE_CACHE_ENTRY_BITS-1:0] probe_entry;
reg memory_write_pending;
reg [STORE_CACHE_BITS-1:0] memory_write_index_q;
reg [STORE_CACHE_ENTRY_BITS-1:0] memory_write_data_q;

assign probe_entry_valid = probe_entry[TAG_VALID_BIT];
assign probe_dirty = probe_entry[TAG_DIRTY_BIT];
assign probe_reuse_count = probe_entry[TAG_REUSE_MSB:TAG_REUSE_LSB];
assign probe_tag = probe_entry[32+STORE_CACHE_TAG_BITS-1:32];
assign probe_data = probe_entry[31:0];

always @(posedge clk) begin
    if (reset) begin
        probe_valid <= 1'b0;
        probe_index_q <= {STORE_CACHE_BITS{1'b0}};
        memory_write_pending <= 1'b0;
        memory_write_index_q <= {STORE_CACHE_BITS{1'b0}};
        memory_write_data_q <= {STORE_CACHE_ENTRY_BITS{1'b0}};
    end else begin
        probe_valid <= probe_enable;
        if (probe_enable)
            probe_index_q <= probe_index;
        memory_write_pending <= memory_write_enable;
        if (memory_write_enable) begin
            memory_write_index_q <= memory_write_index;
            memory_write_data_q <= memory_write_data;
        end
    end
end

`ifdef SYNTHESIS
genvar bram_slice;
generate
    for (bram_slice = 0;
         bram_slice < STORE_CACHE_ENTRY_BITS / 2;
         bram_slice = bram_slice + 1) begin : generate_store_cache_bram
        wire [31:0] unused_doa;
        wire [31:0] dob;
        wire [ 3:0] unused_dopa;
        wire [ 3:0] unused_dopb;

        assign probe_entry[bram_slice*2 +: 2] = dob[1:0];

        RAMB36E1 #(
            .DOA_REG(0),
            .DOB_REG(0),
            .RAM_MODE("TDP"),
            .READ_WIDTH_A(2),
            .READ_WIDTH_B(2),
            .WRITE_MODE_A("READ_FIRST"),
            .WRITE_MODE_B("READ_FIRST"),
            .WRITE_WIDTH_A(2),
            .WRITE_WIDTH_B(2)
        ) store_cache_bram (
            .CASCADEOUTA       (),
            .CASCADEOUTB       (),
            .DBITERR           (),
            .DOADO             (unused_doa),
            .DOBDO             (dob),
            .DOPADOP           (unused_dopa),
            .DOPBDOP           (unused_dopb),
            .ECCPARITY         (),
            .RDADDRECC         (),
            .SBITERR           (),
            .ADDRARDADDR       ({1'b1, memory_write_index_q, 1'b1}),
            .ADDRBWRADDR       ({1'b1, probe_index, 1'b1}),
            .CASCADEINA        (1'b0),
            .CASCADEINB        (1'b0),
            .CLKARDCLK         (clk),
            .CLKBWRCLK         (clk),
            .DIADI             ({30'd0,
                                 memory_write_data_q[bram_slice*2 +: 2]}),
            .DIBDI             (32'd0),
            .DIPADIP           (4'd0),
            .DIPBDIP           (4'd0),
            .ENARDEN           (memory_write_pending),
            .ENBWREN           (probe_enable),
            .INJECTDBITERR     (1'b0),
            .INJECTSBITERR     (1'b0),
            .REGCEAREGCE       (1'b1),
            .REGCEB            (1'b1),
            .RSTRAMARSTRAM     (reset),
            .RSTRAMB           (reset),
            .RSTREGARSTREG     (reset),
            .RSTREGB           (reset),
            .WEA               ({4{memory_write_pending}}),
            .WEBWE             (8'd0)
        );
    end
endgenerate
`else
reg [STORE_CACHE_ENTRY_BITS-1:0]
    store_cache [0:STORE_CACHE_COUNT-1];
reg [STORE_CACHE_ENTRY_BITS-1:0] probe_entry_reg;

assign probe_entry = probe_entry_reg;

always @(posedge clk) begin
    if (reset) begin
        probe_entry_reg <= {STORE_CACHE_ENTRY_BITS{1'b0}};
    end else if (probe_enable) begin
        probe_entry_reg <= store_cache[probe_index];
    end

    if (memory_write_pending)
        store_cache[memory_write_index_q] <= memory_write_data_q;
end
`endif

`ifndef SYNTHESIS
always @(posedge clk) begin
    if (!reset && store_write && !store_region)
        $fatal(1, "DirtyStoreCache store outside cached region");
    if (!reset && probe_enable && memory_write_pending)
        $fatal(1, "DirtyStoreCache read/write conflict");
end
`endif

endmodule

`default_nettype wire
