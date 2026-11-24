# CORE-V-Wally repository instructions

CORE-V-Wally is a configurable, five-stage RV32/RV64 RISC-V processor written in SystemVerilog. See `CLAUDE.md` for the RTL hierarchy and more simulation examples.

## Environment Setup

Use the shell configured for the current environment for all project commands, including commands run by agents. Check the environment's configured shell (for example, `$SHELL`) and site toolchain setup rather than assuming the command runner's default shell is the right one. Start from the repository root.

| Environment shell | Setup command |
| --- | --- |
| Bash, with a Bash-compatible site toolchain | `source ./setup.sh` |
| `csh` or `tcsh`, with a C-shell site toolchain | `source ./setup.csh` (loads `./site-setup.csh` automatically) |

Use the C-shell path on a C-shell-only site even if the command runner starts in Bash. Never source `setup.csh` or `site-setup.csh` in Bash. Run setup and the project command in the same shell invocation; for example, on a `tcsh` site use `tcsh -c 'source ./setup.csh && lint-wally'`. Setup sets `$WALLY` and `$RISCV` and adds `$WALLY/bin` to `PATH`. Python scripts in `bin/` use `uv`.

## Build and validate

- Build test vectors with `make --jobs`, or use targeted goals such as `make act` and `make periph`.
- Run targeted simulations with `wsim <config> <elf_or_directory>... --sim verilator`. Directories select all nested ELFs. Check the final simulation summary: `tohost` value `1` means pass, `(exit_code << 1) | 1` means fail, and halting without writing `tohost` is a failure.
- Run `lint-wally` for standard configurations and `regression-wally` for standard architectural and peripheral tests plus lint. Both accept `--nightly` for broader validation.
- Use Questa for waveform GUI and `testbench_fp`. ImperasDV lockstep requires Questa or VCS and a single ELF. Use `wsim --fcov` for targeted functional coverage, without lockstep.

## RTL and configuration

- Start at `src/wally/wallypipelinedsoc.sv` for SoC integration or `src/wally/wallypipelinedcore.sv` for the core. Preserve the stall/flush behavior controlled by `src/hazard/hazard.sv` when changing the Fetch, Decode, Execute, Memory, or Writeback stages.
- Keep target-specific settings in `config/<cfg>/config.vh` and shared derived settings in `config/shared/config-shared.vh`. Pass configuration through the `cvw_t` parameter `P` rather than adding global defines.
- Regenerate configurations under `config/deriv/` with `derivgen.pl` after editing `config/derivlist.txt`. Follow `.github/instructions/module-port-connections.instructions.md` when changing module instantiations.
- Edit the canonical ACT inputs in `config/<cfg>/act/` and run `bin/actconfig-sync --check` after changing those inputs or `config.vh`. When adding a `*_SUPPORTED` extension parameter, add its UDB mapping to `PARAM_TO_EXTENSION` in that script. Keep the committed ACT submodule pointer on an upstream commit.
