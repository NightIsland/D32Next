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
- Memory: release stack 5140, TEST 3254 (was 4604 / 3076). Work page free 2909 B (was 3390).

## In progress / next
- host tests for each 3a-3f table row + Settled rules + choice struct (test_flow.c)
- build both .NEX, report size/BSS end/stack
- JNext walks shots 19-3a-*, 20-3b-*, 21-3c-*, 22-3d..3f-*; README

## Tests passed
- (13 Dec) make test: flow 276 checks + 30000 walks, journal 1078, crc ok (after the refactor, before new tests)

## Pitfalls
- sccz80: `sizeof in.rom` with `#define in (W->in)` does not parse; a macro name (path, line, in, f, ch, v) clashes with a struct member of the same name (romsrc.path became file[] arrays).
