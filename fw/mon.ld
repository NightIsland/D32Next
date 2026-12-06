/* mon.ld - the CPU debug monitor overlay (M11, mon.h): runs in place from
   SRAM at MON_BASE through the helper's SRAM window (0x4000_0000 + byte
   address); the header first, .bss after the image (cleared by the entry),
   then .noinit (kept). */
MEMORY { ovl (rwx) : ORIGIN = 0x40112000, LENGTH = 0xE000 }
ENTRY(mon_hdr)
SECTIONS {
    .header : { KEEP(*(.header)) } > ovl
    .text : { *(.text .text.*) } > ovl
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ovl
    .data : { *(.data .data.* .sdata .sdata.*) } > ovl
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > ovl
    /* kept from one monitor entry to the next (symbols): not cleared; valid
       while their magic is right */
    .noinit (NOLOAD) : ALIGN(4) { *(.noinit) . = ALIGN(4); __ovl_end = .; } > ovl
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) }
}
