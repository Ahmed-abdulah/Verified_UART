module tx (
    input wire clk,
    input wire rst,
    input wire [7:0] data_in,
    input wire clk_en,
    input wire wr_en,
    
    output reg busy,
    output reg data_serial
    
);

localparam IDLE = 2'b00;
localparam START =2'b01;
localparam DATA =2'b10;
localparam STOP =2'b11;

reg [1:0] state =IDLE;
reg [7:0] latch_data;
reg [2:0] counter = 0;


always@(posedge clk)
begin
    if (~rst) begin
        counter<='b0;
    end
    else
        begin
            if(state == DATA && clk_en)
                counter<=counter+1'b1;
        end
end
always@(posedge clk)
begin
    if(~rst)
    begin
        state<=IDLE;
        busy<='b0;
        data_serial<='b1;
        latch_data<='b0;
    end
    else
    begin
        case (state)
           IDLE :
            begin
                if(wr_en && clk_en)
                    begin
                        state<=START;
                        latch_data<=data_in;
                        busy<=1'b1;
                    end 
                else
                    begin
                        state<=IDLE;
                    end
            end 
          START:
            begin

                data_serial<=1'b0;
                if (clk_en) begin
                    state<=DATA;
                end
                else
                begin
                    state<=START;
                end
            end
          DATA:
            begin
                
                data_serial<=latch_data[counter];
                 if(counter==7 && clk_en)
                   begin
                
                     state<=STOP;
                end
                
                else
                    begin
                        state<=DATA;
                    end
            end
          STOP:
          begin
            data_serial<=1'b1;

            if (clk_en) begin
                busy<=1'b0;
                state<=IDLE;
            end
          end
            
            default: 
            begin
              state<=IDLE;
              busy<='b0;
              data_serial<='b1;
            end
        endcase
    end
end
endmodule
