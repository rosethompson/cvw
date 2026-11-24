---
name: run-sim
description: Baseline and validate CORE-V-Wally RTL changes with lint, regression, code and functional coverage, and targeted simulation debugging. Use before changing RTL and when validating or debugging a feature, bug fix, or simulation.
---

# Run and validate simulations

Use `CLAUDE.md` for current setup, simulation options, and test locations.
Start at the repository root. Check the configured shell and site toolchain;
run setup and each project command in the same shell invocation:

- Bash with a Bash-compatible toolchain: `source ./setup.sh && <command>`
- C-shell site: `tcsh -c 'source ./setup.csh && <command>'`

Never source C-shell setup files in Bash.

## Lint first

When validating a new feature or bug fix, run `lint-wally` as the first project
script, before building test vectors or running simulations. Capture its exit
status and stdout and stderr; Verilator diagnostics can appear on stderr.
Report a pass only when lint exits successfully and prints
`All lints passed with no errors or warnings`. Otherwise report the affected
configuration and relevant syntax errors or other diagnostics; distinguish
warnings, tool/setup failures, and interrupted runs from syntax errors.
Do not treat a failed or incomplete lint as a pass. Fix issues in scope and
rerun lint before simulation; if blocked, report the blocker.

## Regression and debugging

For new development and bug fixes, run `regression-wally` after lint passes.
This is the main test program; it builds the required vectors and runs the
standard configurations and tests. Capture its exit status and stdout/stderr,
and report individual failing tests and configurations using its output and
the referenced logs. A build failure, missing test, timeout, interruption, or
nonzero exit is not a pass. Check logs to identify the actual failing ELF when
a regression run contains a group of tests.

Rerun each identifiable failing ELF on its failing configuration with
`wsim <config> <elf> --sim verilator`, preserving relevant regression options.
Report a failure that cannot be attributed to an ELF separately rather than
guessing one. After a fix, rerun lint and regression to confirm the fix and
check for regressions, then repeat the coverage comparisons below. For a
direct simulation request, select the relevant
configuration and existing ELF files or test directories; directories include
all nested `.elf` files. Build missing vectors with an appropriate target such
as `make act` or `make periph` only after lint passes.

## Coverage before and after RTL changes

### Pre-edit gate

Before any RTL edit, on the unchanged design, run `lint-wally` first and
then `regression-wally`. Only after both pass, run both coverage measurements
for each relevant supported configuration:

```
regression-wally --ccov <config>
regression-wally --fcov <config>
```

Supported coverage configurations are `rv64gc`, `rv32gc`, and `rv32imc`.
Choose configurations that exercise the affected RTL and ACT instructions.
These commands default to Questa; `--coveragesim vcs` selects VCS. Code
coverage uses lockstep and requires its simulator and ImperasDV; functional
coverage does not use lockstep. Keep the simulator, configuration, test
selection, and exclusions consistent between baseline and comparison.

Check that both runs completed successfully and that their full reports
contain the applicable RTL scopes and ACT covergroups. Before editing RTL
or exclusions, save the baseline full reports in the session workspace
along with the baseline revision, commands and exit statuses, configuration,
simulator/version, test selection, and exclusions. Later runs overwrite
reports. Missing baseline evidence is a blocker, not a post-edit task.

For Questa, code coverage is in
`sim/questa/cov/<config>_coverage_hierarchical.rpt` and detailed reports;
functional coverage is in `sim/questa/fcov/<config>_fcov.log`. For VCS,
consult `sim/vcs/cov/<config>_coverage_hierarchical.rpt` and the detailed
reports under `sim/vcs/cov/<config>/report/`, and functional reports under
`sim/vcs/fcov/<config>_fcov/report/`. Use full reports, not just uncovered
reports, so 100% baseline values are retained.

### Post-edit comparison

After the RTL update, run lint and regression successfully, then run both
coverage commands again for the same configurations. Compare code coverage
for every modified module and applicable coverage metric, and ACT functional
coverage for each instruction or covergroup affected by the change. Each
must be equal to or better than its baseline; overall totals alone are not
enough. Investigate decreases, missing scopes or covergroups, changed
denominators, and incomparable results rather than treating them as passes.
Add or adjust relevant tests and repeat validation as needed.
If the change requires updated coverage exclusions, retain a comparison
with the baseline exclusions and report the effect of the revised
exclusions separately. If no comparable result can be produced, report
the blocker rather than treating exclusions as coverage gains.

Report baseline and current values, the configuration and relevant report
locations, and any decreases or missing evidence. If baseline regression,
coverage tools, licenses, reports, or a valid comparison are unavailable,
report the blocker; do not make RTL changes without the required baseline or
claim the coverage requirement is met without evidence.

Prefer Verilator for runs without lockstep: after RTL compilation it is more
than 10 times faster than Questa. If an available lockstep simulator and
ImperasDV support the failing test, use `wsim <config> <elf> --sim questa
--lockstep` (or `--sim vcs`) to help debug it. Lockstep normally runs one ELF
at a time; functional coverage cannot run with lockstep. Check for applicable
lockstep waivers and report unavailable or unsupported lockstep rather than
assuming it is installed.

For waveform debugging use `wsim <config> <elf> --sim verilator --vcd` for a
VCD, or `wsim <config> <elf> -g` for a Questa GUI/WLF run. Questa is required
for GUI and `testbench_fp`. Respect an explicitly requested simulator or mode.

Capture the command's exit status and output, including stderr. For ordinary
non-GUI ELF runs, report a pass only if the command exits successfully and the
final summary says `SUCCESS! All tests ran without failures.` Check reported
per-test errors: `tohost` of 1 passes, `(exit_code << 1) | 1` fails, and
halting without a `tohost` result fails. A `FAIL` summary, nonzero exit,
missing success summary, timeout, or interrupted run is not a pass. Report
the failing tests and relevant output, or explain why the result is incomplete.

Special modes such as buildroot, fpga, coremark, and embench, GUI runs, and
`testbench_fp` have different completion criteria. Do not infer success from
an exit code or the ordinary ELF summary alone; check the applicable output
and artifacts. For non-GUI `testbench_fp`, require
`All Tests completed with 0 errors` and a successful exit.

Report results as stdout text: identify the commands/configurations, lint
pass or relevant syntax errors and other failures, and simulation pass, fail,
or incomplete with concise evidence. Do not claim a simulation passed if it
was not run or its validity could not be established.
