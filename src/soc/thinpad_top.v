`default_nettype none

module thinpad_top #(
    parameter integer CPU_CLOCK_HZ = 133000000,
    parameter real CPU_CLKFB_MULTIPLY = 16.625,
    parameter real CPU_CLKOUT_DIVIDE = 6.250,
    parameter integer SRAM_READ_WAIT_CYCLES = 3,
    parameter integer ENABLE_DCACHE = 1,
    parameter integer ENABLE_DIRECT_DATA_CHAIN = 0,
    parameter integer ENABLE_DIRECT_DATA_RESPONSE = 1,
    parameter integer ENABLE_ORDERED_STORE = 1
) (
    input wire clk_50M,
    input wire clk_11M0592,

    input wire clock_btn,
    input wire reset_btn,

    input  wire [ 3:0] touch_btn,
    input  wire [31:0] dip_sw,
    output wire [15:0] leds,
    output wire [ 7:0] dpy0,
    output wire [ 7:0] dpy1,

    inout  wire [31:0] base_ram_data,
    output wire [19:0] base_ram_addr,
    output wire [ 3:0] base_ram_be_n,
    output wire        base_ram_ce_n,
    output wire        base_ram_oe_n,
    output wire        base_ram_we_n,

    inout  wire [31:0] ext_ram_data,
    output wire [19:0] ext_ram_addr,
    output wire [ 3:0] ext_ram_be_n,
    output wire        ext_ram_ce_n,
    output wire        ext_ram_oe_n,
    output wire        ext_ram_we_n,

    output wire txd,
    input  wire rxd,

    output wire [22:0] flash_a,
    inout  wire [15:0] flash_d,
    output wire        flash_rp_n,
    output wire        flash_vpen,
    output wire        flash_ce_n,
    output wire        flash_oe_n,
    output wire        flash_we_n,
    output wire        flash_byte_n,

    output wire [2:0] video_red,
    output wire [2:0] video_green,
    output wire [1:0] video_blue,
    output wire       video_hsync,
    output wire       video_vsync,
    output wire       video_clk,
    output wire       video_de
);

wire clk_cpu;
wire pll_locked;
localparam USE_BOOSTED_CLOCK = (CPU_CLOCK_HZ != 50000000);

CPUClock #(
    .BYPASS            (!USE_BOOSTED_CLOCK),
    .FEEDBACK_MULTIPLY (CPU_CLKFB_MULTIPLY),
    .OUTPUT_DIVIDE     (CPU_CLKOUT_DIVIDE)
) cpu_clock (
    .clk_in (clk_50M),
    .reset  (reset_btn),
    .clk_out(clk_cpu),
    .locked (pll_locked)
);

reg [1:0] reset_sync;
(* keep = "true" *) reg [7:0] rf_reset_sync_0;
(* keep = "true" *) reg [7:0] rf_reset_sync_1;
always @(posedge clk_cpu) begin
    if (!pll_locked) begin
        reset_sync <= 2'b11;
        rf_reset_sync_0 <= 8'hff;
        rf_reset_sync_1 <= 8'hff;
    end else begin
        reset_sync <= {reset_sync[0], 1'b0};
        rf_reset_sync_0 <= 8'h00;
        rf_reset_sync_1 <= rf_reset_sync_0;
    end
end
wire cpu_reset = reset_sync[1];

reg cache_reset;
always @(posedge clk_cpu) begin
    if (cpu_reset)
        cache_reset <= 1'b1;
    else
        cache_reset <= 1'b0;
end

wire        cpu_inst_req;
wire [31:0] cpu_inst_addr;
wire [31:0] cpu_inst_rdata;
wire        cpu_inst_ready;
wire        cached_inst_req;
wire [31:0] cached_inst_addr;
wire [31:0] cached_inst_rdata;
wire        cached_inst_ready;
wire        cpu_data_req;
wire        cpu_data_we;
wire [ 3:0] cpu_data_wstrb;
wire [ 2:0] cpu_data_size;
wire [31:0] cpu_data_addr;
wire [31:0] cpu_data_wdata;
wire [31:0] cpu_data_rdata;
wire        cpu_data_ready;
wire        cpu_data_lookup_req;
wire [31:0] cpu_data_lookup_addr;
wire        cpu_store_req;
wire [ 3:0] cpu_store_wstrb;
wire [ 2:0] cpu_store_size;
wire [31:0] cpu_store_addr;
wire [31:0] cpu_store_wdata;
wire        cpu_store_dirty_allowed;
wire        cpu_store_accept;
wire        cpu_store_complete;
wire        store_buffer_invalidate;
wire [31:0] store_buffer_invalidate_addr;
wire [ 3:0] store_buffer_invalidate_wstrb;
wire [31:0] store_buffer_invalidate_wdata;
wire [31:0] debug_pc;
wire [ 2:0] debug_state;
wire [31:0] perf_cycle_count;
wire [31:0] perf_retired_count;
wire [31:0] perf_fetch_wait_count;
wire [31:0] perf_load_wait_count;
wire [31:0] perf_store_wait_count;
wire [31:0] perf_load_use_count;
wire [31:0] perf_control_flush_count;
wire [31:0] perf_multiply_count;
wire [31:0] perf_store_buffer_busy_count;

CPU #(
    .ENABLE_ORDERED_STORE(ENABLE_ORDERED_STORE)
) cpu(
    .clk         (clk_cpu),
    .reset       (cpu_reset),
    .rf_reset    (rf_reset_sync_1),
    .inst_req    (cpu_inst_req),
    .inst_addr   (cpu_inst_addr),
    .inst_rdata  (cpu_inst_rdata),
    .inst_ready  (cpu_inst_ready),
    .data_req    (cpu_data_req),
    .data_we     (cpu_data_we),
    .data_wstrb  (cpu_data_wstrb),
    .data_size   (cpu_data_size),
    .data_addr   (cpu_data_addr),
    .data_wdata  (cpu_data_wdata),
    .data_rdata  (cpu_data_rdata),
    .data_ready  (cpu_data_ready),
    .data_lookup_req (cpu_data_lookup_req),
    .data_lookup_addr(cpu_data_lookup_addr),
    .store_req   (cpu_store_req),
    .store_wstrb (cpu_store_wstrb),
    .store_size  (cpu_store_size),
    .store_addr  (cpu_store_addr),
    .store_wdata (cpu_store_wdata),
    .store_dirty_allowed(cpu_store_dirty_allowed),
    .store_accept(cpu_store_accept),
    .store_complete(cpu_store_complete),
    .store_buffer_invalidate      (store_buffer_invalidate),
    .store_buffer_invalidate_addr (store_buffer_invalidate_addr),
    .store_buffer_invalidate_wstrb(store_buffer_invalidate_wstrb),
    .store_buffer_invalidate_wdata(store_buffer_invalidate_wdata),
    .debug_pc                 (debug_pc),
    .debug_state              (debug_state),
    .perf_cycle_count         (perf_cycle_count),
    .perf_retired_count       (perf_retired_count),
    .perf_fetch_wait_count    (perf_fetch_wait_count),
    .perf_load_wait_count     (perf_load_wait_count),
    .perf_store_wait_count    (perf_store_wait_count),
    .perf_load_use_count      (perf_load_use_count),
    .perf_control_flush_count (perf_control_flush_count),
    .perf_multiply_count      (perf_multiply_count),
    .perf_store_buffer_busy_count(perf_store_buffer_busy_count)
);

wire [31:0] icache_hit_count;
wire [31:0] icache_miss_count;

ICache instruction_cache (
    .clk             (clk_cpu),
    .reset           (cache_reset),
    .cpu_req         (cpu_inst_req),
    .cpu_addr        (cpu_inst_addr),
    .cpu_rdata       (cpu_inst_rdata),
    .cpu_ready       (cpu_inst_ready),
    .memory_req      (cached_inst_req),
    .memory_addr     (cached_inst_addr),
    .memory_rdata    (cached_inst_rdata),
    .memory_rsp_valid(cached_inst_ready),
    .invalidate      (store_buffer_invalidate),
    .invalidate_addr (store_buffer_invalidate_addr),
    .hit_count       (icache_hit_count),
    .miss_count      (icache_miss_count)
);

wire data_sram_hit = (cpu_data_addr[31:23] == 9'h038);
wire lookup_sram_hit = (cpu_data_lookup_addr[31:23] == 9'h038);
wire uart_address_hit = (cpu_data_addr[31:20] == 12'h1f0);
wire uart_read;
wire uart_write;
wire [7:0] uart_read_data;
wire [31:0] sram_data_rdata;
wire        sram_data_ready;
wire        sram_data_rsp_valid;
wire        sram_inst_rsp_valid;
wire        sram_store_rsp_valid;
wire        sram_store_accept;
wire        sram_store_issue_ready;
wire [31:0] cache_data_rdata;
wire        cache_data_ready;
wire        cache_store_accept;
wire        cache_store_complete;
wire        cache_mem_req;
wire        cache_mem_we;
wire [ 3:0] cache_mem_wstrb;
wire [31:0] cache_mem_addr;
wire [31:0] cache_mem_wdata;
wire [31:0] cache_mem_rdata;
wire        cache_mem_ready;
wire        cache_mem_store_req;
wire [ 3:0] cache_mem_store_wstrb;
wire [31:0] cache_mem_store_addr;
wire [31:0] cache_mem_store_wdata;
wire        cache_mem_store_accept;
wire        cache_mem_store_ready;
wire        cache_mem_request_pending;
wire        cache_mem_we_q;
wire        cache_mem_ext_q;
wire [19:0] cache_mem_word_addr_q;
wire [19:0] cache_mem_word_addr_base_q;
wire [ 3:0] cache_mem_be_n_q;
wire [31:0] cache_mem_wdata_q;
wire        cache_mem_response_q;
wire [31:0] cache_mem_response_rdata_q;
reg         cache_flush_req;
wire        cache_flush_done;
reg         direct_flush_pending;
reg         direct_flush_pass;

assign cache_mem_rdata = ENABLE_DIRECT_DATA_RESPONSE
                       ? sram_data_rdata : cache_mem_response_rdata_q;
assign cache_mem_ready = ENABLE_DIRECT_DATA_RESPONSE
                       ? (cache_mem_request_pending && !cache_mem_we_q
                       && sram_data_rsp_valid)
                       : cache_mem_response_q;
assign sram_data_ready = sram_data_rsp_valid;
assign cached_inst_ready = sram_inst_rsp_valid;

SRAMRequestRegister cache_request_register (
    .clk             (clk_cpu),
    .reset           (cache_reset || !ENABLE_DCACHE),
    .request         (cache_mem_req),
    .request_we      (cache_mem_we),
    .request_wstrb   (cache_mem_wstrb),
    .request_addr    (cache_mem_addr),
    .request_wdata   (cache_mem_wdata),
    .response        (sram_data_rsp_valid),
    .response_rdata  (sram_data_rdata),
    .request_pending (cache_mem_request_pending),
    .request_we_q    (cache_mem_we_q),
    .request_ext_q   (cache_mem_ext_q),
    .request_word_addr_q(cache_mem_word_addr_q),
    .request_word_addr_base_q(cache_mem_word_addr_base_q),
    .request_be_n_q  (cache_mem_be_n_q),
    .request_wdata_q (cache_mem_wdata_q),
    .response_q      (cache_mem_response_q),
    .response_rdata_q(cache_mem_response_rdata_q)
);

DCache #(
    .SET_BITS(11),
    .ENABLE_INDEX_PERMUTE(1),
    .STORE_CACHE_BITS(16),
    .DIRTY_STORE_CACHE_BITS(14),
    .ENABLE_ORDERED_STORE(ENABLE_ORDERED_STORE)
) data_cache (
    .clk              (clk_cpu),
    .reset            (cache_reset),
    .flush_req        (cache_flush_req),
    .flush_done       (cache_flush_done),
    .lookup_req       (ENABLE_DCACHE && cpu_data_lookup_req
                    && lookup_sram_hit),
    .lookup_addr      (cpu_data_lookup_addr),
    .invalidate       (store_buffer_invalidate),
    .invalidate_addr  (store_buffer_invalidate_addr),
    .invalidate_wstrb (store_buffer_invalidate_wstrb),
    .invalidate_wdata (store_buffer_invalidate_wdata),
    .cpu_req          (ENABLE_DCACHE && cpu_data_req && data_sram_hit),
    .cpu_we           (cpu_data_we),
    .cpu_wstrb        (cpu_data_wstrb),
    .cpu_addr         (cpu_data_addr),
    .cpu_wdata        (cpu_data_wdata),
    .cpu_rdata        (cache_data_rdata),
    .cpu_ready        (cache_data_ready),
    .store_req        (ENABLE_DCACHE && cpu_store_req),
    .store_wstrb      (cpu_store_wstrb),
    .store_addr       (cpu_store_addr),
    .store_wdata      (cpu_store_wdata),
    .store_dirty_allowed(ENABLE_DCACHE && cpu_store_dirty_allowed),
    .store_accept     (cache_store_accept),
    .store_complete   (cache_store_complete),
    .mem_req          (cache_mem_req),
    .mem_we           (cache_mem_we),
    .mem_wstrb        (cache_mem_wstrb),
    .mem_addr         (cache_mem_addr),
    .mem_wdata        (cache_mem_wdata),
    .mem_rdata        (cache_mem_rdata),
    .mem_ready        (cache_mem_ready),
    .mem_store_req    (cache_mem_store_req),
    .mem_store_wstrb  (cache_mem_store_wstrb),
    .mem_store_addr   (cache_mem_store_addr),
    .mem_store_wdata  (cache_mem_store_wdata),
    .mem_store_accept (cache_mem_store_accept),
    .mem_store_ready  (cache_mem_store_ready)
);

always @(posedge clk_cpu) begin
    if (cpu_reset || !ENABLE_DCACHE) begin
        cache_flush_req <= 1'b0;
        direct_flush_pending <= 1'b0;
        direct_flush_pass <= 1'b0;
    end else begin
        cache_flush_req <= 1'b0;
        if (!cpu_data_req || data_sram_hit || !cpu_data_we) begin
            direct_flush_pending <= 1'b0;
            direct_flush_pass <= 1'b0;
        end else if (!direct_flush_pending && !direct_flush_pass) begin
            cache_flush_req <= 1'b1;
            direct_flush_pending <= 1'b1;
        end else if (direct_flush_pending && cache_flush_done) begin
            direct_flush_pending <= 1'b0;
            direct_flush_pass <= 1'b1;
        end
    end
end

SRAMController #(
    .READ_WAIT_CYCLES   (USE_BOOSTED_CLOCK ? SRAM_READ_WAIT_CYCLES : 1),
    .WRITE_PULSE_CYCLES(2),
    .WRITE_HOLD_CYCLES (1),
    .ENABLE_DIRECT_DATA_CHAIN(ENABLE_DIRECT_DATA_CHAIN),
    .ENABLE_SPLIT_DATA_ADDR(ENABLE_DCACHE)
) sram_controller (
    .clk           (clk_cpu),
    .reset         (cpu_reset),
    .inst_req      (cached_inst_req),
    .inst_addr     (cached_inst_addr),
    .inst_rdata    (cached_inst_rdata),
    .inst_rsp_valid(sram_inst_rsp_valid),
    .data_req      (ENABLE_DCACHE ? cache_mem_request_pending
                                  : (cpu_data_req && data_sram_hit)),
    .data_we       (ENABLE_DCACHE ? cache_mem_we_q : cpu_data_we),
    .data_ext      (ENABLE_DCACHE ? cache_mem_ext_q : cpu_data_addr[22]),
    .data_addr     (ENABLE_DCACHE ? cache_mem_word_addr_q
                                  : cpu_data_addr[21:2]),
    .data_addr_base(ENABLE_DCACHE ? cache_mem_word_addr_base_q
                                  : cpu_data_addr[21:2]),
    .data_be_n     (ENABLE_DCACHE ? cache_mem_be_n_q
                                  : (cpu_data_we ? ~cpu_data_wstrb
                                                 : 4'b0000)),
    .data_wdata    (ENABLE_DCACHE ? cache_mem_wdata_q : cpu_data_wdata),
    .data_rdata    (sram_data_rdata),
    .data_rsp_valid(sram_data_rsp_valid),
    .store_req     (ENABLE_DCACHE ? cache_mem_store_req : cpu_store_req),
    .store_wstrb   (ENABLE_DCACHE ? cache_mem_store_wstrb
                                  : cpu_store_wstrb),
    .store_addr    (ENABLE_DCACHE ? cache_mem_store_addr : cpu_store_addr),
    .store_wdata   (ENABLE_DCACHE ? cache_mem_store_wdata : cpu_store_wdata),
    .store_accept  (sram_store_accept),
    .store_issue_ready(sram_store_issue_ready),
    .store_rsp_valid(sram_store_rsp_valid),
    .base_ram_data (base_ram_data),
    .base_ram_addr (base_ram_addr),
    .base_ram_be_n (base_ram_be_n),
    .base_ram_ce_n (base_ram_ce_n),
    .base_ram_oe_n (base_ram_oe_n),
    .base_ram_we_n (base_ram_we_n),
    .ext_ram_data  (ext_ram_data),
    .ext_ram_addr  (ext_ram_addr),
    .ext_ram_be_n  (ext_ram_be_n),
    .ext_ram_ce_n  (ext_ram_ce_n),
    .ext_ram_oe_n  (ext_ram_oe_n),
    .ext_ram_we_n  (ext_ram_we_n)
);

assign cache_mem_store_accept = sram_store_issue_ready;
assign cache_mem_store_ready = sram_store_rsp_valid;

assign uart_read = cpu_data_req && uart_address_hit && !cpu_data_we;
assign uart_write = cpu_data_req && uart_address_hit && cpu_data_we
                 && (!ENABLE_DCACHE || direct_flush_pass);
assign cpu_data_rdata = uart_read ? {4{uart_read_data}}
                                  : (ENABLE_DCACHE ? cache_data_rdata
                                                   : sram_data_rdata);
assign cpu_data_ready = data_sram_hit
                      ? (ENABLE_DCACHE ? cache_data_ready : sram_data_ready)
                      : (cpu_data_req && (!cpu_data_we
                                      || !ENABLE_DCACHE || direct_flush_pass));
assign cpu_store_accept = ENABLE_DCACHE ? cache_store_accept
                        : (ENABLE_ORDERED_STORE != 0)
                        ? sram_store_accept : cache_mem_store_ready;
assign cpu_store_complete = ENABLE_DCACHE ? cache_store_complete
                                          : cache_mem_store_ready;

simple_uart #(
    .CLOCK_HZ(CPU_CLOCK_HZ),
    .BAUD(115200)
) uart (
    .clk        (clk_cpu),
    .reset      (cpu_reset),
    .write_en   (uart_write),
    .read_en    (uart_read),
    .addr       (cpu_data_addr[2:0]),
    .write_data (cpu_data_wdata[7:0]),
    .read_data  (uart_read_data),
    .txd        (txd),
    .rxd        (rxd)
);

assign dpy0 = 8'hff;
assign dpy1 = 8'hff;
assign leds = debug_pc[17:2];

assign flash_a = 23'd0;
assign flash_d = 16'bz;
assign flash_rp_n = 1'b1;
assign flash_vpen = 1'b0;
assign flash_ce_n = 1'b1;
assign flash_oe_n = 1'b1;
assign flash_we_n = 1'b1;
assign flash_byte_n = 1'b1;

assign video_red = 3'd0;
assign video_green = 3'd0;
assign video_blue = 2'd0;
assign video_hsync = 1'b0;
assign video_vsync = 1'b0;
assign video_clk = clk_50M;
assign video_de = 1'b0;

wire unused_inputs = clk_11M0592 ^ clock_btn
                   ^ ^touch_btn ^ ^dip_sw ^ ^cpu_data_size ^ ^cpu_store_size
                   ^ ^debug_state
                   ^ ^icache_hit_count ^ ^icache_miss_count
                   ^ ^perf_cycle_count ^ ^perf_retired_count
                   ^ ^perf_fetch_wait_count ^ ^perf_load_wait_count
                   ^ ^perf_store_wait_count ^ ^perf_load_use_count
                   ^ ^perf_control_flush_count ^ ^perf_multiply_count
                   ^ ^perf_store_buffer_busy_count;

endmodule

`default_nettype wire
