interface uart_if (input logic clk);


logic rst;
logic wr_en;
logic [7:0] data_in;

logic rdy_clr;

logic [7:0] data_out;
logic ready;
logic busy;

endinterface
