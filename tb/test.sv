class test ; 

virtual uart_if vif;
environment env;
int N;

function new(virtual uart_if vif, int N);
    this.vif=vif;
    this.N=N;
    env=new(vif,N);
endfunction

task run;
env.run();
endtask

endclass