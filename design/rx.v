module rx (
    input wire clk,
    input wire rst,
    input wire clk_en,
    input wire rdy_clr,
    input wire data_serial,

    output reg [7:0] data_parallel,
    output reg       ready

);


localparam START = 2'b00;
localparam DATA  = 2'b01;
localparam STOP  = 2'b10;


reg [1:0] state;
reg [3:0] sample =0;
reg [2:0] counter;


//sample counter

always @(posedge clk)
    begin
        if(~rst)
            sample<='b0;                         // CHANGED: was counter
        else
            if (clk_en) begin
                if(state == START && data_serial)
                    sample<=0;                   // CHANGED: was counter
                else
                    sample<=sample+1;            // CHANGED: was counter
            end
    end
//bit counter
always @ (posedge clk)
    begin
        if (~rst) begin
            counter<='b0;
        end
        else
        begin
          if(clk_en &  state==DATA & sample == 4'd15) 
             counter<=counter+1;
            else if (state!=DATA)
             counter<=0;
           end
        
    end

always@(posedge clk)
begin
    if(~rst)
    begin
      ready<=1'b0;
      data_parallel<=8'b0;
    end
    else
  begin
    if(rdy_clr)
        ready<=1'b0;
    
    if(clk_en &&state == DATA && sample ==4'd7)
        begin
        ready<=1'b0;
        data_parallel[counter]<=data_serial;
        end
    if(state ==STOP && clk_en &&sample ==4'd7 && data_serial )
        begin
            ready<=1'b1;
        end
  end
end

always @(posedge clk)
begin
    if(~rst)
        state<=START;
    else
        if(clk_en)
        begin
          
        
        begin
            case (state)
                START:begin
                    if (sample == 15) begin
                        state<=DATA;
                    end
                    else
                        state<=START;
                end 
                DATA:
                begin
                    if (counter == 7 && sample == 15) begin
                        state <= STOP;
                    end
                    else
                        state<=DATA;
                end
                STOP:
                begin
                    if(sample==15)
                        state<=START; 
                    else
                        state<=STOP;
                    end

                    
                default:
                    state<=START;
            endcase
        end 
end
end
endmodule
