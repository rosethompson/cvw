// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1

  if (P.BUS_SUPPORTED && P.ICACHE_SUPPORTED && P.DCACHE_SUPPORTED) begin : cachebusprobe
    always @(posedge clk)
      if (!reset && $test$plusargs("CACHE_BUS_TRACE"))
        $display("CACHEBUS %0t I %h %b %b %b %h %b %b %b %s D %h %b %b %b %h %b %b %b %b %h %s",
          $time, dut.core.ifu.PCPF, dut.core.ifu.bus.icache.icache.CacheRW, dut.core.ifu.bus.icache.icache.Hit,
          dut.core.IFUHREADY, dut.core.IFUHADDR, dut.core.IFUHTRANS, dut.core.ifu.bus.icache.ICacheBusAck, dut.core.StallD,
          dut.core.ifu.bus.icache.icache.cachefsm.CurrState.name(),
          dut.core.lsu.PAdrM, dut.core.lsu.bus.dcache.dcache.CacheRW, dut.core.lsu.bus.dcache.dcache.Hit,
          dut.core.LSUHREADY, dut.core.LSUHADDR, dut.core.LSUHTRANS, dut.core.LSUHWRITE,
          dut.core.lsu.bus.dcache.DCacheBusAck, dut.core.StallW, dut.core.LSUHWDATA,
          dut.core.lsu.bus.dcache.dcache.cachefsm.CurrState.name());
  end

`ifndef CACHE_BANK_BASELINE
  if (P.BUS_SUPPORTED && P.ICACHE_SUPPORTED && P.AHBW == 64 && P.ICACHE_LINELENINBITS == 256 && P.ZCA_SUPPORTED) begin : icacheedgeprobe
    logic [P.PA_BITS-1:0] TargetPC;
    logic CheckOddHit;
    initial CheckOddHit = $value$plusargs("CACHE_ODD_IHIT=%h", TargetPC);
    always @(posedge clk)
      if (!reset && CheckOddHit && dut.core.ifu.PCPF == TargetPC &&
          dut.core.ifu.bus.icache.icache.Hit && !dut.core.StallD && !dut.core.FlushD) begin
        assert (!dut.core.ifu.Spill.SelSpillF && !dut.core.ifu.SelSpillNextF &&
                dut.core.ifu.PostSpillInstrRawF == 32'h00150513 &&
                $past(dut.core.ifu.bus.icache.icache.DataCe &&
                      dut.core.ifu.bus.icache.icache.BankAddr[0][0] == 1'b1 &&
                      dut.core.ifu.bus.icache.icache.BankAddr[1][0] == 1'b0))
          else $fatal(1, "same-line odd-bank I$ hit did not return from adjacent rows without a spill");
        $display("CACHEEDGE odd-bank I$ hit used rows 1/0 without a spill");
      end
  end

  if (P.BUS_SUPPORTED && P.DCACHE_SUPPORTED && P.LLEN == 64 && P.DCACHE_LINELENINBITS == 512 && P.ZICCLSM_SUPPORTED) begin : dcacheedgeprobe
    always @(posedge clk)
      if (!reset && $test$plusargs("CACHE_STORE_CLAMP") && dut.core.lsu.PAdrM[5:0] == 6'h3c &&
          dut.core.lsu.bus.dcache.dcache.cachefsm.CurrState.name() == "STATE_WRITE_LINE" &&
          dut.core.lsu.bus.dcache.dcache.CacheRW[0]) begin
        assert (dut.core.lsu.bus.dcache.dcache.ByteMask == 16'h0ff0 &&
                dut.core.lsu.bus.dcache.dcache.BankWriteSel == 2'b10 &&
                dut.core.lsu.bus.dcache.dcache.BankBwe[0] == 8'h00 &&
                dut.core.lsu.bus.dcache.dcache.BankBwe[1] == 8'hf0)
          else $fatal(1, "cross-line store miss did not clamp the wrapped bank mask");
        $display("CACHEEDGE cross-line store miss clamped 0ff0 to bank masks 00/f0");
      end
  end

  if (P.BUS_SUPPORTED && P.DCACHE_SUPPORTED && P.ZICBOZ_SUPPORTED && P.DCACHE_NUMWAYS > 1) begin : cachezeroprobe
    logic ZeroSweep;
    bit InterruptTest, InterruptPending, InterruptTaken;
    logic [P.DCACHE_NUMWAYS-1:0] ZeroHitWay;
    int unsigned ZeroCount = 0;
    initial InterruptTest = $test$plusargs("CACHE_ZERO_INTERRUPT");
    assign ZeroSweep = dut.core.lsu.bus.dcache.dcache.cachefsm.CurrState.name() == "STATE_ZERO";
    always @(negedge clk)
      if (!reset && InterruptTest && ZeroSweep && !InterruptPending) begin
        assert (!dut.core.lsu.bus.dcache.dcache.ZeroRowFlag)
          else $fatal(1, "interrupt test requires a multi-row zero sweep");
        force dut.MTimerInt = 1'b1;
        InterruptPending = 1'b1;
        $display("CACHEZERO interrupt asserted within the sweep");
      end else if (InterruptTaken) release dut.MTimerInt;

    always @(posedge clk) begin
      if (!reset && InterruptTest && InterruptPending && !InterruptTaken && dut.core.TrapM) begin
        assert (!ZeroSweep) else $fatal(1, "timer interrupt taken during cbo.zero");
        InterruptTaken <= 1'b1;
        $display("CACHEZERO pending timer interrupt taken after the sweep");
      end
      if (!reset && $test$plusargs("CACHE_ZERO_LRU") && ZeroSweep && dut.core.lsu.bus.dcache.dcache.ZeroRowFlag) begin
        assert (dut.core.lsu.bus.dcache.dcache.LRUWriteEn &&
                dut.core.lsu.bus.dcache.dcache.vict.LRUUpdateWay == dut.core.lsu.bus.dcache.dcache.ActiveWay)
          else $fatal(1, "cbo.zero updated LRU for the wrong way");
        if (ZeroCount == 0) begin
          assert ((&dut.core.lsu.bus.dcache.dcache.ValidWay) && dut.core.lsu.bus.dcache.dcache.Hit &&
                  dut.core.lsu.bus.dcache.dcache.ActiveWay != dut.core.lsu.bus.dcache.dcache.VictimWay)
            else $fatal(1, "cbo.zero did not hit a non-victim in a full set");
          ZeroHitWay <= dut.core.lsu.bus.dcache.dcache.ActiveWay;
        end else if (ZeroCount == 1) begin
          assert (dut.core.lsu.bus.dcache.dcache.ActiveWay != ZeroHitWay)
            else $fatal(1, "cbo.zero miss evicted the just-zeroed way");
          $display("CACHEZERO LRU selected and retained the non-victim zero hit");
        end
        ZeroCount <= ZeroCount + 1;
      end
    end
  end
`endif
