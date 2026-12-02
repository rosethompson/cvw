// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
main:
    SC_STRICT_TRAPS
    la a0, clean_line
    la a1, flush_line
    li a2, 101
    li a3, 202
    .option push
    .option norvc
    .balign 64
    lw t0, 0(a0)
    lw t0, 0(a1)
    sw a2, 0(a0)
    cbo.clean (a0)
    sw a3, 0(a1)
    cbo.flush (a1)

    // Discard the cleaned copy without writing it back again.
    cbo.inval (a0)
    lw t0, 0(a0)
    SC_CHECK_EQ_ADR t0, a2, a0, 1
    lw t0, 0(a1)
    SC_CHECK_EQ_ADR t0, a3, a1, 2
    SC_PASS
    j done
    .option pop

.data
.balign 64
clean_line:
    .word 19
.balign 64
flush_line:
    .word 23
