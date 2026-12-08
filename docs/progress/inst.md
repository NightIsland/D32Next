## inst4 Resume (8 Dec, C4 real)
- [x] step 1: spec fix (INSTALL.NEX beside zips only)
- [x] step 2: mkpkgsums.sh, pkgsums.h (from /home/claude/inst-pkg/D32Next-1.2-test-*.zip), release.sh step (the nex build needs pkgsums.h in main.c: step 3)
- [x] step 3a: crc.c/crc.h + test_crc.c (make test: crc ok)
- [x] step 3b: main.c C4 real (compiles; -1 = not set by scenario => real check; ui_status progress line). Untested in emulator.
- step 4 partial: real C4 runs in JNext (progress line OK); CRC is slow: Dragon 6% at frame 590, 19% at ~750 => ~1200 frames/zip. run.sh got EXTRA="files" (copied beside INSTALL.NEX); scenario /home/claude/inst-pkg/c4.tst
- [x] step 4 done: shots/12-real-c4.png, README note, timing ~1250 frames/zip (~2640 both). ALL STEPS DONE. Untested: P_DAMAGED, P_OTHER (opendir ".") in the emulator.
Next: nothing (inst4 done). Old next was: JNext walk, see emu/README.md and emu/run.sh (zips from /home/claude/inst-pkg/ beside INSTALL.NEX, scenario without dragon=/coco=)

## inst3 Resume (8 Dec)
- [x] step 1: C1/C2 code in main.c/flow.c/flow.h (osver field), host tests pass
- [x] step 2: JNext walks done (shots 10, 11, README). Stub reports 1.94 and has no C:/machines, so both real checks stop; happy path only with overrides. Fixed errno reset before INSTALL.TST open.
Next: nothing (inst3 done); verify the version text on real hardware.

## inst2 Resume (JNext, 8 Dec)
- [x] step 1: JNext run works, see tools/installer/emu/README.md (screen 1 OK)
- [x] step 2: tools/installer/emu/run.sh SCENARIO KEY... (one jnext run per shot)
- [x] step 3: happy path shots in emu/shots, all OK
- [x] step 4: BREAK/Quit?/No and DELETE walks done, OK. ALL STEPS DONE, no bug found.
Next: nothing (done).

# inst: INSTALL.NEX skeleton (branch inst, from main fbbd773)

## Resume after interruption
1. cd /home/claude/inst; `roms` is an untracked symlink: never git add it. git log -3.
2. Tools (outside the repo, in the workspace snapshot area):
   - z88dk: /home/claude/ref/z88dk (v2.5 built from source). Env: `export ZCCCFG=/home/claude/ref/z88dk/lib/config PATH=/home/claude/ref/z88dk/bin:$PATH`
   - ZEsarUX 13.1-B1: /home/claude/ref/zesarux/src/zesarux (built headless: `./configure --disable-xwindows --disable-sdl --disable-curses --disable-cursesw --disable-pulse --disable-alsa && make`)
3. Host test: `make -C tools/installer test`. Next build: `make -C tools/installer nex`.
4. Emulator run: see "Emulator" below (not done yet if not listed under done).

## Done
- Toolchain: apt has no z88dk; GitHub release asset names unknown (no API access); built v2.5 from source (git clone --depth 1 --branch v2.5 --recurse-submodules; apt: bison flex re2c dos2unix m4 libxml2-dev libgmp-dev texinfo ragel; `sh build.sh -k -p zxn`). First all-targets build died part-way (libs for every target); zxn only is quick.
- ZEsarUX cloned (depth 1, 4e2d0b1) to ref/zesarux, built in ~1 min (apt libsdl2-dev libssl-dev libpulse-dev).
- tools/installer/flow.h, flow.c written (host-compiles clean).

- BOTH TOOLS INSTALLED (z88dk + ZEsarUX under /home/claude/ref, 8 Dec ~16:40): ready for the snapshot; see envsetup.md.
- test_flow.c: 246 table-row/screen checks + 30000 random walks (reachability, no dead ends, menus numbered, <= 32 cols): 0 failed.
- ui.h, ui_zxn.c, main.c; `make nex` (add TEST=1 for INSTALL.TST support) -> build/INSTALL.NEX 33280 bytes (sccz80, no zsdcc).

## In progress / next
- Emulator: harness tools/installer/emu/emu.py (copy of tools/next/emu.py, C: = bundled tbblue.mmc, files into C:/inst) boots
  ZEsarUX but NextZXOS does not reach its menu: first boot shows the Next video-mode test card (ENTER, then y, answers it), then
  "Welcome to NextZXOS" and a grey dialog box ("...ase re...") with the CPU in IM1 at 0038 forever. Needs the old working card
  images (bc/card0.orig, NextZXOS 2.10a) or a fix; scripted walks (emu/walk.sh) not written.
- INSTALL.NEX has never run anywhere yet (only compiled).

## Pitfalls
- Env is not kept between shell calls: Makefile sets ZCCCFG/PATH itself.
- ZEsarUX's bundled tbblue.mmc is dated Nov 2026 but does not boot to the menu headless; the old bc card images are gone.

## inst5: asm CRC (8 Dec)
- tools/installer/crc_zxn.asm: crc32_update in Z80 for the Next build (host keeps crc.c); `make nex` links it instead of crc.c.
  4 page-aligned 256-byte tables (bss, built on first call), crc in BC/DE', 113 T-states/byte.
- Self-check: TEST build, scenario line `crctest=1` -> screen "CRC asm PASS" (pattern lengths 1/255/256/257/4096, a chained 1000+3096 feed, "123456789"; values from python zlib): shots/13-crc-selftest.png PASS.
- Next: re-run C4 walk, note frame counts.
- C4 walk re-run with the asm CRC: shots/12-real-c4.png still "Packages: Dragon, CoCo  ok". JNext: ~230 frames per zip, ~460 for both (was ~1250 / ~2640), 5.7x faster; checks done by frame ~960. inst5 finished.

## inst6: C5
Resume after interruption: check `git log -3` and this section; re-run the walks not yet listed under Done.
- Done: C5 real in tools/installer/main.c (version from VERSION.TXT vs the version in pkg_name; file CRC/size vs the zip central directory, members directly under machines/<core>/ except d32next.cfg; media subfolders skipped). flow.h inputs.instver[2][12]; flow.c prints it in the older/newer lines only (screens 3b/nothing/summary still say 1.1/1.3: follow-up). iobuf cut 4096 -> 2048 (BSS_END was over 64K; now 0xFD08, stack 0xFF58 down: ~590 bytes); crctest uses 2048.
- Walk fixtures: /home/claude/inst-pkg/fx/{none,same,differs,missing,v11,v99,cfgonly}/machines (made from the zip contents), scenario c5.tst. Folders reach the stub root by EXTRA (run.sh now cp -r).
- Re-run: `P=/home/claude/inst-pkg; EXTRA="$P/D32Next-1.2-test-Dragon.zip $P/D32Next-1.2-test-CoCo.zip $P/fx/same/machines" F0=5000 OUT=$PWD/tools/installer/build/w-same sh tools/installer/emu/run.sh $P/c5.tst enter` (~35 s). same: "v1.2 is already installed" OK.
- Next: walks none/differs/missing/v11/v99/cfgonly, shots 14-c5-*.png, README.
- Done (all walks): none / same / differs / missing / v11 / v99 / cfgonly -> shots/14-c5-*.png all as specified; README updated. Remaining: rebase check, final tests, report.

## inst7: version texts + C6
Resume after interruption: check `git log -3` and this section; remaining: final report only.
- Done: flow.c uses in->ver (this installer's version, from pkg_name in main) and in->instver[c]; stop text prints real MB (inputs.space_core/space_need/space_free in KiB). main.c: C6 real; the zip central directory is read once for sizes (all members) and a second time only for the same-version file compare; free space via z88dk esx_f_getfree() (rst 8 F_GETFREE, 512-byte blocks; error = plenty). Scenario free=<KiB> overrides (TEST). test_flow updated (264 checks, 0 failed).
- Pitfalls: sccz80 returns non-0/1 from a comparison used in arithmetic (`1 + (a == b)` broke the loop): use ?: . Memory is tight: TEST iobuf 1024, flow.c text via few strcat (each strcat ~12 B).
- Walks: shots/15-c6-*.png (README).

## inst8: SP_EITHER + C7
Resume after interruption: check `git log -3` and this section; re-run the walks not yet listed under Done.
- Done: Task A (flow.h SP_EITHER, flow.c: 3a without Both, "Free space: one core only"; test_flow 273 checks). Task B code in main.c (C7: cfg-named ROMs, cwd files, non-package zip members by directory CRC, core folders; table rt[] in code; rk/re/rm remember source). Build: -startup=31 (no console driver, saves ~2.3 KB code; INSTALL.NEX ui unchanged). Walk "none yet" OK.
- BSS helper: sh /home/claude/inst-pkg/bss.sh [T] (run in tools/installer) -> map in build/bss/I.map (__BSS_END_tail). main's locals are now static (smaller sccz80 code).
- ROM fixtures (outside repo): /home/claude/inst/roms (untracked symlink, read only); copy into /home/claude/inst-pkg/fx/.
- Next: walks (files beside NEX, non-package zip, unknown-version file, core folder cfg), shots 16-c7-*, README, final report.
- Pitfalls: crc tables page aligned: BSS end jumps with code size.
