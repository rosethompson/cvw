///////////////////////////////////////////
// ram1p1rwbe_512x23.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 512x23 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_512x23(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [8:0]    A,
  input  logic [23-1:0]  D,
  input  logic [23-1:0]  BWEB,
  output logic [23-1:0]  Q
);

  // replace "generic512x23RAM" with "TS1N..512X23.." module from your memory vendor
  // generic512x23RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB512X23M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
