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
- Architect (14 Dec): F_GETCWD. Done: jf_cwd (jfile_zxn.c), chooser starts at the full cwd, DELETE goes up to the drive root, home[40] = start folder (files in/below it stored relative, else whole), dir[64], path[80], WIN_CODE 0x1650, scan_dir moved to main code (PAGE_80 tail 0x7F85, 123 B free). Spec updated (Top, Paths, work-stage warning about slot 3).
- Left: walks re-run with that build (`sh emu/walks-chooser.sh; sh emu/walks-choices.sh`, logs /tmp/wch2.log /tmp/wc2.log; look at shots 23-chooser-* and 19-22), release+TEST sizes, final commit, report.

## Tests passed
- (14 Dec) make test: flow 522 + 1063044 random checks 0 failed, journal 1078, chooser 341 (incl. jf_cwd cases), crc ok.
- (13 Dec, before jf_cwd) all walks-choices + walks-chooser walks ran, 0 failed to run; zip walks viewed OK after the io fix.
- getcwd probe in JNext (/tmp/probe): stub returns "C:/" and "C:/ROMS/" after chdir, drive-prefixed, trailing slash; real NextZXOS not tried.

## Pitfalls
- sccz80: W->member is not folded into a constant (8 bytes of code per access): use WIN_AT(member) (winmap.h); a macro named like the member breaks offsetof (WO_ enumerators); pointer-to-array casts crash the compiler.
- sccz80 mis-compiles `iobuf[i]` compares through the constant pointer (zip signature always failed): rom.c uses a static `io` pointer set per function.
- `sizeof` of a macro-named array no longer works: use IOBUF.
- rom_file (flow.h) is the standard-file-name array: the ROM scanner is rom_scan.
- Code in PAGE_80 vanishes when slot 3 maps another page (work stage must not call it then).
- jf_dnext names are cut at 13 characters (test names must be <= 12 + dot forms).
