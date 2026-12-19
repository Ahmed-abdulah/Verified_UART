class scoreboard ; 
mailbox#(logic [7:0]) mon2sb;
mailbox#(logic [7:0]) rm2sb;
int passed =0, failed=0;

function new(mailbox#(logic [7:0]) mon2sb,mailbox#(logic [7:0]) rm2sb);
    this.mon2sb=mon2sb;
    this.rm2sb=rm2sb;
    
endfunction

task  run();
    logic [7:0] actual;
    logic [7:0] expected;

    forever
    begin
        mon2sb.get(actual);
        rm2sb.get(expected);
        if (actual === expected) begin
            passed++;
            $display("[SB] PASS: expected 0x%02h, got 0x%02h", expected, actual);
        end
        else
            begin
            failed++;
            $display("[SB] FAILED: expected 0x%02h, got 0x%02h", expected, actual);
    end
    end

    


endtask //

    function void report();
        $display("[SB] passed=%d , failed = %d",passed, failed);
    endfunction
endclass