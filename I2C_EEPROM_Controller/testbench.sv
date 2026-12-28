`timescale 1ns/1ps
// Behavioral EEPROM model (testbench only). No write-cycle delay is modelled.
module eeprom_model (input wire scl, inout wire sda);
  localparam bit [6:0] ADDR = 7'h50;
  localparam int M_DEV = 0, M_WORD = 1, M_DATA = 2, M_READ = 3;

  logic [7:0] mem [0:255];
  logic [7:0] sh, word_addr;
  logic       drive_low = 0, active = 0, present = 1, master_nack = 0;
  int         mode, cnt, starts = 0, stops = 0;

  assign sda = drive_low ? 1'b0 : 1'bz;

  initial for (int i = 0; i < 256; i++) mem[i] = 8'hFF;

  always @(negedge sda) if (scl === 1'b1) begin     // START
    starts++; active = 1; mode = M_DEV; cnt = 0;
  end
  always @(posedge sda) if (scl === 1'b1) begin     // STOP
    stops++; active = 0;
  end

  always @(posedge scl) if (active) begin
    if (cnt < 8) begin
      if (mode != M_READ) sh = {sh[6:0], sda};
    end else if (mode == M_READ) master_nack = (sda === 1'b1);
    cnt++;
  end

  always @(negedge scl) if (active) begin
    if (cnt == 8) begin
      drive_low = 0;
      if (mode == M_DEV) begin
        if (present && sh[7:1] == ADDR) drive_low = 1;   // ACK
        else active = 0;
      end else if (mode == M_WORD) begin
        word_addr = sh; drive_low = 1;
      end else if (mode == M_DATA) begin
        mem[word_addr] = sh; drive_low = 1;
      end
    end else if (cnt == 9) begin
      drive_low = 0; cnt = 0;
      if (mode == M_DEV)       mode = sh[0] ? M_READ : M_WORD;
      else if (mode == M_WORD) mode = M_DATA;
      else if (mode == M_READ) active = 0;
      if (mode == M_READ && active) drive_low = ~mem[word_addr][7];
    end else if (mode == M_READ && cnt > 0) begin
      drive_low = ~mem[word_addr][7 - cnt];
    end
  end
endmodule

module tb_i2c_eeprom;
  logic       clk = 0, rst_n = 0, start = 0, rw = 0;
  logic [7:0] mem_addr = 0, wdata = 0;
  wire  [7:0] rdata;
  wire        busy, done, ack_error, scl;
  tri1        sda;                                    // pull-up

  int errors = 0, checks = 0;

  always #5 clk = ~clk;

  i2c_eeprom_ctrl dut (.*);
  eeprom_model    eeprom (.scl(scl), .sda(sda));

  task automatic check(input string name, input int got, input int exp);
    checks++;
    if (got !== exp) begin
      errors++;
      $display("FAIL %s: got %0h expected %0h", name, got, exp);
    end
  endtask

  task automatic xfer(input logic is_read, input logic [7:0] a, input logic [7:0] d);
    int s0 = 0, p0 = 0;
    @(negedge clk);
    s0 = eeprom.starts; p0 = eeprom.stops;
    start = 1; rw = is_read; mem_addr = a; wdata = d;
    @(negedge clk);
    start = 0;
    @(posedge done);
    #20;
    check("START count", eeprom.starts - s0, (is_read && !ack_error) ? 2 : 1);
    check("STOP count",  eeprom.stops - p0, 1);
  endtask

  logic [7:0] ref_mem [0:255];
  logic [7:0] a, d;

  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, tb_i2c_eeprom);
    repeat (5) @(negedge clk);
    rst_n = 1;

    xfer(0, 8'h10, 8'hA5);
    check("write ACK", ack_error, 0);
    check("stored byte", eeprom.mem[8'h10], 8'hA5);
    xfer(1, 8'h10, 0);
    check("read ACK", ack_error, 0);
    check("read data", rdata, 8'hA5);
    check("master NACK at end of read", eeprom.master_nack, 1);

    for (int i = 0; i < 20; i++) begin
      a = i * 13; d = $urandom;
      ref_mem[a] = d;
      xfer(0, a, d);
    end
    for (int i = 0; i < 20; i++) begin
      a = i * 13;
      xfer(1, a, 0);
      check("random read back", rdata, ref_mem[a]);
    end

    eeprom.present = 0;                               // no device on the bus
    xfer(0, 8'h20, 8'h11);
    check("ACK error flagged", ack_error, 1);
    eeprom.present = 1;
    xfer(1, 8'h10, 0);
    check("recovery ACK", ack_error, 0);

    $display("%s: %0d checks, %0d errors", errors ? "FAIL" : "PASS", checks, errors);
    $finish;
  end

  initial begin
    #2000000;
    $display("FAIL: timeout");
    $finish;
  end
endmodule
