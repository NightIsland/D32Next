# motor - snapshots with the tape motor on (branch motor, worktree /home/claude/wt-motor)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/*.txt and `git log --oneline -5`; restart the runs under "Re-run" that are not PASS.
3. roms/ may be untracked symlinks; `git add` named files only.

## Bug
After an auto-running tape game the motor stays on (PIA1 CRA bit 3); snap_ok has
`!cas_motor`, so every save says "Busy: disk or tape active".

## Investigation (what exists, 11 Dec)
- cas_player.v: its chain already holds everything that lives between two reads:
  level, motor, pos, pres_q, cur, nb, np, cnt (running pulse), active, ph, bcnt,
  pw0/pw1, s_rem, ff_left, and the prefetched unit (rbyte, rvalid, c_on, c_tp,
  c_pos, c_k, c_kind, c_a, c_end, c_w0/1, c_sil, c_eot). SNAP-SKIP: rbusy, rdrop
  (request handshake). So tape position = pos (+ nb/np/cnt/CUE engine) is saved
  already (fw/snap.c uses SO_tape_pos for the menu's tape counter), and so is
  motor. SNAP_ID / SNAP_LEN need no change: no new field, old snapshots load as
  before (they just have motor = 0).
- Request in flight (rbusy / tape_req / mp_busy): the shift already waits for it
  (sn_iq has !mp_busy && !tape_req); the stop does not need to. While stopped
  cep = 0 (no new rd_req: it needs ce) but rd_ack/rbyte/rvalid load in any clk, so
  an answer in flight lands before the chain shifts. rdrop only matters across a
  cold reset or a tape change, not at a snap stop.
- cas_fast.v: all SNAP-SKIP; it is idle (on = 0, ff idle) except inside a trap.
  tf_hold = (on && !ends) || hit || catch-up (cu && ff). snap_ok already has
  !tf_hold, so a stop never falls inside a trap, a fast-forward or a catch-up. At
  the boundary where the trap ends (`ends`, on still 1 because cep = 0 from the
  stop) the loaded machine has on = 0: equivalent (on would clear at the next ce;
  a trap PC at that boundary is re-hit by `hit` and then hold = 1, no stop).
- Firmware: "tape position" = tape.pos (file offset of the next byte), with nb/np
  and the CUE engine; the snapshot names the tape file by size + CRC-32 and the
  load re-mounts it if needed; the chain then overwrites pos & co. A load does a
  cold reset first (motor off, rewind), then the chain restores motor = 1 and the
  position; the PIA1 CRA is restored by the PIA chain so CA2 and the player agree.
- Turbo (dragon_core.v:702 `tw <= ... && !cas_motor && ... && !dbg_snap`): unchanged;
  with the motor on turbo is already off, and it is off while SNAP is armed.

## Design
1. RTL: snap_ok loses `!cas_motor`; keeps `!tf_hold` (no trap / fast-forward /
   catch-up) and the media-port wait (sn_iq). Nothing is added to the chain; no
   layout/version change. Update the comments (snap_ok, SNAP-SKIP of cas_fast).
2. Firmware (fw/snap.c): when halt() fails and the tape motor is on (MR_STAT bit
   18), the message is "The tape is being read." / "Try again when it stops." (48
   chars: it does not fit one 40-column row, so two rows: F5 rows 11/12, the page
   rows 22/23 replacing the help line for that moment); else the existing text
   "Busy: disk or tape active, try again" stays word for word.
3. Tests: snaprt.sh scenarios "tapem" (CLOAD, motor left on, saves at random ticks
   in and after the load: every load continues the bus trace, so the next tape
   reads match) and "tapef" (the same with --tape-fast); the mutant check stays.
   Board snap.script: a save with the motor on, and the message when it is busy.

## Done (11 Dec)
- rtl: snap_ok without !cas_motor (dragon_core.v), comments (cas_fast SNAP-SKIP). Chain unchanged (id 80b7).
- fw/snap.c: busy() picks the text; tape_busy = two rows (F5 rows 11/12, page rows 22/23).
- tb.cpp --lat-tick (media latency from the tick, not rand(): a loaded run starts rand() anew and the
  fast-tape trap's BRA * spin length depends on the latency; found by the first tapef run).
- snaprt.sh scenarios tapem (snap-short) and tapef (long list): motor on at the saves (POKE &HFF21,60),
  CLOAD"SECOND" skips FIRST and loads SECOND. system snap tapem PASS (saves at ticks 66.2M, 67.6M),
  tapef PASS (65.2M, 76.0M) with NT=2 (~25 min each).
- sim/board snap.script: F5 with the motor on (SNAP0003, motor=1 checked by d32s.py), F6, CLOADM again;
  the CWAI hang gives the new message on two rows; snap-b.script: the old text with the motor off.

## Decisions / open
- Which message: firmware cannot see why SNAP failed; "motor on" (MR_STAT bit 18) after a failed halt selects
  the tape text. Any other hang with the motor on (a CPU that never reaches a boundary) shows it too. The
  disk wording stays "Busy: disk or tape active, try again" verbatim (the brief: keep the disk case's own).
- 48 chars do not fit a 40-column row: two rows (design choice, easy to change).
- A save while a fast-tape trap runs waits for the trap to end (tf_hold); not measured how often that makes
  the 2 s timeout fire on hardware.

## Re-run
cd sim/system && make snap NT=2 SNAPS='tapem tapef'   (out_snap/summary.txt)

## snapm / board snap runs (log, since each run overwrites board_snapm.log)
- board snap (motor section in snap.script) FAIL 9642 s: line 171 "255" not found, screen "S" only: the early POKE
  motor-on ate BYTES' leader. Moved to its own target `snapm` (snapm.script); snap.script/snap-b.script back to main's.
- snapm #1 FAIL 8130 s: line 27 "255" not found: screen "OK / PEEK(12288)1000+PEEK(12543) / ?SN ERROR": '?' and '*'
  were lost by the key typer, and typing during CLOADM loses keys. Changed: sleep 12000 after the save/load, PRINT PEEK+PEEK.
- snapm #2 FAIL 11466 s: only line 41: OSD row 12 empty (row 11 "The tape is being read." ok; the save, load, 255 checks
  and the disk text passed): the check ran before the second say(). Changed: `wait snap: Try again when it stops.` first.
- snapm #3 PASS 12007 s (all checks: disk text, mid-read save, load, 255 twice, tape message on two rows; SNAP0002 tape.motor=1).

## Gate results (final, branch tip, main still d6a226d, no rebase needed)
PASS system snapchain 45s, snap-short 3850s (bas d64 dos tape tapem coco mut), board synth 323s; system snap tapef
(long list) PASS ~25 min; board snap 7542s; board snapm 12007s; fw tier: helper 275s (firmware rebuilt, committed);
smoke 4537s wall, 0 FAIL.
