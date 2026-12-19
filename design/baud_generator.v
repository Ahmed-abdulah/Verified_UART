module baud_generator #(
    parameter baud_rate=9600,
    parameter Freq=50_000_000,
    parameter sample=16
    )(
    input wire rst,
    input wire clk,
    output reg rx_en,
    output reg tx_en
);
localparam N_tx = Freq/baud_rate;
localparam N_rx = Freq/(baud_rate*sample);
reg [$clog2(N_tx)-1:0] tx_count ;
reg [$clog2(N_rx)-1:0] rx_count ;

always@(posedge clk)
begin
    if(~rst)
    begin
        tx_count<='b0;
        tx_en<='b0;
    end
    else
    begin

        tx_en <=1'b0;
        tx_count <= tx_count + 1;
        if(tx_count == N_tx)
        begin
            tx_count <= 0;
            tx_en <=1'b1;

       end
    end
    
end

always@(posedge clk)
begin
    if(~rst)
    begin
        rx_count<='b0;
        rx_en<='b0;
    end
    else
    begin
        rx_en<=1'b0;
        rx_count <= rx_count + 1;
        if(rx_count == N_rx)
        begin
            rx_count <= 0;
            rx_en <=1'b1;

       end
    end
    
end

endmodule
