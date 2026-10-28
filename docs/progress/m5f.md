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

## Status (28 Oct 15:20): M5f DONE, all gates PASS
- sim/system: rec (csave poke app plain warm pause: bus + .CAS identical),
  cmp m2 cart warm ghost cputest tape dos media; sim/vdg; sim/hdmi.
- sim/board: rec (card REC.CAS == XRoar, CLOAD plays it), all (15),
  e2e (=dos=cas), ce-mutant, synth, depth.
- yosys vs 7c27e36: LUT 13867 -> 14230 (+363), FF +240, CARRY4 +34,
  RAM32M +5 (FIFO), BRAM unchanged (36 RAMB36 + 6 RAMB18).  depth: worst
  sam.b15 79.75 (unchanged); recorder every-clk endpoints <= 30.75 levels
  (mp_rbw), below fdc.hr 31 (M5e).  fw 29.0K text/data + 16.2K bss, 3.5K stack.

## How to test
- sim/system: `D32_REF=/home/claude/ref make rec [RECS='csave poke app plain warm pause']` (~20 min)
- sim/board: `make rec` (~30 min?), plus all / e2e / ce-mutant / synth / depth

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- fw/helper_fw.hex: after `git checkout` of it, rm it before make (mtime).
- Never `git stash` while a gate runs from the tree.
