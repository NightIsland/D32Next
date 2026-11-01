/* link.ld - helper BRAM: code, data and stack in one region (MEM_KB in the
   Makefile = helper MEM_KB / ks3_board HELPER_KB).  .data is loaded in place
   (the BRAM image is the whole memory), so no copy is needed. */
MEMORY { ram (rwx) : ORIGIN = 0, LENGTH = MEM_SIZE }
ENTRY(_start)
SECTIONS {
    .text : { *(.text.start) *(.text .text.*) } > ram
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ram
    .data : { *(.data .data.* .sdata .sdata.*) } > ram
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > ram
    __stack_top = ORIGIN(ram) + LENGTH(ram);
    __stack_size = __stack_top - __bss_end;
    ASSERT(__stack_size >= 4096, "helper firmware: less than 4 KiB left for the stack")
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) }
}
