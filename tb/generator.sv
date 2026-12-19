

class generator ; 
int count;
mailbox #(transaction) gen2drv;


function new(mailbox#(transaction) m, int count);
    this.gen2drv =m;
    this.count = count;
endfunction

task run();
transaction tr;
repeat(count)
begin
    tr =new();

    if(!tr.randomize()) $fatal(1,"randomization failed!");
    tr.display("gen");
    gen2drv.put(tr);
end
endtask
endclass


// module gen_test;
// generator gen;
// transaction tr;
// mailbox #(transaction) m;

// initial
// begin
// m = new();
// gen =new(m,10);

// gen.run();
// repeat(10)
// begin
// m.get(tr);
// tr.display("got");
// end
// end
// endmodule