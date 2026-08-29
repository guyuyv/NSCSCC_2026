`default_nettype none

module FetchFIFO(
    input  wire        clk,
    input  wire        reset,
    input  wire        flush,

    input  wire        enqueue,
    input  wire        enqueue_write,
    output wire        enqueue_ready,
    input  wire [31:0] enqueue_pc,
    input  wire [31:0] enqueue_instruction,
    input  wire        enqueue_predicted_taken,
    input  wire [31:0] enqueue_predicted_target,

    output wire        head_valid,
    input  wire        dequeue,
    output wire [31:0] head_pc,
    output wire [31:0] head_instruction,
    output wire        head_predicted_taken,
    output wire [31:0] head_predicted_target
);

reg [31:0] pc_array [0:3];
reg [31:0] instruction_array [0:3];
reg        predicted_taken_array [0:3];
reg [31:0] predicted_target_array [0:3];
reg [ 1:0] read_pointer;
reg [ 1:0] write_pointer;
reg [ 2:0] entry_count;

wire enqueue_fire = enqueue && enqueue_ready;
wire dequeue_fire = dequeue && head_valid;

assign enqueue_ready = entry_count != 3'd4;
assign head_valid = entry_count != 3'd0;
assign head_pc = pc_array[read_pointer];
assign head_instruction = instruction_array[read_pointer];
assign head_predicted_taken = predicted_taken_array[read_pointer];
assign head_predicted_target = predicted_target_array[read_pointer];

always @(posedge clk) begin
    if (enqueue_write) begin
        pc_array[write_pointer] <= enqueue_pc;
        instruction_array[write_pointer] <= enqueue_instruction;
        predicted_taken_array[write_pointer] <= enqueue_predicted_taken;
        predicted_target_array[write_pointer] <= enqueue_predicted_target;
    end
end

always @(posedge clk) begin
    if (reset || flush) begin
        read_pointer  <= 2'd0;
        write_pointer <= 2'd0;
        entry_count   <= 3'd0;
    end else begin
        if (enqueue_fire) begin
            write_pointer <= write_pointer + 2'd1;
        end

        if (dequeue_fire)
            read_pointer <= read_pointer + 2'd1;

        case ({enqueue_fire, dequeue_fire})
            2'b10: entry_count <= entry_count + 3'd1;
            2'b01: entry_count <= entry_count - 3'd1;
            default: entry_count <= entry_count;
        endcase
    end
end

endmodule

`default_nettype wire
