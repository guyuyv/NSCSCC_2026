`default_nettype none

module SRAMRequestRegister (
    input  wire        clk,
    input  wire        reset,
    input  wire        request,
    input  wire        request_we,
    input  wire [ 3:0] request_wstrb,
    input  wire [31:0] request_addr,
    input  wire [31:0] request_wdata,
    input  wire        response,
    input  wire [31:0] response_rdata,
    output reg         request_pending,
    output reg         request_we_q,
    output reg         request_ext_q,
    output reg  [19:0] request_word_addr_q,
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *)
    output reg  [19:0] request_word_addr_base_q,
    output reg  [ 3:0] request_be_n_q,
    output reg  [31:0] request_wdata_q,
    output reg         response_q,
    output reg  [31:0] response_rdata_q
);

always @(posedge clk) begin
    if (reset) begin
        request_pending <= 1'b0;
        request_we_q    <= 1'b0;
        request_ext_q   <= 1'b0;
        request_word_addr_q <= 20'd0;
        request_word_addr_base_q <= 20'd0;
        request_be_n_q  <= 4'b1111;
        request_wdata_q <= 32'd0;
        response_q      <= 1'b0;
        response_rdata_q <= 32'd0;
    end else if (response) begin
        request_pending <= 1'b0;
        response_q      <= 1'b1;
        response_rdata_q <= response_rdata;
    end else if (response_q) begin
        response_q <= 1'b0;
    end else if (!request_pending && request) begin
        request_pending <= 1'b1;
        request_we_q    <= request_we;
        request_ext_q   <= request_addr[22];
        request_word_addr_q <= request_addr[21:2];
        request_word_addr_base_q <= request_addr[21:2];
        request_be_n_q  <= request_we ? ~request_wstrb : 4'b0000;
        request_wdata_q <= request_wdata;
    end
end

`ifndef SYNTHESIS
wire perf_request_accept = !response && !response_q
                         && !request_pending && request;
reg [31:0] perf_cycle_count;
reg [31:0] perf_request_accept_count;
reg [31:0] perf_raw_response_count;
reg [31:0] perf_registered_response_count;
reg [31:0] perf_raw_latency_sum;
reg [31:0] perf_raw_latency_min;
reg [31:0] perf_raw_latency_max;
reg [31:0] perf_request_start_cycle;
reg        perf_request_active;
reg        perf_raw_response_q;
reg [31:0] perf_raw_to_registered_count;

always @(posedge clk) begin
    if (reset) begin
        perf_cycle_count <= 32'd0;
        perf_request_accept_count <= 32'd0;
        perf_raw_response_count <= 32'd0;
        perf_registered_response_count <= 32'd0;
        perf_raw_latency_sum <= 32'd0;
        perf_raw_latency_min <= 32'hffffffff;
        perf_raw_latency_max <= 32'd0;
        perf_request_start_cycle <= 32'd0;
        perf_request_active <= 1'b0;
        perf_raw_response_q <= 1'b0;
        perf_raw_to_registered_count <= 32'd0;
    end else begin
        perf_cycle_count <= perf_cycle_count + 32'd1;
        perf_raw_response_q <= response;
        if (perf_request_accept) begin
            perf_request_accept_count <= perf_request_accept_count + 32'd1;
            perf_request_start_cycle <= perf_cycle_count;
            perf_request_active <= 1'b1;
        end
        if (response) begin
            perf_raw_response_count <= perf_raw_response_count + 32'd1;
            perf_request_active <= 1'b0;
            if (perf_request_active) begin
                perf_raw_latency_sum <= perf_raw_latency_sum
                                      + (perf_cycle_count
                                         - perf_request_start_cycle);
                if ((perf_cycle_count - perf_request_start_cycle)
                        < perf_raw_latency_min)
                    perf_raw_latency_min <= perf_cycle_count
                                          - perf_request_start_cycle;
                if ((perf_cycle_count - perf_request_start_cycle)
                        > perf_raw_latency_max)
                    perf_raw_latency_max <= perf_cycle_count
                                          - perf_request_start_cycle;
            end
        end
        if (response_q)
            perf_registered_response_count
                <= perf_registered_response_count + 32'd1;
        if (response_q && perf_raw_response_q)
            perf_raw_to_registered_count
                <= perf_raw_to_registered_count + 32'd1;
    end
end

final begin
    $display("[SRAM_REQUEST] accepts=%0d raw=%0d registered=%0d raw_to_registered_1cycle=%0d raw_latency_sum=%0d raw_latency_min=%0d raw_latency_max=%0d active=%0d",
             perf_request_accept_count, perf_raw_response_count,
             perf_registered_response_count,
             perf_raw_to_registered_count, perf_raw_latency_sum,
             perf_raw_response_count == 0 ? 0 : perf_raw_latency_min,
             perf_raw_latency_max, perf_request_active);
end
`endif

endmodule

module SRAMController #(
    parameter [7:0] READ_WAIT_CYCLES = 8'd1,
    parameter [7:0] WRITE_PULSE_CYCLES = 8'd1,
    parameter [7:0] WRITE_HOLD_CYCLES = 8'd1,
    parameter integer ENABLE_DIRECT_DATA_CHAIN = 1'b0,
    parameter integer ENABLE_SPLIT_DATA_ADDR = 1'b0
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        inst_req,
    input  wire [31:0] inst_addr,
    output wire [31:0] inst_rdata,
    output wire        inst_rsp_valid,

    input  wire        data_req,
    input  wire        data_we,
    input  wire        data_ext,
    input  wire [19:0] data_addr,
    input  wire [19:0] data_addr_base,
    input  wire [ 3:0] data_be_n,
    input  wire [31:0] data_wdata,
    output wire [31:0] data_rdata,
    output wire        data_rsp_valid,

    input  wire        store_req,
    input  wire [ 3:0] store_wstrb,
    input  wire [31:0] store_addr,
    input  wire [31:0] store_wdata,
    output wire        store_accept,
    output wire        store_issue_ready,
    output wire        store_rsp_valid,

    inout  wire [31:0] base_ram_data,
    (* KEEP = "TRUE" *) output wire [19:0] base_ram_addr,
    (* KEEP = "TRUE" *) output wire [ 3:0] base_ram_be_n,
    (* KEEP = "TRUE" *) output wire        base_ram_ce_n,
    (* KEEP = "TRUE" *) output wire        base_ram_oe_n,
    (* KEEP = "TRUE" *) output wire        base_ram_we_n,

    inout  wire [31:0] ext_ram_data,
    (* KEEP = "TRUE" *) output wire [19:0] ext_ram_addr,
    (* KEEP = "TRUE" *) output wire [ 3:0] ext_ram_be_n,
    (* KEEP = "TRUE" *) output wire        ext_ram_ce_n,
    (* KEEP = "TRUE" *) output wire        ext_ram_oe_n,
    (* KEEP = "TRUE" *) output wire        ext_ram_we_n
);

wire inst_ext = inst_addr[22];
wire store_ext = store_addr[22];
wire [19:0] base_data_addr = ENABLE_SPLIT_DATA_ADDR
                           ? data_addr_base : data_addr;

wire [31:0] base_inst_rdata;
wire [31:0] ext_inst_rdata;
wire        base_inst_ready;
wire        ext_inst_ready;
wire [31:0] base_data_rdata;
wire [31:0] ext_data_rdata;
wire        base_data_ready;
wire        ext_data_ready;
wire        base_store_ready;
wire        ext_store_ready;
wire        base_store_accept;
wire        ext_store_accept;
wire        base_store_slot_valid;
wire        ext_store_slot_valid;
wire        base_store_launch;
wire        ext_store_launch;
reg         store_active;

wire store_launch = base_store_launch || ext_store_launch;
wire store_complete = base_store_ready || ext_store_ready;
wire store_slot_valid = base_store_slot_valid || ext_store_slot_valid;
wire base_store_launch_enable = !store_active && base_store_slot_valid;
wire ext_store_launch_enable = !store_active && !base_store_slot_valid
                            && ext_store_slot_valid;
wire store_slot_pop = base_store_launch || ext_store_launch;
wire store_slot_ready = !store_slot_valid || store_slot_pop;
wire base_store_req = store_req && !store_ext && store_slot_ready;
wire ext_store_req = store_req && store_ext && store_slot_ready;

assign inst_rdata = inst_ext ? ext_inst_rdata : base_inst_rdata;
assign inst_rsp_valid = base_inst_ready || ext_inst_ready;
assign data_rdata = data_ext ? ext_data_rdata : base_data_rdata;
assign data_rsp_valid = base_data_ready || ext_data_ready;
assign store_accept = base_store_accept || ext_store_accept;
assign store_issue_ready = !reset && store_slot_ready;
assign store_rsp_valid = store_complete;

always @(posedge clk) begin
    if (reset) begin
        store_active <= 1'b0;
    end else begin
        case ({store_launch, store_complete})
            2'b10, 2'b11: store_active <= 1'b1;
            2'b01:        store_active <= 1'b0;
            default:      store_active <= store_active;
        endcase
    end
end

SRAMBankController #(
    .BANK_ID           (0),
    .READ_WAIT_CYCLES  (READ_WAIT_CYCLES),
    .WRITE_PULSE_CYCLES(WRITE_PULSE_CYCLES),
    .WRITE_HOLD_CYCLES (WRITE_HOLD_CYCLES),
    .ENABLE_DIRECT_DATA_CHAIN(ENABLE_DIRECT_DATA_CHAIN)
) base_bank (
    .clk        (clk),
    .reset      (reset),
    .inst_req   (inst_req && !inst_ext),
    .inst_addr  (inst_addr[21:2]),
    .inst_rdata (base_inst_rdata),
    .inst_ready (base_inst_ready),
    .data_req   (data_req && !data_ext),
    .data_we    (data_we),
    .data_be_n  (data_be_n),
    .data_addr  (base_data_addr),
    .data_wdata (data_wdata),
    .data_rdata (base_data_rdata),
    .data_ready (base_data_ready),
    .store_req  (base_store_req),
    .store_wstrb(store_wstrb),
    .store_addr (store_addr[21:2]),
    .store_wdata(store_wdata),
    .store_launch_enable(base_store_launch_enable),
    .store_slot_valid(base_store_slot_valid),
    .store_launch(base_store_launch),
    .store_accept(base_store_accept),
    .store_ready(base_store_ready),
    .ram_data   (base_ram_data),
    .ram_addr   (base_ram_addr),
    .ram_be_n   (base_ram_be_n),
    .ram_ce_n   (base_ram_ce_n),
    .ram_oe_n   (base_ram_oe_n),
    .ram_we_n   (base_ram_we_n)
);

SRAMBankController #(
    .BANK_ID           (1),
    .READ_WAIT_CYCLES  (READ_WAIT_CYCLES),
    .WRITE_PULSE_CYCLES(WRITE_PULSE_CYCLES),
    .WRITE_HOLD_CYCLES (WRITE_HOLD_CYCLES),
    .ENABLE_DIRECT_DATA_CHAIN(ENABLE_DIRECT_DATA_CHAIN)
) ext_bank (
    .clk        (clk),
    .reset      (reset),
    .inst_req   (inst_req && inst_ext),
    .inst_addr  (inst_addr[21:2]),
    .inst_rdata (ext_inst_rdata),
    .inst_ready (ext_inst_ready),
    .data_req   (data_req && data_ext),
    .data_we    (data_we),
    .data_be_n  (data_be_n),
    .data_addr  (data_addr),
    .data_wdata (data_wdata),
    .data_rdata (ext_data_rdata),
    .data_ready (ext_data_ready),
    .store_req  (ext_store_req),
    .store_wstrb(store_wstrb),
    .store_addr (store_addr[21:2]),
    .store_wdata(store_wdata),
    .store_launch_enable(ext_store_launch_enable),
    .store_slot_valid(ext_store_slot_valid),
    .store_launch(ext_store_launch),
    .store_accept(ext_store_accept),
    .store_ready(ext_store_ready),
    .ram_data   (ext_ram_data),
    .ram_addr   (ext_ram_addr),
    .ram_be_n   (ext_ram_be_n),
    .ram_ce_n   (ext_ram_ce_n),
    .ram_oe_n   (ext_ram_oe_n),
    .ram_we_n   (ext_ram_we_n)
);

`ifndef SYNTHESIS
always @(posedge clk) begin
    if (!reset && (store_accept != (store_req && store_issue_ready)))
        $fatal(1, "SRAM store ready/fire contract mismatch");
end
`endif

endmodule

module SRAMBankController #(
    parameter integer BANK_ID = 0,
    parameter [7:0] READ_WAIT_CYCLES = 8'd1,
    parameter [7:0] WRITE_PULSE_CYCLES = 8'd1,
    parameter [7:0] WRITE_HOLD_CYCLES = 8'd1,
    parameter integer ENABLE_DIRECT_DATA_CHAIN = 1'b0
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        inst_req,
    input  wire [19:0] inst_addr,
    output wire [31:0] inst_rdata,
    output wire        inst_ready,

    input  wire        data_req,
    input  wire        data_we,
    input  wire [ 3:0] data_be_n,
    input  wire [19:0] data_addr,
    input  wire [31:0] data_wdata,
    output wire [31:0] data_rdata,
    output wire        data_ready,

    input  wire        store_req,
    input  wire [ 3:0] store_wstrb,
    input  wire [19:0] store_addr,
    input  wire [31:0] store_wdata,
    input  wire        store_launch_enable,
    output wire        store_slot_valid,
    output wire        store_launch,
    output wire        store_accept,
    output wire        store_ready,

    inout  wire [31:0] ram_data,
    (* IOB = "TRUE" *) output reg [19:0] ram_addr,
    (* IOB = "TRUE" *) output reg [ 3:0] ram_be_n,
    (* IOB = "TRUE" *) output reg        ram_ce_n,
    (* IOB = "TRUE" *) output reg        ram_oe_n,
    (* IOB = "TRUE" *) output reg        ram_we_n
);

localparam [4:0] STATE_IDLE        = 5'b00001;
localparam [4:0] STATE_READ        = 5'b00010;
localparam [4:0] STATE_WRITE_SETUP = 5'b00100;
localparam [4:0] STATE_WRITE_PULSE = 5'b01000;
localparam [4:0] STATE_WRITE_HOLD  = 5'b10000;

localparam [1:0] REQUEST_INST  = 2'd0;
localparam [1:0] REQUEST_DATA  = 2'd1;
localparam [1:0] REQUEST_STORE = 2'd2;
localparam [1:0] REQUEST_PREFETCH = 2'd3;

(* fsm_encoding = "one_hot" *) reg [4:0] state;
reg [7:0] wait_counter;
reg [1:0] request_source;
reg       pending_valid;
reg [1:0] pending_source;
reg       pending_write;
reg [19:0] pending_addr;
reg [ 3:0] pending_be_n;
reg [31:0] pending_wdata;
reg        store_launch_valid;
reg [19:0] store_launch_addr;
reg [ 3:0] store_launch_be_n;
reg [31:0] store_launch_wdata;
reg        prefetch_valid;
reg [19:0] prefetch_addr;
reg [31:0] prefetch_data;
reg        last_data_read_valid;
reg [19:0] last_data_read_addr;
reg [19:0] active_addr;
(* IOB = "TRUE" *) reg [31:0] ram_wdata;
(* IOB = "TRUE" *) reg        write_drive;

wire request_read = state[1];
wire request_write_pulse = state[3];
wire request_write_hold = state[4];
wire read_complete = request_read && (wait_counter <= 8'd1);
wire write_complete = (request_write_hold && (wait_counter <= 8'd1))
                   || (request_write_pulse && (wait_counter <= 8'd1)
                       && (WRITE_HOLD_CYCLES == 0));
wire prefetch_active = !state[0] && (request_source == REQUEST_PREFETCH);
wire prefetch_request_hit = data_req && !data_we
                         && (data_addr == prefetch_addr);
wire prefetch_complete_hit = read_complete && prefetch_active
                          && prefetch_request_hit;
wire buffered_store_prefetch_conflict = store_launch_valid
                                      && (store_launch_addr == prefetch_addr);
wire buffered_data_hit = state[0] && prefetch_valid
                      && prefetch_request_hit
                      && !buffered_store_prefetch_conflict;
wire candidate_data = data_req
                   && (state[0] || (request_source != REQUEST_DATA))
                   && !(prefetch_active && prefetch_request_hit);
wire candidate_inst = inst_req
                   && (state[0] || (request_source != REQUEST_INST));
wire candidate_valid = candidate_data || candidate_inst;
wire [1:0] candidate_source = candidate_data ? REQUEST_DATA : REQUEST_INST;
wire candidate_write = candidate_data && data_we;
wire [19:0] candidate_addr = candidate_data ? data_addr : inst_addr;
wire [3:0] candidate_be_n = candidate_data ? data_be_n : 4'b0000;
wire [31:0] candidate_wdata = candidate_data ? data_wdata : 32'd0;
wire candidate_capture = !reset && !pending_valid
                      && candidate_valid && !buffered_data_hit;
wire direct_data_chain = ENABLE_DIRECT_DATA_CHAIN
                       && !pending_valid && candidate_data;
wire store_slot_pop = store_launch_enable && store_launch_valid
                   && !pending_valid && !direct_data_chain
                   && !buffered_data_hit
                   && (state[0] || read_complete || write_complete);
wire store_slot_ready = !store_launch_valid || store_slot_pop;
wire store_slot_push = !reset && store_req && store_slot_ready;
wire next_valid = pending_valid || direct_data_chain || store_slot_pop;
wire [1:0] next_source = pending_valid ? pending_source
                       : direct_data_chain ? candidate_source : REQUEST_STORE;
wire next_write = pending_valid ? pending_write
                : direct_data_chain ? candidate_write : 1'b1;
wire [19:0] next_addr = pending_valid ? pending_addr
                      : direct_data_chain ? candidate_addr
                                          : store_launch_addr;
wire [3:0] next_be_n = pending_valid ? pending_be_n
                     : direct_data_chain ? candidate_be_n
                                         : store_launch_be_n;
wire [31:0] next_wdata = pending_valid ? pending_wdata
                       : direct_data_chain ? candidate_wdata
                                           : store_launch_wdata;
wire sequential_data_chain = 1'b0;

`ifndef SYNTHESIS
reg [31:0] perf_busy_cycles;
reg [31:0] perf_pending_cycles;
reg [31:0] perf_blocked_candidate_cycles;
reg [31:0] perf_completion_count;
reg [31:0] perf_chained_completion_count;
reg [31:0] perf_idle_accept_count;
reg [31:0] perf_turnaround_accept_count;
reg [31:0] perf_same_source_turnaround_count;
reg [31:0] perf_data_completion_count;
reg [31:0] perf_inst_completion_count;
reg [31:0] perf_store_completion_count;
reg [31:0] perf_data_turnaround_count;
reg [31:0] perf_inst_turnaround_count;
reg [31:0] perf_store_turnaround_count;
reg [31:0] perf_sequential_data_turnaround_count;
reg        perf_turnaround_pending;
reg [ 1:0] perf_last_source;
reg [19:0] perf_last_addr;
reg [31:0] perf_cycle_count;
reg [31:0] perf_idle_cycles;
reg [31:0] perf_read_cycles;
reg [31:0] perf_write_setup_cycles;
reg [31:0] perf_write_pulse_cycles;
reg [31:0] perf_write_hold_cycles;
reg [31:0] perf_write_start_count;
reg [31:0] perf_store_write_start_count;
reg [31:0] perf_direct_write_start_count;
reg [31:0] perf_write_chain_count;
reg [31:0] perf_write_interval_sum;
reg [31:0] perf_write_interval_min;
reg [31:0] perf_write_interval_max;
reg [31:0] perf_last_write_start_cycle;
reg        perf_write_start_seen;
`endif

assign inst_rdata = ram_data;
assign data_rdata = buffered_data_hit ? prefetch_data : ram_data;
assign inst_ready = read_complete && (request_source == REQUEST_INST);
assign data_ready = (request_source == REQUEST_DATA)
                 && (read_complete || write_complete)
                 || prefetch_complete_hit || buffered_data_hit;
assign store_slot_valid = store_launch_valid;
assign store_launch = store_slot_pop;
assign store_accept = store_slot_push;
assign store_ready = request_write_pulse && (wait_counter <= 8'd1)
                  && (request_source == REQUEST_STORE);

assign ram_data = write_drive ? ram_wdata : 32'bz;

task launch_next_request;
    begin
        request_source <= next_source;
        pending_valid  <= 1'b0;
        active_addr    <= next_addr;
        ram_addr       <= next_addr;
        ram_wdata      <= next_wdata;
        ram_be_n       <= next_write ? next_be_n : 4'b0000;
        ram_ce_n       <= 1'b0;
        ram_oe_n       <= next_write;
        ram_we_n       <= 1'b1;
        write_drive    <= 1'b0;
        if (next_write) begin
            state <= STATE_WRITE_SETUP;
        end else begin
            wait_counter <= READ_WAIT_CYCLES;
            state <= STATE_READ;
        end
    end
endtask

task launch_sequential_data_request;
    begin
        request_source <= REQUEST_DATA;
        pending_valid  <= 1'b0;
        active_addr    <= active_addr + 20'd1;
        ram_addr       <= active_addr + 20'd1;
        ram_be_n       <= 4'b0000;
        ram_ce_n       <= 1'b0;
        ram_oe_n       <= 1'b0;
        ram_we_n       <= 1'b1;
        write_drive    <= 1'b0;
        wait_counter   <= READ_WAIT_CYCLES;
        state          <= STATE_READ;
    end
endtask

task launch_prefetch;
    input [19:0] address;
    begin
        request_source <= REQUEST_PREFETCH;
        prefetch_addr  <= address;
        active_addr    <= address;
        ram_addr       <= address;
        ram_be_n       <= 4'b0000;
        ram_ce_n       <= 1'b0;
        ram_oe_n       <= 1'b0;
        ram_we_n       <= 1'b1;
        write_drive    <= 1'b0;
        wait_counter   <= READ_WAIT_CYCLES;
        state          <= STATE_READ;
    end
endtask

always @(posedge clk) begin
    if (reset) begin
        state          <= STATE_IDLE;
        wait_counter   <= 8'd0;
        request_source <= REQUEST_INST;
        pending_valid  <= 1'b0;
        pending_source <= REQUEST_INST;
        pending_write  <= 1'b0;
        pending_addr   <= 20'd0;
        pending_be_n   <= 4'b1111;
        pending_wdata  <= 32'd0;
        store_launch_valid <= 1'b0;
        store_launch_addr  <= 20'd0;
        store_launch_be_n  <= 4'b1111;
        store_launch_wdata <= 32'd0;
        prefetch_valid <= 1'b0;
        prefetch_addr  <= 20'd0;
        prefetch_data  <= 32'd0;
        last_data_read_valid <= 1'b0;
        last_data_read_addr  <= 20'd0;
        active_addr    <= 20'd0;
        ram_wdata      <= 32'd0;
        write_drive    <= 1'b0;
        ram_addr       <= 20'd0;
        ram_be_n       <= 4'b1111;
        ram_ce_n       <= 1'b1;
        ram_oe_n       <= 1'b1;
        ram_we_n       <= 1'b1;
`ifndef SYNTHESIS
        perf_busy_cycles                 <= 32'd0;
        perf_pending_cycles              <= 32'd0;
        perf_blocked_candidate_cycles    <= 32'd0;
        perf_completion_count            <= 32'd0;
        perf_chained_completion_count    <= 32'd0;
        perf_idle_accept_count            <= 32'd0;
        perf_turnaround_accept_count      <= 32'd0;
        perf_same_source_turnaround_count <= 32'd0;
        perf_data_completion_count        <= 32'd0;
        perf_inst_completion_count        <= 32'd0;
        perf_store_completion_count       <= 32'd0;
        perf_data_turnaround_count        <= 32'd0;
        perf_inst_turnaround_count        <= 32'd0;
        perf_store_turnaround_count       <= 32'd0;
        perf_sequential_data_turnaround_count <= 32'd0;
        perf_turnaround_pending           <= 1'b0;
        perf_last_source                  <= REQUEST_INST;
        perf_last_addr                    <= 20'd0;
        perf_cycle_count                  <= 32'd0;
        perf_idle_cycles                  <= 32'd0;
        perf_read_cycles                  <= 32'd0;
        perf_write_setup_cycles           <= 32'd0;
        perf_write_pulse_cycles           <= 32'd0;
        perf_write_hold_cycles            <= 32'd0;
        perf_write_start_count            <= 32'd0;
        perf_store_write_start_count      <= 32'd0;
        perf_direct_write_start_count     <= 32'd0;
        perf_write_chain_count            <= 32'd0;
        perf_write_interval_sum           <= 32'd0;
        perf_write_interval_min           <= 32'hffffffff;
        perf_write_interval_max           <= 32'd0;
        perf_last_write_start_cycle       <= 32'd0;
        perf_write_start_seen             <= 1'b0;
`endif
    end else begin
        if ((data_req && data_we && (data_addr == prefetch_addr))
                || buffered_store_prefetch_conflict)
            prefetch_valid <= 1'b0;
`ifndef SYNTHESIS
        perf_cycle_count <= perf_cycle_count + 32'd1;
        if (state[0])
            perf_idle_cycles <= perf_idle_cycles + 32'd1;
        else if (state[1])
            perf_read_cycles <= perf_read_cycles + 32'd1;
        else if (state[2])
            perf_write_setup_cycles <= perf_write_setup_cycles + 32'd1;
        else if (state[3])
            perf_write_pulse_cycles <= perf_write_pulse_cycles + 32'd1;
        else if (state[4])
            perf_write_hold_cycles <= perf_write_hold_cycles + 32'd1;
        if (state[2]) begin
            perf_write_start_count <= perf_write_start_count + 32'd1;
            if (request_source == REQUEST_STORE)
                perf_store_write_start_count
                    <= perf_store_write_start_count + 32'd1;
            else if (request_source == REQUEST_DATA)
                perf_direct_write_start_count
                    <= perf_direct_write_start_count + 32'd1;
            if (perf_write_start_seen) begin
                perf_write_interval_sum
                    <= perf_write_interval_sum
                     + (perf_cycle_count - perf_last_write_start_cycle);
                if ((perf_cycle_count - perf_last_write_start_cycle)
                        < perf_write_interval_min)
                    perf_write_interval_min
                        <= perf_cycle_count - perf_last_write_start_cycle;
                if ((perf_cycle_count - perf_last_write_start_cycle)
                        > perf_write_interval_max)
                    perf_write_interval_max
                        <= perf_cycle_count - perf_last_write_start_cycle;
            end
            perf_last_write_start_cycle <= perf_cycle_count;
            perf_write_start_seen <= 1'b1;
        end
        if (write_complete && next_valid && next_write)
            perf_write_chain_count <= perf_write_chain_count + 32'd1;
        if (!state[0])
            perf_busy_cycles <= perf_busy_cycles + 32'd1;
        if (pending_valid)
            perf_pending_cycles <= perf_pending_cycles + 32'd1;
        if (pending_valid && candidate_valid)
            perf_blocked_candidate_cycles <= perf_blocked_candidate_cycles + 32'd1;
        if (read_complete || write_complete) begin
            perf_completion_count <= perf_completion_count + 32'd1;
            perf_last_source <= request_source;
            perf_last_addr <= active_addr;
            if (request_source == REQUEST_DATA)
                perf_data_completion_count <= perf_data_completion_count + 32'd1;
            else if (request_source == REQUEST_INST)
                perf_inst_completion_count <= perf_inst_completion_count + 32'd1;
            else if (request_source == REQUEST_STORE)
                perf_store_completion_count <= perf_store_completion_count + 32'd1;
            if (next_valid) begin
                perf_chained_completion_count <= perf_chained_completion_count + 32'd1;
                perf_turnaround_pending <= 1'b0;
            end else begin
                perf_turnaround_pending <= 1'b1;
            end
        end
        if (state[0] && (data_req || inst_req || store_req)) begin
            perf_idle_accept_count <= perf_idle_accept_count + 32'd1;
            if (perf_turnaround_pending) begin
                perf_turnaround_accept_count <= perf_turnaround_accept_count + 32'd1;
                if ((data_req && (perf_last_source == REQUEST_DATA))
                        || (inst_req && !data_req
                            && (perf_last_source == REQUEST_INST))
                        || (store_req && !data_req && !inst_req
                            && (perf_last_source == REQUEST_STORE)))
                    perf_same_source_turnaround_count
                        <= perf_same_source_turnaround_count + 32'd1;
                if (data_req && (perf_last_source == REQUEST_DATA))
                    perf_data_turnaround_count <= perf_data_turnaround_count + 32'd1;
                else if (inst_req && !data_req
                        && (perf_last_source == REQUEST_INST))
                    perf_inst_turnaround_count <= perf_inst_turnaround_count + 32'd1;
                else if (store_req && !data_req && !inst_req
                        && (perf_last_source == REQUEST_STORE))
                    perf_store_turnaround_count <= perf_store_turnaround_count + 32'd1;
                if (data_req && (perf_last_source == REQUEST_DATA)
                        && (data_addr == (perf_last_addr + 20'd1)))
                    perf_sequential_data_turnaround_count
                        <= perf_sequential_data_turnaround_count + 32'd1;
                perf_turnaround_pending <= 1'b0;
            end
        end
`endif
        if (candidate_capture) begin
            pending_valid  <= 1'b1;
            pending_source <= candidate_source;
            pending_write  <= candidate_write;
            pending_addr   <= candidate_addr;
            pending_be_n   <= candidate_be_n;
            pending_wdata  <= candidate_wdata;
        end

        case ({store_slot_push, store_slot_pop})
            2'b10, 2'b11: begin
                store_launch_valid <= 1'b1;
                store_launch_addr  <= store_addr;
                store_launch_be_n  <= ~store_wstrb;
                store_launch_wdata <= store_wdata;
            end
            2'b01: store_launch_valid <= 1'b0;
            default: store_launch_valid <= store_launch_valid;
        endcase

        case (state)
            STATE_IDLE: begin
                if (buffered_data_hit) begin
                    prefetch_valid       <= 1'b0;
                    last_data_read_valid <= 1'b1;
                    last_data_read_addr  <= prefetch_addr;
                    if (pending_valid) begin
                        launch_next_request();
                    end else if (prefetch_addr != 20'hfffff) begin
                        launch_prefetch(prefetch_addr + 20'd1);
                    end else begin
                        ram_be_n <= 4'b0000;
                        ram_ce_n <= 1'b1;
                        ram_oe_n <= 1'b1;
                        state    <= STATE_IDLE;
                    end
                end else if (next_valid) begin
                    if (prefetch_valid)
                        prefetch_valid <= 1'b0;
                    launch_next_request();
                end
            end

            STATE_READ: begin
                if (wait_counter <= 8'd1) begin
                    if (request_source == REQUEST_PREFETCH) begin
                        if (prefetch_complete_hit) begin
                            prefetch_valid       <= 1'b0;
                            last_data_read_valid <= 1'b1;
                            last_data_read_addr  <= prefetch_addr;
                            if (next_valid)
                                launch_next_request();
                            else if (prefetch_addr != 20'hfffff)
                                launch_prefetch(prefetch_addr + 20'd1);
                            else begin
                                ram_be_n <= 4'b0000;
                                ram_ce_n <= 1'b1;
                                ram_oe_n <= 1'b1;
                                state    <= STATE_IDLE;
                            end
                        end else begin
                            prefetch_data  <= ram_data;
                            prefetch_valid <= !(next_valid && next_write
                                             && (next_addr == prefetch_addr));
                            if (sequential_data_chain) begin
                                launch_sequential_data_request();
                            end else if (next_valid) begin
                                launch_next_request();
                            end else begin
                                ram_be_n <= 4'b0000;
                                ram_ce_n <= 1'b1;
                                ram_oe_n <= 1'b1;
                                state    <= STATE_IDLE;
                            end
                        end
                    end else begin
                        if (request_source == REQUEST_DATA) begin
                            last_data_read_valid <= 1'b1;
                            last_data_read_addr  <= active_addr;
                        end
                        if (sequential_data_chain) begin
                            launch_sequential_data_request();
                        end else if (next_valid) begin
                            launch_next_request();
                        end else if ((request_source == REQUEST_DATA)
                                && last_data_read_valid
                                && (active_addr == (last_data_read_addr + 20'd1))
                                && (active_addr != 20'hfffff)) begin
                            launch_prefetch(active_addr + 20'd1);
                        end else begin
                            ram_be_n <= 4'b0000;
                            ram_ce_n <= 1'b1;
                            ram_oe_n <= 1'b1;
                            state    <= STATE_IDLE;
                        end
                    end
                end else begin
                    wait_counter <= wait_counter - 8'd1;
                end
            end

            STATE_WRITE_SETUP: begin
                wait_counter <= WRITE_PULSE_CYCLES;
                ram_we_n     <= 1'b0;
                write_drive  <= 1'b1;
                state        <= STATE_WRITE_PULSE;
            end

            STATE_WRITE_PULSE: begin
                if (wait_counter <= 8'd1) begin
                    wait_counter <= WRITE_HOLD_CYCLES;
                    ram_we_n     <= 1'b1;
                    write_drive  <= (WRITE_HOLD_CYCLES != 0);
                    if (WRITE_HOLD_CYCLES == 0) begin
                        if (sequential_data_chain) begin
                            launch_sequential_data_request();
                        end else if (next_valid) begin
                            launch_next_request();
                        end else begin
                            ram_be_n <= 4'b0000;
                            ram_ce_n <= 1'b1;
                            state    <= STATE_IDLE;
                        end
                    end else begin
                        state <= STATE_WRITE_HOLD;
                    end
                end else begin
                    wait_counter <= wait_counter - 8'd1;
                end
            end

            STATE_WRITE_HOLD: begin
                if (wait_counter <= 8'd1) begin
                    if (sequential_data_chain) begin
                        launch_sequential_data_request();
                    end else if (next_valid) begin
                        launch_next_request();
                    end else begin
                        ram_be_n    <= 4'b0000;
                        ram_ce_n    <= 1'b1;
                        write_drive <= 1'b0;
                        state       <= STATE_IDLE;
                    end
                end else begin
                    wait_counter <= wait_counter - 8'd1;
                end
            end

            default: state <= STATE_IDLE;
        endcase
    end
end

`ifndef SYNTHESIS
always @(posedge clk) begin
    if (!reset) begin
        if (store_accept && !store_req)
            $fatal(1, "SRAM bank accepted a store without a request");
        if (store_launch && !store_launch_valid)
            $fatal(1, "SRAM bank launched an empty store slot");
        if (store_req && store_launch_valid && !store_slot_pop
                && store_accept)
            $fatal(1, "SRAM bank overwrote a full store slot");
    end
end

final begin
    $display("[SRAM_PERF] bank=%0d busy=%0d pending=%0d blocked_candidate=%0d completions=%0d chained=%0d idle_accept=%0d turnaround=%0d same_source_turnaround=%0d",
             BANK_ID, perf_busy_cycles, perf_pending_cycles,
             perf_blocked_candidate_cycles, perf_completion_count,
             perf_chained_completion_count, perf_idle_accept_count,
             perf_turnaround_accept_count, perf_same_source_turnaround_count);
    $display("[SRAM_SOURCE] bank=%0d data_complete=%0d inst_complete=%0d store_complete=%0d data_turnaround=%0d sequential_data_turnaround=%0d inst_turnaround=%0d store_turnaround=%0d",
             BANK_ID, perf_data_completion_count, perf_inst_completion_count,
             perf_store_completion_count, perf_data_turnaround_count,
             perf_sequential_data_turnaround_count,
             perf_inst_turnaround_count, perf_store_turnaround_count);
    $display("[SRAM_WRITE] bank=%0d starts=%0d store_starts=%0d direct_starts=%0d chains=%0d interval_samples=%0d interval_sum=%0d interval_min=%0d interval_max=%0d idle_cycles=%0d read_cycles=%0d setup_cycles=%0d pulse_cycles=%0d hold_cycles=%0d",
             BANK_ID, perf_write_start_count,
             perf_store_write_start_count, perf_direct_write_start_count,
             perf_write_chain_count,
             perf_write_start_count == 0 ? 0 : perf_write_start_count - 1,
             perf_write_interval_sum,
             perf_write_start_count < 2 ? 0 : perf_write_interval_min,
             perf_write_interval_max, perf_idle_cycles, perf_read_cycles,
             perf_write_setup_cycles, perf_write_pulse_cycles,
             perf_write_hold_cycles);
end
`endif

endmodule

`default_nettype wire
