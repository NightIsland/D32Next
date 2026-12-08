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

## In progress / next
- test_flow.c, ui_zxn.c, main.c, Makefile, emu scripts, scenario file INSTALL.TST (-DTEST).

## Pitfalls
- ZEsarUX's bundled tbblue.mmc is NextZXOS 2.06H, not 2.10a (the old bc card images are gone).
