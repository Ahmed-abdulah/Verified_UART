module UART (
input wire clk,
input wire rst,
input wire [7:0] data_in,
input wire wr_en,
input wire rdy_clr,

output wire ready,
output wire busy,
output wire [7:0] data_out
);

wire rx_en;
wire tx_en;
wire data;



baud_generator bg(
    .clk(clk),
    .rst(rst),
    .tx_en(tx_en),
    .rx_en(rx_en)
);

tx tx_dut(
    .clk(clk),
    .rst(rst),
    .data_in(data_in),
    .wr_en(wr_en),
    .clk_en(tx_en),
    .data_serial(data),
    .busy(busy)
);


rx rx_dut(
    .clk(clk),
    .rst(rst),
    .rdy_clr(rdy_clr),
    .clk_en(rx_en),
    .data_serial(data),
    .data_parallel(data_out),
    .ready(ready)
);
endmodule