///////////////////////////////////////////
// resermanager.sv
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
   input logic  clk,
   input logic  SyncReset,
   input logic  DataMemResetDone,
   input logic  InstrMemResetDone,
   output logic reset,
   output logic MemReset);

  logic InstrMemResetDoneD;
  logic InstrMemResetDoneRise;
  logic DataMemResetDoneD;
  logic DataMemResetDoneRise;

  logic MemResetEarly;
  logic MemResetFSM;
  logic MainReset;

  typedef enum logic {STATE_RESET, STATE_DONE} statetype;

  statetype CurrState, NextState;

  always_ff @(posedge clk)
    if (SyncReset) CurrState <= STATE_RESET;
    else CurrState <= NextState;

  always_comb begin
    NextState = CurrState;
    case(CurrState)
      STATE_RESET: if(InstrMemResetDoneD & DataMemResetDoneD) NextState = STATE_DONE;
      else NextState = STATE_RESET;
      STATE_DONE: NextState = STATE_DONE;
      default: NextState = STATE_RESET;
    endcase
  end

  // rising edge detector
  flopr #(1) datamemresetdonereg (clk, SyncReset, DataMemResetDone | DataMemResetDoneD, DataMemResetDoneD);
  assign DataMemResetDoneRise = DataMemResetDoneD;

  flopr #(1) instrmemresetdonereg (clk, SyncReset, InstrMemResetDone | InstrMemResetDoneD, InstrMemResetDoneD);
  assign InstrMemResetDoneRise = InstrMemResetDoneD;

  // FSM Outputs
  assign MainReset = CurrState == STATE_RESET | SyncReset;
  assign MemResetEarly  = SyncReset;

  flops #(1) outputresetregmain(clk, SyncReset, MainReset, reset);
  flops #(1) outputresetremem(clk, SyncReset, MemResetEarly, MemReset);

endmodule
