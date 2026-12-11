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
  if (USE_SRAM == 1) begin : ram
    logic MacroCEB, MacroWEB;
    assign MacroCEB = ~ce;
    assign MacroWEB = ~we;
    if (WIDTH == 64) begin
      if      (DEPTH == 256)  ram1p1rwbe_256x64  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x64  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 2048) ram1p1rwbe_2048x64 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 32) begin
      if (DEPTH == 512)       ram1p1rwbe_512x32  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 128) begin
      if (DEPTH == 64)        ram1p1rwbe_64x128  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 46) begin
      if (DEPTH == 64)        ram1p1rwbe_64x46   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x46  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x46  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x46  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x46 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 45) begin
      if (DEPTH == 64)        ram1p1rwbe_64x45   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x45  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x45  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x45  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x45 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 44) begin
      if (DEPTH == 64)        ram1p1rwbe_64x44   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x44  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x44  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x44  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x44 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 43) begin
      if (DEPTH == 64)        ram1p1rwbe_64x43   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x43  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x43  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x43  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x43 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 24) begin
      if      (DEPTH == 64)   ram1p1rwbe_64x24   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x24  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x24  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x24  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x24 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 23) begin
      if      (DEPTH == 64)   ram1p1rwbe_64x23   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x23  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x23  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x23  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x23 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 22) begin
      if      (DEPTH == 64)   ram1p1rwbe_64x22   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x22  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x22  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x22  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x22 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else if (WIDTH == 21) begin
      if      (DEPTH == 64)   ram1p1rwbe_64x21   sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 128)  ram1p1rwbe_128x21  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 256)  ram1p1rwbe_256x21  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 512)  ram1p1rwbe_512x21  sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else if (DEPTH == 1024) ram1p1rwbe_1024x21 sramIP(.CLK(clk), .CEB(MacroCEB), .WEB(MacroWEB), .A(addr), .D(din), .BWEB('0), .Q(dout));
      else $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end else begin
      $error("Unsupported SRAM macro %0dx%0d", DEPTH, WIDTH);
    end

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
