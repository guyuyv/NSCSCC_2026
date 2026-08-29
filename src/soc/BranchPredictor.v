`default_nettype none

module BranchPredictor(
    input  wire        clk,
    input  wire        reset,

    input  wire [31:0] lookup_pc,
    output wire        predicted_taken,
    output wire [31:0] predicted_target,

    input  wire        update,
    input  wire [31:0] update_pc,
    input  wire        update_taken,
    input  wire [31:0] update_target,

    input  wire        invalidate,
    input  wire [31:0] invalidate_pc
);

reg [63:0] valid_array;
reg [23:0] tag_array [0:63];
reg [31:0] target_array [0:63];
reg [ 1:0] counter_array [0:63];

wire [5:0] lookup_index = lookup_pc[7:2];
wire [5:0] update_index = update_pc[7:2];
wire [5:0] invalidate_index = invalidate_pc[7:2];
wire lookup_hit = valid_array[lookup_index]
               && (tag_array[lookup_index] == lookup_pc[31:8]);

assign predicted_taken = lookup_hit && counter_array[lookup_index][1];
assign predicted_target = target_array[lookup_index];

always @(posedge clk) begin
    if (reset) begin
        valid_array <= 64'd0;
    end else begin
        if (invalidate
                && valid_array[invalidate_index]
                && (tag_array[invalidate_index] == invalidate_pc[31:8]))
            valid_array[invalidate_index] <= 1'b0;

        if (update) begin
            valid_array[update_index] <= 1'b1;
            tag_array[update_index] <= update_pc[31:8];
            target_array[update_index] <= update_target;
            if (!valid_array[update_index]
                    || (tag_array[update_index] != update_pc[31:8])) begin
                counter_array[update_index] <= update_taken ? 2'b10 : 2'b01;
            end else if (update_taken && (counter_array[update_index] != 2'b11)) begin
                counter_array[update_index] <= counter_array[update_index] + 2'b01;
            end else if (!update_taken && (counter_array[update_index] != 2'b00)) begin
                counter_array[update_index] <= counter_array[update_index] - 2'b01;
            end
        end
    end
end

endmodule

`default_nettype wire
