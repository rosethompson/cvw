///////////////////////////////////////////
// ram1p1rwbe_64x23.sv
//
// Purpose: 64x23 single-port SRAM macro wrapper.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2023-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module ram1p1rwbe_64x23(
  input  logic          CLK,
  input  logic          CEB,
  input  logic          WEB,
  input  logic [5:0]    A,
  input  logic [22:0]   D,
  input  logic [22:0]   BWEB,
  output logic [22:0]   Q
);

  logic [44:0] Dfull, BWEBfull, Qfull;
  assign Dfull = {22'b0, D};
  assign BWEBfull = {22'b0, BWEB};
  TS1N28HPCPSVTB64X45M4SW sramIP(.CLK, .CEB, .WEB, .A, .D(Dfull), .BWEB(BWEBfull), .Q(Qfull));
  assign Q = Qfull[22:0];

endmodule
