# DragonDOS feature: progress note (DOS agent)

## Done
- e791f84: rtl/wd2797.v (WD2797 + vdrive + vdisk track layout + $FF48 latch, port
  of XRoar wd279x.c/vdrive.c/vdisk.c/dragondos.c), dragon_core ports `cart_dos`,
  `dsk_*`; sim/system tb `--dos/--disk/--disk-out/--dsk-seed` (random-latency
  disk model); tools/xroar-ref run.sh `--dos/--disk`, patch 0005 (FDC event
  trace only); tools/dos/mkdisk.py (DragonDOS FS, `--selftest` = byte-identical
  to an XRoar DSKINIT+SAVE image).
- 538bf01, 5ad59d6: depth restructure (one chain state per clk, registered
  due flags, 3-stage event-time pipeline, offsets one clk later).
- `make dos` on 5ad59d6: all 4 runs PASS (ddos10/ddos12a x {a: no disk, 200
  frames; d: DIR, LOAD"HELLO", RUN, SAVE"NEW", DIR, 900 frames}): bus trace,
  frames and final disk image identical to XRoar.
- 01706bc: no DSP inference (x458, x18 as adds), soft reset and latch
  update_signals one clk late; `make dos` all 4 PASS again on it. Depth (own
  script, below): fdc max 23.25 (was 96). yosys est. wd2797 ~2.0k LUT, 860 FF.
- e0f757f: VDK scenario v<rom> added to make dos (not yet run in RTL).

## In progress / next
1. Run the VDK scenario (make dos DOS_ROMS= ; or the v run alone).
2. Regression gates (running: out_dos/gates.log): sim/system make cmp m2 cputest cart warm ghost; sim/vdg
   make test; sim/board make synth (board Makefile is the board agent's, in
   flux; `make depth` there failed on a mangled read line, so use
   scratchpad-style script: yosys `synth_xilinx -family xc7 -top dragon_core
   -abc9 -flatten` on rtl/*.v incl. wd2797.v, then tools/board/logic_depth.py).
3. ce_excl: wd2797 disk-port flops (q_st, h_*, h_i, g_*, f_done, f_q, dsk_*)
   change on any clk -> must be in ce_excl of rtl/board/ks3_timing.xdc.
4. docs/ISSUES.md entry + final report.

## How to test
- `cd sim/system && make build && make dos` (~45 min on 2 cores; ROMs
  roms/ddos10.rom, roms/ddos12a.rom, not committed). Results: out_dos/make_dos.log.
- Single run: `./build/Vdragon_core --rom ../../roms/d32.rom --frames N --dos
  ROM --disk IMG --keys 'F:TEXT' --out DIR [+fdctrace]`; XRoar: run.sh with
  the same --dos/--disk/--keys; compare with tools/tracediff.
- XRoar FDC events: events.txt lines FDC/FDCW/FDCR/NMI/INTRQ/IDX/LATCH/CART.

## Pitfalls
- XRoar's DragonDOS wires DRQ to CART (PIA1 CB1, FIRQ), not HALT; no autorun.
- XRoar inserts the disk at tick 0 (after reset): index pulses at 2872576*k.
- Interleave is 2 on Dragons (sector slot s: s/2+1 or (s-1)/2+10).
- yosys/ABC9 aborts on some structures; DSP48 inference hides pipeline flops
  from logic_depth.py (DSP not treated as sequential).
- The board agent shares the tree: commit only DOS files.
