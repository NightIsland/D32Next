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
- e0f757f: VDK scenario v<rom> in make dos: vddos10 PASS (bus, frames, image
  incl. the VDK header XRoar rewrites).
- Gates green on e0f757f RTL: sim/system cmp m2 cart warm ghost cputest,
  sim/vdg make test; sim/board make synth ran (board agent's flow).
- 5f9dac4: docs/ISSUES.md DragonDOS section. Final report sent to Architect.

## In progress / next
- Nothing open in scope.  Possible follow-ups: write track (DSKINIT), NMI
  re-trigger while INTRQ high (needs a CPU input), board dsk_size wiring,
  sim speed (wd2797's comb block costs ~30-40% sim throughput).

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
