`timescale 1ns/1ps

module uart_tb;

    // Approximate clock cycles per bit (50 MHz / 9600 baud). Used only for timeouts.
    localparam BIT = 5209;

    reg        clk     = 0;
    reg        rst     = 0;          // active-low reset
    reg  [7:0] data_in = 8'd0;
    reg        wr_en   = 0;
    reg        rdy_clr = 0;
    wire       ready;
    wire       busy;
    wire [7:0] data_out;

    UART dut (
        .clk(clk),
        .rst(rst),
        .data_in(data_in),
        .wr_en(wr_en),
        .rdy_clr(rdy_clr),
        .ready(ready),
        .busy(busy),
        .data_out(data_out)
    );

    // 50 MHz clock
    always #10 clk = ~clk;

    integer errors = 0;
    integer t;

    task check_idle;
        begin
            if (ready !== 1'b0 || busy !== 1'b0) begin
                errors = errors + 1;
                $display("FAIL @%0t: idle state wrong (ready=%b busy=%b), expected 0 and 0",
                         $time, ready, busy);
            end else
                $display("PASS @%0t: idle state ok (ready low, busy low)", $time);
        end
    endtask

    // Send one byte through tx, let it travel into rx, and check what comes out.
    task send_and_check(input [7:0] value);
        begin
            // 1. write the byte, hold wr_en until busy goes high
            @(negedge clk);
            data_in = value;
            wr_en   = 1;
            t = 0;
            while (busy !== 1'b1 && t < 2*BIT) begin
                @(negedge clk);
                t = t + 1;
            end
            if (busy !== 1'b1) begin
                $display("FAIL: busy never went high for 0x%02h", value);
                $finish;
            end
            wr_en = 0;

            // 2. wait for the receiver to report a byte
            t = 0;
            while (ready !== 1'b1 && t < 16*BIT) begin
                @(negedge clk);
                t = t + 1;
            end
            if (ready !== 1'b1) begin
                $display("FAIL: ready never went high for 0x%02h", value);
                $finish;
            end

            // 3. compare the received byte with the sent byte
            if (data_out !== value) begin
                errors = errors + 1;
                $display("FAIL: sent 0x%02h, received 0x%02h", value, data_out);
            end else
                $display("PASS: sent 0x%02h, received 0x%02h", value, data_out);

            // 4. clear ready (hold rdy_clr until ready drops)
            rdy_clr = 1;
            t = 0;
            while (ready !== 1'b0 && t < 2*BIT) begin
                @(negedge clk);
                t = t + 1;
            end
            rdy_clr = 0;
            if (ready !== 1'b0) begin
                errors = errors + 1;
                $display("FAIL: ready did not clear after rdy_clr for 0x%02h", value);
            end

            // 5. wait for the transmitter to finish before the next byte
            t = 0;
            while (busy !== 1'b0 && t < 2*BIT) begin
                @(negedge clk);
                t = t + 1;
            end
            if (busy !== 1'b0) begin
                errors = errors + 1;
                $display("FAIL: busy did not drop after 0x%02h", value);
            end
        end
    endtask

    // ---------------- stimulus ----------------
    initial begin
        // reset: nothing ready, not busy
        rst = 0;
        repeat (4) @(negedge clk);
        check_idle;

        @(negedge clk);
        rst = 1;                          // release reset
        repeat (3) @(negedge clk);
        check_idle;                       // still idle, nothing sent

        send_and_check(8'hA5);
        send_and_check(8'h3C);
        send_and_check(8'h00);            // all zeros
        send_and_check(8'hFF);            // all ones

        if (errors == 0)
            $display("PASS: all checks passed");
        else
            $display("FAIL: %0d error(s) found", errors);

        $finish;
    end

endmodule