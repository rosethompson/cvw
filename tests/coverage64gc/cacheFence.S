// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
#include "WALLY-init-lib.h"
#include "WALLY-selfcheck.h"

main:
    SC_STRICT_TRAPS
    la a0, fence_data
    lw a1, 0(a0)
    j fence_line
    .balign 64
    .option push
    .option norvc
fence_line:
    .rept 14
    nop
    .endr
fence_measured:
    fence.i
fence_redirect:
    addi a2, a1, 9
    li a3, 26
    SC_CHECK_EQ a2, a3, 1
    SC_PASS
    j done
    .option pop

.data
.balign 64
fence_data:
    .word 17
