# Fast tape loading (tapefast, 1 Dec 2026)

**As built (1 Dec).** Differences from section 2 below:
* Config is one media register, 0x020 {short leader, enable}; the five PCs and
  seven variable addresses are constants chosen by COCO (XRoar's "dragon" and
  "bas1x" tables), so the firmware only checks the CRC and the leader.
* Engine: a sample whose skip ends inside the running pulse keeps the skip
  for the next one (2 clks); only edge crossings use the fast-forward port.
  CBIN costs ~80 CPU cycles of substituted code plus a few BRA loops.
* Width convention: the hold starts the tick after the hook's boundary, so
  XRoar's in_pulse_width = the player's cnt + 1; a forward that leaves cnt =
  0 takes the next pulse in the first tick after the trap (its level a tick
  late; no CPU access can fall there).
* Firmware: `fasttape=` / "Fast tape" row (after Fast disk), `tape_fast()`
  (fw/media.c).  The helper firmware had 4 bytes of its 3 KiB stack margin
  left, so `mslot` (1176 B) moved from the helper BRAM to SRAM page 14
  (0x038100, the unused gap before the transfer buffer).
* Dragon 64 in 64K mode: XRoar 1.12.1 does not trap there (no symbols for
  the 64K BASIC); branch d64fast (section 5) adds the 64K set to the core
  and the symbols to XRoar.

User request (1 Dec): an optional fast tape loading mode modelled on XRoar's
`-tape-fast`; real-time loading stays the default.

## 1. What XRoar 1.12.1 does (src/tape.c, symtab.c, rom.c)

**Traps.** `set_breakpoints()` puts instruction breakpoints (the CPU's
`instruction_hook`, at label_b before the opcode fetch, by PC only) on ROM
routines while the tape motor is on, the deck is playing and a tape is open
for reading:

| list | symbol | handler | Dragon | CoCo (bas10-13) |
|---|---|---|---|---|
| pad  | tape.motor_on_delay | fast_motor_on    | $BDD7 | $A7D1 |
| pad  | tape.sync_leader    | fast_sync_leader | $BDED | $A782 |
| fast | tape.p0_wait_p1     | fast_tape_p0_wait_p1 | $BD99 | $A769 |
| fast | BITIN               | fast_bitin       | $BDA5 | $A755 |
| fast | CBIN                | fast_cbin        | $BDAD | $A749 |

The pad list is set when `fast || (short_leader && pad_auto)`, the fast list
when `fast`.  RAM variables: Dragon pwcount $82, bcount $83, bphase $84,
mincw1200 $92, minpw1200 $93, maxpw1200 $94, motor_delay $95 (16-bit); CoCo
$83, $82, $84, $8F, $91, $90, $8A.  Constants: BSR 7 cycles (6809), initial
motor delay 5 cycles (Dragon) / 0 (CoCo), short-leader threshold 114 (Dragon)
/ 130 (CoCo) leader bytes.

**ROM detection.** The symbols come from ROM0's symbol table, which
`recompute_crc32()` includes only when a slot's CRC-32 is in rom.c's list:
"dragon" for D32 BASIC e3879310, ff7bf41e, 9c7eed69 and D64 32K BASIC
84f68bf9, 60a4634c, ee33ae92, 95af0a0a (200-E); "bas10..13" for Colour BASIC
00b50aaa, 6270955a, 54368805, d8f4d15e, d918156e, d11b1c96.  Extended BASIC
and the D64 64K BASIC (17893a42) carry no table.  Unknown ROM: no symbols, no
breakpoints.  XRoar traps by PC whatever is mapped there: on a Dragon 64 in
64K mode the 64K BASIC (run from RAM) has its tape routines $FB lower
(CBIN $BCB2 ...), so the 32K addresses are other code there (section 3).

**Handlers.** Each one re-runs the ROM routine in C at pulse level, in zero
machine time: `update_read_time()` takes the remaining width of the current
pulse, the routine counts every instruction's cycles into `skip_ncycles`,
and each simulated PIA read (`sample_cas`: INC pwcount, LDB $FF20) first
advances the tape by the cycles so far x 16 ticks (`advance_read_time`:
whole pulses, then the remainder).  It writes pwcount/bcount/bphase through
the CPU's address space, sets CC (op_sub/op_add/op_clr: N Z V C, H for add),
A (CBIN only) or X = 0 + CC.Z (motor delay), then `op_rts` (pops PC from S,
no cycles) and advances the tape by the rest.  End of tape (`in_pulse` < 0)
unwinds the loops early; CBIN still finishes its 8 bits (giving $FF).
Short leader: `fast_motor_on` skips the delay (X = 0, Z = 1, no tape time),
`fast_sync_leader` returns at once (bphase unchanged).  `leader_count` is the
number of $55/$AA bytes from the start (`tape_cas.c`; 0 if the first CUE
entry is a silence).  Rewrite (`-tape-rewrite`) is a separate option that
re-records the input; not part of fast loading.

## 2. Design (D32Next)

The machine cannot stop for free on the board: a debug-unit stop holds the
video stream until it is back at the same position, at least one frame
(ks3_board.v pause), so a stop per CBIN would be slower than real time.
Instead the trap runs while the machine runs, and only the CPU and the tape
see it:

* **Trap** (rtl/cas_fast.v, in dragon_core): at the CPU's BOUNDARY (XRoar's
  hook point) with PC = one of the five addresses, fast tape enabled, the
  motor on, a tape present, 1x (not turbo), SAM map type 0 and (D64) ROM 0
  selected (the PC is in the ROM the addresses belong to).  From that tick
  the CAS player is held (its ce gated), so the tape stands still while the
  trap runs, as XRoar's machine time does.
* **Substituted code**: while trapped, CPU reads at PC .. PC+N are answered
  from a generated program instead of the ROM: `LDA >var` for the seven RAM
  variables (the engine latches the data as the CPU reads them), then `BRA *`
  until the engine is done (the switch happens only at the BRA's opcode
  fetch), then `LDA #v / STA >var` for pwcount, bcount, bphase, `LDA #a`,
  `LDX #x`, `ANDCC #cc / ORCC #cc` (CC exactly as XRoar leaves it, from the
  entry registers the CPU exports) and `RTS` (XRoar's op_rts).  B, Y, U, DP
  are untouched, as in XRoar.  ~90 CPU cycles per CBIN (real time: ~6000).
* **Engine**: XRoar's handlers as a state machine (same cycle counts, flags,
  EOT exits), stepping on cep.  Its "advance the tape by n ticks" is a new
  fast-forward port of cas_player: while held, whole pulses are skipped
  (one per clk, the byte prefetch as in play) and the last one shortened,
  so the player's position, level and remaining width afterwards are
  XRoar's.  The player resumes at the boundary after the RTS.
* **Config** (media registers 0x020-0x023): enable, short leader, Dragon or
  CoCo constants, the five PCs and seven variable addresses.  The firmware
  writes them: CRC-32 of the BASIC ROM page (Dragon: 16 KiB at the ROM
  page = D32 BASIC or D64 IC17; CoCo: the Colour BASIC 8 KiB) against
  XRoar's lists above, short leader from the mounted image (or its CUE
  table), and the setting `fasttape=` (menu settings page, saved in
  d32next.cfg, default off).  Unknown ROM: disabled.
* Off (default): the player's ce, the CPU's read data and everything else are
  as before, so every existing gate stays bit-identical.  On: loading is not
  cycle-exact (the trap costs CPU cycles where XRoar's costs none), the
  loaded data, registers and tape position are XRoar's.

## 3. Decisions for the Architect

1. pad_auto (XRoar default on: short-leader files get the pad traps even
   without fast): not exposed; fast on implies it (as in XRoar).  Real-time
   mode stays exact; FIXCAS.DOT remains the real-time fix.
2. rewrite: not implemented (a recording feature, not loading).
3. Dragon 64 in 64K mode: no traps in 1.12.1 (the 32K addresses are other
   code in the 64K BASIC).  Since d64fast: traps there too (section 5).
4. Firmware memory: mslot moved to SRAM (see "As built"); alternatives were
   lowering the 3 KiB stack assertion or no firmware setting.

## 4. Test plan

* XRoar reference: tools/xroar-ref patch 0011 (XREF_TAPEFAST: one line per
  trap after the handler: kind, A, B, X, CC, pwcount, bcount, bphase, pulse
  level, remaining width; XREF_RAMEND: RAM at exit) and run.sh --tape-fast.
* sim/system `make tapefast`: the same ROM and .CAS on XRoar (fast on) and the
  RTL (tb --tape-fast): trap logs identical line by line, the final RAM
  identical outside the time-driven bytes, BASIC runs the program (screen).
  Scenarios: Dragon 32 CLOAD+RUN, CLOADM+EXEC, CLOAD"SECOND" (SKIPF-style
  search), gapped file, a TOSEC-style short-leader file (16 leader bytes, no
  end byte), EOT (CLOAD with no tape left), CUE file; Dragon 64 32K mode;
  CoCo Colour BASIC 1.3 + Extended 1.1.
* With the option off: the existing tape gates (system tape rec cue rate,
  board rec all-short) and smoke, bit-identical.
* Firmware: the fw tier (menu row, settings), FWSCOPE board gates.

## 5. Dragon 64 in 64K mode (d64fast, 1 Dec)

User request (1 Dec): fast loading in 64K mode too, and a patch giving XRoar
the same.

**Addresses.** IC18's 64K BASIC (d64_2, CRC 17893a42) runs from its RAM
copy at $C000 (map type 1, PIA1 PB2 low).  Checked byte for byte against
the 32K BASIC (d64_1): the tape code $BD99-$BE11 is at $FC9E-$FD16 ($3F05
lower than +$4000) with one byte different (motor_on_delay's LBRA offset
to delay_1ms); BLKIN/post_sync/post_blkin move by $3F80 with JSR $80xx ->
$C0xx; the jump table at $C000 gives the rest.  RAM variables unchanged.

| symbol | 32K | 64K | first byte |
|---|---|---|---|
| tape.motor_on_delay | $BDD7 | $FCDC | $9E |
| tape.sync_leader | $BDED | $FCF2 | $8D |
| tape.p0_wait_p1 | $BD99 | $FC9E | $8D |
| BITIN | $BDA5 | $FCAA | $8D |
| CBIN | $BDAD | $FCB2 | $86 |
| tape.tape_on / post_bitin | $BDEB / $BDAC | $FCF0 / $FCB1 | |
| tape.post_sync / post_blkin | $B94D / $B97E | $F8CD / $F8FE | |
| _CBIN / _BITIN | $8024 / $8027 | $C024 / $C027 | |

The full table (with POLCAT $FAEB, CSRDON $FCEC, kbd.scan_key $C51B,
delay_1ms $FACB, ...; no BASIC 69 vectors, $A000 is RAM) is "d64_2" in the
XRoar patch.

**XRoar.** tools/xroar-ref/upstream/0001-d64-64k-tape-symbols.patch, against
1.13.1 (www.6809.org.uk was refused by the proxy; the user supplied the
1.13.1 source), with a covering note beside it: symtab "d64_2", tagged on
17893a42 in rom.c; dragon64.c's get_symbol() reads the selected BASIC's
table (PB2, as the keyboard chord mode); on a change of PB2's ROM the tape
interface and auto_kbd replace their breakpoints (so -type also works
across EXEC into 64K mode).  32K mode unchanged.  Patch 0012 is the same
change on 1.12.1 for our reference.  XRoar traps by PC only, whatever is in
RAM there.

**Core.** cas_fast.v takes the 64K set (PCs above) when tf_64 = D64 &&
map type 1 && ROM 1 selected, enabled by media register 0x020 bit 2 (the
firmware: IC18's CRC is 17893a42, page 15 of SRAM; tb the same from
--altbas).  The 32K set and the CoCo keep their conditions.  Opcode check
(64K only): the trap's first read is the opcode fetch at PC; the substitute
there is $B6 only if the real byte (the read data before the substitution,
rd0) is BASIC's, else the real byte, and the trap ends at that strobe:
the CPU runs the RAM's code unchanged.  The player was held from the
boundary (kk ticks); it is fast-forwarded by the held ticks (+1 when the
forward crosses a pulse end and needs a second clk), so the tape stands
where it would have without the trap (a level change in those ticks shows
late, but the CPU reads no PIA in them).  Here the core differs from XRoar
on purpose: XRoar would intercept by PC and replace whatever is there.

**Tests** (sim/system `make tapefast`): m64b CLOAD/RUN, m64m CLOADM/EXEC,
m64s short leader, all = XRoar with 0012 (trap logs, RAM); m64x: a BASIC
program puts JMPs to copies of the first instruction at all five
routines, CLOAD then traps nowhere (every check fails) and the RTL equals
XRoar with fast off (run.sh --tape-fast-off).
Checked once at bus level too (m64x with bus and events, 1 Dec): 12666
traps refused, the bus identical to XRoar's with fast off for all 22.8 M
cycles; 43 of the 5537 tape level changes show 2 ticks late (an edge inside
a refused trap's hold, before the catch-up), none of them read by the CPU.
tfcmp.py now ignores bit 7 of the keyboard rollover table $0151-$0158 (PA7,
the joystick comparator as last scanned: time-driven like TIMER; XRoar
alone gives $7F or $FF there in 64K mode, fast on or off).
The Dragon 64 scenarios (d64, m64*) also leave out $011E (tfcmp --skip):
both D64 ROMs' IRQ code ($BF35 / $FE2D) decrements it every frame and
reloads it on a key, clearing the rollover table when it reaches 0, so it
follows the machine's time like TIMER (XRoar alone: $22 $19 $0F $05 $FB at
frames 240-280 of m64m).  m64m differed there ($0F / $0E) on 2 Dec.  m64s
ends at frame 270: at 260 XRoar is inside a subroutine (S $BF15).
