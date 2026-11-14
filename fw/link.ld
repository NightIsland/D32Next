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
    /* 3 KiB (romsel, 14 Nov; was 4 KiB): crt0 paints the stack and sim/board
       prints its high-water mark: 448-936 bytes over every logged board run
       (docs/investigations/patched-rom.md section 5), 832 (rom12a: menu, DOS
       chooser, reloads, settings write) and 768 (fmt-short: write-back) on
       master de113d8; 3072 keeps > 3x the worst measured. */
    ASSERT(__stack_size >= 3072, "helper firmware: less than 3 KiB left for the stack")
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) }
}
