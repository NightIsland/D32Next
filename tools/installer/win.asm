; win.asm - makes the .NEX carry 16 KiB bank 40 (8 KiB pages 80, 81: the work page and a spare),
; so the loader writes it (docs/investigations/installer-c.md, "Memory map"). The content is zeroed at start.
    section PAGE_80
    defb 0
