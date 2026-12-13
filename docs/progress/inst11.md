# inst11: the file chooser (branch inst11, from main 7580550)

## Resume after interruption
1. cd /home/claude/wt-inst11; `roms` is an untracked symlink: never git add it. git log -3; read this note.
2. Tools: z88dk /home/claude/ref/z88dk (Makefile sets ZCCCFG/PATH). Host test: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. JNext walks: tools/installer/emu/README.md, emu/run.sh. Fixtures `sh emu/fixtures.sh /tmp/fx` (now also /tmp/fx/ch-tree for the chooser). Zips in /home/claude/inst-pkg/.
4. Memory check: /tmp/measure.sh is not in the repo (see inst10.md): BSS end = __BSS_END_tail in the zcc -m map, stack = 0xFF58 - BSS end.

## Done (WIP)
- rom.c/rom.h: the ROM table + content tests + zip directory moved out of main.c's C7 (C7 and the chooser share them).
- chooser.c/chooser.h: the chooser (state in work page, ch_open / ch_view / ch_answer); jf_size, jf_dopen/dnext/dclose in the file layer.
- flow.c: absolute work-page addresses on the Next (F, IN, CH, V macros), static locals; flow_rom ends the chooser only for the slot asked for; 3e/3f test ch->use; Disk BASIC fix (a) in step().
- Memory: the code was ~3.6 KB too big for the main area, so rom.c and the first half of chooser.c are linked into the work page's free end (win.asm pads 0x1600, `#pragma codeseg PAGE_80`).

## In progress / next
- host test test_chooser.c (fake layer); spec text; walks 23-chooser-*; README; sizes.

## Tests passed
- (13 Dec) make test: flow 492 + 30000 walks, journal 1078, crc ok (before the chooser tests).

## Pitfalls
- sccz80: W->member is not folded into a constant (8 bytes of code per access): use WIN_AT(member) (winmap.h); a macro named like the member breaks offsetof (WO_ enumerators); pointer-to-array casts crash the compiler.
- `sizeof` of a macro-named array no longer works: use IOBUF.
- rom_file (flow.h) is the standard-file-name array: the ROM scanner is rom_scan.
