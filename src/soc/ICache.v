`default_nettype none

module ICache (
    input  wire        clk,
    input  wire        reset,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    output wire [31:0] cpu_rdata,
    output wire        cpu_ready,

    output wire        memory_req,
    output wire [31:0] memory_addr,
    input  wire [31:0] memory_rdata,
    input  wire        memory_rsp_valid,

    input  wire        invalidate,
    input  wire [31:0] invalidate_addr,

    output reg  [31:0] hit_count,
    output reg  [31:0] miss_count
);

localparam STATE_IDLE = 1'b0;
localparam STATE_MISS = 1'b1;

reg        state;
reg [31:0] request_addr;
reg        refill_invalidated;
reg        refill_response_pending;

reg [255:0] valid_array;
(* ram_style = "distributed" *) reg [21:0] tag_array [0:255];
(* ram_style = "distributed" *) reg [31:0] data_array [0:255];

wire [7:0] cpu_index = cpu_addr[9:2];
wire [21:0] cpu_tag = cpu_addr[31:10];
wire [7:0] request_index = request_addr[9:2];
wire [21:0] request_tag = request_addr[31:10];
wire [7:0] invalidate_index = invalidate_addr[9:2];
wire [21:0] invalidate_tag = invalidate_addr[31:10];
wire invalidate_cache_line = invalidate
                           && valid_array[invalidate_index]
                           && (tag_array[invalidate_index] == invalidate_tag);
wire invalidate_cpu_word = invalidate
                           && (invalidate_addr[31:2] == cpu_addr[31:2]);
wire invalidate_request_word = invalidate
                               && (invalidate_addr[31:2] == request_addr[31:2]);
wire cache_hit = valid_array[cpu_index]
              && (tag_array[cpu_index] == cpu_tag)
              && !invalidate_cpu_word;
assign cpu_rdata = (state == STATE_IDLE) ? data_array[cpu_index] : memory_rdata;
assign cpu_ready = refill_response_pending
                || ((state == STATE_IDLE) && cpu_req && cache_hit);
assign memory_req = (state == STATE_MISS);
assign memory_addr = request_addr;

always @(posedge clk) begin
    if (reset) begin
        state                <= STATE_IDLE;
        request_addr         <= 32'd0;
        refill_invalidated   <= 1'b0;
        refill_response_pending <= 1'b0;
        valid_array          <= 256'd0;
        hit_count            <= 32'd0;
        miss_count           <= 32'd0;
    end else begin
        refill_response_pending <= 1'b0;

        if (invalidate_cache_line)
            valid_array[invalidate_index] <= 1'b0;

        case (state)
            STATE_IDLE: begin
                request_addr <= cpu_addr;
                if (cpu_req) begin
                    if (cache_hit) begin
                        hit_count <= hit_count + 32'd1;
                    end else begin
                        refill_invalidated <= 1'b0;
                        miss_count         <= miss_count + 32'd1;
                        state              <= STATE_MISS;
                    end
                end
            end

            STATE_MISS: begin
                if (invalidate_request_word)
                    refill_invalidated <= 1'b1;

                if (memory_rsp_valid) begin
                    if (refill_invalidated || invalidate_request_word) begin
                        refill_invalidated <= 1'b0;
                    end else begin
                        valid_array[request_index] <= 1'b1;
                        tag_array[request_index]   <= request_tag;
                        data_array[request_index]  <= memory_rdata;
                        refill_response_pending   <= 1'b1;
                    end
                    state <= STATE_IDLE;
                end
            end

            default: state <= STATE_IDLE;
        endcase
    end
end

`ifdef VERILATOR
final begin
    $display("[PERF] icache_hit=%0d icache_miss=%0d", hit_count, miss_count);
end
`endif

endmodule

`default_nettype wire
