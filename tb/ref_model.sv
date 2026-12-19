class ref_model ; 
mailbox#(logic [7:0]) rm2sb;
mailbox#(logic [7:0]) mon2rm;


function new (mailbox#(logic [7:0]) mon2rm, mailbox#(logic [7:0]) rm2sb);
    this.mon2rm=mon2rm;
    this.rm2sb=rm2sb;
endfunction

task  run();
    logic [7:0] d;
    forever
    begin
       mon2rm.get(d);
       rm2sb.put(d); 
    end
    
endtask //
endclass