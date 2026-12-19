`timescale 1ns/1ps

module baud_generator_tb;

    parameter baud_rate = 9600;
    parameter Freq      = 50_000_000;
    parameter sample    = 16;

    // Your design compares counter == N, so a pulse comes every N+1 cycles.
    // If you change the design to compare with N-1, remove the "+ 1" below.
    localparam RX_PERIOD  = Freq / (baud_rate * sample) + 1;   // 326
    localparam TX_PERIOD  = Freq / baud_rate + 1;              // 5209

    localparam RUN_CYCLES = 4 * TX_PERIOD + 10;                // how long to run
    localparam EXP_RX     = RUN_CYCLES / RX_PERIOD;            // expected rx pulses
    localparam EXP_TX     = RUN_CYCLES / TX_PERIOD;            // expected tx pulses

    reg  clk = 0;
    reg  rst = 0;
    wire rx_en, tx_en;

    baud_generator #(
        .baud_rate(baud_rate),
        .Freq(Freq),
        .sample(sample)
    ) dut (
        .rst(rst),
        .clk(clk),
        .rx_en(rx_en),
        .tx_en(tx_en)
    );

    // 50 MHz clock (20 ns period)
    always #10 clk = ~clk;

    // ---------------- checker ----------------
    integer cycle    = 0;     // clock cycles since reset was released
    integer rx_last  = 0;     // cycle of the previous rx_en pulse
    integer tx_last  = 0;     // cycle of the previous tx_en pulse
    integer rx_count = 0;
    integer tx_count = 0;
    integer errors   = 0;
    reg     rx_prev  = 0;
    reg     tx_prev  = 0;

    // Sample on the falling edge so the outputs are stable (no race).
    always @(negedge clk) begin
        if (!rst) begin
            // During reset: restart the measurements, enables must be 0.
            cycle   = 0;
            rx_last = 0;
            tx_last = 0;
            rx_prev = 0;
            tx_prev = 0;
            if (rx_en !== 1'b0 || tx_en !== 1'b0) begin
                $display("FAIL @%0t: enables are not 0 during reset", $time);
                errors = errors + 1;
            end
        end else begin
            cycle = cycle + 1;

            if (rx_en === 1'bx || tx_en === 1'bx) begin
                $display("FAIL @%0t: enable is X", $time);
                errors = errors + 1;
            end

            // ---- rx_en ----
            if (rx_en && rx_prev) begin
                $display("FAIL @%0t: rx_en is high for more than one cycle", $time);
                errors = errors + 1;
            end
            if (rx_en && !rx_prev) begin
                rx_count = rx_count + 1;
                if ((cycle - rx_last) != RX_PERIOD) begin
                    $display("FAIL @%0t: rx_en spacing = %0d cycles, expected %0d",
                             $time, cycle - rx_last, RX_PERIOD);
                    errors = errors + 1;
                end
                rx_last = cycle;
            end
            rx_prev = rx_en;

            // ---- tx_en ----
            if (tx_en && tx_prev) begin
                $display("FAIL @%0t: tx_en is high for more than one cycle", $time);
                errors = errors + 1;
            end
            if (tx_en && !tx_prev) begin
                tx_count = tx_count + 1;
                $display("tx_en pulse %0d at cycle %0d (spacing %0d)",
                         tx_count, cycle, cycle - tx_last);
                if ((cycle - tx_last) != TX_PERIOD) begin
                    $display("FAIL @%0t: tx_en spacing = %0d cycles, expected %0d",
                             $time, cycle - tx_last, TX_PERIOD);
                    errors = errors + 1;
                end
                tx_last = cycle;
            end
            tx_prev = tx_en;
        end
    end

    // ---------------- stimulus ----------------
    initial begin
        rst = 0;                          // active-low reset: hold it low first
        repeat (5) @(negedge clk);
        #1 rst = 1;                       // release reset

        repeat (RUN_CYCLES) @(negedge clk);

        if (rx_count != EXP_RX) begin
            $display("FAIL: counted %0d rx_en pulses, expected %0d", rx_count, EXP_RX);
            errors = errors + 1;
        end
        if (tx_count != EXP_TX) begin
            $display("FAIL: counted %0d tx_en pulses, expected %0d", tx_count, EXP_TX);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS: rx_en every %0d cycles (%0d pulses), tx_en every %0d cycles (%0d pulses)",
                     RX_PERIOD, rx_count, TX_PERIOD, tx_count);
        else
            $display("FAIL: %0d error(s) found", errors);

        $finish;
    end

endmodule