# L1 Instruction and Data Cache SRAM Reset Initialization Plan

## 0. Mandatory Agent Execution Rules & Halt Protocol

> **CRITICAL — READ BEFORE TAKING ANY ACTION**
>
> 1. **Zero Unapproved Design Decisions**: Every architectural and RTL choice in this document has been explicitly reviewed and approved by the user. Do **not** deviate from the state transitions, reset polarities, flop-output constraints, zeroing locations, port names, or file locations specified below.
> 2. **Mandatory User Feedback on Snags**: If you encounter **any** snag, unexpected synthesis/lint/simulation/coverage failure, tool incompatibility, or ambiguity requiring a design decision not explicitly resolved in this plan, you **must stop and ask the user** before changing the design.
> 3. **Mandatory Halt if User is Unavailable**: If a snag or newly uncovered issue requires a major change or architectural decision and the user is unavailable to approve it, **you must immediately halt implementation in a clean, documented state and wait until the user returns**. Never guess, work around architectural constraints, or commit unapproved design changes.
> 4. **Architectural Reset/Control Rule**: Signals `reset`, `FlushD`/`FlushE`/`FlushM`/`FlushW`, and `StallF`/`StallD`/`StallE`/`StallM`/`StallW` must **only** drive flip-flop inputs in newly added logic and must **never** be routed into combinational module outputs or FSM `NextState` combinational equations. Furthermore, every reset output driven by `resetmanager` (`reset` and `MemReset`) must come **directly from the `.q` output of a flip-flop**.
> 5. **Module Port Connection Rule** (`.github/instructions/module-port-connections.instructions.md`): In all project-owned `.sv` and `.v` files outside `addins/`, every **new or modified** module port connection must be a direct signal reference (with optional bit/part-select) or a standalone literal constant (`'0`, `1'b0`, etc.). Never put operators (`|`, `&`, `~`), ternaries (`?:`), or concatenations (`{...}`) directly inside port parentheses; assign to an intermediate named `logic` signal first. Do not rewrite untouched port connections solely to satisfy this rule.
> 6. **Preserve Unrelated Working-Tree Files**: Do not run destructive git commands (`git reset --hard`, `git checkout --`, `git clean`, `git stash`) and do not touch unrelated modified/untracked files in the workspace (such as `setup.csh`, `site-setup.csh`, `cache-rest-plan.org`, `#cache-reset-plan.org#`, `agent-plan-instructions.org`, `benchmarks/coremark/*`, `addins/*`).

---

## 1. Purpose, Scope, and Prior Partial Commits

### 1.1 Purpose
Write `'0` to every set and way of the L1 instruction and data cache tag and data SRAMs before releasing system reset. The SRAMs may receive addresses and drive read data during the reset sweep and the subsequent address setup; those signals need not be gated. The requirement is that neither cache **acts on SRAM outputs to service a fetch, load, store, or writeback** until initialization is complete. Current non-ECC caches can operate after clearing `ValidBits` alone; deterministic contents prepare the arrays for future ECC checking. This plan does not add or enable ECC checking.

### 1.2 Scope Boundary
- **Authoritative Source**: `cache-rest-plan.org` (note filename spelling on disk) in the repository root.
- **In Scope**:
  1. Reusing `FlushAdr` (`FlushAdrReg` / `FlushAdrMux` in `src/cache/cache.sv`) to scan all cache sets on reset (out-of-order set scanning `1, 2, ..., NUMSETS-1, 0` is explicitly acceptable).
  2. Sequencing memory reset (`MemReset`) and system reset (`reset`) via `src/generic/resetmanager.sv` using `InstrMemResetDone` and `DataMemResetDone`, ensuring every reset output of `resetmanager` comes directly from a flop.
  3. Completing the cache FSM, datapath, and way-write logic in `src/cache/cachefsm.sv`, `src/cache/cache.sv`, and `src/cache/cacheway.sv`.
  4. Adding simulation-only startup poisoning inside the behavioral cache RAM models and a read-only sweep-write and zero-content checker in `testbench/common/cacheresetcheck.sv` (instantiated in `testbench/testbench.sv`).
  5. Passing `lint-wally`, targeted Verilator/Questa simulations, and full `regression-wally`.
  6. Adding one asymmetric `rv64gc` derivative and registering it in nightly regression (§5.8).
- **Explicitly Out of Scope**: Ignore `#cache-reset-plan.org#` (a stale Emacs autosave from an earlier draft). Do **not** merge `ValidBits` or `DirtyBits` into the Tag SRAM array, do **not** initialize branch predictor SRAMs, and do **not** alter `cacheLRU` reset behavior (`cacheLRU` and `ValidBits` are already flip-flop arrays cleared by `reset`). Defer code-coverage exclusion and test-selection changes to a separate plan (§5.7).
- **SRAM backend sign-off**: Validate reset initialization with behavioral SRAMs (`USE_SRAM=0`) for this handoff. Keep the macro backend and its interfaces unchanged; macro-backed reset validation and sign-off are deferred to §7. A behavioral pass does not establish a macro-backed pass.

### 1.3 Already-Completed Partial Implementation (`e74d431b0` and `ce1a91528`)
Commits `e74d431b0` ("started adding FSM and reset manager to clear the cache SRAM arrays") and `ce1a91528` ("partially done with cache reset.") already made the following changes:
- Added `flops` (`flop` with synchronous `set`) in `src/generic/flop/flops.sv`.
- Created `src/generic/resetmanager.sv` and instantiated it in `src/wally/wallypipelinedsoc.sv`.
- Threaded `MemReset`, `InstrMemResetDone`, and `DataMemResetDone` through `wallypipelinedsoc.sv`, `wallypipelinedcore.sv`, `ifu.sv` (tying `InstrMemResetDone = '1` when `!P.ICACHE_SUPPORTED` or `!P.BUS_SUPPORTED`), `lsu.sv` (tying `DataMemResetDone = '1` when `!P.DCACHE_SUPPORTED` or `!P.BUS_SUPPORTED`), `cache.sv`, and `cachefsm.sv`.
- Moved `FlushAdrReg` / `FlushAdrMux` / `FlushAdrFlag` outside `if (!READ_ONLY_CACHE)` in `src/cache/cache.sv` so both I$ and D$ have the `FlushAdr` counter, resetting `FlushAdrReg` on `ResetOrFlushCntRst = MemReset | FlushCntRst`.
- Added `STATE_RESET` to `src/cache/cachefsm.sv`, resetting `CurrState <= STATE_RESET` on `MemReset`, enabling `FlushAdrCntEn` in `STATE_RESET`, and driving `MemResetDone = CurrState != STATE_RESET`.

However, **no actual SRAM writes occur during `STATE_RESET` yet**, and several subtle race conditions exist in the partial commits. Section 2 documents every flaw found.

---

## 2. Flaws Identified in Instructions & Existing Partial Implementation

### Flaw 1: Cache SRAMs Are Never Actually Written During `STATE_RESET` (Incomplete Datapath)
In the current partial RTL:
1. **Set Address Muxes**: `AdrSelMuxData` and `AdrSelMuxTag` in `src/cache/cache.sv` (lines 92–97) only select `d2 = FlushAdr` when `FlushCache == 1`. During `STATE_RESET`, `FlushCache == 0`, so `CacheSetData` and `CacheSetTag` select `PAdr` (or `NextSet`) instead of `FlushAdr`.
2. **SRAM Write Enables**: In `src/cache/cacheway.sv` (lines 93, 111, 116), `CacheTagMem.we` is `SetValidEN` and `CacheDataMem.we` is `SelectedWriteWordEn`. Both are `0` throughout `STATE_RESET` because neither `SetValid` nor `SetDirty` is asserted.
3. **Way Selection**: Even if `SetValid` were asserted, `SetValidWay = SetValid & SelectedWay` would only write at most one way (`VictimWay`, which is 1-hot), whereas reset scanning `FlushAdr` once across `NUMSETS` cycles requires writing **all `NUMWAYS` ways in parallel** on every cycle of `STATE_RESET`.
4. **D$ Byte Enables**: `ram1p1rwbe` in D$ gates writes with `bwe = FinalByteMask`. During `STATE_RESET`, `SetValidWay == 0` and `SetDirty == 0` (`LineByteMask == '1` currently when `~SetDirty`, but explicitly forcing `FinalByteMask = '1` on `InitCache` removes reliance on `SetDirty` state).
5. **Non-Zero Write Data**: `CacheTagMem.din` is `PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN]` (bits of `RESET_VECTOR`, which is non-zero, e.g., `0x8000_0000` or `0x0000_1000`), and `LineWriteData` in `cache.sv` comes from `FetchBuffer` / `WriteData` rather than `'0`.
6. **`ValidBits` Contamination Trap**: In `src/cache/cacheway.sv` (line 139), `ValidBits[CacheSetData] <= SetValidWay` is enabled by `SetValidEN`. Therefore, `InitCache` must **never** assert `SetValidEN`; dedicated `TagWriteEn` and `DataWriteEn` signals must be used so `ValidBits` stay `'0`.

### Flaw 2: `resetmanager.sv` Short-Pulse / Warm-Reset Race Condition
In `src/generic/resetmanager.sv` (lines 55–58, 65):
- `MemReset` is registered one clock cycle behind `SyncReset` (`outputresetremem`).
- `datamemresetdonereg` and `instrmemresetdonereg` are cleared only by `SyncReset`, while latching `DataMemResetDone | DataMemResetDoneD` whenever `SyncReset == 0`.
- On a 1-cycle `SyncReset` pulse (or on the cycle `SyncReset` deasserts after a warm reset if `MemReset` hadn't already forced `STATE_RESET`), during the cycle where `SyncReset == 0` and `MemReset == 1`, `cachefsm.CurrState` has **not yet** clocked into `STATE_RESET` (it transitions on the *upcoming* posedge when `MemReset == 1`). Thus `DataMemResetDone` and `InstrMemResetDone` (`CurrState != STATE_RESET`) are still `1` during that cycle!
- Because `SyncReset == 0`, `datamemresetdonereg` and `instrmemresetdonereg` immediately latch `1` **before `STATE_RESET` even begins**, causing `resetmanager` to prematurely transition to `STATE_DONE` and drop system `reset` 2 cycles into the 64-cycle SRAM initialization sweep!
- **Fix**: Clear both done-latch registers with `DoneRst = SyncReset | MemReset`. Also replace `assign MainReset = CurrState == STATE_RESET | SyncReset;` with `assign MainReset = CurrState == STATE_RESET;` (since `outputresetregmain` already receives `SyncReset` on its `set` input) and replace `flops` on `outputresetremem` with `flop #(1) outputresetremem(clk, SyncReset, MemReset);` (eliminating a dead `set != d` input state since `d` and `set` were both `SyncReset`).

### Flaw 3: Premature `STATE_RESET -> STATE_ACCESS -> STATE_FETCH` Transition While `reset == 1`
In `src/cache/cachefsm.sv` (line 112):
- Currently, when `FlushAdrFlag` asserts on the final set of the sweep (`Cycle T`), `NextState = STATE_ACCESS`, so `CurrState` enters `STATE_ACCESS` at `Cycle T+1`.
- However, `MemResetDone` (`CurrState != STATE_RESET`) only becomes `1` at `Cycle T+1`. It then takes:
  - `Cycle T+1 -> T+2`: `datamemresetdonereg` / `instrmemresetdonereg` latch `1`.
  - `Cycle T+2 -> T+3`: `resetmanager.CurrState` transitions `STATE_RESET -> STATE_DONE` (`MainReset` becomes `0`).
  - `Cycle T+3 -> T+4`: `outputresetregmain` clocks `reset <= 0`.
  - Even longer if I$ and D$ have different `NUMSETS` (e.g., derivative configs in `config/derivlist.txt`), where the smaller cache finishes dozens of cycles before the larger cache!
- While `CurrState == STATE_ACCESS` and `reset == 1`:
  1. In I$, `CacheRWF = 2'b10` (for `PCF == RESET_VECTOR`), `ValidBits == '0` (`Hit == 0`), so `AnyMiss == 1`!
  2. At `Cycle T+1 -> T+2`, I$'s `cachefsm` transitions `STATE_ACCESS -> STATE_FETCH` and asserts `CacheBusRW[1] = 1` **while the AHB bus (`HRESETn = ~reset = 0`) and `ahbcacheinterface` are still held in reset**!
  3. Furthermore, when `reset` finally drops to `0`, if a cache were still in a wait state without stalling the pipeline or selecting `PAdr` on `SelAdrData`/`SelAdrTag`, `PCF` would advance past `RESET_VECTOR` (`PCNextF = RESET_VECTOR + 4`) before `STATE_ACCESS` read `RESET_VECTOR`.
- **Fix (Obeying the Flop-Only `reset` Constraint)**: Add `STATE_RESET_WAIT` to `cachefsm.sv`. Transition `STATE_RESET -> STATE_RESET_WAIT` on `FlushAdrFlag`, and `STATE_RESET_WAIT -> STATE_ACCESS` when `~resetDelay` (where `resetDelay` is the Q output of existing `flop #(1) resetDelayReg(.clk, .d(reset), .q(resetDelay));`, so `reset` never feeds combinational logic directly in the new state machine). Assert `CacheStall`, `SelAdrData`, and `SelAdrTag` in `STATE_RESET_WAIT`, and exclude `STATE_RESET` and `STATE_RESET_WAIT` from `CacheCommitted`.

### Flaw 4: Behavioral SRAM Models Initialize to `0` at Time 0, Masking Broken Reset Logic
In `src/generic/mem/ram1p1rwe.sv` (line 52) and `src/generic/mem/ram1p1rwbe.sv` (line 64), the behavioral SRAM array is declared as 2-state `bit [WIDTH-1:0] RAM[DEPTH-1:0];`.
- In SystemVerilog, `bit` initializes to `'0` at simulation time 0!
- Consequently, `regression-wally` (which uses `USE_SRAM = 0` behavioral RAMs in Verilator) **cannot detect a completely non-functional SRAM reset on cold boot** unless those RAMs start with nonzero contents and the checker asserts that they are all `'0` when `reset` deasserts.
- Note also that `cache-rest-plan.org` Require­ment 5 ("Must pass `regression-wally`") is necessary but **not sufficient** on its own without this testbench check.

---

## 3. Risks and Concerns

1. **Out-of-Order Set Sweep & Power-of-Two `NUMSETS` Assumption**:
   - During `MemReset == 1`, `FlushAdrReg` resets `NextFlushAdr <= '0`.
   - On the first cycle of `STATE_RESET` after `MemReset` falls, `FlushAdrCntEn == 1`, so `FlushAdrMux` outputs `FlushAdr = FlushAdrP1 = NextFlushAdr + 1'b1 = 1`.
   - Over `NUMSETS` cycles (`NextFlushAdr = 0, 1, ..., NUMSETS-1`), `FlushAdr` takes values `1, 2, ..., NUMSETS-1, 0` (wrapping modulo $2^{\text{SETLEN}}$ to `0` on the final cycle when `NextFlushAdr == NUMSETS - 1` and `FlushAdrFlag == 1`).
   - **Risk**: If `NUMSETS` were ever non-power-of-two, `NextFlushAdr + 1'b1` on `NUMSETS - 1` would not wrap to `0`, leaving set `0` uninitialized! This is safe in Wally because `testbench/common/riscvassertions_wally.sv` (lines 28–31) asserts at time 0 that `DCACHE_LINELENINBITS`, `DCACHE_WAYSIZEINBYTES`, `ICACHE_LINELENINBITS`, and `ICACHE_WAYSIZEINBYTES` are all powers of 2 and way size strictly exceeds line length (`NUMSETS = 2^SETLEN >= 2`). Do not weaken those assertions.
2. **Asymmetric I$ and D$ Set Counts**:
   - Standard `rv64gc` and `rv32gc` have 64 sets in both I$ and D$. The existing derivatives with both caches enabled also have equal set counts (`8 * WAYSIZEINBYTES / LINELENINBITS`). The planned `asymcache_rv64gc` derivative has 32 I$ sets and 64 D$ sets, so the instruction cache finishes first. See §5.8 and Step 7.
   - With `STATE_RESET_WAIT` holding until `~resetDelay`, the faster cache safely parks in `STATE_RESET_WAIT` with `InitCache = 0`, `MemResetDone = 1`, `CacheBusRW = 2'b00`, and `CacheStall = 1` until the slower cache finishes and `resetmanager` releases `reset`.
3. **Optional debug probe (out of scope)**:
   - The existing `MEMPIPE_PROBE` state legend and numeric state filter are stale. Leave the probe unchanged; do not use it as acceptance evidence for cache reset.
4. **Code Coverage Exclusions (`sim/questa/coverage-exclusions-rv64gc.do` & `rv32gc.do`)**:
   - `wally-run.do` collects code coverage on `/testbench/dut/core` (so `resetmanager` in `wallypipelinedsoc` is outside `/core`, while `cache.sv`, `cachefsm.sv`, and `cacheway.sv` are inside `/core`).
   - Previously, I$'s `AdrSelMuxData` and `AdrSelMuxTag` never selected `d2 = FlushAdr` (`s[1] == 1`), so branch 1 was excluded in `coverage-exclusions-rv64gc.do` and `coverage-exclusions-rv32gc.do`. With `InitCache` driving `s[1] = 1` during `STATE_RESET`, **branch 1 IS now hit** in `AdrSelMuxData` and `AdrSelMuxTag` (`AdrSelMuxLRU` remains untouched, so its exclusion stays).
   - Keeping `resetDelay` in `SelAdrData`/`SelAdrTag` and `reset` in `CacheEn` changes which FEC rows are hit during `STATE_RESET`:
     - In `SelAdrData` and `SelAdrTag`, during the 64 cycles of `STATE_RESET`, `resetDelay == 1` while all other OR terms (`STATE_ACCESS`, `STATE_FETCH`, `STATE_WRITEBACK`, `STATE_WRITE_LINE`, `STATE_RESET_WAIT`) are `0`. Thus `resetDelay_1` **becomes reachable and hit** in I$ (previously excluded!).
     - In `CacheEn`, `(CurrState != STATE_ACCESS)` is `1` throughout `STATE_RESET` and `STATE_RESET_WAIT`, which may change whether the D$ `reset_1` FEC row is hit. Code coverage runs per ELF; do not assume back-to-back warm resets in that suite. Exclusion and test-selection changes are deferred (§5.7).
5. **`testbench_fp` Compilation Compatibility**:
   - `sim/verilator/Makefile`, `sim/questa/wally-compile.do`, and `sim/vcs/run_vcs` compile **all** `${WALLY}/testbench/common/*.sv` files even when building `TESTBENCH=testbench_fp`. Placing the simulation checker in a standalone module `cacheresetcheck` in `testbench/common/cacheresetcheck.sv` and instantiating it **only** in `testbench/testbench.sv` (matching `watchdog.sv` and `loggers.sv`) ensures `testbench_fp` and `lint-wally` (`wallywrapper.sv`) continue to compile cleanly.
6. **Site Shell Environment**:
   - Per `CLAUDE.md` and `.github/copilot-instructions.md`, some environments use Bash (`source ./setup.sh`) while C-shell sites require `tcsh -c 'source ./setup.csh && ...'`. Note that `setup.csh` and `site-setup.csh` have local site modifications in the working tree. Always check `$SHELL` and test toolchain setup before running `lint-wally` / `wsim` / `regression-wally`, and never overwrite `setup.csh` or `site-setup.csh`.

---

## 4. Cycle-Accurate Reset Timing Specification

Each row denotes a clock edge. **Before edge** lists the values sampled
at that edge; **After edge** lists the resulting register values and
settled outputs. All edges are rising unless marked falling. The release
trace assumes no new reset and no pipeline flush in `STATE_RESET_WAIT`
(where §5.2 retains the flush override).

### One-cycle warm `SyncReset` pulse

| Edge | Before edge | After edge |
| --- | --- | --- |
| `A` | `SyncReset=1`, `MemReset=0`, `reset=0`, `DoneRst=1`. The caches are still operating normally. | Manager enters `STATE_RESET` and clears both done latches. `MemReset=1`, `reset=1`. Cache FSMs have not yet sampled `MemReset`; `resetDelay=0`. |
| `B` | `SyncReset=0`, `MemReset=1`, `reset=1`, `DoneRst=1`. Any stale cache done indication is ignored. | Enabled caches enter `STATE_RESET`, `NextFlushAdr=0`, `resetDelay=1`. The manager stays in reset with both done latches clear. `MemReset=0`, `DoneRst=0`. |

### Held `SyncReset` (two or more sampled high edges)

| Edge | Before edge | After edge |
| --- | --- | --- |
| First assertion | `SyncReset=1`, `DoneRst=1`. Prior register values may be unknown on cold boot. | Manager enters `STATE_RESET`, clears both done latches, and drives `MemReset=1` and `reset=1` from its flops. |
| Each subsequent high sample | `SyncReset=1`, `MemReset=1`, `reset=1`, `DoneRst=1`. | Enabled caches are forced to `STATE_RESET` with `NextFlushAdr=0` and `resetDelay=1`. Manager done latches stay clear. Once the caches are in `STATE_RESET`, `InitCache=1` and set `1` can be written repeatedly; these writes do not advance the counter or count toward the sweep. |
| `B`: first low sample | `SyncReset=0`, `MemReset=1`, `reset=1`, `DoneRst=1`. The caches are already in `STATE_RESET`. | Enabled caches remain in `STATE_RESET` with `NextFlushAdr=0` and `resetDelay=1`. Manager done latches stay clear. `MemReset=0`, `DoneRst=0`. |

### Sweep and release after either assertion trace

Let `N` be the largest set count among the enabled caches. `B+k` is the
`k`th rising edge after `B`. A cache with `n` sets completes on `B+n`,
independently of the other cache. Each disabled cache supplies a constant
done indication, which is latched at `B+1`.

The behavioral cache RAMs start poisoned at simulation time zero (§5.5).
No testbench action rewrites them before a cold or warm sweep.

| Edge | Before edge | Action at edge / after edge |
| --- | --- | --- |
| `B+1` through `B+n-1` (per cache) | `MemReset=0`, `STATE_RESET`, `InitCache=1`, `MemResetDone=0`. On `B+k`, `NextFlushAdr=k-1` and `FlushAdr=k`. | Write zero to all tag and data ways of set `k` and advance `NextFlushAdr` to `k`. System `reset` remains high. |
| `B+n` (per cache) | `NextFlushAdr=n-1`, `FlushAdr=0`, `FlushAdrFlag=1`, `InitCache=1`. | Write zero to all ways of set `0`. The counter wraps to zero and the cache enters `STATE_RESET_WAIT`; `InitCache=0`, `MemResetDone=1`. An earlier-finishing cache waits here while the other cache continues. |
| `B+N+1` | Both raw done inputs are high; system `reset=1`. | The manager latches the last done indication. Both done latches are now high; the manager is still in `STATE_RESET`. |
| `B+N+2` | Manager sees both done latches high; system `reset=1`. | Manager enters `STATE_DONE`; `MainReset=0`. The registered system `reset` is still high. |
| `B+N+3` | `MainReset=0`, `reset=1`, `resetDelay=1`. | System `reset` falls (`HRESETn=1`). Caches stay in `STATE_RESET_WAIT` with `resetDelay=1`; the I$ stall holds the fetch PC at `RESET_VECTOR`. |
| `B+N+4` | `reset=0`, `resetDelay=1`; the checker sees `ResetFallingEdge=1`. | Checker verifies that all sets, ways, and byte lanes were written during the sweep and that the RAMs and valid bits are zero. `resetDelay` falls; caches remain in `STATE_RESET_WAIT` for this edge. |
| `B+N+5` | `resetDelay=0`, caches still in `STATE_RESET_WAIT`, with the SRAM address selectors set for the current address. | SRAM address registers capture the current set (the reset-vector set for I$); caches enter `STATE_ACCESS`. Normal cache access starts after this edge. |

For `asymcache_rv64gc`, the I$ completes at `B+32`, the D$ completes at
`B+64`, and system reset falls at `B+67`. If both caches are absent, there
is no sweep or wait state: both done latches set at `B+1`, the manager
enters `STATE_DONE` at `B+2`, and system reset falls at `B+3`.

---

## 5. Exact File-by-File Implementation Changes

### 5.1 `src/generic/resetmanager.sv`
**Why**:
- Fix the `SyncReset == 0, MemReset == 1` warm-reset / 1-cycle-reset race by resetting `datamemresetdonereg` and `instrmemresetdonereg` on `DoneRst = SyncReset | MemReset`.
- Obey `.github/instructions/module-port-connections.instructions.md` by extracting `DoneRst`, `DataMemResetDoneNext`, and `InstrMemResetDoneNext` into named `logic` signals rather than inline `|` expressions in `flopr` port connections.
- Remove unused wires (`InstrMemResetDoneRise`, `DataMemResetDoneRise`, `MemResetEarly`, `MemResetFSM`), simplify `MainReset = CurrState == STATE_RESET;` (since `SyncReset` already drives the `set` port of `outputresetregmain`), replace `flops` on `outputresetremem` with `flop #(1)` (keeping `MemReset` directly driven by a flop output), and fix the header comment typo (`resermanager.sv` -> `resetmanager.sv`).

**Replace the full contents of `src/generic/resetmanager.sv` with**:
```systemverilog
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

  // Clear done latches throughout both SyncReset and the 1-cycle-delayed MemReset pulse
  // so stale MemResetDone=1 values before cachefsm enters STATE_RESET cannot be latched.
  assign DoneRst = SyncReset | MemReset;
  assign DataMemResetDoneNext = DataMemResetDone | DataMemResetDoneD;
  assign InstrMemResetDoneNext = InstrMemResetDone | InstrMemResetDoneD;

  flopr #(1) datamemresetdonereg(clk, DoneRst, DataMemResetDoneNext, DataMemResetDoneD);
  flopr #(1) instrmemresetdonereg(clk, DoneRst, InstrMemResetDoneNext, InstrMemResetDoneD);

  // FSM Outputs: every reset output comes directly from a flip-flop Q output
  assign MainReset = CurrState == STATE_RESET;

  flops #(1) outputresetregmain(clk, SyncReset, MainReset, reset);
  flop  #(1) outputresetremem(clk, SyncReset, MemReset);

endmodule
```

---

### 5.2 `src/cache/cachefsm.sv`
**Why**:
- Add `output logic InitCache` (`assign InitCache = CurrState == STATE_RESET;`) to drive set-mux selection, zero data/tag muxes, and all-way SRAM write enables during `STATE_RESET`.
- Add `STATE_RESET_WAIT` to `statetype` right after `STATE_RESET`.
- Keep `MemReset` at highest priority. Ignore `FlushStage` while in `STATE_RESET` so it cannot interrupt the SRAM sweep. No pipeline instructions are expected to remain after one cycle of system reset, but sweep completion does not depend on that assumption. Leave the existing flush override in all other states, including `STATE_RESET_WAIT`.
- Transition `STATE_RESET -> STATE_RESET_WAIT` when `FlushAdrFlag` is high, and `STATE_RESET_WAIT -> STATE_ACCESS` when `~resetDelay` (using the existing `resetDelayReg` flop output so `reset` itself never enters combinational NextState or new output logic).
- Exclude `STATE_RESET` and `STATE_RESET_WAIT` from `CacheCommitted`.
- Append `| (CurrState == STATE_RESET_WAIT)` as the **final** OR term of `CacheStall`, `SelAdrData`, and `SelAdrTag`, keeping existing `CacheEn` and `resetDelay` terms intact as approved by the user. Do not assume the tool preserves FEC row numbers.

**Exact edits in `src/cache/cachefsm.sv`**:

1. **Port list** (around lines 56–60) — add `output logic InitCache`:
```systemverilog
  output logic       FlushCntRst,       // Reset both flush counters
  output logic       SelFetchBuffer,    // Bypass the SRAM for a load hit by directly using the read data from the ahbcacheinterface's FetchBuffer
  output logic       CacheEn,           // Enable the cache memory arrays.  Disable hold read data constant
  output logic       InitCache          // Initialize all cache tag and data SRAMs to zero during STATE_RESET
);
```

2. **`statetype` enum** (lines 72–82) — insert `STATE_RESET_WAIT` immediately after `STATE_RESET`:
```systemverilog
  typedef enum logic [3:0] {STATE_RESET,
                            STATE_RESET_WAIT,
                            STATE_ACCESS, // hit states
                           // miss states
                           STATE_FETCH,
                           STATE_WRITEBACK,
                           STATE_WRITE_LINE,
                           STATE_ADDRESS_SETUP,  // required for back to back reads. structural hazard on writing SRAM
                           // flush cache
                           STATE_FLUSH,
                           STATE_FLUSH_WRITEBACK
                           } statetype;
```

3. **State register** (lines 103–106) — limit the synchronous flush override to states other than `STATE_RESET`:
```systemverilog
  always_ff @(posedge clk)
    if      (MemReset)                               CurrState <= STATE_RESET;
    else if (FlushStage & (CurrState != STATE_RESET)) CurrState <= STATE_ACCESS;
    else                                             CurrState <= NextState;
```

4. **`NextState` `case (CurrState)`** (lines 111–113) — transition `STATE_RESET` to `STATE_RESET_WAIT`, and `STATE_RESET_WAIT` to `STATE_ACCESS` once `resetDelay` clears if the flush override is inactive:
```systemverilog
      STATE_RESET:           if (FlushAdrFlag)                                     NextState = STATE_RESET_WAIT;
                             else                                                  NextState = STATE_RESET;
      STATE_RESET_WAIT:      if (resetDelay)                                       NextState = STATE_RESET_WAIT;
                             else                                                  NextState = STATE_ACCESS;
```

5. **`CacheCommitted` and `CacheStall`** (lines 139–146) — exclude reset states from `CacheCommitted` and append `(CurrState == STATE_RESET_WAIT)` at the end of `CacheStall`:
```systemverilog
  // Signals back to the CPU
  assign CacheCommitted = (CurrState != STATE_ACCESS) & (CurrState != STATE_RESET) & (CurrState != STATE_RESET_WAIT) & ~(READ_ONLY_CACHE & (CurrState == STATE_ADDRESS_SETUP));
  assign StallConditions = FlushCache | AnyMiss | (|CMOpM);                            // exclusion-tag: icache FlushCache
  assign CacheStall = (CurrState == STATE_ACCESS & StallConditions) | // exclusion-tag: icache StallStates
                      (CurrState == STATE_FETCH) |
                      (CurrState == STATE_WRITEBACK) |
                      (CurrState == STATE_WRITE_LINE) |  // this cycle writes the sram, must keep stalling so the next cycle can read the next hit/miss unless it's a write.
                      (CurrState == STATE_FLUSH) |
                      (CurrState == STATE_FLUSH_WRITEBACK) |
                      (CurrState == STATE_RESET_WAIT);
```

6. **`SelAdrData`, `SelAdrTag`, `CacheEn`, `InitCache`, and `MemResetDone`** (lines 190–204) — keep `resetDelay` and `CacheEn` intact, append `| (CurrState == STATE_RESET_WAIT)` at the end of `SelAdrData` and `SelAdrTag`, and drive `InitCache`:
```systemverilog
  assign SelAdrData = (CurrState == STATE_ACCESS & (CacheRW[0] | AnyMiss | (|CMOpM))) | // exclusion-tag: icache SelAdrCauses // changes if store delay hazard removed
                      (CurrState == STATE_FETCH) |
                      (CurrState == STATE_WRITEBACK) |
                      (CurrState == STATE_WRITE_LINE) |
                      resetDelay |
                      (CurrState == STATE_RESET_WAIT);
  assign SelAdrTag = (CurrState == STATE_ACCESS & (AnyMiss | (|CMOpM))) | // exclusion-tag: icache SelAdrTag // changes if store delay hazard removed
                     (CurrState == STATE_FETCH) |
                     (CurrState == STATE_WRITEBACK) |
                     (CurrState == STATE_WRITE_LINE) |
                     resetDelay |
                     (CurrState == STATE_RESET_WAIT);
  assign SelFetchBuffer = CurrState == STATE_WRITE_LINE | CurrState == STATE_ADDRESS_SETUP;
  assign CacheEn = (~Stall | StallConditions) | (CurrState != STATE_ACCESS) | reset | InvalidateCache; // exclusion-tag: dcache CacheEn

  assign InitCache = CurrState == STATE_RESET;
  assign MemResetDone = CurrState != STATE_RESET;
```

---

### 5.3 `src/cache/cache.sv`
**Why**:
- Declare `InitCache` and `UnzeroedLineWriteData`.
- Select `d2 = FlushAdr` in `AdrSelMuxData` and `AdrSelMuxTag` when `FlushCache | InitCache` is high (`mux3` evaluates `s[1] ? d2 : (s[0] ? d1 : d0)`, so `s[1] = FlushCache | InitCache` overrides `s[0]` during `STATE_RESET`). **Do not modify `AdrSelMuxSelLRU`** (`cacheLRU` is flop-based and resets via `reset`).
- Zero `LineWriteData` in one place in `cache.sv` when `InitCache` is asserted (`assign LineWriteData = InitCache ? '0 : UnzeroedLineWriteData;`) so both I$ and D$ write `'0` into all data SRAM subarrays during `STATE_RESET`.
- Connect `.InitCache` on `CacheWays` and `cachefsm` (direct signal reference, satisfying `.github/instructions/module-port-connections.instructions.md`).

**Exact edits in `src/cache/cache.sv`**:

1. **Internal signal declarations** (around lines 60–82) — add `UnzeroedLineWriteData` and `InitCache`:
```systemverilog
  logic [LINELEN-1:0]            UnzeroedLineWriteData, LineWriteData;
```
and near `CacheEn`:
```systemverilog
  logic                          CacheEn;
  logic                          InitCache;
```

2. **`AdrSelMuxSelData`, `AdrSelMuxSelTag`, `AdrSelMuxSelLRU`, and `CacheWays`** (lines 92–108):
```systemverilog
  assign AdrSelMuxSelData = {FlushCache | InitCache, ((SelAdrData | SelHPTW) & ~((READ_ONLY_CACHE == 1) & FlushStage))};
  mux3 #(SETLEN) AdrSelMuxData(NextSet[SETTOP-1:OFFSETLEN], PAdr[SETTOP-1:OFFSETLEN], FlushAdr,
    AdrSelMuxSelData, CacheSetData);
  assign AdrSelMuxSelTag = {FlushCache | InitCache, ((SelAdrTag | SelHPTW) & ~((READ_ONLY_CACHE == 1) & FlushStage))};
  mux3 #(SETLEN) AdrSelMuxTag(NextSet[SETTOP-1:OFFSETLEN], PAdr[SETTOP-1:OFFSETLEN], FlushAdr,
    AdrSelMuxSelTag, CacheSetTag);

  assign AdrSelMuxSelLRU = {FlushCache, ((SelAdrTag | SelHPTW | Stall) & ~((READ_ONLY_CACHE == 1) & FlushStage))};
  mux3 #(SETLEN) AdrSelMuxLRU(NextSet[SETTOP-1:OFFSETLEN], PAdr[SETTOP-1:OFFSETLEN], FlushAdr,
    AdrSelMuxSelLRU, CacheSetLRU);

  // Array of cache ways, along with victim, hit, dirty, and read merging logic
  cacheway #(P, PA_BITS, NUMSETS, LINELEN, TAGLEN, OFFSETLEN, SETLEN, READ_ONLY_CACHE) CacheWays[NUMWAYS-1:0](
    .clk, .reset, .CacheEn, .InitCache, .CacheSetData, .CacheSetTag, .PAdr, .LineWriteData, .LineByteMask, .SelVictim,
    .SetValid, .ClearValid, .SetDirty, .ClearDirty, .VictimWay,
    .FlushWay, .FlushCache, .ReadDataLineWay, .HitWay, .ValidWay, .DirtyWay, .HitDirtyWay, .TagWay, .FlushStage, .InvalidateCache, .InvalidateFlushStage);
```

3. **Write Path zeroing** (lines 160–179) — write `UnzeroedLineWriteData` inside `WriteSelLogic` and zero `LineWriteData` when `InitCache` is high:
```systemverilog
  if (!READ_ONLY_CACHE) begin : WriteSelLogic
    logic [LINELEN/8-1:0]          DemuxedByteMask, FetchBufferByteSel;

    // Adjust byte mask from word to cache line
    logic [LINELEN/8-1:0]          BlankByteMask;
    assign BlankByteMask[WORDLEN/8-1:0] = ByteMask;
    assign BlankByteMask[LINELEN/8-1:WORDLEN/8] = 0;

    assign DemuxedByteMask = BlankByteMask << ((MUXINTERVAL/8) * WordOffsetAddr);

    assign FetchBufferByteSel = SetDirty ? ~DemuxedByteMask : '1;  // If load miss set all muxes to 1.

    // Merge write data into fetched cache line for store miss
    // cbo.zero takes every byte from WriteData, which the LSU forces to zero
    for (index = 0; index < LINELEN/8; index++) begin
      mux2 #(8) WriteDataMux(.d0(WriteData[(8*index)%WORDLEN+7:(8*index)%WORDLEN]),
        .d1(FetchBuffer[8*index+7:8*index]), .s(FetchBufferByteSel[index] & ~CMOpM[CMO_ZERO]), .y(UnzeroedLineWriteData[8*index+7:8*index]));
    end
    assign LineByteMask = SetDirty ? DemuxedByteMask : '1;
  end else begin : WriteSelLogic
    // No need for this mux if the cache does not handle writes.
    assign UnzeroedLineWriteData = FetchBuffer;
    assign LineByteMask = '1;
  end
  assign LineWriteData = InitCache ? '0 : UnzeroedLineWriteData;
```

4. **`cachefsm` instantiation** (lines 207–214) — add `.InitCache`:
```systemverilog
  cachefsm #(READ_ONLY_CACHE) cachefsm(.clk, .reset, .MemReset, .MemResetDone, .CacheBusRW, .CacheBusAck,
    .FlushStage, .InvalidateFlushStage, .CacheRW, .Stall,
    .Hit, .LineDirty, .HitLineDirty, .CacheStall, .CacheCommitted,
    .CacheMiss, .CacheAccess, .SelAdrData, .SelAdrTag, .SelVictim,
    .ClearDirty, .SetDirty, .SetValid, .ClearValid, .SelWriteback,
    .FlushAdrCntEn, .FlushWayCntEn, .FlushCntRst,
    .FlushAdrFlag, .FlushWayFlag, .FlushCache, .SelFetchBuffer,
    .InvalidateCache, .CMOpM, .CacheEn, .InitCache, .LRUWriteEn);
```

---

### 5.4 `src/cache/cacheway.sv`
**Why**:
- Add `input logic InitCache` (and update misleading `(D$ only)` port comment on `LineWriteData`, which is used by both I$ and D$).
- Create dedicated SRAM write-enable and tag-data signals:
  - `DataWriteEn = SelectedWriteWordEn | InitCache;`
  - `TagWriteEn = SetValidEN | InitCache;`
  - `TagWriteData = InitCache ? '0 : PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN];`
  - `FinalByteMask = (SetValidWay | InitCache) ? '1 : LineByteMask;`
- **Crucial**: Keep `SetValidEN` itself unchanged (`SetValidWay & ~FlushStage`) so `ValidBits[CacheSetData] <= SetValidWay` at line 139 is **never** triggered during `InitCache`!
- Connect `.din(TagWriteData)` and `.we(TagWriteEn)` on `CacheTagMem`, and `.we(DataWriteEn)` on both `CacheDataMem` branches (all direct signal references per `.github/instructions/module-port-connections.instructions.md`).
- Enable the simulation-only `POISON_INIT` parameter from §5.5 on the cache tag and both cache data RAM instantiations only when `P.USE_SRAM == 0`.

**Exact edits in `src/cache/cacheway.sv`**:

1. **Port list** (lines 21–30) — add `input logic InitCache`:
```systemverilog
  input  logic                        clk,
  input  logic                        reset,
  input  logic                        FlushStage,     // Pipeline flush of second stage (prevent writes and bus operations)
  input  logic                        InvalidateFlushStage, // Flush of the stage issuing InvalidateCache (suppresses the invalidate)
  input  logic                        CacheEn,        // Enable the cache memory arrays.  Disable hold read data constant
  input  logic                        InitCache,      // Initialize tag and data SRAM arrays to zero on reset
  input  logic [$clog2(NUMSETS)-1:0]  CacheSetData,   // Data array set, the output of the address select mux: NextSet, PAdr, or FlushAdr
  input  logic [$clog2(NUMSETS)-1:0]  CacheSetTag,    // Tag array set, the output of the address select mux: NextSet, PAdr, or FlushAdr
  input  logic [PA_BITS-1:0]          PAdr,           // Physical address
  input  logic [LINELEN-1:0]          LineWriteData,  // Final data written to cache
```

2. **Signal declarations** (around lines 54–62) — add `DataWriteEn`, `TagWriteEn`, and `TagWriteData`:
```systemverilog
  logic                               SelectedWriteWordEn;
  logic                               DataWriteEn;
  logic                               TagWriteEn;
  logic [TAGLEN-1:0]                  TagWriteData;
  logic [LINELEN/8-1:0]               FinalByteMask;
```

3. **Write Enable demux & Tag Array** (lines 77–95):
```systemverilog
  assign SetValidWay = SetValid & SelectedWay;
  assign ClearValidWay = ClearValid & SelectedWay;                             // exclusion-tag: icache ClearValidWay
  assign SetDirtyWay = SetDirty & SelectedWay;                                 // exclusion-tag: icache SetDirtyWay
  assign ClearDirtyWay = ClearDirty & SelectedWay;
  assign SelectedWriteWordEn = (SetValidWay | SetDirtyWay) & ~FlushStage;  // exclusion-tag: icache SelectedWriteWordEn
  assign DataWriteEn = SelectedWriteWordEn | InitCache;
  assign SetValidEN = SetValidWay & ~FlushStage;                           // exclusion-tag: cache SetValidEN
  assign TagWriteEn = SetValidEN | InitCache;
  assign TagWriteData = InitCache ? '0 : PAdr[PA_BITS-1:OFFSETLEN+INDEXLEN];
  assign ClearValidEN = ClearValidWay & ~FlushStage;                       // exclusion-tag: cache ClearValidEN

  // If writing the whole line set all write enables to 1, else only set the correct word.
  assign FinalByteMask = (SetValidWay | InitCache) ? '1 : LineByteMask; // OR

  /////////////////////////////////////////////////////////////////////////////////////////////
  // Tag Array
  /////////////////////////////////////////////////////////////////////////////////////////////

  ram1p1rwe #(.USE_SRAM(P.USE_SRAM), .DEPTH(NUMSETS), .WIDTH(TAGLEN),
              .POISON_INIT(!P.USE_SRAM)) CacheTagMem(.clk, .ce(CacheEn),
    .addr(CacheSetTag), .dout(ReadTag),
    .din(TagWriteData), .we(TagWriteEn));
```

4. **Data Array** (lines 107–120) — replace `.we(SelectedWriteWordEn)` with `.we(DataWriteEn)` in both branches:
```systemverilog
  for (words = 0; words < NUMSRAM; words++) begin : word
    if (READ_ONLY_CACHE) begin : wordram // no byte-enable needed for i$.
      ram1p1rwe #(.USE_SRAM(P.USE_SRAM), .DEPTH(NUMSETS), .WIDTH(P.CACHE_SRAMLEN),
                  .POISON_INIT(!P.USE_SRAM)) CacheDataMem(.clk, .ce(CacheEn), .addr(CacheSetData),
        .dout(ReadDataLine[P.CACHE_SRAMLEN*(words+1)-1:P.CACHE_SRAMLEN*words]),
        .din(LineWriteData[P.CACHE_SRAMLEN*(words+1)-1:P.CACHE_SRAMLEN*words]),
        .we(DataWriteEn));
    end else begin : wordram // D$ needs byte enables
      ram1p1rwbe #(.USE_SRAM(P.USE_SRAM), .DEPTH(NUMSETS), .WIDTH(P.CACHE_SRAMLEN),
                   .POISON_INIT(!P.USE_SRAM)) CacheDataMem(.clk, .ce(CacheEn), .addr(CacheSetData),
        .dout(ReadDataLine[P.CACHE_SRAMLEN*(words+1)-1:P.CACHE_SRAMLEN*words]),
        .din(LineWriteData[P.CACHE_SRAMLEN*(words+1)-1:P.CACHE_SRAMLEN*words]),
        .we(DataWriteEn), .bwe(FinalByteMask[SRAMLENINBYTES*(words+1)-1:SRAMLENINBYTES*words]));
    end
  end
```

---

### 5.5 Behavioral RAM Startup Poisoning and Read-Only Reset Checker
**Why**:
- The behavioral RAMs use 2-state `bit` arrays that default to zero. Initialize each cache tag and data array to a nonzero pattern once at simulation time zero, inside the RAM module. The testbench and checker must never write the RAM arrays.
- Check every SRAM and `ValidBits` entry at the first rising clock edge after system reset deasserts. Independently require a write to each tag and data SRAM entry and every D$ data byte lane during the sweep. This catches skipped writes even if the entry was already zero, including set `1` on a held cold reset and any untouched set on a warm reset.
- Simulator file lists (`sim/verilator/Makefile`, `sim/questa/wally-compile.do`, `sim/vcs/run_vcs`, `sim/xcelium/wally.xrun`) already glob `${WALLY}/testbench/common/*.sv` automatically — **no simulator build scripts need file-list edits**.
- **Important SystemVerilog elaboration requirement**: `CacheWays[w]` and `word[wd]` are generate arrays and **must** be indexed by `genvar` loops (`for (genvar w = ...)`), whereas `RAM[s]` is an unpacked array indexed by an `int s` runtime loop. Guarding with `if (P.BUS_SUPPORTED & P.ICACHE_SUPPORTED & !P.USE_SRAM)` and `if (P.BUS_SUPPORTED & P.DCACHE_SUPPORTED & !P.USE_SRAM)` guarantees hierarchical paths exist only in configurations that instantiate behavioral cache RAMs.

**1. Initialize the arrays locally in `src/generic/mem/ram1p1rwe.sv` and `src/generic/mem/ram1p1rwbe.sv`**:

Append a default-off `parameter bit POISON_INIT = 1'b0` to each module's parameter list. In the existing behavioral `ram` generate branch, add the following nested generate block. Leave the `RAM` declaration in `ram` so its hierarchy path is unchanged. The width cast keeps the low bits of the repeated pattern; each byte is nonzero so a missed D$ byte write can be detected on cold reset.

```systemverilog
    // synthesis translate_off
    if (POISON_INIT && !USE_SRAM) begin : poisoninit
      localparam logic [WIDTH-1:0] POISON = WIDTH'({((WIDTH+31)/32){32'hA5A5_CC33}});
      initial
        for (int s = 0; s < DEPTH; s++)
          RAM[s] = POISON;
    end
    // synthesis translate_on
```

In `ram1p1rwbe`, also require `!PRELOAD_ENABLED` in the generate condition so the poison and FPGA preload cannot both initialize the array. Enable the parameter only on the cache instances shown in §5.4. Keep macro paths, normal clocked writes, and non-cache RAM behavior unchanged.

**2. Create new file `testbench/common/cacheresetcheck.sv`**:

Give each RAM instance its own write bitmap. Sample its actual `ce`, `we`, `addr`, and (for D$ data) `bwe` ports on the rising edge, just as the behavioral RAM does. Clear the bitmap on every sampled high `MemReset`, including edge `B`, so held-reset writes never count. Count writes from `B+1` while system reset remains high. Use a single always-enabled lane for tag and I$ data RAMs; OR in the sampled byte mask for D$ data RAMs. At reset release, require every lane of every set to have been written, separately from the contents check.

```systemverilog
///////////////////////////////////////////
// cacheresetcheck.sv
//
// Written: Rose Thompson rose@rosethompson.net
//
// Purpose: Verify that reset writes and clears every set and way of the
//          behavioral L1 I$/D$ tag and data RAMs.
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwfoundation/cvw
//
// Copyright (C) 2021-26 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
////////////////////////////////////////////////////////////////////////////////////////////////

module cacheresetcheck import cvw::*; #(parameter cvw_t P) (
  input logic clk,
  input logic reset,
  input logic MemReset
);

  logic resetD, ResetFallingEdge, TrackSweep;
  logic SeenMemReset;

  flop #(1) ResetDelayCheckReg(clk, reset, resetD);
  assign ResetFallingEdge = resetD & ~reset;
  assign TrackSweep = SeenMemReset & reset;

  if (P.BUS_SUPPORTED & (P.ICACHE_SUPPORTED | P.DCACHE_SUPPORTED) & !P.USE_SRAM) begin : memresettrack
    always_ff @(posedge clk)
      if (MemReset)                  SeenMemReset <= 1'b1;
      else if (ResetFallingEdge)     SeenMemReset <= 1'b0;

    always @(posedge clk)
      if (ResetFallingEdge)
        assert (SeenMemReset)
          else $fatal(1, "cacheresetcheck: system reset deasserted without observing MemReset");
  end

  if (P.BUS_SUPPORTED & P.ICACHE_SUPPORTED & !P.USE_SRAM) begin : icachecheck
    localparam int NUMSETS   = (P.ICACHE_WAYSIZEINBYTES * 8) / P.ICACHE_LINELENINBITS;
    localparam int NUMSRAM   = P.ICACHE_LINELENINBITS / P.CACHE_SRAMLEN;

    for (genvar w = 0; w < P.ICACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          assert (dut.core.ifu.bus.icache.icache.CacheWays[w].ValidBits == '0)
            else $fatal(1, "cacheresetcheck: I$ way %0d ValidBits not zero after reset (%h)",
                        w, dut.core.ifu.bus.icache.icache.CacheWays[w].ValidBits);
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: I$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.ifu.bus.icache.icache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar wd = 0; wd < NUMSRAM; wd++) begin : sramword
        cacheresetwritecheck #(.NUMSETS(NUMSETS)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ce),
          .we(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.we),
          .addr(dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.addr),
          .bwe(1'b1));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < NUMSETS; s++)
              assert (dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: I$ way %0d word %0d set %0d data RAM not zero after reset (%h)",
                            w, wd, s, dut.core.ifu.bus.icache.icache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s]);
          end
        end
      end
    end
  end

  if (P.BUS_SUPPORTED & P.DCACHE_SUPPORTED & !P.USE_SRAM) begin : dcachecheck
    localparam int NUMSETS   = (P.DCACHE_WAYSIZEINBYTES * 8) / P.DCACHE_LINELENINBITS;
    localparam int NUMSRAM   = P.DCACHE_LINELENINBITS / P.CACHE_SRAMLEN;
    localparam int BYTELANES = (P.CACHE_SRAMLEN+7) / 8;

    for (genvar w = 0; w < P.DCACHE_NUMWAYS; w++) begin : way
      cacheresetwritecheck #(.NUMSETS(NUMSETS)) tagwrites (
        .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
        .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ce),
        .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.we),
        .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.addr),
        .bwe(1'b1));

      always @(posedge clk) begin
        if (ResetFallingEdge) begin
          assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].ValidBits == '0)
            else $fatal(1, "cacheresetcheck: D$ way %0d ValidBits not zero after reset (%h)",
                        w, dut.core.lsu.bus.dcache.dcache.CacheWays[w].ValidBits);
          for (int s = 0; s < NUMSETS; s++)
            assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s] == '0)
              else $fatal(1, "cacheresetcheck: D$ way %0d set %0d tag RAM not zero after reset (%h)",
                          w, s, dut.core.lsu.bus.dcache.dcache.CacheWays[w].CacheTagMem.ram.RAM[s]);
        end
      end

      for (genvar wd = 0; wd < NUMSRAM; wd++) begin : sramword
        cacheresetwritecheck #(.NUMSETS(NUMSETS), .LANES(BYTELANES)) datawrites (
          .clk, .MemReset, .TrackSweep, .ResetFallingEdge,
          .ce(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ce),
          .we(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.we),
          .addr(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.addr),
          .bwe(dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.bwe));

        always @(posedge clk) begin
          if (ResetFallingEdge) begin
            for (int s = 0; s < NUMSETS; s++)
              assert (dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s] == '0)
                else $fatal(1, "cacheresetcheck: D$ way %0d word %0d set %0d data RAM not zero after reset (%h)",
                            w, wd, s, dut.core.lsu.bus.dcache.dcache.CacheWays[w].word[wd].wordram.CacheDataMem.ram.RAM[s]);
          end
        end
      end
    end
  end

endmodule

module cacheresetwritecheck #(parameter int NUMSETS = 64, LANES = 1) (
  input logic                       clk, MemReset, TrackSweep, ResetFallingEdge,
  input logic                       ce, we,
  input logic [$clog2(NUMSETS)-1:0]  addr,
  input logic [LANES-1:0]           bwe
);
  logic [NUMSETS-1:0][LANES-1:0] Written;

  always @(posedge clk) begin
    if (ResetFallingEdge)
      for (int s = 0; s < NUMSETS; s++)
        assert (Written[s] === '1)
          else $fatal(1, "%m: reset sweep missed writes to set %0d (written lane mask %b)",
                      s, Written[s]);

    if (MemReset)
      Written <= '0;
    else if (TrackSweep && ce && we)
      Written[addr] <= Written[addr] | bwe;
  end
endmodule
```
Compile the ordinary `testbench` with the checker enabled: `lint-wally` does not elaborate it. If a simulator rejects the local initialization or reports a new warning, stop for approval before adding a waiver or changing the RAM write logic.

**3. Instantiate the read-only checker in `testbench/testbench.sv`**, beside `riscvassertions_wally`. Do not add any poison signals or FSM logic.
```systemverilog
  riscvassertions       #(P) riscvassertions();     // check assertions for a legal architectural configuration
  riscvassertions_wally #(P) riscvassertions_wally();  // check assertions for a legal microarchitectural configuration
  cacheresetcheck       #(P) cacheresetcheck(.clk, .reset, .MemReset(dut.MemReset));
```

---

### 5.7 Code Coverage Follow-up (Deferred)

Leave Questa/VCS coverage exclusions and code-coverage test selection
unchanged in this implementation. See §7 for the follow-up tasks. The
pre-edit and post-edit code and functional coverage measurements in §6
remain required. Record any coverage blocker; do not waive it or change
exclusions in this implementation.

---

### 5.8 Asymmetric Cache Derivative and Nightly Registration

Add this entry in the cache section of `config/derivlist.txt`:

```text
deriv asymcache_rv64gc rv64gc
ICACHE_WAYSIZEINBYTES 32'd2048
```

Inherit both cache enables, both 512-bit line widths, and the 4096-byte
D$ way size from `rv64gc`. Run `derivgen.pl` after editing the list and
confirm the generated configuration has 32 I$ sets and 64 D$ sets. Do not
hand-edit the generated header or add a separate ACT configuration.

Add this entry to `derivconfigtests` in `bin/regression-wally` beside the
other RV64 cache derivatives, reusing the existing `rv64gc` ACT ELFs:

```python
        ["asymcache_rv64gc", "rv64gc", ["rv64i/I"]],
```

Keep the simulation nightly-only. For this geometry, extend the behavioral
reset checker in §5.5 to monitor rising edges from the first sweep write
through system reset release. On each reset sequence, require at least one
sampled cycle with `InstrMemResetDone=1` and `DataMemResetDone=0`. On every
such cycle, require system reset asserted, I$ in `STATE_RESET_WAIT`, and
no I$ cache-line bus request. At the existing reset-falling-edge check,
require that the interval was observed and that both done signals are high,
in addition to the existing SRAM checks. Clear the observation for each
new sweep. This distinguishes staggered completion from a boot test that
happens to pass.

## 6. Step-by-Step Single-Pass Validation Procedure

### Step 1: Detect Shell & Source Environment Setup
Check `$SHELL` first (`echo $SHELL`).
- On a `csh`/`tcsh` site (note local `setup.csh` / `site-setup.csh` in repo root): run every project command as:
  ```bash
  tcsh -c 'source ./setup.csh && <command>'
  ```
- On a Bash site:
  ```bash
  source ./setup.sh && <command>
  ```
*(If neither setup script succeeds due to missing tools/licenses on the host, **stop and ask the user** per Section 0.)*

### Step 2: Capture the Pre-Edit Baseline (Required)
Before editing the RTL or testbench, follow the
[run-sim pre-edit gate](../.github/skills/run-sim/SKILL.md#pre-edit-gate).
Run these commands in order on the unchanged checkout:
```bash
lint-wally
regression-wally
regression-wally --ccov rv64gc
regression-wally --fcov rv64gc
regression-wally --ccov rv32gc
regression-wally --fcov rv32gc
```
The coverage commands default to Questa; append `--coveragesim vcs` to all
four for a VCS baseline. Code coverage also requires ImperasDV. Save the full
reports and run details in the session workspace as specified by the skill.
Before editing, the implementing agent must analyze reachable code coverage
for `resetmanager`. Identify reachable FSM states, transitions, and decision
outcomes for cold reset, a one-cycle warm reset, and unequal cache completion.
For each reachable item, identify the test that can exercise it; explain any
item judged unreachable. Distinguish reachable but untested code from code
missing from the report. Standard Questa collection is limited to
`/testbench/dut/core`; **do not stop because that report omits `resetmanager`**.
Before any implementation changes, set up and run a separate code-coverage
collection that includes `/testbench/dut/resetmanager`. For Questa, save a
separate UCDB for that instance; for VCS, include the equivalent instance
in a separate coverage run. Keep the collection setup and resulting full
baseline reports in the session workspace. Use the existing RTL, record
which reachable items the baseline exercises, and leave the standard
collection and exclusions unchanged.

Do not begin implementation until the supplemental baseline is captured.
The expected omission from the standard report is not a reason to halt;
if a tool, license, or run failure prevents collecting the supplemental
baseline, report that failure under §0.

### Step 3: Run Post-Edit Verilator Lint (Standard + Nightly Derivative Configs)
After Step 2 passes and the planned changes are applied:
```bash
lint-wally
lint-wally --nightly
```
- `lint-wally` validates `rv32e`, `rv64gc`, `rv32gc`, `rv32imc`, `rv32imcb`, `rv32i`, `rv64i`, and `fdqh_rv64gc` with `-Wall`.
- `lint-wally --nightly` also lints generated derivatives other than `syn_sram*`, including cacheless, single-cache, and direct-mapped (`NUMWAYS=1`) configurations. It does not simulate reset timing.
- Must pass with **zero warnings and zero errors**.

### Step 4: Targeted Simulation Verification (Cold Reset, Warm Reset, and Cache Ops)
Run targeted Verilator simulations before launching full regression:
1. **Multi-ELF I$ + D$ run on `rv64gc`** (exercises cold power-on reset from time-zero poison **and** back-to-back warm resets from existing cache contents; `cacheresetcheck` verifies every set, way, and byte lane was written and all contents are `'0` after each `reset` fall):
   ```bash
   wsim rv64gc $WALLY/addins/riscv-arch-test/work/cvw-rv64gc/elfs/rv64i/I --sim verilator
   ```
2. **Cache management / `fence.i` / D$ flush coverage tests on `rv64gc` and `rv32gc`** (verifies sharing `FlushAdr` between `STATE_RESET` and `STATE_FLUSH` / `Zicbom` / `Zicboz` / `Zifencei` did not regress normal cache flushes or invalidations):
   ```bash
   wsim rv64gc $WALLY/tests/coverage64gc --sim verilator
   wsim rv32gc $WALLY/tests/coverage32gc --sim verilator
   ```
3. **Cacheless configuration sanity check (`rv32imc` and `rv64i`)** (verifies `InstrMemResetDone = '1` and `DataMemResetDone = '1` release `resetmanager` cleanly):
   ```bash
   wsim rv32imc $WALLY/tests/coverage32imc --sim verilator
   ```
4. **Directed one-cycle warm reset on `rv64gc`**. In `testbench.sv`, add
   an opt-in top-level parameter `CACHE_RESET_SHORT_PULSE`, default `0`.
   In this mode, after validating the first ELF and before selecting or
   loading the next one, insert `STATE_SHORT_RESET` to assert `reset_ext`
   for exactly one clock. Then
   wait in a separate state for the resulting system reset to assert and
   deassert. Keep the existing held-reset and memory-load
   sequence unchanged. Give the wait a 128-cycle timeout that fails the
   simulation rather than allowing a hung reset to pass unnoticed.

   Monitor `dut.SyncReset` and require exactly one high sample, followed
   by the one-cycle trace in §4. At edge `B`, **require** the sampled
   inputs to be `SyncReset=0`, `MemReset=1`, and both raw cache done
   flags high (`dut.InstrMemResetDone=1`, `dut.DataMemResetDone=1`).
   Fail if any of these conditions is absent: the run did not exercise
   the stale-done race. Require both manager done latches to be low
   before `B` and still low when sampled at `B+1`, after the edge at
   which the old design would have latched the stale highs. Also require
   both raw done flags to be low at `B+1`, showing that both caches
   entered the sweep.

   Require system reset to stay asserted until both sweeps finish and
   require both the SRAM write and contents checks to pass at reset release. Emit a
   distinct success message only after observing the stale-high inputs,
   verifying the manager rejected them, and checking reset release.

   Run this specific configuration and ELF pair with assertions enabled:
   ```bash
   wsim rv64gc \
     "$WALLY/addins/riscv-arch-test/work/cvw-rv64gc/elfs/rv64i/I/I-sub-00.elf" \
     "$WALLY/addins/riscv-arch-test/work/cvw-rv64gc/elfs/rv64i/I/I-xor-00.elf" \
     --sim verilator --params CACHE_RESET_SHORT_PULSE=1
   ```
   Require both the directed success message and the ordinary all-tests
   success summary. If either ELF is missing, build it with `make act`
   after lint passes. This case is separate from the late nightly
   asymmetric run.

Confirm `cacheresetcheck` is elaborated with assertions enabled in the
positive runs. The negative self-check is deferred to §7.

### Step 5: Full Regression (`cache-rest-plan.org` Requirement 5)
```bash
regression-wally
```
- Runs incremental test builds, `lint-wally`, and all architectural (`act`) + peripheral (`periph`) suites across `rv32i`, `rv64i`, `rv32imc`, `rv32imcb`, `rv32gc`, and `rv64gc`.
- Every suite must report `SUCCESS! All tests ran without failures.`

### Step 6: Compare Post-Edit Code and Functional Coverage (Required)
After lint and full regression pass, repeat all four coverage commands from
Step 2 using the same simulator, configurations, test selection, and baseline
exclusions. Apply the [run-sim comparison rules](../.github/skills/run-sim/SKILL.md#post-edit-comparison):
compare applicable metrics for each modified RTL module and affected ACT
instruction or covergroup against the saved full reports. Rerun the separate
`resetmanager` collection with the baseline simulator, configurations, and
test inputs, and compare it with the saved manager baseline. Record observations
for the deferred §5.7 follow-up without changing exclusions. Investigate
decreases, changed denominators, and missing evidence; if a valid comparison cannot be made,
report the blocker and do not claim validation passed.

### Step 7: Nightly Regression (Only After All Earlier Validation Passes)
Run `regression-wally --nightly` only after the baseline, post-edit lint,
targeted simulations, standard regression, and coverage comparisons pass.
Confirm the nightly ACT runs for `noicache_rv64gc` (D$ only) and
`nodcache_rv64gc` (I$ only) actually run and pass. These exercise the absent
cache's done tie-off and initialization of the remaining cache.

Confirm the `asymcache_rv64gc` ACT suite also runs and passes with the
§5.8 assertions active. The single-cache results do not substitute for
this case.

### Step 8: Final Git Hygiene Check
Run `git status` and `git diff` to verify:
- Only the intended files (`src/generic/resetmanager.sv`, `src/cache/cachefsm.sv`, `src/cache/cache.sv`, `src/cache/cacheway.sv`, `src/generic/mem/ram1p1rwe.sv`, `src/generic/mem/ram1p1rwbe.sv`, `testbench/common/cacheresetcheck.sv`, `testbench/testbench.sv`, `config/derivlist.txt`, and `bin/regression-wally`) were touched. Coverage exclusions remain unchanged.
- Every modified/new module port connection obeys `.github/instructions/module-port-connections.instructions.md`.
- All unrelated pre-existing modified/untracked files remain completely untouched.

## 7. Deferred TODOs for a Future Plan

- [ ] **Prove the reset checker detects a missed write even if the data is already zero.**
  In an isolated held cold-reset run, suppress one D$ byte lane write
  at set `1` only during the sweep, leaving its held-reset writes intact.
  Require the write monitor to fail with the expected cache, way, SRAM
  word, set, and lane mask even though that lane already holds zero.
  Rerun without injection and require success. A normal boot, elaboration
  check, or mental walkthrough is not a substitute.
- [ ] **Review code-coverage exclusions and test selection.** Use actual
  Questa/VCS reports to review the I$ set-mux branches and `resetDelay_1`,
  the D$ `CacheEn.reset_1` row, and any other changed reachability. Verify
  row identities rather than assuming row numbers are stable. Code coverage
  runs per ELF; add a separate warm-reset case if needed for a reachable
  row. Exclude only proven-unreachable items, and report exclusion changes
  separately from measured coverage.
- [ ] **Validate macro-backed cache SRAM reset.** Select a `USE_SRAM=1`
  configuration that instantiates actual tag and data macros, not behavioral
  fallbacks. Verify that every set and way is written to zero before system
  reset releases, including D$ byte enables. Use macro readback or a
  macro-aware checker rather than the behavioral RAM hierarchy.
