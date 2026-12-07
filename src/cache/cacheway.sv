///////////////////////////////////////////
// cacheway.sv
//
// Written:  Rose Thompson rose@rosethompson.net 7 July 2021
// Modified: David Harris, Alec Vercruysse, Katherine Parry
//
// Purpose: One cache way: tag, valid, dirty, and data arrays with hit detection.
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

module cacheway import cvw::*; #(parameter cvw_t P,
                                 parameter PA_BITS, NUMSETS, TAGLEN, OFFSETLEN, INDEXLEN, READ_ONLY_CACHE,
                                           BANK_WIDTH, NUMBANKS, DATA_DEPTH, DATA_ADDR_BITS) (
  input  logic                        clk,
  input  logic                        FlushStage,     // Pipeline flush of second stage (prevent writes and bus operations)
  input  logic                        CacheEn,        // Enable the cache memory arrays.  Disable hold read data constant
  input  logic                        InitCache,      // Initialize tag and data SRAM arrays to zero on reset
  input  logic                        InvalidateTag,  // Clear a set of tag entries during invalidation
  input  logic                        TagInitEn,
  input  logic [$clog2(NUMSETS)-1:0]  CacheSetTag,    // Tag array set, the output of the address select mux: NextSet, PAdr, or FlushAdr
  input  logic [PA_BITS-1:0]          PAdr,           // Physical address
  input  wire logic [DATA_ADDR_BITS-1:0] BankAddr [NUMBANKS-1:0],
  input  wire logic [BANK_WIDTH-1:0]     BankDin [NUMBANKS-1:0],
  input  wire logic [BANK_WIDTH/8-1:0]   BankBwe [NUMBANKS-1:0],
  input  logic [NUMBANKS-1:0]         BankWriteSel,
  input  logic                        DataCe,
  input  logic                        DataFillWriteEn, ZeroLineEn, InvalidateVictim,
  input  logic                        SetValid,       // Set the valid bit in the selected way and set
  input  logic                        ClearValid,     // Clear the valid bit in the selected way and set
  input  logic                        SetDirty,       // Set the dirty bit in the selected way and set
  input  logic                        SelVictim,      // Overrides HitWay Tag matching.  Selects the victim tag/data regardless of hit
  input  logic                        ActiveWay, SelActiveWay,
  input  logic                        ClearDirty,     // Clear the dirty bit in the selected way and set
  input  logic                        FlushCache,     // [0] Use SelAdr, [1] SRAM reads/writes from FlushAdr
  input  logic                        VictimWay,      // LRU selected this way as victim to evict
  input  logic                        FlushWay,       // This way is selected for flush and possible writeback if dirty
  output logic [NUMBANKS*BANK_WIDTH-1:0] ReadDataBanksWay,
  output logic                        HitWay,         // This way hits
  output logic                        ValidWay,       // This way is valid
  output logic                        HitDirtyWay,    // The hit way is dirty
  output logic                        DirtyWay,       // The selected way is dirty
  output logic [TAGLEN-1:0]           TagWay);        // This way's tag if valid

  localparam                          TAGCOMBLEN = READ_ONLY_CACHE ? TAGLEN + 1 : TAGLEN + 2;

  logic [NUMBANKS*BANK_WIDTH-1:0]     ReadDataBanks;
  logic [TAGLEN-1:0]                  ReadTag;
  logic [TAGCOMBLEN-1:0]              ReadTagEntry;
  logic                               Dirty;
  logic                               SelectedDirty;
  logic                               WayDataWriteEn;
  logic                               TagWriteEn;
  logic [TAGCOMBLEN-1:0]              TagWriteData;
  logic                               SetValidEN, ClearValidEN;
  logic                               SetValidWay;
  logic                               ClearValidWay;
  logic                               SetDirtyWay;
  logic                               ClearDirtyWay;
  logic                               SelectedWay, AccessWay;
  logic [1:0]                         AccessWaySel;

  if (!READ_ONLY_CACHE) begin : flushlogic
    mux2 #(1) seltagmux(VictimWay, FlushWay, FlushCache, SelectedDirty);
    assign AccessWaySel = {SelVictim, FlushCache};
    mux3 #(1) selectedmux(.d0(HitWay), .d1(FlushWay), .d2(VictimWay), .s(AccessWaySel), .y(AccessWay));
    // FlushWay is part of a one hot way selection. Must clear it if FlushWay not selected.
    // coverage off -item e 1 -fecexprrow 3
    // nonzero ways will never see FlushCache=0 while FlushWay=1 since FlushWay only advances on a subset of FlushCache assertion cases.
  end else begin : flushlogic // no flush operation for read-only caches.
    assign SelectedDirty = VictimWay;
    mux2 #(1) selectedwaymux(.d0(HitWay), .d1(SelectedDirty), .s(SelVictim), .y(AccessWay));
  end
  assign SelectedWay = SelActiveWay ? ActiveWay : AccessWay;

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Write Enable demux
  /////////////////////////////////////////////////////////////////////////////////////////////

  assign SetValidWay = SetValid & SelectedWay;
  assign ClearValidWay = ClearValid & SelectedWay;                             // exclusion-tag: icache ClearValidWay
  assign SetDirtyWay = SetDirty & SelectedWay;                                 // exclusion-tag: icache SetDirtyWay
  assign ClearDirtyWay = ClearDirty & SelectedWay;
  assign WayDataWriteEn = ((DataFillWriteEn | ZeroLineEn | SetDirtyWay) & SelectedWay & ~FlushStage) | InitCache;
  assign SetValidEN = SetValidWay & ~FlushStage;                           // exclusion-tag: cache SetValidEN
  assign ClearValidEN = (ClearValidWay | (InvalidateVictim & SelectedWay)) & ~FlushStage; // exclusion-tag: cache ClearValidEN

  if (READ_ONLY_CACHE) begin : tagwrite
    logic InvalidateVictimEN;
    assign InvalidateVictimEN = InvalidateVictim & SelectedWay & ~FlushStage;
    assign TagWriteEn = SetValidEN | InvalidateVictimEN | (InitCache & TagInitEn) | InvalidateTag;
    assign TagWriteData = (InitCache | InvalidateTag | InvalidateVictimEN) ? '0 : {1'b1, PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN]};
    // *** RT: potential optimization: move the Data and Tag muxes out of way and into cache.sv. This allows them
    // to shared between the ways.  The cost is increased fanout.
  end else begin : tagwrite
    logic              SetDirtyTagEN, ClearDirtyEN;
    logic              TagWriteValid, TagWriteDirty;
    logic [TAGLEN-1:0] TagWriteTag;

    assign SetDirtyTagEN = SetDirtyWay & ~Dirty & ~FlushStage;
    assign ClearDirtyEN = ClearDirtyWay & ~FlushStage;
    assign TagWriteEn = SetValidEN | ClearValidEN | SetDirtyTagEN | ClearDirtyEN | (InitCache & TagInitEn);

    assign TagWriteValid = ~(InitCache | ClearValidEN);
    assign TagWriteDirty = SetDirtyWay & ~(InitCache | ClearValidEN | ClearDirtyWay);
    assign TagWriteTag = (InitCache | ClearValidEN) ? '0 :
                         FlushCache                 ? ReadTag :
                                                      PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN];
    assign TagWriteData = {TagWriteDirty, TagWriteValid, TagWriteTag};
  end


  /////////////////////////////////////////////////////////////////////////////////////////////
  // Tag Array
  /////////////////////////////////////////////////////////////////////////////////////////////

  ram1p1rwe #(.USE_SRAM(P.USE_SRAM), .DEPTH(NUMSETS), .WIDTH(TAGCOMBLEN),
              .POISON_INIT(!P.USE_SRAM)) CacheTagMem(.clk, .ce(CacheEn),
    .addr(CacheSetTag), .dout(ReadTagEntry),
    .din(TagWriteData), .we(TagWriteEn));

  assign ReadTag = ReadTagEntry[TAGLEN-1:0];
  assign ValidWay = ReadTagEntry[TAGLEN];
  if (!READ_ONLY_CACHE) begin : dirtybit
    assign Dirty = ReadTagEntry[TAGLEN+1];
  end else begin : dirtybit
    assign Dirty = 1'b0;
  end

  // AND portion of distributed tag multiplexer
  assign TagWay = SelectedWay ? ReadTag : 0; // AND part of AOMux
  assign HitDirtyWay = Dirty & ValidWay;
  assign DirtyWay = SelectedDirty & HitDirtyWay;                               // exclusion-tag: icache DirtyWay
  assign HitWay = ValidWay & (ReadTag == PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN]);

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Data Array
  /////////////////////////////////////////////////////////////////////////////////////////////

  for (genvar b = 0; b < NUMBANKS; b++) begin : bank
    logic BankWe;
    assign BankWe = WayDataWriteEn & BankWriteSel[b];
    if (READ_ONLY_CACHE) begin : bankram
      ram1p1rwe #(.USE_SRAM(P.USE_SRAM), .DEPTH(DATA_DEPTH), .WIDTH(BANK_WIDTH),
                  .POISON_INIT(!P.USE_SRAM)) CacheDataMem(
        .clk, .ce(DataCe), .addr(BankAddr[b]), .din(BankDin[b]), .we(BankWe), .dout(ReadDataBanks[BANK_WIDTH*b+:BANK_WIDTH]));
    end else begin : bankram
      ram1p1rwbe #(.USE_SRAM(P.USE_SRAM), .DEPTH(DATA_DEPTH), .WIDTH(BANK_WIDTH),
                   .POISON_INIT(!P.USE_SRAM)) CacheDataMem(
        .clk, .ce(DataCe), .addr(BankAddr[b]), .din(BankDin[b]), .we(BankWe), .bwe(BankBwe[b]), .dout(ReadDataBanks[BANK_WIDTH*b+:BANK_WIDTH]));
    end
  end

  // AND portion of distributed read multiplexers
  assign ReadDataBanksWay = SelectedWay ? ReadDataBanks : '0;

endmodule
