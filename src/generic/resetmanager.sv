///////////////////////////////////////////
// resetmanager.sv
//
// Written:  Rose Thompson rose@rosethompson.net Nov 12 2026
// Modified:
//
// Purpose: Delay reset to core and bus logic until SRAM are reset.
//
// Documentation: RISC-V System on Chip Design
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2021-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module resetmanager import cvw::*;
  (
   input  logic clk,
   input  logic SyncReset,
   input  logic DataMemResetDone,
   input  logic InstrMemResetDone,
   output logic reset,
   output logic MemReset);

  logic DoneRst;
  logic InstrMemResetDoneNext, InstrMemResetDoneD;
  logic DataMemResetDoneNext, DataMemResetDoneD;
  logic MainReset;

  typedef enum logic {STATE_RESET, STATE_DONE} statetype;

  statetype CurrState, NextState;

  always_ff @(posedge clk)
    if (SyncReset) CurrState <= STATE_RESET;
    else CurrState <= NextState;

  always_comb begin
    NextState = CurrState;
    case (CurrState)
      STATE_RESET: if (InstrMemResetDoneD & DataMemResetDoneD) NextState = STATE_DONE;
                   else                                        NextState = STATE_RESET;
      STATE_DONE:                                              NextState = STATE_DONE;
      default:                                                 NextState = STATE_RESET;
    endcase
  end

  // Clear done latches through the delayed reset so stale done flags cannot be latched.
  assign DoneRst = SyncReset | MemReset;
  assign DataMemResetDoneNext = DataMemResetDone | DataMemResetDoneD;
  assign InstrMemResetDoneNext = InstrMemResetDone | InstrMemResetDoneD;

  flopr #(1) datamemresetdonereg(clk, DoneRst, DataMemResetDoneNext, DataMemResetDoneD);
  flopr #(1) instrmemresetdonereg(clk, DoneRst, InstrMemResetDoneNext, InstrMemResetDoneD);

  assign MainReset = CurrState == STATE_RESET;

  flops #(1) outputresetregmain(clk, SyncReset, MainReset, reset);
  flop  #(1) outputresetremem(clk, SyncReset, MemReset);

endmodule
