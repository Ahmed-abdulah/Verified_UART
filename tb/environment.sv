class environment ; 

virtual uart_if vif;

int N_trans;

generator gen ;
driver drv ;
monitor mon;
scoreboard scr;
ref_model rm;


mailbox#(transaction) gen2drv;
mailbox#(logic [7:0]) mon2rm, mon2sb,rm2sb;

function new(virtual uart_if vif, int N);
    this.vif =vif;
    this.N_trans=N;

    mon2rm=new();
    mon2sb=new();
    gen2drv = new();
    rm2sb =new();

    mon=new(vif,mon2rm, mon2sb);
    gen = new(gen2drv,N);
    drv = new(gen2drv, vif);
    rm =new(mon2rm,rm2sb);
    scr = new(mon2sb,rm2sb);
endfunction

task pre_test();
    drv.reset();
endtask

task test();
      fork
        gen.run();
        drv.run();  
        mon.run();  
        rm.run();
        scr.run();
    join_none
endtask
task post_test();
        wait(drv.count == N_trans);
         repeat(10) @(posedge vif.clk); $display("Transactions have finsished");
         scr.report();
endtask
task run();
        pre_test();
        test();
        post_test();
    endtask

endclass