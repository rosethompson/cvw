// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
#include "WALLY-init-lib.h"
#include "WALLY-selfcheck.h"

.macro pte_pfn dest, symbol
    la \dest, \symbol
    srli \dest, \dest, 12
    slli \dest, \dest, 10
.endm

main:
    SC_STRICT_TRAPS
    li t0, 1 << 61
    csrs menvcfg, t0
    pte_pfn t0, pte_level1
    ori t0, t0, 1
    la t1, pte_root
    sd t0, 24(t1)
    pte_pfn t0, pte_level0
    ori t0, t0, 1
    la t2, pte_level1
    sd t0, 0(t2)
    pte_pfn s1, page
    ori s1, s1, 0x07
    la s0, pte_level0
    sd s1, 0(s0)
    cbo.clean (s0)

    srli t1, t1, 12
    li t0, 8 << 60
    or t1, t1, t0
    csrw satp, t1
    sfence.vma
    la s2, page
    li a0, 0xc0000040
    li a1, 0x10203040
    li t0, (1 << 17) | (1 << 11)  // MPRV + MPP=S: translate only data
    li t1, 3 << 11
    csrc mstatus, t1
    csrs mstatus, t0
svadu_store:
    sd a1, 0(a0)
    csrc mstatus, t0
svadu_successor:
    ld a2, 64(s2)
    ld a3, 0(s0)
    ori a4, s1, 0xc0
    SC_CHECK_EQ a2, a1, 1
    SC_CHECK_EQ a3, a4, 2
    SC_PASS
    j done

.data
.balign 4096
pte_root:   .zero 4096
pte_level1: .zero 4096
pte_level0: .zero 4096
page:       .zero 4096
