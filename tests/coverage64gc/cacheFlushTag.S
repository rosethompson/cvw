// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
#include "WALLY-init-lib.h"
#include "WALLY-selfcheck.h"

main:
    SC_STRICT_TRAPS
    la s0, flush_lines
    li s1, 4096
    li a1, 41
    li a2, 73
    mv a0, s0
    li a3, 4
1:
    sw a1, 0(a0)
    sw a2, 64(a0)
    add a0, a0, s1
    addi a1, a1, 1
    addi a2, a2, 1
    addi a3, a3, -1
    bnez a3, 1b
flush_measured:
    fence.i
    li a1, 41
    li a2, 73
    mv a0, s0
    li a3, 4
2:
    addi a4, a0, 64
    cbo.inval (a0)
    cbo.inval (a4)
    lw a5, 0(a0)
    lw a6, 0(a4)
    SC_CHECK_EQ_ADR a5, a1, a0, 1
    SC_CHECK_EQ_ADR a6, a2, a4, 2
    add a0, a0, s1
    addi a1, a1, 1
    addi a2, a2, 1
    addi a3, a3, -1
    bnez a3, 2b
    SC_PASS
    j done

.data
.balign 4096
    .zero 3968
flush_lines:
    .zero 4*4096
