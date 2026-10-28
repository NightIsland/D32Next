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

## Status
- (in progress) RTL + fw + tb written; first sim/system comparison running.

## Next
- sim/system `make cue` (csave/app/warm XRoar files played on both).
- sim/board rec: CLOAD stage TAPE/MOTOR events vs XRoar playing the file.
- ks3_timing.xdc ce_excl: tape/c_*.
- TASK 2 VDG mid-row write gate.

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- xroar events.txt for tape runs is ~0.5-0.7 GB: delete after use.
