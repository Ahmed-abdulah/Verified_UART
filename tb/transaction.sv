class transaction ; 

rand bit [7:0] data_in;
rand bit       wr_en;


constraint wr_en_cons  {
 wr_en dist {0 := 2, 1:=8};   
}

constraint data_in_cons {
    data_in dist {8'hFF:=10 , 8'h00 :=10, [8'h01:8'hFE] :/80};
}

function void display(string tag = "");
    $display("[%0t] %s data_in=0x%02h wr_en=%0b" ,$time,tag,data_in,wr_en);
    
endfunction
endclass

// module tr_test;
//     transaction tr;
//     int writes;
//     int ones;
//     int zeroes;
// initial begin
    
//     tr =new();
//     for (int i = 0;i <1000 ;i++ ) begin
        
    
//     begin
//         if(!tr.randomize()) $fatal(1,"randomization failed!");
//         if(i<5) tr.display("gen");
//         if (tr.wr_en == 1'b1) begin
//             writes ++;
//         end
//         if(tr.data_in == 8'h00) zeroes++;
//         if(tr.data_in == 8'hFF) ones++;
//     end
// end
//     $display("no of writes =%0d", writes);
//     $display("no of ones =%0d", ones);
//     $display("no of zeros =%0d", zeroes);

// end


    
// endmodule