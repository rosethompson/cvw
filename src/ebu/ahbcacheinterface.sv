///////////////////////////////////////////
// ahbcacheinterface.sv
//
// Written:  Rose Thompson rose@rosethompson.net 29 August 2022
// Modified: David Harris
//
// Purpose: AHB interface for cache line fills, writebacks, and uncached accesses.
//
// Documentation: RISC-V System on Chip Design
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2022-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ahbcacheinterface import cvw::*; #(
  parameter cvw_t P,
  parameter BEATSPERLINE,  // Number of AHBW words (beats) in cacheline
  parameter AHBWLOGBWPL,   // Log2 of ^
  parameter LINELEN,       // Number of bits in cacheline
  parameter LLENPOVERAHBW, // Number of AHB beats in an LLEN word. AHBW cannot be larger than LLEN. (implementation limitation)
  parameter READ_ONLY_CACHE,
  parameter NUMBANKS,
  parameter BANK_WIDTH
)(
  input  logic                   HCLK, HRESETn,
  // bus interface controls
  input  logic                   HREADY,                 // AHB peripheral ready
  output logic [1:0]             HTRANS,                 // AHB transaction type, 00: IDLE, 10 NON_SEQ, 11 SEQ
  output logic                   HWRITE,                 // AHB 0: Read operation 1: Write operation
  output logic [2:0]             HSIZE,                  // AHB transaction width
  output logic [2:0]             HBURST,                 // AHB burst length
  // bus interface buses
  input  logic [P.AHBW-1:0]      HRDATA,                 // AHB read data
  output logic [P.PA_BITS-1:0]   HADDR,                  // AHB address
  output logic [P.AHBW-1:0]      HWDATA,                 // AHB write data
  output logic [P.AHBW/8-1:0]    HWSTRB,                 // AHB byte mask

  // cache interface
  input  logic [P.PA_BITS-1:0]   CacheBusAdr,            // Address of cache line
  input  logic [P.LLEN-1:0]      CacheReadDataWordM,     // One word of cache line during a writeback
  input  logic                   CacheableOrFlushCacheM, // Memory operation is cacheable or flushing D$
  input  logic                   Cacheable,              // Memory operation is cacheable
  input  logic [1:0]             CacheBusRW,             // Cache bus operation, 01: writeback, 10: fetch
  output logic                   CacheBusAck,            // Handshake to $ indicating bus transaction completed
  output logic [NUMBANKS*BANK_WIDTH-1:0] FetchBuffer,    // Demand word(s) from a refill or uncached read
  output logic [AHBWLOGBWPL-1:0] BeatCount,              // Beat position within the cache line in the Address Phase
  output logic [AHBWLOGBWPL-1:0] BeatCountDelayed,
  output logic                   BusCaptureEn,
  output logic                   BusWritebackHold,
  output logic                   CacheWritebackDataPhase,
  output logic                   SelBusBeat,             // Tells the cache to select the word from ReadData or WriteData from BeatCount rather than PAdr

  // uncached interface
  input  logic [P.PA_BITS-1:0]   PAdr,                   // Physical address of uncached memory operation
  input  logic [P.LLEN-1:0]      WriteDataM,             // IEU write data for uncached store
  input  logic [1:0]             BusRW,                  // Uncached memory operation read/write control: 10: read, 01: write
  input  logic                   BusAtomic,              // Uncached atomic memory operation
  input  logic [2:0]             Size,                   // Size of uncached memory operation
  input  logic                   BusCMOZero,             // Uncached cbo.zero must write zero to full sized cacheline without going through the cache

  // lsu/ifu interface
  input  logic                   Stall,                  // Core pipeline is stalled
  input  logic                   Flush,                  // Pipeline stage flush. Prevents bus transaction from starting
  output logic                   BusStall,               // Bus is busy with an in flight memory operation
  output logic                   BusCommitted);          // Bus is busy with an in flight memory operation and it is not safe to take an interrupt

  localparam              BeatCountThreshold = BEATSPERLINE - 1;      // Largest beat index
  localparam              OFFSETLEN = $clog2(LINELEN / 8);
  localparam              BANK_OFFSET_BITS = $clog2(BANK_WIDTH / 8);
  localparam              WORDS_PER_LINE = LINELEN / BANK_WIDTH;
  localparam              WORD_IDX_BITS = (WORDS_PER_LINE > 1) ? $clog2(WORDS_PER_LINE) : 1;
  localparam              SUBBEAT_BITS = (!READ_ONLY_CACHE && LLENPOVERAHBW > 1) ? $clog2(LLENPOVERAHBW) : 0;
  logic [P.PA_BITS-1:0]   LocalHADDR;                                 // Address after selecting between cached and uncached operation
  logic                   CaptureEn;                                  // Enable updating the Fetch buffer with valid data from HRDATA
  logic [P.PA_BITS-1:0]   PAdrZero;
  logic [WORD_IDX_BITS-1:0] DemandWordIdx, BeatWordIdx;
  logic                   UncachedCapture;

  if (WORDS_PER_LINE > 1) begin
    assign DemandWordIdx = PAdr[OFFSETLEN-1:BANK_OFFSET_BITS];
    assign BeatWordIdx = BeatCountDelayed[AHBWLOGBWPL-1:SUBBEAT_BITS];
  end else begin
    assign DemandWordIdx = '0;
    assign BeatWordIdx = '0;
  end
  assign UncachedCapture = CaptureEn & ~BusCaptureEn;
  for (genvar s = 0; s < BANK_WIDTH/P.AHBW; s++) begin : fetchbufferbeat
    logic SubBeatMatch, CaptureLo;
    logic [P.AHBW-1:0] FetchLo;
    if (SUBBEAT_BITS > 0) assign SubBeatMatch = BeatCountDelayed[SUBBEAT_BITS-1:0] == SUBBEAT_BITS'(s);
    else                  assign SubBeatMatch = 1'b1;
    assign CaptureLo = (UncachedCapture & (s == 0)) | (BusCaptureEn & (BeatWordIdx == DemandWordIdx) & SubBeatMatch);
    flopen #(P.AHBW) fb_lo(.clk(HCLK), .en(CaptureLo), .d(HRDATA), .q(FetchLo));
    assign FetchBuffer[s*P.AHBW+:P.AHBW] = FetchLo;
    if (NUMBANKS == 2) begin : upper
      logic CaptureHi;
      logic [P.AHBW-1:0] FetchHi;
      assign CaptureHi = BusCaptureEn & (DemandWordIdx != WORD_IDX_BITS'(WORDS_PER_LINE-1)) &
                         (BeatWordIdx == (DemandWordIdx + 1'b1)) & SubBeatMatch;
      flopen #(P.AHBW) fb_hi(.clk(HCLK), .en(CaptureHi), .d(HRDATA), .q(FetchHi));
      assign FetchBuffer[BANK_WIDTH+s*P.AHBW+:P.AHBW] = FetchHi;
    end
  end

  assign PAdrZero = BusCMOZero ? {PAdr[P.PA_BITS-1:$clog2(LINELEN/8)], {$clog2(LINELEN/8){1'b0}}} : PAdr;
  mux2 #(P.PA_BITS) localadrmux(PAdrZero, CacheBusAdr, Cacheable, LocalHADDR);
  assign HADDR = ({{P.PA_BITS-AHBWLOGBWPL{1'b0}}, BeatCount} << $clog2(P.AHBW/8)) + LocalHADDR;

  mux2 #(3) sizemux(.d0(Size), .d1(P.AHBW == 32 ? 3'b010 : 3'b011), .s(Cacheable | BusCMOZero), .y(HSIZE));

  if (READ_ONLY_CACHE) begin
    assign HWDATA = '0;
    assign HWSTRB = '0;
  end else begin // compute byte mask for AHB transaction based on size and address.  AHBW may be different than LLEN
    logic [P.AHBW/8-1:0] BusByteMaskM; // Byte enables within a word. For cache request all 1s
    logic [P.AHBW-1:0] CacheReadDataWordAHB, UncachedHWDATA;

    if (SUBBEAT_BITS > 0)
      assign CacheReadDataWordAHB = CacheReadDataWordM[BeatCountDelayed[SUBBEAT_BITS-1:0]*P.AHBW+:P.AHBW];
    else assign CacheReadDataWordAHB = CacheReadDataWordM[P.AHBW-1:0];
    flopen #(P.AHBW) wdreg(.clk(HCLK), .en(HREADY), .d(WriteDataM[P.AHBW-1:0]), .q(UncachedHWDATA));
    assign HWDATA = CacheWritebackDataPhase ? CacheReadDataWordAHB : UncachedHWDATA;

    swbytemask #(P.AHBW) busswbytemask(.Size(HSIZE), .Adr(HADDR[$clog2(P.AHBW/8)-1:0]), .ByteMask(BusByteMaskM), .ByteMaskExtended());
    flopen #(P.AHBW/8) HWSTRBReg(HCLK, HREADY, BusByteMaskM[P.AHBW/8-1:0], HWSTRB);
  end

  buscachefsm #(BeatCountThreshold, AHBWLOGBWPL, READ_ONLY_CACHE, P.BURST_EN) AHBBuscachefsm(
    .HCLK, .HRESETn, .Flush, .BusRW, .BusAtomic, .Stall, .BusCommitted, .BusStall, .CaptureEn, .SelBusBeat,
    .BusCaptureEn, .BusWritebackHold, .CacheWritebackDataPhase,
    .CacheBusRW, .BusCMOZero, .CacheBusAck, .BeatCount, .BeatCountDelayed,
    .HREADY, .HTRANS, .HWRITE, .HBURST);
endmodule
