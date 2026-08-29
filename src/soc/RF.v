`default_nettype none

module RF(
    input  wire        clk,
    input  wire [ 7:0] reset,
    input  wire        write_enable,
    input  wire [ 4:0] write_index,
    input  wire [31:0] write_data,
    input  wire [ 4:0] read_index_1,
    input  wire [ 4:0] read_index_2,
    output wire [31:0] read_data_1,
    output wire [31:0] read_data_2
);

reg [31:0] registers [31:0];

wire bypass_read_1 = write_enable && (write_index != 5'd0) && (write_index == read_index_1);
wire bypass_read_2 = write_enable && (write_index != 5'd0) && (write_index == read_index_2);

assign read_data_1 = (read_index_1 == 5'd0) ? 32'd0 :
                     bypass_read_1 ? write_data : registers[read_index_1];
assign read_data_2 = (read_index_2 == 5'd0) ? 32'd0 :
                     bypass_read_2 ? write_data : registers[read_index_2];

genvar reset_bank;
generate
    for (reset_bank = 0; reset_bank < 8; reset_bank = reset_bank + 1) begin : reset_banks
        integer register_index;
        always @(posedge clk) begin
            if (reset[reset_bank]) begin
                for (register_index = reset_bank * 4;
                        register_index < reset_bank * 4 + 4;
                        register_index = register_index + 1)
                    registers[register_index] <= 32'd0;
            end else begin
                if (reset_bank == 0)
                    registers[0] <= 32'd0;
                if (write_enable && (write_index != 5'd0)
                        && (write_index[4:2] == reset_bank)) begin
                    case (write_index[1:0])
                        2'd0: registers[reset_bank * 4]     <= write_data;
                        2'd1: registers[reset_bank * 4 + 1] <= write_data;
                        2'd2: registers[reset_bank * 4 + 2] <= write_data;
                        2'd3: registers[reset_bank * 4 + 3] <= write_data;
                    endcase
                end
            end
        end
    end
endgenerate

endmodule

`default_nettype wire
