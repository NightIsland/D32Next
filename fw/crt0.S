# crt0.S - D32Next helper firmware start-up (RV32IC, no interrupts)
# M5h: the stack area (bss end .. top) is painted with 0x4b435453 ("STCK")
# so its high-water mark can be measured (sim/board tb reads the helper RAM)
    .section .text.start
    .globl _start
_start:
    la    sp, __stack_top
    la    a0, __bss_start
    la    a1, __bss_end
1:  bgeu  a0, a1, 2f
    sw    zero, 0(a0)
    addi  a0, a0, 4
    j     1b
2:  li    a2, 0x4b435453
3:  bgeu  a0, sp, 4f
    sw    a2, 0(a0)
    addi  a0, a0, 4
    j     3b
4:  call  main
5:  j     5b
