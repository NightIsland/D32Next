; win.asm - makes the .NEX carry 16 KiB bank 40 (8 KiB pages 80, 81: the work page and a spare),
; so the loader writes it (docs/investigations/installer-c.md, "Memory map"). The page is mapped at 6000 (slot 3):
; struct win (winmap.h) from 6000, zeroed at start; the code that the C files put in section PAGE_80
; (#pragma codeseg PAGE_80: rom.c, chooser.c) after it, from 6000 + WIN_CODE (winmap.h: keep both equal).
    section PAGE_80
    defs 0x1600
