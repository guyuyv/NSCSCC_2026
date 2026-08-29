`default_nettype none

module simple_uart #(
    parameter integer CLOCK_HZ = 50000000,
    parameter integer BAUD = 115200
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       write_en,
    input  wire       read_en,
    input  wire [2:0] addr,
    input  wire [7:0] write_data,
    output reg  [7:0] read_data,
    output wire       txd,
    input  wire       rxd
);

localparam integer BIT_CYCLES = CLOCK_HZ / BAUD;
localparam integer HALF_BIT_CYCLES = BIT_CYCLES / 2;

function [15:0] counter_reload;
    input integer value;
    begin
        counter_reload = value[15:0];
    end
endfunction

localparam [15:0] BIT_COUNTER_RELOAD = counter_reload(BIT_CYCLES - 1);
localparam [15:0] RX_FIRST_COUNTER_RELOAD = counter_reload(BIT_CYCLES + HALF_BIT_CYCLES - 1);

reg [7:0] line_control;
reg [9:0] tx_shift;
reg [3:0] tx_bits_left;
reg [15:0] tx_counter;
reg tx_output;

reg [1:0] rx_sync;
reg [7:0] rx_shift;
reg [3:0] rx_bit_index;
reg [15:0] rx_counter;
reg rx_busy;
reg rx_ready;
reg [7:0] rx_data;

wire tx_ready = (tx_bits_left == 4'd0);
wire data_register_selected = (addr == 3'd0) && !line_control[7];

assign txd = tx_output;

always @(*) begin
    case (addr)
        3'd0: read_data = rx_data;
        3'd3: read_data = line_control;
        3'd5: read_data = {2'd0, tx_ready, 4'd0, rx_ready};
        default: read_data = 8'd0;
    endcase
end

always @(posedge clk) begin
    if (reset) begin
        line_control <= 8'h03;
        tx_shift     <= 10'h3ff;
        tx_bits_left <= 4'd0;
        tx_counter   <= 16'd0;
        tx_output    <= 1'b1;
    end else begin
        if (write_en && (addr == 3'd3))
            line_control <= write_data;

        if (write_en && data_register_selected && tx_ready) begin
            tx_shift     <= {1'b1, write_data, 1'b0};
            tx_bits_left <= 4'd10;
            tx_counter   <= BIT_COUNTER_RELOAD;
            tx_output    <= 1'b0;
        end else if (!tx_ready) begin
            if (tx_counter == 16'd0) begin
                tx_shift     <= {1'b1, tx_shift[9:1]};
                tx_bits_left <= tx_bits_left - 1'b1;
                tx_counter   <= BIT_COUNTER_RELOAD;
                tx_output    <= tx_shift[1];
            end else begin
                tx_counter <= tx_counter - 1'b1;
            end
        end else begin
            tx_output <= 1'b1;
        end
    end
end

always @(posedge clk) begin
    if (reset) begin
        rx_sync      <= 2'b11;
        rx_shift     <= 8'd0;
        rx_bit_index <= 4'd0;
        rx_counter   <= 16'd0;
        rx_busy      <= 1'b0;
        rx_ready     <= 1'b0;
        rx_data      <= 8'd0;
    end else begin
        rx_sync <= {rx_sync[0], rxd};

        if (read_en && data_register_selected)
            rx_ready <= 1'b0;

        if (!rx_busy) begin
            if (!rx_sync[1]) begin
                rx_busy      <= 1'b1;
                rx_bit_index <= 4'd0;
                rx_counter   <= RX_FIRST_COUNTER_RELOAD;
            end
        end else if (rx_counter == 16'd0) begin
            if (rx_bit_index < 4'd8) begin
                rx_shift[rx_bit_index[2:0]] <= rx_sync[1];
                rx_bit_index <= rx_bit_index + 1'b1;
                rx_counter <= BIT_COUNTER_RELOAD;
            end else begin
                rx_busy <= 1'b0;
                if (rx_sync[1]) begin
                    rx_data  <= rx_shift;
                    rx_ready <= 1'b1;
                end
            end
        end else begin
            rx_counter <= rx_counter - 1'b1;
        end
    end
end

endmodule

`default_nettype wire
