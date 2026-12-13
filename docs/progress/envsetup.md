# envsetup: rebuild the workspace after a reclaim (27 Nov)

## Resume after interruption
1. `cd /home/claude/d32next && rm -rf sim/*/build`
2. Check `sim/gates/smoke.txt` (PASS lines are kept) and `git -C /home/claude/envsetup log -3`.
3. Re-run `sh /home/claude/envsetup/tools/setup-env.sh /home/claude/resources`
   (idempotent) if /home/claude/ref is incomplete, then restart smoke (below)
   with a run_in_background waiter.

## Done
- apt: verilator 5.020, yosys 0.33 (Ubuntu 24.04 = the versions of the gate logs).
- Mac Resources staged (tarball, Mac copy removed) to /home/claude/resources.

- tools/setup-env.sh written and run (idempotent re-run OK); ref + roms laid out.

- smoke run 1: all PASS up to board synth, which FAILed: yosys -m ghdl needs yosys-plugin-ghdl (now installed, in setup-env.sh).
- restore mode tested in scratch: XRoar bus = golden M1 window, debs install (simulated).

- smoke on master f36e4cf: 17/17 PASS, 0 cached (after adding yosys-plugin-ghdl,
  ghdl-gcc, mtools, dosfstools; synth + board fmt-short re-run).
- fw/ builds byte-identical helper_fw.hex with the apt RISC-V gcc 13.2 + picolibc.
- Snapshot (ref/ incl. debs, gatecache.txt, d32next/roms): 24 x 20 MiB ws.tgz.NN +
  SHA256SUMS in /mnt/user-data/outputs/workspace and on the Mac
  D32Next/workspace (checksums verified there); restore tested in scratch
  (XRoar = golden M1 bus, lwasm, asm6809, verilator/yosys from the debs).

## Not restored
- ZEsarUX + emu harness (/home/claude/chernandezba): installer emulator test only.
- Old private XRoar variants (xroar-build-os9, -dbg, -m9b, -dos-only): no
  Makefile uses them; xroar-build has 0001-0009.

## Installer toolchain (inst branch, 8 Dec): z88dk + ZEsarUX, in the snapshot area
- z88dk v2.5, built from source in /home/claude/ref/z88dk (apt has no z88dk;
  the GitHub release assets were not reachable by name). Steps:
  `apt-get install -y bison flex re2c dos2unix m4 libxml2-dev libgmp-dev texinfo ragel`;
  `git clone --depth 1 --branch v2.5 --recurse-submodules --shallow-submodules https://github.com/z88dk/z88dk /home/claude/ref/z88dk`;
  `cd /home/claude/ref/z88dk && sh build.sh -k -p zxn` (~15 min, 2 cores; building
  all targets, the default, is far longer and died part-way). No zsdcc (SDCC) is
  built: use sccz80. Env needed:
  `export ZCCCFG=/home/claude/ref/z88dk/lib/config PATH=/home/claude/ref/z88dk/bin:$PATH`
  Check: `zcc +zxn -compiler=sccz80 -clib=new -startup=1 x.c -o x -subtype=nex -create-app` writes x.nex.
- ZEsarUX 13.1-B1 (git 4e2d0b1) in /home/claude/ref/zesarux (src/zesarux; its
  bundled tbblue.mmc = NextZXOS 2.06H): `apt-get install -y libsdl2-dev libssl-dev libpulse-dev`;
  `cd /home/claude/ref/zesarux/src && ./configure --disable-xwindows --disable-sdl --disable-curses --disable-cursesw --disable-pulse --disable-alsa && make` (~1 min).
  Run headless with `--vo null --ao null` (tools/installer/emu/emu.sh sets it). Env: ZESARUX=/home/claude/ref/zesarux/src/zesarux.
- Not restored: the 2.10a card images (old chernandezba/bc); the emulator tests use the bundled 2.06H card.
- Trimmed for the workspace snapshot (Architect, 8 Dec): z88dk keeps bin, lib,
  include, libsrc (without .o/.lis/.sym/.map), src/m4 (z88dk.m4 for the
  crt) and the build scripts; src (except m4), examples, test, testsuite,
  doc and win32 removed. ZEsarUX keeps src/ without *.o *.c *.h *.cpp *.m
  (the binary and its data). Checked: make nex gives the same 33280-byte
  INSTALL.NEX, make test passes, zesarux --help runs. A rebuild from source
  is only needed if a newer z88dk is wanted (steps above).

## JNext (Spectrum Next emulator for the installer's tests; replaces ZEsarUX, 8 Dec)
- Package: ref/debs/jnext_1.5.0_ubuntu24.04_amd64.deb (from
  github.com/jorgegv/jnext/releases/download/v1.5.0/; the release pages and
  the API are blocked, the direct asset URL is not). Install:
  `apt-get install -y ./ref/debs/jnext_1.5.0_ubuntu24.04_amd64.deb`.
- The NextZXOS card (sn-emulator-26.11a, 1 GB) is NOT in the workspace
  snapshot: it is on the Mac in D32Next/Resources/jnext/
  (cspect-next-1gb.img.gz, 76 MB, + .sha256; www.specnext.com is blocked
  here). Restore: stage it, gunzip to /home/claude/jnext-card/, then
  `mkdir -p ~/.jnext/sdcard; ln -s /home/claude/jnext-card/cspect-next-1gb.img
  ~/.jnext/sdcard/; cp ...sha256 ~/.jnext/sdcard/; echo sn-emulator-26.11a.zip
  > ~/.jnext/sdcard/cspect-next-1gb.img.distro`. The first `jnext` run
  verifies it and builds ~/.jnext/sdcard/jnext-sdcard.img (the "fixed"
  card; the raw image alone stops at "Error opening menu.ini").
- Headless boot check: `QT_QPA_PLATFORM=offscreen jnext --headless --rtc
  2026-12-08T12:00:00 --delayed-screenshot out.png
  --delayed-screenshot-frames 800 --delayed-automatic-exit-frames 810`
  shows NextZXOS's welcome screen. Keys: --delayed-keypress-frames N KEY;
  scripts (.jds): --script, with asserts on memory and on C variables via
  a z88dk -debug map (USAGE.md "SCRIPTING").

JNext install note (13 Dec): `apt-get install -y ./jnext_*.deb` needs its Qt6 dependency debs, now all in ref/debs; offline (no network) install with `cd ref/debs && apt-get install -y ./*.deb`
(the whole list). After the card is restored run the headless boot check once: it builds ~/.jnext/sdcard/jnext-sdcard.img (run.sh needs it).
