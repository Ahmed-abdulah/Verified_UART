
class driver ; 

mailbox #(transaction) gen2drv;
virtual uart_if vif;
int count =0;

function new (mailbox#(transaction) m, virtual uart_if vif);
    this.gen2drv =m;
    this.vif=vif;
endfunction


task reset;
    vif.rst <=1'b0;
    vif.data_in <=8'h1;
    vif.wr_en <=1'b0;
    vif.rdy_clr<=1'b0;
repeat(10)@(posedge vif.clk);

vif.rst<=1'b1;

repeat(10)@(posedge vif.clk);

endtask


task drive(transaction tr);
@(posedge vif.clk);
    vif.data_in<= tr.data_in;
    vif.wr_en<=tr.wr_en;

 if(tr.wr_en)
 begin
    wait(vif.busy);
    @(posedge vif.clk);
    vif.wr_en<=1'b0;

    wait(vif.ready);

    @(posedge vif.clk);
    vif.rdy_clr<=1'b1;

    wait(!vif.ready);
    @(posedge vif.clk);
    vif.rdy_clr<=1'b0;

    wait(!vif.busy);
 end
 else
   begin
    
   end
endtask


task  run();
    transaction tr;
    forever begin
        
    
    gen2drv.get(tr);
    drive(tr);
    count ++;
    end
endtask //
endclass