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
- host tests for each 3a-3f table row + Settled rules + choice struct (test_flow.c)
- build both .NEX, report size/BSS end/stack
- JNext walks shots 19-3a-*, 20-3b-*, 21-3c-*, 22-3d..3f-*; README

## Tests passed
- (13 Dec) make test: flow 483 table-row checks + 30000 random walks (992k checks, incl. work-stage struct invariants), journal 1078, crc ok.
- Found while walking: main.c C6 never produced SP_EITHER (both fit alone, not together: it gave SP_DRAGON); fixed (3a then offers 2 items, no Both).
- JNext walks 19-3a-* done (emu/walks-choices.sh 19-; shots in emu/shots, ignored by git). Next: 20-, 21-, 22- (`sh emu/walks-choices.sh 20-` etc, ~25 s each, run with setsid nohup, log /tmp/walksNN.log; fixtures: `sh emu/fixtures.sh /tmp/fx`).

## Pitfalls
- sccz80: `sizeof in.rom` with `#define in (W->in)` does not parse; a macro name (path, line, in, f, ch, v) clashes with a struct member of the same name (romsrc.path became file[] arrays).
