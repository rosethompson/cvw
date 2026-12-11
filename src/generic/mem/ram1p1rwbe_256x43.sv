///////////////////////////////////////////
// ram1p1rwbe_256x43.sv
//
// Written:  James Stine james.stine@okstate.edu 28 January 2023
// Modified: David Harris Rose Thompson
//
// Purpose: 256x43 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_256x43(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [7:0]    A,
  input  logic [43-1:0]  D,
  input  logic [43-1:0]  BWEB,
  output logic [43-1:0]  Q
);

  // replace "generic256x43RAM" with "TS1N..256X43.." module from your memory vendor
  // generic256x43RAM sramIP (.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
  TS1N28HPCPSVTB256X43M4SW sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);

endmodule
