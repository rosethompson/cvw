///////////////////////////////////////////
// ram1p1rwe.sv
//
// Written:  Alec Vercruysse avercruysse@hmc.edu 4 April 2023
// Modified: Rose Thompson rose@rosethompson.net, David Harris
//
// Purpose: Single-port RAM with a word write enable, for read-only cache ways.
//          Coverage is turned off for (ce & we): read-only caches never have we=1 with ce=0.
//
// Documentation:
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

// WIDTH is number of bits in one "word" of the memory, DEPTH is number of such words

module ram1p1rwe import cvw::*; #(parameter USE_SRAM = 0, DEPTH = 64, WIDTH = 44,
                                  parameter bit POISON_INIT = 1'b0) (
  input  logic                     clk,
  input  logic                     ce,
  input  logic [$clog2(DEPTH)-1:0] addr,
  input  logic [WIDTH-1:0]         din,
  input  logic                     we,
  output logic [WIDTH-1:0]         dout
);

  //////////////////////////////////////////////////////////////////////////////
  // TRUE SRAM macro
  //////////////////////////////////////////////////////////////////////////////
  if ((USE_SRAM == 1) && ((WIDTH == 64 && (DEPTH == 256 || DEPTH == 512)) || (WIDTH == 32 && DEPTH == 512))) begin : cachebank
    logic MacroCEB, MacroWEB;
    assign MacroCEB = ~ce;
    assign MacroWEB = ~we;
    if (DEPTH == 256)
      ram1p1rwbe_256x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
    else if (WIDTH == 64)
      ram1p1rwbe_512x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
    else
      ram1p1rwbe_512x32 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 128) & (DEPTH == 64)) begin // Legacy 64x128 mapping
    // 64 x 128-bit SRAM
    ram1p1rwbe_64x128 sram1A (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB('0), .Q(dout));

  end else if ((USE_SRAM == 1) & (WIDTH == 44) & (DEPTH == 64)) begin // RV64 cache tag
    // 64 x 44-bit SRAM
    ram1p1rwbe_64x44 sram1B (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB('0), .Q(dout));

  end else if ((USE_SRAM == 1) & (WIDTH == 22) & (DEPTH == 64)) begin // RV32 cache tag
    // 64 x 22-bit SRAM
    ram1p1rwbe_64x22 sram1 (.CLK(clk), .CEB(~ce), .WEB(~we),
      .A(addr), .D(din),
      .BWEB('0), .Q(dout));

    //////////////////////////////////////////////////////////////////////////////
    // READ first SRAM model
    //////////////////////////////////////////////////////////////////////////////
  end else if ((USE_SRAM == 1) & (WIDTH == 45) & (DEPTH == 64)) begin
    logic ceb, web;
    assign ceb = ~ce;
    assign web = ~we;
    ram1p1rwbe_64x45 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB('0), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 46) & (DEPTH == 64)) begin
    logic ceb, web;
    assign ceb = ~ce;
    assign web = ~we;
    ram1p1rwbe_64x46 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB('0), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 23) & (DEPTH == 64)) begin
    logic ceb, web;
    assign ceb = ~ce;
    assign web = ~we;
    ram1p1rwbe_64x23 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB('0), .Q(dout));
  end else if ((USE_SRAM == 1) & (WIDTH == 24) & (DEPTH == 64)) begin
    logic ceb, web;
    assign ceb = ~ce;
    assign web = ~we;
    ram1p1rwbe_64x24 sramIP(.CLK(clk), .CEB(ceb), .WEB(web), .A(addr), .D(din), .BWEB('0), .Q(dout));
  end else begin : ram
    // Vivado is not implementing this as block ram for some reason.
    // The version with byte write enables correctly infers block ram.

    bit [WIDTH-1:0] RAM[DEPTH-1:0];

    // synthesis translate_off
    if (POISON_INIT && !USE_SRAM) begin : poisoninit
      localparam logic [WIDTH-1:0] POISON = WIDTH'({((WIDTH+31)/32){32'hA5A5_CC33}});
      initial
        for (int s = 0; s < DEPTH; s++)
          RAM[s] = POISON;
    end
    // synthesis translate_on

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
    always @(posedge clk)
      // coverage off
      // ce only goes low when cachefsm is in READY state and Flush is asserted.
      // for read-only caches, we only goes high in the STATE_WRITE_LINE cachefsm state.
      // so we can never get we=1, ce=0 for I$.
      if (ce & we)
        // coverage on
        RAM[addr] <= din;
  end
endmodule
