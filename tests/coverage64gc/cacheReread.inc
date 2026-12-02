// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
.macro setup index
    li t0, 64*\index
    add a0, s0, t0
    add a1, s1, t0
    add a2, s2, t0
    lw t0, 0(a0)
    lw t0, 0(a1)
    lw t0, 0(a2)
.endm

.macro check ptr, expected, index
    lw t2, 0(\ptr)
    li t3, \expected
    SC_CHECK_EQ_ADR t2, t3, \ptr, \index
.endm

main:
    SC_STRICT_TRAPS
    la s0, line_a
    la s1, line_b
    la s2, line_c
    li s3, 0x0200bff8  // CLINT mtime, uncached
    .option push
    .option norvc

    setup 0
    li a3, 101
    li a4, 102
clean_store:
    sw a3, 0(a0)
clean_store_next:
    sw a4, 0(a1)
    check a0, 101, 1
    check a1, 102, 2

    li a3, 103
    li a4, 104
dirty_store:
    sw a3, 0(a0)
dirty_store_next:
    sw a4, 0(a1)
    check a0, 103, 3
    check a1, 104, 4

    setup 1
    li a3, 205
    li a4, 206
clean_amo:
    amoswap.w a5, a3, (a0)
clean_amo_next:
    sw a4, 0(a1)
    li t3, 19
    SC_CHECK_EQ a5, t3, 5
    check a0, 205, 6
    check a1, 206, 7

    li a3, 207
    li a4, 208
dirty_amo:
    amoswap.w a5, a3, (a0)
dirty_amo_next:
    sw a4, 0(a1)
    li t3, 205
    SC_CHECK_EQ a5, t3, 8
    check a0, 207, 9
    check a1, 208, 10

    setup 2
    li a3, 309
clean_alu:
    sw a3, 0(a0)
clean_alu_next:
    addi a4, a3, 1
    li t3, 310
    SC_CHECK_EQ a4, t3, 11
    check a0, 309, 12

    setup 3
    li a3, 411
clean_uncached:
    sw a3, 0(a0)
clean_uncached_next:
    sw zero, 0(s3)
    check a0, 411, 13

    setup 4
    li a3, 513
clean_interlock:
    amoswap.w a5, a3, (a0)
interlocked_load:
    lw a4, 0(a1)
    li t3, 19
    SC_CHECK_EQ a5, t3, 14
    li t3, 23
    SC_CHECK_EQ a4, t3, 15
    check a0, 513, 16

    setup 5
    sw zero, 0(a1)
    li a3, 615
    li a4, 616
    li a5, 617
chain_clean:
    sw a3, 0(a0)
chain_dirty:
    sw a4, 0(a1)
chain_third:
    sw a5, 0(a2)
    check a0, 615, 17
    check a1, 616, 18
    check a2, 617, 19

    SC_PASS
    j done
    .option pop

.data
.balign 4096
line_a:
    .fill 96, 4, 19
.balign 4096
    .space 64
line_b:
    .fill 96, 4, 23
.balign 4096
    .space 128
line_c:
    .fill 96, 4, 29
