///////////////////////////////////////////
// ram1p1rwbe_512x32.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 512x32 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_512x32(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [8:0]    A,
  input  logic [32-1:0]  D,
  input  logic [32-1:0]  BWEB,
  output logic [32-1:0]  Q
);

  // replace "generic512x32RAM" with "TS1N..512X32.." module from your memory vendor
  // generic512x32RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB512X32M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
