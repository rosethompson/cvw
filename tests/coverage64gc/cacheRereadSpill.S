// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
#include "WALLY-init-lib.h"
#include "WALLY-selfcheck.h"

main:
    SC_STRICT_TRAPS
    la a0, lines
    ld t0, 56(a0)
    ld t0, 64(a0)
    li a1, 0x1122334455667788
spill_store:
    sd a1, 60(a0)
    ld a2, 56(a0)
    ld a3, 64(a0)
    li a4, 0x55667788a5a5a5a5
    li a5, 0xa5a5a5a511223344
    SC_CHECK_EQ a2, a4, 1
    SC_CHECK_EQ a3, a5, 2
    SC_PASS
    j done

.data
.balign 4096
lines:
    .fill 128, 1, 0xa5
