# M5f agent progress (tape recording to .CAS) — branch m5f

Worktree /home/claude/m5f (from master 7c27e36). Don't touch /home/claude/d32next.
Gates need `D32_REF=/home/claude/ref`. roms/ is a symlink to /home/claude/d32next/roms.

## Design (see dragon_core.v "TAPE RECORDER", fw/caswr.c header)
- RTL recorder (dragon_core, mp_r* regs): XRoar tape.c tape_update_output /
  update_motor / flush_output (500 ms) / tape_close_writing + the front of
  tape_cas.c cas_sample_out (sense, pulse_ticks, silence loop) and
  cas_motor_off, tick-exact.  Emits 32-bit records P / S / M into an SRAM ring
  (med_* port, lowest priority): CTRL[5] arm, 0x1A BASE, 0x1B SIZE, 0x1C RWP,
  0x1D RRP, STAT[19:16] armed, motor, overflow, busy.
- fw/caswr.c: the rest of tape_cas.c's writer (pulse buffer + int_split,
  bits, dummy leader, CUE list + trailer, append / rewind-on-open), ported
  line by line onto a file image; floats done in exact integer forms
  (host-checked: every argument for the double forms, 3M random + all-equal
  arrays for int_mean).  Shared by the helper firmware and sim/system tb.
- fw: slot M_REC ("Record" row 11, "New tape" form row 12), SRAM pages 0-2
  ring, 3 work, 4-11 image (128 KiB cap); write-back 2 s after the last record
  with motor off, eject (closes), reboot.  RO files refused.
- Reset (warm/cold) = XRoar close; we re-open at once (M record close flag).

## Status (28 Oct 13:00)
- sim/system `make rec`: csave poke app plain warm pause PASS (bus + .CAS identical).
- sim/board `make rec` PASS (card REC.CAS == XRoar, CLOAD plays it). Full regression chain running (scratchpad gates.sh -> sim/gates3.log).
- fw: 29.0K text + 16.6K bss, 3.5K stack (HELPER_KB 48).  Soft-float avoided.

## Next
1. rec gates green -> commit; docs (BOARD, MEDIA, ROADMAP, ISSUES, header).
2. All regression gates; synth/depth deltas; report.

## How to test
- sim/system: `D32_REF=/home/claude/ref make rec [RECS='csave poke app plain warm pause']` (~20 min)
- sim/board: `make rec` (~30 min?), plus all / e2e / ce-mutant / synth / depth

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- fw/helper_fw.hex: after `git checkout` of it, rm it before make (mtime).
- Never `git stash` while a gate runs from the tree.
