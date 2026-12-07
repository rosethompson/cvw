///////////////////////////////////////////
// ram1p1rwbe.sv
//
// Written:  Rose Thompson rose@rosethompson.net 3 May 2021
// Modified: David Harris, James Stine, Jacob Pease
//
// Purpose: Single-port RAM with byte write enables.
//
// Documentation:
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2021-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

// WIDTH is number of bits in one "word" of the memory, DEPTH is number of such words

module ram1p1rwbe import cvw::*; #(parameter USE_SRAM = 0, DEPTH = 64, WIDTH = 44, PRELOAD_ENABLED = 0,
                                   parameter bit POISON_INIT = 1'b0) (
  input  logic                     clk,
  input  logic                     ce,
  input  logic [$clog2(DEPTH)-1:0] addr,
  input  logic [WIDTH-1:0]         din,
  input  logic                     we,
  input  logic [(WIDTH-1)/8:0]     bwe,
  output logic [WIDTH-1:0]         dout
);

  ///////////////////////////////////////////////////////////////////////////////
  // TRUE SRAM macro
  ///////////////////////////////////////////////////////////////////////////////
  if ((USE_SRAM == 1) && ((WIDTH == 64 && (DEPTH == 256 || DEPTH == 512)) || (WIDTH == 32 && DEPTH == 512))) begin : cachebank
    logic MacroCEB, MacroWEB;
    logic [WIDTH-1:0] MacroBWEB;
    assign MacroCEB = ~ce;
    assign MacroWEB = ~we;
    for (genvar b = 0; b < WIDTH; b++) assign MacroBWEB[b] = ~bwe[b/8];
    if (DEPTH == 256)
      ram1p1rwbe_256x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB(MacroBWEB), .Q(dout));
    else if (WIDTH == 64)
      ram1p1rwbe_512x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB(MacroBWEB), .Q(dout));
    else
      ram1p1rwbe_512x32 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB(MacroBWEB), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 128) & (DEPTH == 64)) begin // Legacy 64x128 mapping
    genvar index;
    // 64 x 128-bit SRAM
    logic [WIDTH-1:0] BitWriteMask;
    for (index = 0; index < WIDTH; index++)
      assign BitWriteMask[index] = bwe[index/8];
    ram1p1rwbe_64x128 sram1A (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB(~BitWriteMask), .Q(dout));

  end else if ((USE_SRAM == 1) & (WIDTH == 44) & (DEPTH == 64)) begin // RV64 cache tag
    genvar index;
    // 64 x 44-bit SRAM
    logic [WIDTH-1:0] BitWriteMask;
    for (index = 0; index < WIDTH; index++)
      assign BitWriteMask[index] = bwe[index/8];
    ram1p1rwbe_64x44 sram1B (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB(~BitWriteMask), .Q(dout));

  end else if ((USE_SRAM == 1) & (WIDTH == 22) & (DEPTH == 64)) begin // RV32 cache tag
    genvar index;
    // 64 x 22-bit SRAM
    logic [WIDTH-1:0] BitWriteMask;
    for (index = 0; index < WIDTH; index++)
      assign BitWriteMask[index] = bwe[index/8];
    ram1p1rwbe_64x22 sram1B (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB(~BitWriteMask), .Q(dout));

    ///////////////////////////////////////////////////////////////////////////////
    // READ first SRAM model
    ///////////////////////////////////////////////////////////////////////////////
  end else if ((USE_SRAM == 1) & (WIDTH == 45) & (DEPTH == 64)) begin
    logic ceb, web;
    logic [WIDTH-1:0] BitWriteMaskB;
    assign ceb = ~ce;
    assign web = ~we;
    for (genvar index = 0; index < WIDTH; index++)
      assign BitWriteMaskB[index] = ~bwe[index/8];
    ram1p1rwbe_64x45 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB(BitWriteMaskB), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 46) & (DEPTH == 64)) begin
    logic ceb, web;
    logic [WIDTH-1:0] BitWriteMaskB;
    assign ceb = ~ce;
    assign web = ~we;
    for (genvar index = 0; index < WIDTH; index++)
      assign BitWriteMaskB[index] = ~bwe[index/8];
    ram1p1rwbe_64x46 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB(BitWriteMaskB), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 23) & (DEPTH == 64)) begin
    logic ceb, web;
    logic [WIDTH-1:0] BitWriteMaskB;
    assign ceb = ~ce;
    assign web = ~we;
    for (genvar index = 0; index < WIDTH; index++)
      assign BitWriteMaskB[index] = ~bwe[index/8];
    ram1p1rwbe_64x23 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB(BitWriteMaskB), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 24) & (DEPTH == 64)) begin
    logic ceb, web;
    logic [WIDTH-1:0] BitWriteMaskB;
    assign ceb = ~ce;
    assign web = ~we;
    for (genvar index = 0; index < WIDTH; index++)
      assign BitWriteMaskB[index] = ~bwe[index/8];
    ram1p1rwbe_64x24 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB(BitWriteMaskB), .Q(dout));
  end else begin : ram
    bit [WIDTH-1:0] RAM[DEPTH-1:0];

    // synthesis translate_off
    if (POISON_INIT && !USE_SRAM && !PRELOAD_ENABLED) begin : poisoninit
      localparam logic [WIDTH-1:0] POISON = WIDTH'({((WIDTH+31)/32){32'hA5A5_CC33}});
      initial
        for (int s = 0; s < DEPTH; s++)
          RAM[s] = POISON;
    end
    // synthesis translate_on

    `ifdef VERILATOR
      import "DPI-C" function string getenvval(input string env_name);
    `endif

    initial
      if (PRELOAD_ENABLED) begin
        if (WIDTH == 64) begin
          `ifdef VERILATOR
            // because Verilator doesn't automatically accept $WALLY from shell
            static string WALLY_DIR = getenvval("WALLY");
            $readmemh({WALLY_DIR, "/fpga/src/data.mem"}, RAM, 0);  // load boot RAM for FPGA
          `else
            $readmemh({"$WALLY/fpga/src/data.mem"}, RAM, 0);  // load boot RAM for FPGA
          `endif
        end else begin // put something in the RAM so it is not optimized away
          RAM[0] = 'h00002197;
        end
      end

    // Combinational read: register address and read after clock edge
    logic [$clog2(DEPTH)-1:0] addrd;
    flopen #($clog2(DEPTH)) adrreg(clk, ce, addr, addrd);
    assign dout = RAM[addrd];

    /*      // Alternate read logic reads the old contents of mem[addr].  Increases setup time and adds dout reg, but reduces clk to q
     always_ff @(posedge clk)
     if(ce) dout <= mem[addr]; */

    // Write divided into part for bytes and part for extra msbs
    // Questa sim version 2022.3_2 does not allow multiple drivers for RAM when using always_ff.
    // Therefore these always blocks use the older always @(posedge clk)
    if (WIDTH >= 8) begin
      integer i;
      always @(posedge clk)
        if (ce & we)
          for (i = 0; i < WIDTH/8; i++)
            if (bwe[i]) RAM[addr][i*8 +: 8] <= din[i*8 +: 8];
    end

    if (WIDTH%8 != 0) // handle msbs if width not a multiple of 8
      always @(posedge clk)
        if (ce & we & bwe[WIDTH/8])
          RAM[addr][WIDTH-1:WIDTH-WIDTH%8] <= din[WIDTH-1:WIDTH-WIDTH%8];
  end

endmodule
