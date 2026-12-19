class monitor ; 

virtual  uart_if vif;
mailbox#(logic[7:0]) mon2rm;
mailbox#(logic [7:0]) mon2sb;

function new(virtual uart_if vif, mailbox#(logic[7:0] )mon2rm, mailbox#(logic [7:0])mon2sb);

    this.vif =vif;
    this.mon2rm=mon2rm;
    this.mon2sb=mon2sb;
endfunction


task  run();

    fork
        begin
            forever
            
                begin
                    @(posedge vif.busy);
                       mon2rm.put(vif.data_in);
                        $display("[MON] IN  : %02h", vif.data_in);
                end
            end
            begin
                forever
                begin
                    @(posedge vif.ready);
                        mon2sb.put(vif.data_out);
                        $display("[MON] OUT  : %02h", vif.data_out);
                end
            end    
    
    join
    
endtask //
endclass