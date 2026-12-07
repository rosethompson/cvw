// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1

module ram1p1rwbe_512x64(
  input  logic        CLK, CEB, WEB,
  input  logic [8:0]  A,
  input  logic [63:0] D, BWEB,
  output logic [63:0] Q
);
`ifdef WALLY_SRAM_512X64_CELL
  `WALLY_SRAM_512X64_CELL sramIP(.CLK, .CEB, .WEB, .A, .D, .BWEB, .Q);
`else
  $error("USE_SRAM requires WALLY_SRAM_512X64_CELL bound to a matching vendor SRAM");
`endif
endmodule
