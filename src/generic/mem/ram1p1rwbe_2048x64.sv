///////////////////////////////////////////
// ram1p1rwbe_2048x64.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 2048x64 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_2048x64(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [10:0]    A,
  input  logic [64-1:0]  D,
  input  logic [64-1:0]  BWEB,
  output logic [64-1:0]  Q
);

  // replace "generic2048x64RAM" with "TS1N..2048X64.." module from your memory vendor
  // generic2048x64RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB2048X64M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
