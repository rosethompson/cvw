// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
// Standalone tohost checks; build with the target ISA and the matching LINE_BYTES.

#ifndef LINE_BYTES
#define LINE_BYTES 64
#endif
#if __riscv_xlen == 32
#define STORE sw
#define LOAD lw
#define AMOADD amoadd.w
#define PATTERN 0x55667700
#else
#define STORE sd
#define LOAD ld
#define AMOADD amoadd.d
#define PATTERN 0x1122334455667700
#endif

.option norelax
.section .text
.global _start
_start:
    li s11, 1
#ifdef TEST_SLOTS
    li a0, 0
    call instr_low_slot
    call instr_low_slot
    call instr_high_slot
    call instr_high_slot
    li t0, 4
    bne a0, t0, fail
#endif
#ifdef TEST_SPILL
    li a0, 0
    call instr_odd_bank
    call instr_odd_bank
    call instr_last_halfword
    call instr_last_halfword
    li t0, 4
    bne a0, t0, fail
#endif

    li s11, 2
    la s0, aliases
    li s1, 4096
    li s2, 4
    mv a0, s0
    li t0, PATTERN
1:  li t1, 0
2:  add t2, a0, t1
    add t3, t0, t1
    STORE t3, 0(t2)
    addi t1, t1, 8
    li t4, LINE_BYTES
    blt t1, t4, 2b
    addi t0, t0, 1
    add a0, a0, s1
    addi s2, s2, -1
    bnez s2, 1b

#ifdef TEST_ZERO
    li s11, 3
#ifdef TEST_INTERRUPT
    mv s6, zero
    la t0, timer_handler
    csrw mtvec, t0
    li t0, 0x80
    csrs mie, t0
    csrsi mstatus, 8
#endif
    add t0, s0, s1
    cbo.zero (t0)
    cbo.zero (a0)
    mv a1, a0
    li t1, LINE_BYTES
3:  LOAD t2, 0(a1)
    bnez t2, fail
    addi a1, a1, 8
    addi t1, t1, -8
    bnez t1, 3b
    add t0, s0, s1
    li t1, LINE_BYTES
4:  LOAD t2, 0(t0)
    bnez t2, fail
    addi t0, t0, 8
    addi t1, t1, -8
    bnez t1, 4b
#ifdef TEST_INTERRUPT
    li t0, 1
    bne s6, t0, fail
#endif
#else
    LOAD t0, 0(a0)
    bnez t0, fail
#endif

    li s11, 4
    li t0, PATTERN
    mv a1, s0
    li t1, LINE_BYTES
5:  LOAD t2, 0(a1)
    bne t2, t0, fail
    addi t0, t0, 8
    addi a1, a1, 8
    addi t1, t1, -8
    bnez t1, 5b

#ifdef TEST_MISALIGN
    li s11, 5
    la s0, misaligned
    li s1, 4
    li s2, 0x6A
    li s3, 0x8070605040302010
    li s4, LINE_BYTES
    li s5, 0
6:  add a0, s0, s1
    bnez s5, 7f
    sd s3, 0(a0)                 # cold first line; offset 0x3c tests the wrap clamp
    j 8f
7:  ld t0, 0(s0)
    add t0, s0, s4
    ld t0, 0(t0)                # both lines resident before this store
    sd s3, 0(a0)
8:  ld t0, 0(a0)
    bne t0, s3, fail
    li t0, 0
    slli t5, s4, 1
9:  add t2, s0, t0
    lbu t2, 0(t2)
    sub t3, t0, s1
    li t4, 8
    bgeu t3, t4, 10f
    slli t3, t3, 3
    srl t4, s3, t3
    andi t4, t4, 255
    j 11f
10: mv t4, s2
    bnez t0, 14f
    li t4, 0xA5                 # first-line sentinel at offset 0
14:
11: bne t2, t4, fail
    addi t0, t0, 1
    blt t0, t5, 9b
    add s0, s0, t5
    xori s5, s5, 1
    bnez s5, 6b
    addi s1, s1, 8
    blt s1, s4, 6b

    la s0, cold_loads
    li s1, 4
    li t1, 0x6A6A6A6A6A6A6A6A
15: add t0, s0, s1
    ld t2, 0(t0)
    bne t2, t1, fail
    ld t2, 0(t0)
    bne t2, t1, fail
    add s0, s0, t5
    addi s1, s1, 8
    blt s1, s4, 15b
#endif

#ifdef TEST_AMO
    li s11, 7
    la t0, atomic_word
    li t1, 7
    AMOADD t2, t1, (t0)
    li t3, 0x31
    bne t2, t3, fail
    LOAD t2, 0(t0)
    li t3, 0x38
    bne t2, t3, fail
#endif

#ifdef TEST_QUAD
    li s11, 6
    li t0, 0x6000
    csrs mstatus, t0
    la s0, quad_values
    flq ft0, 0(s0)
    li s1, 4096
    li s2, 5
    add s3, s0, s1
12: fsq ft0, 0(s3)
    add s3, s3, s1
    addi s2, s2, -1
    bnez s2, 12b
    add s3, s0, s1
    flq ft1, 0(s3)
    fsq ft1, 16(s0)
    ld t0, 0(s0)
    ld t1, 16(s0)
    bne t0, t1, fail
    ld t0, 8(s0)
    ld t1, 24(s0)
    bne t0, t1, fail
#endif

    li t0, 1
    j report
fail:
    slli t0, s11, 1
    ori t0, t0, 1
report:
    la t1, tohost
    STORE t0, 0(t1)
13: j 13b

#ifdef TEST_INTERRUPT
    .balign 4
timer_handler:
    csrr t5, mcause
    li t6, 0x8000000000000007
    bne t5, t6, fail
    csrw mie, zero
    addi s6, s6, 1
    mret
#endif

#ifdef TEST_SLOTS
    .balign 64
instr_low_slot:
    addi a0, a0, 1
    ret
    .balign 64
    nop
instr_high_slot:
    addi a0, a0, 1
    ret
#endif

#ifdef TEST_SPILL
    .balign 64
    .rept 7
    c.nop
    .endr
instr_odd_bank:
    .option push
    .option norvc
    addi a0, a0, 1               # offset 0x0e
    .option pop
    c.jr ra
    .balign 64
    .rept 31
    c.nop
    .endr
instr_last_halfword:
    .option push
    .option norvc
    addi a0, a0, 1               # offset 0x3e, last halfword for all tested lines
    .option pop
    c.jr ra
#endif

.section .data
.balign 4096
aliases:
    .zero 5*4096
#ifdef TEST_MISALIGN
.balign 64
misaligned:
    .rept (LINE_BYTES/8)*2
    .byte 0xA5
    .fill 2*LINE_BYTES-1, 1, 0x6A
    .endr
cold_loads:
    .fill (LINE_BYTES/8)*2*LINE_BYTES, 1, 0x6A
#endif
#ifdef TEST_QUAD
.balign 4096
quad_values:
    .quad 0x0123456789ABCDEF, 0x1032547698BADCFE
    .zero 6*4096-16
#endif
#ifdef TEST_AMO
.balign LINE_BYTES
atomic_word:
    .dword 0x31
#endif

.section .tohost,"aw"
.balign 8
.global tohost
tohost:
    .dword 0
