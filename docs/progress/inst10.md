# inst10: screens 3a-3f real (branch inst10, from main 3d83433)

## Resume after interruption
1. cd /home/claude/wt-inst10; `roms` is an untracked symlink: never git add it. git log -3; read this note.
2. Tools: z88dk /home/claude/ref/z88dk (Makefile sets ZCCCFG/PATH). Host test: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. JNext walks: tools/installer/emu/README.md, emu/run.sh (WRITABLE=1 for a writable stub C:). Zips in /home/claude/inst-pkg/.
4. Memory check (size, BSS end, stack): /tmp/measure.sh is not in the repo; BSS end = __BSS_END_tail in the zcc -m map (add `-m`), stack = 0xFF58 - BSS end.

## Done
- struct choice (flow.h): job[2] (JOB_NEWER = replace yes), use/kept/member/file per ROM slot; flow_rom(f, r, ok) = the file chooser's answer; f->want = slot+1 asks for the chooser. flow_init(f, in, ch).
- flow.c: chosen/declined/set replaced by ch->job / ch->use (smaller code); 3e/3f Skip drops what was chosen; 3c rows show the file's name.
- main.c: in, f, ch in the work page; C7 records file/member/kept; placeholder chooser (TEST: browser=ok -> the slot's standard file); Makefile: CLIB_STDIO_HEAP_SIZE=0 (frees the 256-byte stdio heap in BSS).
- Memory (after the C6 fix): release stack 5103, TEST 3217 (was 4604 / 3076); .nex 49664 both. Work page free 2909 B (was 3390).

## In progress / next
- Nothing open in the job. All walks 19-22 done (emu/walks-choices.sh). Final report to the Architect: see the end of this thread.

## Tests passed
- (13 Dec) make test: flow 483 table-row checks + 30000 random walks (992k checks, incl. work-stage struct invariants), journal 1078, crc ok.
- Found while walking: main.c C6 never produced SP_EITHER (both fit alone, not together: it gave SP_DRAGON); fixed (3a then offers 2 items, no Both).
- JNext walks 19, 20, 21, 22 all done (`sh emu/walks-choices.sh [PATTERN]`, fixtures `sh emu/fixtures.sh /tmp/fx`; shots in emu/shots, ignored by git). Found and fixed: C6 SP_EITHER, 2n listing a core that still has a job.
- Final (2n fix): make test 486 + 30000 walks, journal 1078, crc ok; nex release/TEST 49664 bytes, BSS end 0xEBA7 / 0xF305, stack 5041 / 3155.

## Pitfalls
- sccz80: `sizeof in.rom` with `#define in (W->in)` does not parse; a macro name (path, line, in, f, ch, v) clashes with a struct member of the same name (romsrc.path became file[] arrays).
