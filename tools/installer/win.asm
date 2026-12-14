; win.asm - makes the .NEX carry 16 KiB bank 40 (8 KiB pages 80, 81: the work page and the unpack page) and banks 41, 42
; (pages 82-85: the 32 KiB window ring), so the loader writes them (docs/investigations/installer-c.md, "Memory map" and
; "Memory plan for stage 4").  Page 80 is mapped at 6000 (slot 3): struct win (winmap.h) from 6000, zeroed at start; the code
; that the C files put in section PAGE_80 (#pragma codeseg PAGE_80: rom.c, chooser.c) after it, from 6000 + WIN_CODE
; (winmap.h: keep both equal).  Page 81 is mapped there for the work stage: struct uwin (work.h) from 6000 and the code of
; work.c (section PAGE_81) from 6000 + UW_CODE (work.h: keep equal).  Pages 82-85 hold only data.
    section PAGE_80
    defs 0x1650
    section PAGE_81
    defs 0x9C0
    section PAGE_82
    defs 0xA00
    section PAGE_84
    defb 0
    section PAGE_86
    defb 0

; struct win, ustate and sstate are at 6000 (slot 3) whichever page is mapped there: C names them as extern objects
    public _win_mem, _umem_u, _umem_s
    defc _win_mem = 0x6000
    defc _umem_u = 0x6000
    defc _umem_s = 0x6000
