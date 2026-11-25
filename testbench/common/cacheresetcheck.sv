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

  if (P.BUS_SUPPORTED & P.ICACHE_SUPPORTED & P.DCACHE_SUPPORTED & !P.USE_SRAM & (ISETS < DSETS)) begin : staggeredcheck
    logic SawInstrDoneFirst;
    always @(posedge clk) begin
      if (MemReset) SawInstrDoneFirst <= 1'b0;
      else if (SeenMemReset && dut.InstrMemResetDone && !dut.DataMemResetDone) begin
        SawInstrDoneFirst <= 1'b1;
        assert (reset && dut.core.ifu.bus.icache.icache.cachefsm.CurrState.name() == "STATE_RESET_WAIT" &&
                dut.core.ifu.bus.icache.icache.CacheBusRW == 2'b00)
          else $fatal(1, "cacheresetcheck: I$ did not wait for D$ with system reset asserted and no bus request");
      end
      if (ResetFallingEdge)
        assert (SawInstrDoneFirst && dut.InstrMemResetDone && dut.DataMemResetDone)
          else $fatal(1, "cacheresetcheck: missing staggered I$/D$ completion before reset release");
    end
  end

  if (P.BUS_SUPPORTED & P.ICACHE_SUPPORTED & !P.USE_SRAM) begin : icachecheck
    localparam int NUMSETS = ISETS;
    localparam int NUMSRAM = P.ICACHE_LINELENINBITS / P.CACHE_SRAMLEN;

    for (genvar w = 0; w < P.ICACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          assert (dut.core.ifu.bus.icache.icache.CacheWays[w].ValidBits == '0)
            else $fatal(1, "cacheresetcheck: I$ way %0d ValidBits not zero after reset (%h)",
                        w, dut.core.ifu.bus.icache.icache.CacheWays[w].ValidBits);
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: I$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar wd = 0; wd < NUMSRAM; wd++) begin : sramword
        cacheresetwritecheck #(.NUMSETS(NUMSETS)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ce),
          .we(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.we),
          .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.addr),
          .bwe(1'b1));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < NUMSETS; s++)
              assert (dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: I$ way %0d word %0d set %0d data RAM not zero after reset (%h)",
                            w, wd, s, dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s]);
          end
        end
      end
    end
  end

  if (P.BUS_SUPPORTED & P.DCACHE_SUPPORTED & !P.USE_SRAM) begin : dcachecheck
    localparam int NUMSETS   = DSETS;
    localparam int NUMSRAM   = P.DCACHE_LINELENINBITS / P.CACHE_SRAMLEN;
    localparam int BYTELANES = (P.CACHE_SRAMLEN+7) / 8;

    for (genvar w = 0; w < P.DCACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].ValidBits == '0)
            else $fatal(1, "cacheresetcheck: D$ way %0d ValidBits not zero after reset (%h)",
                        w, dut.core.lsu.bus.dcache.dcache.CacheWays[w].ValidBits);
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: D$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar wd = 0; wd < NUMSRAM; wd++) begin : sramword
        cacheresetwritecheck #(.NUMSETS(NUMSETS), .LANES(BYTELANES)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ce),
          .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.we),
          .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.addr),
          .bwe(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.bwe));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < NUMSETS; s++)
              assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: D$ way %0d word %0d set %0d data RAM not zero after reset (%h)",
                            w, wd, s, dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s]);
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
