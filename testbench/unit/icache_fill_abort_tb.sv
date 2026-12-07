// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1

`include "config.vh"

module icache_fill_abort_tb;
  import cvw::*;
  `include "parameter-defs.vh"

  localparam int LINELEN = P.ICACHE_LINELENINBITS;
  localparam int NUMSETS = P.ICACHE_WAYSIZEINBYTES*8/LINELEN;
  localparam int NUMWAYS = P.ICACHE_NUMWAYS;
  localparam int OFFSETLEN = $clog2(LINELEN/8);
  localparam int SETLEN = $clog2(NUMSETS);
  localparam int BEATS = LINELEN/P.AHBW;
  localparam int BEAT_BITS = $clog2(BEATS);

  bit clk, reset, MemReset;
  logic MemResetDone, FlushStage, BusCaptureEn, CacheBusAck;
  logic [1:0] CacheRW, CacheBusRW;
  logic [P.PA_BITS-1:0] PAdr;
  logic [BEAT_BITS-1:0] BeatCountDelayed;
  logic [P.AHBW-1:0] BusReadData;
  logic [2*P.AHBW-1:0] FetchBuffer;
  logic [31:0] ReadDataWord;
  logic [P.PA_BITS-1:0] Resident [NUMWAYS];
  logic [31:0] Pattern [NUMWAYS];
  localparam logic [P.PA_BITS-1:0] BASE = P.PA_BITS'(32'h8000_0000);
  localparam int INCOMING_OFFSET = (NUMWAYS+1)*P.ICACHE_WAYSIZEINBYTES;
  localparam logic [P.PA_BITS-1:0] Incoming = BASE + P.PA_BITS'(INCOMING_OFFSET);

  always #5 clk = ~clk;

  cache #(.P(P), .PA_BITS(P.PA_BITS), .LINELEN(LINELEN), .NUMSETS(NUMSETS), .OFFSETLEN(OFFSETLEN),
          .SETLEN(SETLEN), .NUMWAYS(NUMWAYS), .AHBWLOGBWPL(BEAT_BITS), .WORDLEN(32), .MUXINTERVAL(16),
          .READ_ONLY_CACHE(1), .BANK_WIDTH(P.AHBW), .NUMBANKS(2)) dut(
    .clk, .reset, .MemReset, .MemResetDone, .Stall(1'b0), .FlushStage, .InvalidateFlushStage(1'b0),
    .CacheRW, .FlushCache(1'b0), .InvalidateCache(1'b0), .CMOpM('0),
    .NextSet(PAdr[OFFSETLEN+SETLEN-1:0]), .PAdr, .ByteMask('0), .WriteData('0),
    .CacheCommitted(), .CacheStall(), .ReadDataWord, .CacheMiss(), .CacheAccess(), .SelHPTW(1'b0),
    .CacheBusAck, .SelBusBeat(1'b0), .BeatCount('0), .BeatCountDelayed, .BusCaptureEn,
    .BusWritebackHold(1'b0), .CacheWritebackDataPhase(1'b0), .BusReadData, .FetchBuffer, .CacheBusRW, .CacheBusAdr());

  task automatic tick;
    @(negedge clk);
  endtask

  task automatic reset_cache;
    reset = 1;
    MemReset = 1;
    FlushStage = 0;
    BusCaptureEn = 0;
    CacheBusAck = 0;
    CacheRW = '0;
    PAdr = '0;
    BeatCountDelayed = '0;
    BusReadData = '0;
    FetchBuffer = '0;
    tick();
    MemReset = 0;
    while (!MemResetDone) tick();
    reset = 0;
    repeat (3) tick();
  endtask

  task automatic start_fill(input logic [P.PA_BITS-1:0] address, output logic [NUMWAYS-1:0] victim);
    PAdr = address;
    tick();
    assert (!dut.Hit) else $fatal(1, "refill target already hits");
    victim = dut.VictimWay;
    CacheRW = 2'b10;
    #1;
    assert (CacheBusRW == 2'b10) else $fatal(1, "refill did not request bus data");
    tick();
    assert (dut.ActiveWay == victim && $onehot(victim)) else $fatal(1, "refill selected wrong victim");
  endtask

  task automatic fill(input int abort_beat, input bit abort_commit, input logic [31:0] data);
    for (int b = 0; b < BEATS; b++) begin
      BeatCountDelayed = BEAT_BITS'(b);
      BusCaptureEn = 1;
      BusReadData = {data ^ 32'(b), data + 32'(b)};
      CacheBusAck = b == BEATS-1;
      FlushStage = b == abort_beat;
      #1;
      assert (dut.cachefsm.CurrState.name() == "STATE_FETCH" && dut.DataFillWriteEn &&
              BusCaptureEn && BeatCountDelayed == BEAT_BITS'(b))
        else $fatal(1, "intended refill edge was not exercised: beat %0d", b);
      tick();
      if (FlushStage) break;
    end
    BusCaptureEn = 0;
    CacheBusAck = 0;
    if (abort_beat < 0) begin
      FlushStage = abort_commit;
      #1;
      assert (dut.cachefsm.CurrState.name() == "STATE_WRITE_LINE" && dut.SetValid)
        else $fatal(1, "intended tag commit edge was not exercised");
      tick();
    end
    CacheRW = '0;
    FlushStage = 0;
    tick();
  endtask

  task automatic probe(input logic [P.PA_BITS-1:0] address, input bit expect_hit, input logic [31:0] expected);
    assert (CacheRW == '0) else $fatal(1, "tag probe must not start a refill");
    PAdr = address;
    tick();
    assert (dut.Hit == expect_hit) else $fatal(1, "unexpected validity at %h", address);
    if (expect_hit)
      assert (ReadDataWord == expected) else $fatal(1, "victim data changed at %h", address);
  endtask

  task automatic check_abort(input int beat, input bit commit);
    logic [NUMWAYS-1:0] victim;
    int old_way;
    reset_cache();
    for (int i = 0; i < NUMWAYS; i++) begin
      start_fill(BASE + P.PA_BITS'(32'(i*P.ICACHE_WAYSIZEINBYTES)), victim);
      for (int w = 0; w < NUMWAYS; w++)
        if (victim[w]) begin
          Resident[w] = PAdr;
          Pattern[w] = 32'h51ab_0123 + 32'(i);
        end
      fill(-1, 0, 32'h51ab_0123 + 32'(i));
    end
    assert (&dut.ValidWay) else $fatal(1, "all ways must be valid at the victim set");
    start_fill(Incoming, victim);
    for (int w = 0; w < NUMWAYS; w++) if (victim[w]) old_way = w;
    fill(beat, commit, 32'hdead_beef);
    probe(Resident[old_way], beat == 0, Pattern[old_way]);
    probe(Incoming, 0, '0);
    $display("PASS: I$ fill abort on beat %0d, tag commit=%b", beat, commit);
  endtask

  initial begin
    check_abort(0, 0);
    check_abort(2, 0);
    check_abort(-1, 1);
    $finish;
  end

  initial #100000 $fatal(1, "I$ fill abort test timed out");
endmodule
