`default_nettype none

module StoreFIFO(
    input  wire        clk,
    input  wire        reset,

    input  wire        enqueue,
    output wire        enqueue_ready,
    input  wire [31:0] enqueue_addr,
    input  wire [31:0] enqueue_wdata,
    input  wire [ 3:0] enqueue_wstrb,
    input  wire [ 2:0] enqueue_size,

    output wire        head_valid,
    input  wire        dequeue,
    output wire [31:0] head_addr,
    output wire [31:0] head_wdata,
    output wire [ 3:0] head_wstrb,
    output wire [ 2:0] head_size,

    input  wire [31:0] query_addr,
    input  wire        query_byte_access,
    input  wire        query_enable,
    output reg         query_conflict,
    output reg         query_forward_valid,
    output reg  [31:0] query_forward_data,
    output wire [ 3:0] query_covered
);

reg [31:0] addr_array [0:3];
reg [31:0] wdata_array [0:3];
reg [ 3:0] wstrb_array [0:3];
reg [ 2:0] size_array [0:3];
reg [ 2:0] entry_count;

wire enqueue_fire = enqueue && enqueue_ready;
wire dequeue_fire = dequeue && head_valid;
wire [1:0] write_index = entry_count[1:0];

assign enqueue_ready = (entry_count != 3'd4);
assign head_valid = (entry_count != 3'd0);
assign head_addr = addr_array[0];
assign head_wdata = wdata_array[0];
assign head_wstrb = wstrb_array[0];
assign head_size = size_array[0];

wire [3:0] query_match = query_enable ? {
    (entry_count > 3'd3) && (addr_array[3][22:2] == query_addr[22:2]),
    (entry_count > 3'd2) && (addr_array[2][22:2] == query_addr[22:2]),
    (entry_count > 3'd1) && (addr_array[1][22:2] == query_addr[22:2]),
    (entry_count > 3'd0) && (addr_array[0][22:2] == query_addr[22:2])
} : 4'b0;
wire [3:0] query_byte_0 = query_match & {
    wstrb_array[3][0], wstrb_array[2][0], wstrb_array[1][0], wstrb_array[0][0]
};
wire [3:0] query_byte_1 = query_match & {
    wstrb_array[3][1], wstrb_array[2][1], wstrb_array[1][1], wstrb_array[0][1]
};
wire [3:0] query_byte_2 = query_match & {
    wstrb_array[3][2], wstrb_array[2][2], wstrb_array[1][2], wstrb_array[0][2]
};
wire [3:0] query_byte_3 = query_match & {
    wstrb_array[3][3], wstrb_array[2][3], wstrb_array[1][3], wstrb_array[0][3]
};
reg [3:0] query_covered_reg;

assign query_covered = query_covered_reg;

function [7:0] youngest_byte;
    input [3:1] byte_valid;
    input [7:0] byte_0;
    input [7:0] byte_1;
    input [7:0] byte_2;
    input [7:0] byte_3;
    begin
        youngest_byte = byte_valid[3] ? byte_3 :
                        byte_valid[2] ? byte_2 :
                        byte_valid[1] ? byte_1 : byte_0;
    end
endfunction

always @(*) begin
    query_conflict = |query_match;
    query_covered_reg = {
        |query_byte_3, |query_byte_2, |query_byte_1, |query_byte_0
    };
    query_forward_data[7:0] = youngest_byte(
        query_byte_0[3:1],
        wdata_array[0][7:0], wdata_array[1][7:0],
        wdata_array[2][7:0], wdata_array[3][7:0]);
    query_forward_data[15:8] = youngest_byte(
        query_byte_1[3:1],
        wdata_array[0][15:8], wdata_array[1][15:8],
        wdata_array[2][15:8], wdata_array[3][15:8]);
    query_forward_data[23:16] = youngest_byte(
        query_byte_2[3:1],
        wdata_array[0][23:16], wdata_array[1][23:16],
        wdata_array[2][23:16], wdata_array[3][23:16]);
    query_forward_data[31:24] = youngest_byte(
        query_byte_3[3:1],
        wdata_array[0][31:24], wdata_array[1][31:24],
        wdata_array[2][31:24], wdata_array[3][31:24]);

    if (query_byte_access)
        query_forward_valid = query_covered_reg[query_addr[1:0]];
    else
        query_forward_valid = &query_covered_reg;
end

always @(posedge clk) begin
    if (reset) begin
        entry_count <= 3'd0;
    end else begin
        case ({enqueue_fire, dequeue_fire})
            2'b10: begin
                addr_array[write_index]  <= enqueue_addr;
                wdata_array[write_index] <= enqueue_wdata;
                wstrb_array[write_index] <= enqueue_wstrb;
                size_array[write_index]  <= enqueue_size;
                entry_count              <= entry_count + 3'd1;
            end
            2'b01: begin
                addr_array[0]  <= addr_array[1];
                wdata_array[0] <= wdata_array[1];
                wstrb_array[0] <= wstrb_array[1];
                size_array[0]  <= size_array[1];
                addr_array[1]  <= addr_array[2];
                wdata_array[1] <= wdata_array[2];
                wstrb_array[1] <= wstrb_array[2];
                size_array[1]  <= size_array[2];
                addr_array[2]  <= addr_array[3];
                wdata_array[2] <= wdata_array[3];
                wstrb_array[2] <= wstrb_array[3];
                size_array[2]  <= size_array[3];
                entry_count    <= entry_count - 3'd1;
            end
            2'b11: begin
                case (entry_count)
                    3'd1: begin
                        addr_array[0]  <= enqueue_addr;
                        wdata_array[0] <= enqueue_wdata;
                        wstrb_array[0] <= enqueue_wstrb;
                        size_array[0]  <= enqueue_size;
                    end
                    3'd2: begin
                        addr_array[0]  <= addr_array[1];
                        wdata_array[0] <= wdata_array[1];
                        wstrb_array[0] <= wstrb_array[1];
                        size_array[0]  <= size_array[1];
                        addr_array[1]  <= enqueue_addr;
                        wdata_array[1] <= enqueue_wdata;
                        wstrb_array[1] <= enqueue_wstrb;
                        size_array[1]  <= enqueue_size;
                    end
                    default: begin
                        addr_array[0]  <= addr_array[1];
                        wdata_array[0] <= wdata_array[1];
                        wstrb_array[0] <= wstrb_array[1];
                        size_array[0]  <= size_array[1];
                        addr_array[1]  <= addr_array[2];
                        wdata_array[1] <= wdata_array[2];
                        wstrb_array[1] <= wstrb_array[2];
                        size_array[1]  <= size_array[2];
                        addr_array[2]  <= enqueue_addr;
                        wdata_array[2] <= enqueue_wdata;
                        wstrb_array[2] <= enqueue_wstrb;
                        size_array[2]  <= enqueue_size;
                    end
                endcase
            end
            default: entry_count <= entry_count;
        endcase
    end
end

endmodule

`default_nettype wire
