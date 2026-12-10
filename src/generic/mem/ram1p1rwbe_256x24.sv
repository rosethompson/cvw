///////////////////////////////////////////
// ram1p1rwbe_256x24.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 256x24 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_256x24(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [5:0]    A,
  input  logic [24-1:0]  D,
  input  logic [24-1:0]  BWEB,
  output logic [24-1:0]  Q
);

  // replace "generic256x24RAM" with "TS1N..256X24.." module from your memory vendor
  // generic256x24RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB256X24M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
