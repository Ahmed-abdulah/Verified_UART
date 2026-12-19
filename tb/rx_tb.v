`timescale 1ns/1ps
//============================================================================
// tb_rx : self-checking, text-only testbench for module rx
//
//   Run (Icarus):   iverilog -g2012 -o sim tb_rx.v rx.v && vvp sim
//   With waves:     iverilog -g2012 -DDUMP -o sim tb_rx.v rx.v && vvp sim
//
// Black-box: the DUT is driven only through its ports.  Every byte that is
// sent is pushed into a scoreboard; every rising edge of `ready` must match
// the next expected byte, and a rise with nothing pending is an error.
//
//   ERROR  = the DUT violates something a UART receiver must do
//   INFO   = behaviour that is a design choice / known limit (reported only)
//
// Conventions: rst active low, rdy_clr active high, line idles at 1,
// 8 data bits LSB first, 16 clk_en ticks per bit.
//============================================================================
module tb_rx;

  // ------------------------------------------------------------ DUT hookup
  reg        clk         = 1'b0;
  reg        rst         = 1'b0;
  reg        clk_en      = 1'b0;
  reg        rdy_clr     = 1'b0;
  reg        data_serial = 1'b1;
  wire [7:0] data_parallel;
  wire       ready;

  rx dut (.clk(clk), .rst(rst), .clk_en(clk_en), .rdy_clr(rdy_clr),
          .data_serial(data_serial),
          .data_parallel(data_parallel), .ready(ready));

  always #5 clk = ~clk;                       // 100 MHz

  // ------------------------------------------------------------ bookkeeping
  integer errors     = 0;
  integer good_bytes = 0;
  integer frames_tx  = 0;

  task fail;
    input [8*96:1] msg;
    begin
      errors = errors + 1;
      $display("[%0t ns] ERROR: %0s", $time, msg);
    end
  endtask

  // ------------------------------------------------------------ clk_en generator
  // mode 0: one tick every tick_div clocks      (1 = clk_en tied high)
  // mode 1: random spacing, 0..rnd_gap_max idle clocks between ticks
  integer tick_mode   = 0;
  integer tick_div    = 4;
  integer rnd_gap_max = 6;
  integer tick_cnt    = 0;
  integer gap_left    = 0;
  integer seed_tick   = 32'h1234;

  always @(posedge clk) begin
    if (tick_mode == 0) begin
      if (tick_cnt >= tick_div - 1) begin clk_en <= 1'b1; tick_cnt <= 0; end
      else                          begin clk_en <= 1'b0; tick_cnt <= tick_cnt + 1; end
    end else begin
      if (gap_left <= 0) begin
        clk_en   <= 1'b1;
        gap_left <= {$random(seed_tick)} % (rnd_gap_max + 1);
      end else begin
        clk_en   <= 1'b0;
        gap_left <= gap_left - 1;
      end
    end
  end

  // ------------------------------------------------------------ time helpers
  // wait_tick returns 1 ns after a clock edge on which clk_en was high, i.e.
  // exactly one tick later.  Changing data_serial right after it is race-free.
  task wait_tick;
    begin
      @(posedge clk);
      while (clk_en !== 1'b1) @(posedge clk);
      #1;
    end
  endtask

  task wait_clks;
    input integer n;
    integer w;
    begin
      for (w = 0; w < n; w = w + 1) @(posedge clk);
      #1;
    end
  endtask

  // ------------------------------------------------------------ scoreboard / monitor
  reg [7:0] exp_mem [0:8191];
  integer   wr_ptr     = 0;
  integer   rd_ptr     = 0;
  integer   rise_count = 0;
  reg [7:0] rise_data  = 8'h00;
  reg       check_en   = 1'b1;
  reg       chk_x_en   = 1'b0;
  reg       ready_d    = 1'b0;

  always @(posedge clk) begin
    ready_d <= ready;
    if (ready === 1'b1 && ready_d !== 1'b1) begin          // rising edge of ready
      rise_count = rise_count + 1;
      rise_data  = data_parallel;
      if (check_en) begin
        if (rd_ptr >= wr_ptr) begin
          errors = errors + 1;
          $display("[%0t ns] ERROR: 'ready' rose with no frame pending (data_parallel=%h)",
                   $time, data_parallel);
        end else begin
          if (data_parallel !== exp_mem[rd_ptr]) begin
            errors = errors + 1;
            $display("[%0t ns] ERROR: byte #%0d wrong: got %h, expected %h",
                     $time, rd_ptr, data_parallel, exp_mem[rd_ptr]);
          end else
            good_bytes = good_bytes + 1;
          rd_ptr = rd_ptr + 1;
        end
      end
    end
    if (chk_x_en && ((^{ready, data_parallel}) === 1'bx)) begin
      errors = errors + 1;
      $display("[%0t ns] ERROR: X/Z on an output (ready=%b data_parallel=%b)",
               $time, ready, data_parallel);
    end
  end

  // ------------------------------------------------------------ consumer model
  // ack_mode 0: never acknowledges      ack_mode 1: pulses rdy_clr after a rise
  integer ack_mode  = 0;
  integer ack_delay = 0;       // clocks between the rise and the ack
  integer ack_width = 1;       // clocks rdy_clr stays high
  integer ack_rand  = 0;       // 1: delay = 0..ack_delay, width = 1..ack_width
  integer seed_ack  = 7;
  integer d_, w_;

  initial begin : ack_thread
    forever begin
      @(posedge ready);
      if (ack_mode == 1) begin
        d_ = ack_delay;
        w_ = ack_width;
        if (ack_rand) begin
          d_ = {$random(seed_ack)} % (ack_delay + 1);
          w_ = 1 + ({$random(seed_ack)} % ack_width);
        end
        repeat (d_) @(posedge clk);
        #1 rdy_clr = 1'b1;
        repeat (w_) @(posedge clk);
        #1 rdy_clr = 1'b0;
      end
    end
  end

  // ------------------------------------------------------------ transmitter model
  integer collide_en = 0;      // 1: rdy_clr is high across stop-bit tick 7
  integer timing_chk = 0;      // 1: (no-ack tests) ready must be 1 at end of stop bit

  task drive_bit;
    input        b;
    input integer n;
    integer i;
    begin
      data_serial = b;
      for (i = 0; i < n; i = i + 1) wait_tick;
    end
  endtask

  task idle_ticks;
    input integer n;
    begin drive_bit(1'b1, n); end
  endtask

  task send_frame_full;
    input [7:0]  d;
    input integer start_ticks;
    input integer bit_ticks;
    input integer stop_ticks;
    input        stop_val;
    input        push_exp;
    integer k;
    begin
      if (push_exp) begin
        exp_mem[wr_ptr] = d;
        wr_ptr    = wr_ptr + 1;
        frames_tx = frames_tx + 1;
      end
      drive_bit(1'b0, start_ticks);
      for (k = 0; k < 8; k = k + 1) drive_bit(d[k], bit_ticks);
      if (push_exp && ready !== 1'b0)
        fail("ready is high before the stop bit: byte announced before it was complete");
      if (collide_en) begin
        drive_bit(stop_val, 6);
        rdy_clr = 1'b1;            // ack lands on the very tick the byte completes
        wait_tick;
        rdy_clr = 1'b0;
        drive_bit(stop_val, stop_ticks - 7);
      end else
        drive_bit(stop_val, stop_ticks);
      if (push_exp && timing_chk && ready !== 1'b1)
        fail("ready not high by the end of the stop bit (no ack was given)");
    end
  endtask

  task send_byte;
    input [7:0] d;
    begin send_frame_full(d, 16, 16, 16, 1'b1, 1'b1); end
  endtask

  // check that every byte sent so far has arrived
  task flush_check;
    input [8*40:1] name;
    begin
      idle_ticks(40);
      if (rd_ptr != wr_ptr) begin
        errors = errors + 1;
        $display("[%0t ns] ERROR: %0s: %0d byte(s) sent but 'ready' never rose",
                 $time, name, wr_ptr - rd_ptr);
        rd_ptr = wr_ptr;
      end
    end
  endtask

  task do_reset;
    input integer n;
    begin
      rst         = 1'b0;
      data_serial = 1'b1;
      rdy_clr     = 1'b0;
      repeat (n) @(posedge clk);
      #1;
      if (ready !== 1'b0)         fail("ready not 0 during reset");
      if (data_parallel !== 8'h00) fail("data_parallel not 0 during reset");
      rst = 1'b1;
      wait_clks(2);
    end
  endtask

  // ------------------------------------------------------------ INFO probes
  integer base_rises;

  task soft_begin;
    begin
      do_reset(3);
      check_en  = 1'b0;
      ack_mode  = 1; ack_delay = 1; ack_width = 1; ack_rand = 0;
      timing_chk = 0; collide_en = 0;
      tick_mode = 0; tick_div  = 4;
      base_rises = rise_count;
    end
  endtask

  task soft_end;
    input [8*76:1] label;
    begin
      $display("INFO  %0s -> %0d byte(s) delivered, last=%h",
               label, rise_count - base_rises, rise_data);
      do_reset(2);
      check_en = 1'b1;
    end
  endtask

  task info_decode;                       // does a frame with odd timing decode?
    input [8*80:1] label;
    input integer start_ticks;
    input integer bit_ticks;
    input integer stop_ticks;
    begin
      soft_begin;
      send_frame_full(8'hA5, start_ticks, bit_ticks, stop_ticks, 1'b1, 1'b0);
      idle_ticks(60);
      if ((rise_count - base_rises) == 1 && rise_data == 8'hA5)
        $display("INFO  %0s -> decoded correctly", label);
      else
        $display("INFO  %0s -> NOT decoded (%0d byte(s), last=%h)",
                 label, rise_count - base_rises, rise_data);
      do_reset(2);
      check_en = 1'b1;
    end
  endtask

  // ------------------------------------------------------------ main
  integer i, j, k2, dv;
  reg [7:0] rb;
  reg [7:0] pat [0:11];
  integer seed_data = 32'hC0FFEE;
  integer seed_gap  = 32'hBEEF;

  initial begin : main
`ifdef DUMP
    $dumpfile("tb_rx.vcd");
    $dumpvars(0, tb_rx);
`endif
    $display("=== tb_rx : start ===");

    // ---------------------------------------------------------------- T01
    $display("--- T01: power-up reset, idle line");
    ack_mode = 1; ack_delay = 2; ack_width = 1;
    do_reset(5);
    chk_x_en = 1'b1;
    idle_ticks(300);                                    // nothing may happen
    if (ready !== 1'b0) fail("ready asserted on an idle line");
    flush_check("T01");

    // ---------------------------------------------------------------- T02
    $display("--- T02: directed data patterns");
    pat[0]=8'h00; pat[1]=8'hFF; pat[2]=8'hA5; pat[3]=8'h5A; pat[4]=8'h01; pat[5]=8'h80;
    pat[6]=8'h55; pat[7]=8'hAA; pat[8]=8'h0F; pat[9]=8'hF0; pat[10]=8'h7F; pat[11]=8'hFE;
    for (i = 0; i < 12; i = i + 1) begin
      send_byte(pat[i]);
      idle_ticks(20);
    end
    flush_check("T02");

    // ---------------------------------------------------------------- T03
    $display("--- T03: walking ones and walking zeros (bit order / every bit position)");
    for (i = 0; i < 8; i = i + 1) begin
      send_byte(8'h01 << i);
      send_byte(~(8'h01 << i));
    end
    flush_check("T03");

    // ---------------------------------------------------------------- T04
    $display("--- T04: all 256 values, back-to-back (no idle between frames)");
    for (i = 0; i < 256; i = i + 1) send_byte(i[7:0]);
    flush_check("T04");

    // ---------------------------------------------------------------- T05
    $display("--- T05: random data, random idle gaps (0..40 ticks)");
    for (i = 0; i < 80; i = i + 1) begin
      rb = $random(seed_data);
      send_byte(rb);
      idle_ticks({$random(seed_gap)} % 41);
    end
    flush_check("T05");

    // ---------------------------------------------------------------- T06
    $display("--- T06: different clk_en rates (including clk_en tied high)");
    tick_mode = 0;
    for (j = 0; j < 6; j = j + 1) begin
      case (j)
        0: tick_div = 1;  1: tick_div = 2;  2: tick_div = 3;
        3: tick_div = 5;  4: tick_div = 8;  default: tick_div = 13;
      endcase
      for (i = 0; i < 12; i = i + 1) begin
        rb = $random(seed_data);
        send_byte(rb);
      end
      flush_check("T06 fixed divider");
    end
    tick_mode = 1;
    for (j = 0; j < 4; j = j + 1) begin
      case (j) 0: rnd_gap_max = 0; 1: rnd_gap_max = 1; 2: rnd_gap_max = 3; default: rnd_gap_max = 9; endcase
      for (i = 0; i < 16; i = i + 1) begin
        rb = $random(seed_data);
        send_byte(rb);
      end
      flush_check("T06 irregular clk_en");
    end
    tick_mode = 0; tick_div = 4;

    // ---------------------------------------------------------------- T07
    $display("--- T07: consumer / handshake behaviour");
    // (a) earliest possible ack, 1-clock pulse
    ack_mode = 1; ack_delay = 0; ack_width = 1; ack_rand = 0;
    for (i = 0; i < 10; i = i + 1) begin rb = $random(seed_data); send_byte(rb); end
    flush_check("T07a");
    // (b) random ack delay (0..120 clocks) and width (1..6 clocks)
    ack_delay = 120; ack_width = 6; ack_rand = 1;
    for (i = 0; i < 30; i = i + 1) begin rb = $random(seed_data); send_byte(rb); end
    flush_check("T07b");
    ack_rand = 0;
    // (c) consumer never acks: ready must still announce every byte
    ack_mode = 0; timing_chk = 1;
    for (i = 0; i < 12; i = i + 1) begin rb = $random(seed_data); send_byte(rb); end
    flush_check("T07c");
    // (d) ready holds while unacked, clears on a 1-clock rdy_clr, and stays low
    ack_mode = 0; timing_chk = 1;
    send_byte(8'hB4);
    repeat (400) begin @(posedge clk); if (ready !== 1'b1) fail("ready dropped without rdy_clr"); end
    #1; rdy_clr = 1'b1;
    @(posedge clk); #1; rdy_clr = 1'b0;
    if (ready !== 1'b0) fail("ready not cleared one clock after a 1-clock rdy_clr");
    repeat (400) begin @(posedge clk); if (ready !== 1'b0) fail("ready came back without a new byte"); end
    flush_check("T07d");
    // (e) ack in the middle of the stop bit must stick
    timing_chk = 0; ack_mode = 1; ack_delay = 0; ack_width = 1;
    for (i = 0; i < 6; i = i + 1) begin
      rb = $random(seed_data);
      send_byte(rb);
      if (ready !== 1'b0) fail("ack during the stop bit was overridden (ready came back)");
    end
    flush_check("T07e");
    // (f) rdy_clr tied high: a new byte must still be announced
    ack_mode = 0; timing_chk = 0; rdy_clr = 1'b1;
    for (i = 0; i < 10; i = i + 1) begin rb = $random(seed_data); send_byte(rb); end
    flush_check("T07f");
    rdy_clr = 1'b0;
    // (g) ack lands on the same tick the byte completes: the new byte must win
    ack_mode = 0; timing_chk = 1; collide_en = 1;
    for (i = 0; i < 8; i = i + 1) begin
      rb = $random(seed_data);
      send_byte(rb);
      #1; rdy_clr = 1'b1; @(posedge clk); #1; rdy_clr = 1'b0;     // clean up
      if (ready !== 1'b0) fail("ready stuck high after rdy_clr");
    end
    collide_en = 0; timing_chk = 0;
    flush_check("T07g");

    // ---------------------------------------------------------------- T08
    $display("--- T08: start-bit glitches must be rejected, receiver must recover");
    ack_mode = 1; ack_delay = 2; ack_width = 1;
    for (i = 1; i <= 14; i = i + 1) begin
      drive_bit(1'b0, i);                 // i-tick low glitch
      idle_ticks(24);
      rb = $random(seed_data);
      send_byte(rb);
      flush_check("T08 glitch then frame");
    end
    for (i = 0; i < 10; i = i + 1) begin   // repeated low/high chatter, never 16 low in a row
      drive_bit(1'b0, 9);
      drive_bit(1'b1, 1);
    end
    idle_ticks(24);
    rb = $random(seed_data); send_byte(rb);
    flush_check("T08 chatter");
    drive_bit(1'b0, 3); drive_bit(1'b1, 1);   // glitch followed by only ONE idle tick, then a real frame
    rb = $random(seed_data); send_byte(rb);
    flush_check("T08 glitch right before frame");

    // ---------------------------------------------------------------- T09
    $display("--- T09: sampling-phase skew: start bit longer by 0..6 ticks");
    for (i = 0; i <= 6; i = i + 1) begin
      rb = $random(seed_data);
      send_frame_full(rb, 16 + i, 16, 16, 1'b1, 1'b1);
      idle_ticks(20);
    end
    flush_check("T09");

    // ---------------------------------------------------------------- T10
    $display("--- T10: resets");
    ack_mode = 0; timing_chk = 0;
    send_byte(8'hC9);                       // leaves ready=1, unacknowledged
    do_reset(2);                            // do_reset checks ready/data_parallel == 0
    idle_ticks(40);
    flush_check("T10a");
    // reset in the middle of a data bit
    drive_bit(1'b0, 16); drive_bit(1'b1, 16); drive_bit(1'b0, 16);
    drive_bit(1'b1, 16); drive_bit(1'b1, 8);
    do_reset(1);
    idle_ticks(40);
    ack_mode = 1; ack_delay = 2; ack_width = 1;
    send_byte(8'h96);
    flush_check("T10b");
    // reset 3 ticks into the stop bit, before the byte is announced
    ack_mode = 0;
    drive_bit(1'b0, 16);
    for (i = 0; i < 8; i = i + 1) drive_bit(8'h6D >> i, 16);
    drive_bit(1'b1, 3);
    do_reset(1);
    idle_ticks(40);
    if (ready !== 1'b0) fail("ready asserted after a reset that aborted the frame");
    ack_mode = 1;
    send_byte(8'h3C);
    flush_check("T10c");
    // reset in the middle of the start bit, 1-clock reset pulse
    drive_bit(1'b0, 8);
    do_reset(1);
    idle_ticks(20);
    send_byte(8'hD2);
    flush_check("T10d");

    // ---------------------------------------------------------------- INFO probes
    $display("--- INFO probes: design choices / limits (not counted as errors)");
    soft_begin; drive_bit(1'b0, 15); idle_ticks(200);
    soft_end("15-tick low glitch on idle line (ideal: 0 bytes)");

    soft_begin; send_frame_full(8'hA5, 16, 16, 16, 1'b0, 1'b0); idle_ticks(60);
    soft_end("stop bit = 0, framing error (ideal: 0 bytes, or an error flag)");

    soft_begin; drive_bit(1'b0, 16*30); idle_ticks(60);
    soft_end("line held low for 30 bit times, a break (ideal: at most 1 byte)");

    info_decode("start bit 16, data 16, stop bit 15 ticks (ok if next start follows)", 16, 16, 15);

    soft_begin;
    send_frame_full(8'hA5, 16, 16, 8, 1'b1, 1'b0);          // half-length stop bit...
    send_frame_full(8'h3C, 16, 16, 16, 1'b1, 1'b0);         // ...then the next frame at once
    idle_ticks(60);
    soft_end("stop bit only 8 ticks long, next frame immediately (ideal: 2 bytes)");

    info_decode("start-bit skew +7 ticks",           16+7, 16, 16);
    info_decode("start-bit skew +8 ticks",           16+8, 16, 16);
    info_decode("bit time 15 ticks (6.25 % fast tx)", 15, 15, 15);
    info_decode("bit time 17 ticks (6.25 % slow tx)", 17, 17, 17);
    info_decode("bit time 16 ticks (baseline)",       16, 16, 16);

    // ---------------------------------------------------------------- summary
    idle_ticks(50);
    $display("=== tb_rx : %0d frames sent, %0d bytes verified, %0d error(s) ===",
             frames_tx, good_bytes, errors);
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL");
    $finish;
  end

  initial begin : watchdog
    #800_000_000;
    $display("RESULT: FAIL (watchdog timeout, simulation hung)");
    $finish;
  end

endmodule