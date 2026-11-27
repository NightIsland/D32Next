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
