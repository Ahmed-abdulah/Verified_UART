
// `include "uart_pkg.sv"
import uart_pkg::*;
module top;

bit clk =0;
int N=100;


always #10 clk=~clk;

uart_if vif(clk);

UART DUT(
    .clk(clk),
    .rst(vif.rst),
    .data_in(vif.data_in),
    .wr_en(vif.wr_en),
    .rdy_clr(vif.rdy_clr),
    .data_out(vif.data_out),
    .busy(vif.busy),
    .ready(vif.ready)
);


initial begin
    test tst;
    tst = new(vif, N);
    tst.run();
    $finish;
end

initial
begin
    #300_000_000;
    $display("TIMEOUT!");
    $finish;
end

endmodule
