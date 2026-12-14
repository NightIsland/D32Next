# inst12w: screen 4 (Work) and 5 (Summary), real (branch inst12w, from main 119b7b9)

## Resume after interruption
1. cd /home/claude/wt-work; `roms` is an untracked symlink: never git add it. git log -5; read this note.
2. Tools: z88dk /home/claude/ref/z88dk. Host: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. Spec: docs/investigations/installer-c.md, "Memory plan for stage 4" (committed first), then Screen 4/5.
4. Walks: tools/installer/emu/README.md (WRITABLE=1), zips /home/claude/inst-pkg, JNext card folder copies.

## Done
- Chooser footer "ENTER pick DELETE up BREAK quit" + spec 3c BREAK line (Architect's extra item). make test passes.
- Memory plan written into the spec.

## In progress / next
- DONE: winmap.h reorder (journal block after crctab), work.h/work.c (inflate+unzip+steps), journal.c undo of an added folder, test_work.c (host: 23186 checks, 0 failed, full fault+BREAK sweeps, real zips), mktestzips.py, ui_status(row, s).
- NEXT: win.asm PAGE_81..85, main.c glue (win_move, work_ask, order copy, undo, summary, TEST hooks failat), build nex (sizes!), test_flow/test_journal case for add-folder undo, spec Screen 4/5 notes, JNext walks.

## Decisions (flag in the report)
- No install.log (Architect, 14 Dec: not in the spec steps, outside the journal).
- A package subfolder (carts, disks, tapes) missing in the core folder is moved whole with one `add` record; undo removes the tree. An existing one is left alone.
- d32next.cfg: installed from the package only if missing; rewritten (mv aside + cfg record) only when ROM keys are set.

## State (14 Dec, after e916fb1)
- Host: make test all green (work 33408 checks). Two-page design is in (page 81 unzip, 82 steps, ring 83-86), asm win_move, nibble CRC.
- JNext walk 1 (Dragon only, scen/nomenu.tst, rom-all fixtures, WRITABLE=1, LAST=30000) ran the unpack for the first time. Found: sccz80 miscompiles
  reads of arrays through a constant pointer ((T*)0x6300)[k], *(p+k), "0x6000+enum": no load (journal.c rec[0], main.c iobuf[k], INB[k] were all wrong).
  Fix: struct win/ustate/sstate are absolute asm symbols (win.asm: _win_mem/_umem_u/_umem_s = 0x6000), WIN_AT/UA_AT = (&sym.member); plus local
  pointers ib in zopen/rdent/extract (a constant offset into an array of the page was still wrong). Uncommitted until the walk passes.
- U_CODE now 0x9C0 (page 81 code was 45 B over). TEST stack: BSS end 0xF3C6 = 2962 B < 3072: needs about -110 B in main.
- Inflate speed: about 6-8 min per core at 28 MHz (C decode/getbit/bits dominate): asm decode may be needed.
- Debug tooling: /tmp/zrt.py etc. (ZRCP via jnext --zrcp-port 11111; breakpoints PC=XXXXh; "enter-cpu-step" then "exit-cpu-step" to resume).

## JNext unpack status (14 Dec, ~03:30)
- Works: whole Dragon package unpacks on JNext (core3.bit 2192103 B, carts, all 18 members; DONE==TOTAL, CRCs ok) after two fixes:
  (1) flush() called old crc32_update, which builds its 1 KiB table over BUF/INB of page 81: now nibble crcu; (2) unpack used jf_exists to test
  the carts folder: false for a folder on the stub, so mkdir failed on the 2nd member: now jf_first (as journal.c does). Both in unzip.c (decode unsigned too).
- Fails: after the unpack, j_recover is reached with a file "could not be written" screen (steps stage: install()/roms(), pages 82). Backtrace at j_recover: 9FF3, 6A51, 6AA6, 6D7E (work page code, around _install 6C3A..). Not yet found which call fails.
- Hypothesis: jf_exists on a folder is false on the stub (steps.c:95 mkdir of core folder / dirs), or sccz80 constant-pointer miscompile in steps.c page 82 accessors.
- Next: map the return addresses to install()/work_run lines (build/*.map, z88dk-dis), break on _jf_mkdir/_jf_rename/_jf_open to see the failing call; then rerun walk (~7 min).

## Update (14 Dec, 04:30)
- FIXED: the install stage failed on a fresh card only because the walk's card had no C:/machines (a walk fixture matter, `machines` now in the EXTRA list). Full Dragon install on JNext PASSES (all 18 files CRC = manifest, d32next.cfg keys set, tmp/d32next gone, screen "Dragon 32/64 1.2 installed."): /tmp/wk/w6.
- emu/walks-work.sh (all the work walks, checkc.py inspects C:), run with `sh emu/walks-work.sh [PATTERN]` (~45 min in all: inflate 7 min/core). Log /tmp/wk/ww.log, results /tmp/wk/24-work-*.
- OPEN (for the Architect): flow.c makes a ROMs-only job only when a machine has no ROM in IN.rom; but C7 sets in.rom for ROM files FOUND beside INSTALL.NEX too, so a core that is installed and complete, with ROM files found but not set in d32next.cfg, gets "Nothing to do" (the old miscompiled build showed "repair" there). Spec C5 line 180 says "ROMs only, if a machine has none": no decision, nothing changed. Walk: inst-same-same + rom-all gives screen 2n (the 2n view is blank grey?? on JNext: check it; text is built in flow_view S_NOTHING).

## Walk results (14 Dec, build after 1d2401a; emu/walks-work.sh, out/walks-work.log, shots emu/shots)
- PASS: new Dragon (18 files = manifest, cfg keys), both cores, update 1.1->1.2 with user carts/disks/cfg (user folders untouched, package carts not merged: by design), ROMs only, nothing-to-do (2n renders fine), BREAK-Yes (old core back, tmp gone), BREAK-No (continues, completes), failat=60 (undone, tmp gone), failall (undo fails: tmp left, journal kept; summary shows undo-failed text).
- Bugs found by the walks: jf_exists false for folders on the stub (fixed: opendir fallback in jfile_zxn.c); flow ROMs job decided on found ROMs (Architect: now on kept); card fixture needs C:/machines.
- All walks run on the final flow (repair, both, break-no pass too). failall walk (failat=60 during unpack): no journaled change to undo, so "old core back", tmp/d32next left (rmtree fails silently, inert). Undo-fails text is host-tested only.
- Timing: one Dragon core (2.19 MB out, 546 KB in) = about 25000 frames at 50 fps = 8.3 min, ~14e9 T at 28 MHz = ~6500 T per output byte. PC sampling (400 samples): ~40% inflate code in page 81 (decode/getbit/bits), ~30% sccz80 helpers (l_gint*, l_pint), ~15% nibble CRC; win_move and esxDOS ~0.
- Sizes: .NEX 98816 B both. Release BSS end 0xEFD3 (stack 3973). TEST BSS end 0xF382 (stack 3030: 42 B under the 3072 rule; trimmed scenario keys to m j d c di ci sp, dropped j=2 jver and the CR strip). Open: Architect to relax or trim 42 B more.
- Left: nothing for the report except those.

## Tests passed
- (14 Dec) make test incl. build/test_work (full sweeps ~45 s).

## Pitfalls
- see inst11.md (sccz80 constants, PAGE_80 code vanishes when slot 3 changes).
