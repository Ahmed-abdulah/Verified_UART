`timescale 1ns/1ps

module tx_tb;

    // Clock cycles per bit time. Small on purpose so the simulation is fast
    // (the real design gets 5209 from the baud generator). Keep it even.
    localparam B = 16;

    reg        clk     = 0;
    reg        rst     = 0;          // active-low reset
    reg  [7:0] data_in = 8'd0;
    reg        clk_en  = 0;
    reg        wr_en   = 0;
    wire       busy;
    wire       data_serial;

    tx dut (
        .clk(clk),
        .rst(rst),
        .data_in(data_in),
        .clk_en(clk_en),
        .wr_en(wr_en),
        .busy(busy),
        .data_serial(data_serial)
    );

    // 50 MHz clock
    always #10 clk = ~clk;

    // clk_en: a one-cycle pulse every B clock cycles (stands in for the baud generator)
    integer cnt = 0;
    always @(posedge clk) begin
        if (cnt == B-1) begin
            cnt    <= 0;
            clk_en <= 1;
        end else begin
            cnt    <= cnt + 1;
            clk_en <= 0;
        end
    end

    // ---------------- checker ----------------
    integer errors = 0;
    integer t;
    integer i;
    reg [7:0] got;
    reg       start_bit;
    reg       stop_bit;
    reg       busy_ok;

    task check_idle;
        begin
            if (data_serial !== 1'b1 || busy !== 1'b0) begin
                $display("FAIL @%0t: idle state wrong (data_serial=%b busy=%b), expected 1 and 0",
                         $time, data_serial, busy);
                errors = errors + 1;
            end else
                $display("PASS @%0t: idle state ok (line high, busy low)", $time);
        end
    endtask

    // Send one byte, then read the frame back from data_serial like a receiver would:
    // find the falling edge, sample in the middle of each bit.
    task send_and_check(input [7:0] value);
        begin
            // 1. request the transmission
            @(negedge clk);
            data_in = value;
            wr_en   = 1;

            // 2. wait for busy to go high, then release wr_en
            t = 0;
            while (busy !== 1'b1 && t < 3*B) begin
                @(negedge clk);
                t = t + 1;
            end
            if (busy !== 1'b1) begin
                $display("FAIL: busy never went high for 0x%02h", value);
                $finish;
            end
            wr_en = 0;

            // 3. wait for the falling edge of the start bit
            t = 0;
            while (data_serial !== 1'b0 && t < 3*B) begin
                @(negedge clk);
                t = t + 1;
            end
            if (data_serial !== 1'b0) begin
                $display("FAIL: no start bit seen for 0x%02h", value);
                $finish;
            end

            // 4. sample: middle of the start bit, 8 data bits (LSB first), stop bit
            repeat (B/2) @(negedge clk);
            start_bit = data_serial;
            busy_ok   = busy;
            for (i = 0; i < 8; i = i + 1) begin
                repeat (B) @(negedge clk);
                got[i]  = data_serial;
                busy_ok = busy_ok & busy;
            end
            repeat (B) @(negedge clk);
            stop_bit = data_serial;
            busy_ok  = busy_ok & busy;

            // 5. busy must drop when the stop bit is over
            t = 0;
            while (busy !== 1'b0 && t < 2*B) begin
                @(negedge clk);
                t = t + 1;
            end

            // 6. report
            if (start_bit !== 1'b0 || got !== value || stop_bit !== 1'b1 ||
                busy_ok !== 1'b1 || busy !== 1'b0 || data_serial !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL: sent 0x%02h -> start=%b data=0x%02h stop=%b busy_during=%b busy_end=%b line_end=%b",
                         value, start_bit, got, stop_bit, busy_ok, busy, data_serial);
            end else
                $display("PASS: sent 0x%02h -> start=0 data=0x%02h stop=1 busy ok", value, got);
        end
    endtask

    // ---------------- stimulus ----------------
    initial begin
        // reset: line must be high and busy low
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