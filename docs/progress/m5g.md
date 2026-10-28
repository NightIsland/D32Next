# M5g agent progress (CUE-aware tape playback + VDG mid-row test) — branch m5g

Worktree /home/claude/m5g (from master 010ae42). Don't touch /home/claude/d32next.
Gates need `D32_REF=/home/claude/ref`. roms/ is a symlink to /home/claude/d32next/roms.

## Design
- fw/caswr.c `cw_table`: XRoar read_cue_data (the M5f port, reading defaults
  203/109) emits a compact table instead of the cue list: 00 end, 01 N
  silence samples, 02 S E data section, 03 C0 C1 timing (24-bit LE fields).
  Recorder state saved/restored (a tape can record while another plays).
- fw/media.c: tape mount puts the table after the image (4-aligned), CUE reg
  0x01E = its offset from the tape BASE (0 = plain).
- rtl/cas_player.v: CUE engine c_* (any clk, ce_excl) walks the table one
  unit ahead (byte + section timing / whole silence / end); the player keeps
  pw0/pw1 and s_rem, plays silences as XRoar (chunks of <= 2237 samples,
  level 1).  Plain mode (cue = 0) is the old logic (cw = 203/109 constants).
- sim/system tb `--tape-cue`: mounts as the firmware does.

## Status (28 Oct ~21:00): M5g + TASK 2 DONE, all gates PASS (merge-ready)
- sim/system: cue (csave app warm synth plain), cart (+midrow), cmp m2 warm
  ghost cputest tape dos media rec; sim/vdg; sim/hdmi.
- sim/board: all (15), e2e (= dos = cas), rec (card == XRoar, CLOAD events
  == XRoar), ce-mutant (caught), synth, depth.
- yosys vs 010ae42: LUT 14230 -> 14621 (+391), FF 6570 -> 6798 (+228),
  CARRY4 +28, BRAM 36 RAMB36 + 6 RAMB18 unchanged.  depth: sam.b15 79.75
  same; tape <= 26.25; fdc.hr 31 -> 32, mp_rbw 30.75 -> 31.75 (not tape
  paths; ABC variation?) -> watch in Vivado.
- fw: text 29012 -> 29684, data 44, bss 16560 -> 16072, stack 3536 -> 3352 B.

## How to test
- sim/system `D32_REF=/home/claude/ref make cue [CUES=...]` (~25 min on 2 cores), `make cart`
- sim/board `make rec` (now also compares CLOAD playback with XRoar)

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- xroar events.txt for tape runs is ~0.5-0.7 GB: delete after use.
