///////////////////////////////////////////
// cacheresetcheck.sv
//
// Written: Rose Thompson rose@rosethompson.net
//
// Purpose: Verify that reset writes and clears every set and way of the
//          behavioral L1 I$/D$ tag and data RAMs.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2021-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module cacheresetcheck import cvw::*; #(parameter cvw_t P) (
  input logic clk,
  input logic reset,
  input logic MemReset
);

  localparam int ISETS = (P.ICACHE_WAYSIZEINBYTES * 8) / P.ICACHE_LINELENINBITS;
  localparam int DSETS = (P.DCACHE_WAYSIZEINBYTES * 8) / P.DCACHE_LINELENINBITS;
  localparam int INUMBANKS = P.ICACHE_SUPPORTED && P.ZCA_SUPPORTED && P.ICACHE_LINELENINBITS > P.AHBW ? 2 : 1;
  localparam int DNUMBANKS = P.DCACHE_SUPPORTED && P.ZICCLSM_SUPPORTED ? 2 : 1;
  localparam int IDATA_DEPTH = P.BUS_SUPPORTED && P.ICACHE_SUPPORTED ? ISETS * (P.ICACHE_LINELENINBITS/P.AHBW/INUMBANKS) : 0;
  localparam int DDATA_DEPTH = P.BUS_SUPPORTED && P.DCACHE_SUPPORTED ? DSETS * (P.DCACHE_LINELENINBITS/P.LLEN/DNUMBANKS) : 0;
  logic resetD, ResetFallingEdge, TrackSweep;
  logic SeenMemReset;

  flop #(1) ResetDelayCheckReg(clk, reset, resetD);
  assign ResetFallingEdge = resetD & ~reset;
  assign TrackSweep = SeenMemReset & reset;

  if (P.BUS_SUPPORTED & (P.ICACHE_SUPPORTED | P.DCACHE_SUPPORTED) & !P.USE_SRAM) begin : memresettrack
    always_ff @(posedge clk)
      if (MemReset)                  SeenMemReset <= 1'b1;
      else if (ResetFallingEdge)     SeenMemReset <= 1'b0;

    always @(posedge clk)
      if (ResetFallingEdge)
        assert (SeenMemReset)
          else $fatal(1, "cacheresetcheck: system reset deasserted without observing MemReset");
  end

  if (P.BUS_SUPPORTED && P.ICACHE_SUPPORTED && P.DCACHE_SUPPORTED && !P.USE_SRAM && IDATA_DEPTH != DDATA_DEPTH) begin : staggeredcheck
    localparam bit InstrFirst = IDATA_DEPTH < DDATA_DEPTH;
    logic SawExpectedFirst, FirstDone, LastDone, FirstWaiting, FirstBusIdle;
    assign FirstDone = InstrFirst ? dut.InstrMemResetDone : dut.DataMemResetDone;
    assign LastDone = InstrFirst ? dut.DataMemResetDone : dut.InstrMemResetDone;
    assign FirstWaiting = InstrFirst ? (dut.core.ifu.bus.icache.icache.cachefsm.CurrState.name() == "STATE_RESET_WAIT") :
                                       (dut.core.lsu.bus.dcache.dcache.cachefsm.CurrState.name() == "STATE_RESET_WAIT");
    assign FirstBusIdle = InstrFirst ? (dut.core.ifu.bus.icache.icache.CacheBusRW == 2'b00) :
                                       (dut.core.lsu.bus.dcache.dcache.CacheBusRW == 2'b00);
    always @(posedge clk) begin
      if (MemReset) SawExpectedFirst <= 1'b0;
      else if (SeenMemReset) begin
        assert (!LastDone || FirstDone)
          else $fatal(1, "cacheresetcheck: deeper cache finished reset first");
        if (FirstDone && !LastDone) begin
          SawExpectedFirst <= 1'b1;
          assert (reset && FirstWaiting && FirstBusIdle)
            else $fatal(1, "cacheresetcheck: shallower cache did not wait in reset with no bus request");
        end
      end
      if (ResetFallingEdge)
        assert (SawExpectedFirst && FirstDone && LastDone)
          else $fatal(1, "cacheresetcheck: missing staggered I$/D$ completion before reset release");
    end
  end

  if (P.BUS_SUPPORTED && P.DCACHE_SUPPORTED && P.ZICBOZ_SUPPORTED) begin : zerosweepcheck
    logic ZeroSweep, DCacheFlushStage, ZeroRowFlag;
    logic [P.PA_BITS-1:0] ZeroTargetAdr;
    logic [P.DCACHE_NUMWAYS-1:0] ZeroTargetWay;
    assign ZeroSweep = dut.core.lsu.bus.dcache.dcache.cachefsm.CurrState.name() == "STATE_ZERO";
    assign DCacheFlushStage = dut.core.lsu.bus.dcache.dcache.FlushStage;
    assign ZeroRowFlag = dut.core.lsu.bus.dcache.dcache.ZeroRowFlag;
    assign ZeroTargetAdr = dut.core.lsu.bus.dcache.dcache.PAdr;
    assign ZeroTargetWay = dut.core.lsu.bus.dcache.dcache.ActiveWay;

    assert property (@(posedge clk) disable iff (reset || MemReset) ZeroSweep |-> !DCacheFlushStage)
      else $fatal(1, "cbo.zero sweep received a non-reset flush");
    assert property (@(posedge clk) disable iff (reset || MemReset)
                     (ZeroSweep && !ZeroRowFlag) |=> (ZeroSweep && $stable(ZeroTargetAdr) && $stable(ZeroTargetWay)))
      else $fatal(1, "cbo.zero sweep exited early or changed its target");
  end

  if (P.BUS_SUPPORTED & P.ICACHE_SUPPORTED & !P.USE_SRAM) begin : icachecheck
    localparam int NUMSETS = ISETS;

    for (genvar w = 0; w < P.ICACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: I$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar b = 0; b < INUMBANKS; b++) begin : bank
        cacheresetwritecheck #(.NUMSETS(IDATA_DEPTH)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].bank[b].bankram.CacheDataMem.ce),
          .we(dut.core.ifu.bus.icache.icache.CacheWays[w].bank[b].bankram.CacheDataMem.we),
          .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].bank[b].bankram.CacheDataMem.addr),
          .bwe(1'b1));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < IDATA_DEPTH; s++)
              assert (dut.core.ifu.bus.icache.icache.CacheWays[w].bank[b].bankram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: I$ way %0d bank %0d address %0d data RAM not zero after reset", w, b, s);
          end
        end
      end
    end
  end

  if (P.BUS_SUPPORTED & P.DCACHE_SUPPORTED & !P.USE_SRAM) begin : dcachecheck
    localparam int NUMSETS   = DSETS;
    localparam int BYTELANES = P.LLEN / 8;

    for (genvar w = 0; w < P.DCACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: D$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar b = 0; b < DNUMBANKS; b++) begin : bank
        cacheresetwritecheck #(.NUMSETS(DDATA_DEPTH), .LANES(BYTELANES)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].bank[b].bankram.CacheDataMem.ce),
          .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].bank[b].bankram.CacheDataMem.we),
          .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].bank[b].bankram.CacheDataMem.addr),
          .bwe(dut.core.lsu.bus.dcache.dcache.CacheWays[w].bank[b].bankram.CacheDataMem.bwe));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < DDATA_DEPTH; s++)
              assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].bank[b].bankram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: D$ way %0d bank %0d address %0d data RAM not zero after reset", w, b, s);
          end
        end
      end
    end
  end

endmodule

module cacheresetwritecheck #(parameter int NUMSETS = 64, LANES = 1) (
  input logic                       clk, MemReset, TrackSweep, ResetFallingEdge,
  input logic                       ce, we,
  input logic [$clog2(NUMSETS)-1:0]  addr,
  input logic [LANES-1:0]           bwe
);
  logic [NUMSETS-1:0][LANES-1:0] Written;

  always @(posedge clk) begin
    if (ResetFallingEdge)
      for (int s = 0; s < NUMSETS; s++)
        assert (Written[s] === '1)
          else $fatal(1, "%m: reset sweep missed writes to set %0d (written lane mask %b)",
                      s, Written[s]);

    if (MemReset)
      Written <= '0;
    else if (TrackSweep && ce && we)
      Written[addr] <= Written[addr] | bwe;
  end
endmodule
