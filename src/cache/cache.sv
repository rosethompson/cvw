///////////////////////////////////////////
// cache.sv
//
// Written:  Rose Thompson rose@rosethompson.net 7 July 2021
// Modified: David Harris, Alec Vercruysse, Katherine Parry, Limnanthes Serafini
//
// Purpose: Configurable set-associative cache for the I$ and D$.
//
// Documentation: RISC-V System on Chip Design
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2021-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module cache import cvw::*; #(parameter cvw_t P,
                              parameter PA_BITS, LINELEN, NUMSETS, OFFSETLEN, SETLEN, NUMWAYS, AHBWLOGBWPL,
                                        WORDLEN, MUXINTERVAL, READ_ONLY_CACHE, BANK_WIDTH, NUMBANKS) (
  input  logic                   clk,
  input  logic                   reset,
  input  logic                   MemReset,
  output logic                   MemResetDone,
  input  logic                   Stall,             // Stall the cache, preventing new accesses. In-flight access finished but does not return to READY
  input  logic                   FlushStage,        // Pipeline flush of second stage (prevent writes and bus operations)
  input  logic                   InvalidateFlushStage, // Flush of the stage issuing InvalidateCache (suppresses the invalidate)
  // cpu side
  input  logic [1:0]             CacheRW,           // [1] Read, [0] Write
  input  logic                   FlushCache,        // Flush all dirty lines back to memory
  input  logic                   InvalidateCache,   // Clear all valid bits
  input  logic [3:0]             CMOpM,             // 1: cbo.inval; 2: cbo.clean; 4: cbo.flush; 8: cbo.zero
  input  logic [OFFSETLEN+SETLEN-1:0] NextSet,      // Set and offset bits of the virtual address
  input  logic [PA_BITS-1:0]     PAdr,              // Physical address
  input  logic [(WORDLEN-1)/8:0] ByteMask,          // Which bytes to write (D$ only)
  input  logic [WORDLEN-1:0]     WriteData,         // Data to write to cache (D$ only)
  output logic                   CacheCommitted,    // Cache has started bus operation that shouldn't be interrupted
  output logic                   CacheStall,        // Cache stalls pipeline during multicycle operation
  output logic [WORDLEN-1:0]     ReadDataWord,      // Word read from cache (goes to CPU and bus)
  // to performance counters to cpu
  output logic                   CacheMiss,         // Cache miss
  output logic                   CacheAccess,       // Cache access
  // lsu control
  input  logic                   SelHPTW,           // Use PAdr from Hardware Page Table Walker rather than NextSet
  // Bus fsm interface
  input  logic                   CacheBusAck,       // Bus operation completed
  input  logic                   SelBusBeat,        // Word in cache line comes from BeatCount
  input  logic [AHBWLOGBWPL-1:0] BeatCount,         // Address-phase beat in burst
  input  logic [AHBWLOGBWPL-1:0] BeatCountDelayed,  // Data-phase beat in burst
  input  logic                  BusCaptureEn, BusWritebackHold, CacheWritebackDataPhase,
  input  logic [P.AHBW-1:0]      BusReadData,
  input  logic [NUMBANKS*BANK_WIDTH-1:0] FetchBuffer,
  output logic [1:0]             CacheBusRW,        // [1] Read (cache line fetch) or [0] write bus (cache line writeback)
  output logic [PA_BITS-1:0]     CacheBusAdr        // Address for bus access
);

  // Cache parameters
  localparam                     SETTOP = SETLEN+OFFSETLEN;          // Number of set plus offset bits
  localparam                     TAGLEN = PA_BITS - SETTOP;          // Number of tag bits
  localparam                     WORDS_PER_LINE = LINELEN / BANK_WIDTH;
  localparam                     WORD_IDX_BITS = (WORDS_PER_LINE > 1) ? $clog2(WORDS_PER_LINE) : 1;
  localparam                     SRAM_ROWS_PER_LINE = WORDS_PER_LINE / NUMBANKS;
  localparam                     SRAM_ROW_BITS = $clog2(SRAM_ROWS_PER_LINE);
  localparam                     DATA_DEPTH = NUMSETS * SRAM_ROWS_PER_LINE;
  localparam                     DATA_ADDR_BITS = SETLEN + SRAM_ROW_BITS;
  localparam                     DATA_READ_WIDTH = NUMBANKS * BANK_WIDTH;
  localparam                     BANK_BYTES = BANK_WIDTH / 8;
  localparam                     BANK_OFFSET_BITS = $clog2(BANK_BYTES);
  localparam                     LLENPOVERAHBW = BANK_WIDTH / P.AHBW;
  localparam                     SUBBEAT_BITS = $clog2(LLENPOVERAHBW);

  logic                          SelAdrData;
  logic                          SelAdrTag;
  logic [1:0]                    AdrSelMuxSelData;
  logic [1:0]                    AdrSelMuxSelTag, AdrSelMuxSelLRU;
  logic [SETLEN-1:0]             DataSet, DemandSet, FlushSet;
  logic [SETLEN-1:0]             CacheSetTag, CacheSetLRU;
  logic                          ClearDirty, SetDirty, SetValid, ClearValid;
  logic [DATA_READ_WIDTH-1:0]    ReadDataBanksWay [NUMWAYS-1:0];
  logic [NUMWAYS-1:0]            HitWay, ValidWay;
  logic [NUMWAYS-1:0]            ActiveWay;
  logic                          Hit;
  logic [NUMWAYS-1:0]            VictimWay, DirtyWay, HitDirtyWay;
  logic                          LineDirty, HitLineDirty;
  logic [TAGLEN-1:0]             TagWay [NUMWAYS-1:0];
  logic [TAGLEN-1:0]             Tag;
  logic [TAGLEN-1:0]             FlushBusTag;
  logic [PA_BITS-1:0]            FlushBusAdr;
  logic [DATA_ADDR_BITS-1:0]     FlushAdr;
  logic                          FlushAdrCntEn, FlushCntRst;
  logic                          FlushAdrFlag, FlushWayFlag, ResetAdrFlag, ZeroRowFlag;
  logic [NUMWAYS-1:0]            FlushWay, NextFlushWay;
  logic                          FlushWayCntEn;
  logic                          SelWriteback;
  logic                          LRUWriteEn;
  logic [DATA_READ_WIDTH-1:0]    ReadDataBanksCache, ReadDataSwapped, ReadDataPair;
  logic                          SelFetchBuffer;
  logic                          CacheEn;
  logic                          InitCache;
  logic                          InvalidateTag, CaptureFlushTag, SelFlushWritebackTag;
  logic                          SelVictim;
  logic                          CaptureActiveWay, SelActiveWay, TagInitEn, DataCe;
  logic                          InvalidateVictim, DataFillWriteEn, ZeroLineEn, FillBeatZero;
  logic                          CacheWritebackAddrBeat, DemandDataAddr;
  logic [WORD_IDX_BITS-1:0]      DataWordIdx;
  logic [DATA_ADDR_BITS-1:0]     BankAddr [NUMBANKS-1:0];
  logic [BANK_WIDTH-1:0]         BankDin [NUMBANKS-1:0];
  logic [BANK_BYTES-1:0]         BankBwe [NUMBANKS-1:0];
  logic [NUMBANKS-1:0]           BankWriteSel;

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Read Path
  /////////////////////////////////////////////////////////////////////////////////////////////

  // Choose read address (CacheSet).  Normally use NextSet, but use PAdr during stalls
  // and FlushAdr during reset initialization or D$ flushes
  // The icache must update to the newest PCNextF on flush as it is probably a trap.  Trap
  // sets PCNextF to XTVEC and the icache must start reading the instruction.
  assign DemandDataAddr = (SelAdrData | SelHPTW) & ~(READ_ONLY_CACHE & FlushStage);
  assign DemandSet = PAdr[SETTOP-1:OFFSETLEN];
  assign FlushSet = FlushAdr[SETLEN-1:0];
  assign AdrSelMuxSelData = {FlushCache, DemandDataAddr};
  mux3 #(SETLEN) AdrSelMuxData(.d0(NextSet[SETTOP-1:OFFSETLEN]), .d1(DemandSet), .d2(FlushSet),
    .s(AdrSelMuxSelData), .y(DataSet));
  assign AdrSelMuxSelTag = {FlushCache | InitCache | InvalidateTag, ((SelAdrTag | SelHPTW) & ~((READ_ONLY_CACHE == 1) & FlushStage))};
  mux3 #(SETLEN) AdrSelMuxTag(.d0(NextSet[SETTOP-1:OFFSETLEN]), .d1(DemandSet), .d2(FlushSet),
    .s(AdrSelMuxSelTag), .y(CacheSetTag));

  assign AdrSelMuxSelLRU = {FlushCache, ((SelAdrTag | SelHPTW | Stall) & ~((READ_ONLY_CACHE == 1) & FlushStage))};
  mux3 #(SETLEN) AdrSelMuxLRU(.d0(NextSet[SETTOP-1:OFFSETLEN]), .d1(DemandSet), .d2(FlushSet),
    .s(AdrSelMuxSelLRU), .y(CacheSetLRU));

  // Array of cache ways, along with victim, hit, dirty, and read merging logic
  cacheway #(P, PA_BITS, NUMSETS, TAGLEN, OFFSETLEN, SETLEN, READ_ONLY_CACHE,
             BANK_WIDTH, NUMBANKS, DATA_DEPTH, DATA_ADDR_BITS) CacheWays[NUMWAYS-1:0](
    .clk, .FlushStage, .CacheEn, .InitCache, .InvalidateTag, .TagInitEn, .CacheSetTag, .PAdr,
    .BankAddr, .BankDin, .BankBwe, .BankWriteSel, .DataCe, .DataFillWriteEn, .ZeroLineEn, .InvalidateVictim,
    .SetValid, .ClearValid, .SetDirty, .SelVictim, .ActiveWay, .SelActiveWay, .ClearDirty, .FlushCache,
    .VictimWay, .FlushWay, .ReadDataBanksWay, .HitWay, .ValidWay, .HitDirtyWay, .DirtyWay, .TagWay);

  // Select victim way for associative caches
  if (NUMWAYS > 1) begin : vict
    logic [NUMWAYS-1:0] NextActiveWay, LRUUpdateWay;
    assign NextActiveWay = (CMOpM[CMO_CLEAN] | CMOpM[CMO_FLUSH] | (CMOpM[CMO_ZERO] & Hit)) ? HitWay : VictimWay;
    flopen #(NUMWAYS) ActiveWayReg(.clk, .en(CaptureActiveWay), .d(NextActiveWay), .q(ActiveWay));
    assign LRUUpdateWay = SelActiveWay ? ActiveWay : HitWay;
    cacheLRU #(NUMWAYS, SETLEN, NUMSETS) cacheLRU(
      .clk, .reset, .InvalidateFlushStage, .CacheEn, .LRUUpdateWay, .ValidWay, .CacheSetLRU,
      .PAdr(DemandSet), .LRUWriteEn, .InvalidateCache, .VictimWay);
  end else begin
    assign VictimWay = 1'b1; // one hot.
    assign ActiveWay = 1'b1;
  end

  assign Hit = |HitWay;
  assign LineDirty = |DirtyWay;
  assign HitLineDirty = |(HitDirtyWay & HitWay);

  or_rows #(NUMWAYS, DATA_READ_WIDTH) ReadDataAOMux(.a(ReadDataBanksWay), .y(ReadDataBanksCache));
  or_rows #(NUMWAYS, TAGLEN) TagAOMux(.a(TagWay), .y(Tag));

  if (NUMBANKS == 2) begin : readswap
    logic ReadWordIdx0;
    assign ReadWordIdx0 = CacheWritebackDataPhase ? BeatCountDelayed[SUBBEAT_BITS] : PAdr[BANK_OFFSET_BITS];
    assign ReadDataSwapped = ReadWordIdx0 ? {ReadDataBanksCache[BANK_WIDTH-1:0], ReadDataBanksCache[2*BANK_WIDTH-1:BANK_WIDTH]} :
                                           ReadDataBanksCache;
  end else assign ReadDataSwapped = ReadDataBanksCache;
  mux2 #(DATA_READ_WIDTH) EarlyReturnMux(.d0(ReadDataSwapped), .d1(FetchBuffer), .s(SelFetchBuffer), .y(ReadDataPair));

  if (!READ_ONLY_CACHE) assign ReadDataWord = ReadDataPair;
  else if (BANK_WIDTH == 32 && !P.ZCA_SUPPORTED) assign ReadDataWord = ReadDataPair[31:0];
  else begin : instrselect
    localparam INDEX_BITS = $clog2(DATA_READ_WIDTH/MUXINTERVAL);
    logic [INDEX_BITS-1:0] InstrIndex;
    assign InstrIndex = INDEX_BITS'(PAdr[BANK_OFFSET_BITS-1:1]);
    subcachelineread #(DATA_READ_WIDTH, WORDLEN, MUXINTERVAL) subcachelineread(
      .PAdr(InstrIndex), .ReadDataLine(ReadDataPair), .ReadDataWord);
  end

  // Bus address for fetch, writeback, or flush writeback
  if (!READ_ONLY_CACHE) begin : flushtag
    logic [TAGLEN-1:0] FlushWritebackTag;

    flopen #(TAGLEN) FlushWritebackTagReg(.clk, .en(CaptureFlushTag), .d(Tag), .q(FlushWritebackTag));
    assign FlushBusTag = SelFlushWritebackTag ? FlushWritebackTag : Tag;
  end else begin : flushtag
    assign FlushBusTag = Tag;
  end
  assign FlushBusAdr = {FlushBusTag, FlushSet, {OFFSETLEN{1'b0}}};
  mux3 #(PA_BITS) CacheBusAdrMux(.d0({PAdr[PA_BITS-1:OFFSETLEN], {OFFSETLEN{1'b0}}}),
    .d1({Tag, PAdr[SETTOP-1:OFFSETLEN], {OFFSETLEN{1'b0}}}),
    .d2(FlushBusAdr),
    .s({FlushCache, SelWriteback}), .y(CacheBusAdr));

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Write Path
  /////////////////////////////////////////////////////////////////////////////////////////////
  assign CacheWritebackAddrBeat = !READ_ONLY_CACHE & SelBusBeat & (SelWriteback | FlushCache);
  assign DataCe = CacheEn & ~BusWritebackHold;
  assign FillBeatZero = BeatCountDelayed == '0;
  if (WORDS_PER_LINE > 1) begin
    assign DataWordIdx = DataFillWriteEn ? BeatCountDelayed[AHBWLOGBWPL-1:SUBBEAT_BITS] :
                         CacheWritebackAddrBeat ? BeatCount[AHBWLOGBWPL-1:SUBBEAT_BITS] :
                         DemandDataAddr ? PAdr[OFFSETLEN-1:BANK_OFFSET_BITS] : NextSet[OFFSETLEN-1:BANK_OFFSET_BITS];
  end else assign DataWordIdx = '0;

  if (SRAM_ROW_BITS == 0) begin : singlerow
    for (genvar b = 0; b < NUMBANKS; b++)
      assign BankAddr[b] = InitCache ? FlushAdr : ZeroLineEn ? DemandSet : DataSet;
  end else begin : multirow
    logic [DATA_ADDR_BITS-1:0] AccessAddr [NUMBANKS-1:0];
    if (NUMBANKS == 1) assign AccessAddr[0] = {DataSet, DataWordIdx};
    else begin : interleaved
      logic [SRAM_ROW_BITS-1:0] Bank0Row, Bank1Row;
      assign Bank1Row = DataWordIdx[WORD_IDX_BITS-1:1];
      assign Bank0Row = (DataFillWriteEn | CacheWritebackAddrBeat) ? Bank1Row :
                        Bank1Row + {{(SRAM_ROW_BITS-1){1'b0}}, DataWordIdx[0]};
      assign AccessAddr[0] = {DataSet, Bank0Row};
      assign AccessAddr[1] = {DataSet, Bank1Row};
    end
    for (genvar b = 0; b < NUMBANKS; b++)
      assign BankAddr[b] = InitCache ? FlushAdr : ZeroLineEn ? {DemandSet, FlushAdr[SRAM_ROW_BITS-1:0]} : AccessAddr[b];
  end

  if (READ_ONLY_CACHE) begin : instrwrite
    for (genvar b = 0; b < NUMBANKS; b++) begin : banksel
      assign BankDin[b] = InitCache ? '0 : BusReadData;
      assign BankBwe[b] = '1;
      assign BankWriteSel[b] = InitCache | (DataFillWriteEn & ((NUMBANKS == 1) | (DataWordIdx[0] == 1'(b))));
    end
  end else begin : datawrite
    logic [BANK_WIDTH-1:0] FillDin, StoreDin [NUMBANKS-1:0];
    logic [BANK_BYTES-1:0] FillBwe, StoreBwe [NUMBANKS-1:0];
    assign FillDin = {LLENPOVERAHBW{BusReadData}};
    if (SUBBEAT_BITS > 0)
      assign FillBwe = BANK_BYTES'({P.AHBW/8{1'b1}}) << (BeatCountDelayed[SUBBEAT_BITS-1:0] * (P.AHBW/8));
    else assign FillBwe = '1;

    if (NUMBANKS == 1) begin : singlestore
      assign StoreDin[0] = WriteData;
      assign StoreBwe[0] = ByteMask;
    end else begin : pairstore
      logic StoreLastWord, StoreOdd;
      logic [BANK_BYTES-1:0] StoreLoBwe, StoreHiBwe;
      assign StoreLastWord = &PAdr[OFFSETLEN-1:BANK_OFFSET_BITS];
      assign StoreOdd = PAdr[BANK_OFFSET_BITS];
      assign StoreLoBwe = ByteMask[BANK_BYTES-1:0];
      assign StoreHiBwe = StoreLastWord ? '0 : ByteMask[2*BANK_BYTES-1:BANK_BYTES];
      assign StoreDin[0] = StoreOdd ? WriteData[2*BANK_WIDTH-1:BANK_WIDTH] : WriteData[BANK_WIDTH-1:0];
      assign StoreDin[1] = StoreOdd ? WriteData[BANK_WIDTH-1:0] : WriteData[2*BANK_WIDTH-1:BANK_WIDTH];
      assign StoreBwe[0] = StoreOdd ? StoreHiBwe : StoreLoBwe;
      assign StoreBwe[1] = StoreOdd ? StoreLoBwe : StoreHiBwe;
    end
    for (genvar b = 0; b < NUMBANKS; b++) begin : banksel
      assign BankDin[b] = (InitCache | ZeroLineEn) ? '0 : DataFillWriteEn ? FillDin : StoreDin[b];
      assign BankBwe[b] = (InitCache | ZeroLineEn) ? '1 : DataFillWriteEn ? FillBwe : StoreBwe[b];
      assign BankWriteSel[b] = (InitCache | ZeroLineEn) |
                               (DataFillWriteEn ? ((NUMBANKS == 1) | (DataWordIdx[0] == 1'(b))) : (|StoreBwe[b]));
    end
  end

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Flush logic
  /////////////////////////////////////////////////////////////////////////////////////////////

  // Flush address generation shared with the initialization logic
  logic                          ResetOrFlushCntRst;
  logic [DATA_ADDR_BITS-1:0]     NextFlushAdr, FlushAdrP1;

  // Flush address (line number)
  assign ResetOrFlushCntRst = MemReset | FlushCntRst;
  flopenr #(DATA_ADDR_BITS) FlushAdrReg(.clk, .reset(ResetOrFlushCntRst), .en(FlushAdrCntEn), .d(FlushAdrP1), .q(NextFlushAdr));
  mux2 #(DATA_ADDR_BITS) FlushAdrMux(.d0(NextFlushAdr), .d1(FlushAdrP1), .s(FlushAdrCntEn), .y(FlushAdr));
  assign FlushAdrP1 = NextFlushAdr + 1'b1;
  assign FlushAdrFlag = NextFlushAdr[SETLEN-1:0] == SETLEN'(NUMSETS-1);
  assign ResetAdrFlag = NextFlushAdr == DATA_ADDR_BITS'(DATA_DEPTH-1);
  if (SRAM_ROW_BITS > 0) begin
    assign TagInitEn = FlushAdr[DATA_ADDR_BITS-1:SETLEN] == '0;
    assign ZeroRowFlag = NextFlushAdr[SRAM_ROW_BITS-1:0] == SRAM_ROW_BITS'(SRAM_ROWS_PER_LINE-1);
  end else begin
    assign TagInitEn = 1'b1;
    assign ZeroRowFlag = 1'b1;
  end

  if (!READ_ONLY_CACHE) begin : flushlogic // D$ can be flushed

    // Flush way
    flopenl #(NUMWAYS) FlushWayReg(clk, FlushWayCntEn, ResetOrFlushCntRst, {{NUMWAYS-1{1'b0}}, 1'b1}, NextFlushWay, FlushWay);
    if (NUMWAYS > 1) assign NextFlushWay = {FlushWay[NUMWAYS-2:0], FlushWay[NUMWAYS-1]};
    else             assign NextFlushWay = FlushWay[NUMWAYS-1];
    assign FlushWayFlag = FlushWay[NUMWAYS-1];
  end else begin : flushlogic // I$ is never flushed because it is never dirty
    assign FlushWay = '0;
    assign FlushWayFlag = 1'b0;
  end

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Cache FSM
  /////////////////////////////////////////////////////////////////////////////////////////////

  cachefsm #(READ_ONLY_CACHE) cachefsm(.clk, .reset, .MemReset, .MemResetDone, .CacheBusRW, .CacheBusAck,
    .BusCaptureEn, .FillBeatZero,
    .FlushStage, .InvalidateFlushStage, .CacheRW, .Stall,
    .Hit, .LineDirty, .HitLineDirty, .CacheStall, .CacheCommitted,
    .CacheMiss, .CacheAccess, .SelAdrData, .SelAdrTag, .SelVictim,
    .CaptureActiveWay, .SelActiveWay, .InvalidateVictim, .DataFillWriteEn, .ZeroLineEn,
    .ClearDirty, .SetDirty, .SetValid, .ClearValid, .SelWriteback,
    .FlushAdrCntEn, .FlushWayCntEn, .FlushCntRst,
    .FlushAdrFlag, .FlushWayFlag, .ResetAdrFlag, .ZeroRowFlag, .FlushCache, .SelFetchBuffer,
    .InvalidateCache, .CMOpM, .CacheEn, .InitCache, .LRUWriteEn,
    .InvalidateTag, .CaptureFlushTag, .SelFlushWritebackTag);
endmodule
