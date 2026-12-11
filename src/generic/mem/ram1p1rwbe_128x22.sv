///////////////////////////////////////////
// ram1p1rwbe_128x22.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 128x22 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_128x22(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [6:0]    A,
  input  logic [22-1:0]  D,
  input  logic [22-1:0]  BWEB,
  output logic [22-1:0]  Q
);

  // replace "generic128x22RAM" with "TS1N..128X22.." module from your memory vendor
  // generic128x22RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB128X22M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
