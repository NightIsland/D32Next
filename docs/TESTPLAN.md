# D32Next on a KS3: hardware test plan (one session)

For the tester with the prototype KS3 (ZX Spectrum Next, PCB issue 5). The
core has only ever run in simulation; this session is its first contact
with real hardware, so **every observation is useful, failures included**.
Work top to bottom. For each step, write PASS / FAIL / SKIP and the notes
asked for. Photos beat descriptions: a phone photo of the screen (straight
on, whole screen, in focus) is the best report.

Time: about 2 hours for everything; steps 1-8 (about 45 minutes) matter most.

## 0. What you need

* The KS3, its PSU, an HDMI monitor or TV (and, if you have one, a VGA
  monitor and a SCART/RGB TV for 15 kHz), a PS/2 keyboard, an Atari-style or
  Mega Drive joystick, headphones or speakers on the audio jack.
* Optional: a cassette player or a phone/PC that can play a Dragon tape
  recording into the Next's EAR socket, and something to record from MIC.
* The SD card we prepared, with up to two builds:
  * `machines/dragon/` - **build A, default** ("Dragon 32")
  * `machines/dragonfb/` - **build B, HDMI fallback** ("Dragon 32 HDMI-FB")
  Each folder has `core3.bit` (and an identical `core.bit`), `core.cfg`,
  `d32.rom`, `ddos10.rom`, `README.txt`, and test media:
  `carts/TESTAUTO.ROM`, `carts/TESTEXEC.ROM`, `disks/TEST.DSK`,
  `tapes/TEST.CAS`.
* Separately (only if the firmware can't start builds A/B, see 1c):
  **build C, standalone** (`core.bit` with the ROMs built in) and **build D,
  standalone + HDMI fallback**. These contain ROM images: don't pass them on.

## Which build when

| situation | use |
|---|---|
| normal start | **A** |
| A starts (you see the diagnostics screen or a picture on VGA) but HDMI shows nothing, "no signal", "unsupported" or a rolling picture | **B** |
| the firmware won't start third-party cores, or starts A but the screen stays black/garbage and the diagnostics say `CONFIG 0` and a wrong ROM CRC | **C** (or **D** if HDMI also failed with A) |

Note which build you used in every report line.

## Reporting

For each step: build, PASS / FAIL, what you saw. On any failure also note
the monitor's on-screen info (resolution / refrequency it reports), and take
a photo of the **diagnostics screen** (step 2) right after the failure: it
shows the clocks, the loader result, and the raw keyboard, joystick, tape
and button inputs, so we can tell a board problem from a Dragon one.

---

## 1. Power up and start the core

a. Install: hold **C** during a hard reset to enter the firmware's extra
   cores menu; pick a free slot, SPACE to choose "Dragon 32", flash it, ENTER
   to run. (Or from NextBASIC: `.CORE DRAGON` once flashed.)
b. The firmware loads only the ROMs (no media questions any more: disks,
   tapes and cartridges come from the core's own media menu, F11).
   * **Success:** within ~3 s a green screen with
     `(C) 1982 DRAGON DATA LTD`, `16K BASIC INTERPRETER 1.0`,
     `(C) 1982 BY MICROSOFT`, then `OK` and a flashing cursor (the RAM test
     takes ~1 s before the text appears). DragonDOS is in the cartridge slot
     by default, so a DragonDOS line may follow.
   * **On failure:** what the firmware printed (photo), which step of the
     menu failed, any error text. If the core starts but the screen is
     black: go to step 2 (diagnostics) before anything else.
c. Firmware 1.45 supports multicore on the KS3 (tester, 27 Oct), so this
   should not happen. If the firmware still refuses or starts A without its
   ROMs: note the firmware version and use build **C/D** (no ROM files
   needed), installed the same way. JTAG is not needed for any step.

## 2. Diagnostics screen (please photograph it at least once)

Hold the **NMI** button (the "multiface" button) while the core starts and
keep holding ~2 s; or press **NMI + D** (membrane) or **F10** (PS/2) at any
time; the same keys leave it. The Dragon keeps running underneath.

* **Success:** a black screen with yellow `D32NEXT DIAGNOSTICS` at the top,
  12 colour bars numbered 0-11, and these lines:
  * `BUILD ...` names the build (A: `624-LINE GENLOCK, FIRMWARE`, B: `625-LINE
    27MHZ FB`, C/D: `STANDALONE`).
  * Colour bars: 0 green, 1 yellow, 2 blue, 3 red, 4 white, 5 cyan,
    6 magenta, 7 orange, 8 black (same as the background), 9 very dark green,
    10 very dark red/brown, 11 yellow again (correct: the Dragon's "bright
    orange" equals yellow in this palette).
  * `CLOCKS MMCM LOCK 1 VIDEO LOCK 1 LOSS 00`; `FRAMES IN xxxx OUT xxxx`:
    both hex counters must be counting.
  * `LOADER CONFIG 1` (0 with C/D is fine), `CART`, `DOS` flags (1 =
    loaded), `DRIVES` (hex digit, bit d = drive d+1 has a disk) and `TAPE`
    from the media menu, `ROM CRC32 E3879310` (anything else: the ROM in
    SRAM is wrong or was overwritten), `CART/DOS CRC32` (`6DB4B13A` =
    DragonDOS 1.0; with a cartridge loaded: that cartridge's CRC;
    `00000000` = nothing).
  * `MEMBRANE` / `EXTENDED`: press and hold Next keys; one bit per key
    turns from green 0 to yellow 1. `PS/2 BYTES`: the last 6 bytes the
    keyboard sent (press A: `1C`, release: `F0 1C`).
  * `JOY LEFT/RIGHT`: 12 bits `MXZYSACBUDLR`, 1 = pressed.
  * `TAPE`: EAR pin / EAR / CAS IN / MIC / MOTOR; `BUTTONS`: RESET, NMI,
    DRIVE.
  * Sound: a **500 Hz tone on the left** channel and **1000 Hz on the right**
    (lower note left, higher note right), on the jack and over HDMI.
* **Note:** photo of the whole screen; which membrane keys or PS/2 keys
  don't show; whether left/right tones are swapped or missing; whether `LOSS`
  increases or `VIDEO LOCK` is 0.

## 3. Video on HDMI

With build A, BASIC screen showing:

* **Success:** stable picture, no flicker, rolling or tearing; green text
  area with a black border, text sharp. Monitor reports 720x576 (576p) 50 Hz.
* **Note:** monitor make/model, what its info button reports, any message
  ("unsupported", "no signal"), whether the picture drops out now and then
  (count per minute), colour cast. **If HDMI fails with A, repeat steps 1-3
  with build B** and note whether B works on the same monitor.
* Build B only: by design one frame is dropped about every 3 s on the
  Dragon 32, and shown twice about every 34 s on the Dragon 64 (a tiny hitch
  in moving pictures). Report anything worse: tearing lines, judder every
  second, a picture that jumps.

## 4. Video on VGA (and RGB 15 kHz)

* Connect the VGA monitor. **Success:** the same picture at 31 kHz.
  The core always sends 720x576 at 50 Hz (a PAL Dragon), whatever video
  mode (0-6, 50/60 Hz) the Next is set to. If the monitor shows the Next
  menu in 50 Hz mode it should show the core; if not, note what the monitor
  reports, and whether it shows the Next itself at 50 Hz.
* Press **F2** (PS/2) or **NMI + 2**: switches VGA to 15 kHz RGB (for a
  SCART TV / 15 kHz monitor; a normal VGA monitor will lose the picture,
  press again to come back). Build B has no 15 kHz mode.
* **F7** / **NMI + 7**: scanlines, 4 steps (off, 75 %, 50 %, 25 %).
* **Note:** monitor info, picture position/size, colours, sync problems.

## 5. Keyboard: Next membrane

Type on the membrane: `PRINT "HELLO"` ENTER.

* **Success:** `HELLO`. Check: all letters and digits; SPACE; ENTER;
  SYMBOL SHIFT + letter gives its red symbol where the Dragon has it
  (SYM+P `"`, SYM+L `=`, SYM+K `+`, SYM+J `-`, SYM+Z `:`, SYM+O `;`,
  SYM+M `.`, SYM+N `,`, SYM+B `*`, SYM+V `/`, SYM+C `?`); cursor keys move
  the cursor (Dragon arrows); DELETE erases; BREAK stops a program; EDIT =
  CLEAR (clears the screen); CAPS LOCK toggles upper/lower case (inverse
  letters).
* **Note:** keys that do nothing or give the wrong character (diagnostics
  screen: does the bit change?).

## 6. Keyboard: PS/2

Same as step 5 on the PS/2 keyboard (UK layout assumed).

* **Success:** letters, digits, Shift + digits give the PC symbols
  (`! " # $ % & * ( )`), `;` `:` `,` `.` `/` `-` `=` `+` as printed; Esc =
  BREAK; Home = CLEAR; Backspace erases; cursor keys; Caps Lock.
* **Note:** keyboard model; keys that don't work; whether the keyboard's
  LEDs stay off (expected: the core doesn't send LED commands).

## 7. BASIC typing test

```
10 FOR I=1 TO 10
20 PRINT I;I*I
30 NEXT
100 PMODE 4,1:SCREEN 1,1:PCLS:CIRCLE(128,96),60:LINE(0,0)-(255,191),PSET
110 GOTO 110
200 PMODE 3,1:SCREEN 1,0:PCLS 2:CIRCLE(128,96),50,4
210 GOTO 210
RUN
LIST
RUN 100
RUN 200
```
(RUN prints the table and stops at line 100's graphics: press BREAK to get
back to the text screen. `RUN 100` / `RUN 200` show the graphics again;
BREAK each time.)

* **Success:** squares 1..100 printed, LIST shows the program; `RUN 100`:
  black-and-white hi-res, a round circle in the middle and a clean diagonal
  line; `RUN 200`: yellow screen, red circle.
* Change line 200's `SCREEN 1,0` to `SCREEN 1,1` for the other colour set
  (buff/cyan/magenta/orange).
* **Note:** photos of the graphics screens, any garbage or wrong colours.

## 8. Sound

```
SOUND 100,20
SOUND 200,20
PLAY "O3CDEFGAB"
```
* **Success:** clean tones on both jack channels, the internal speaker
  and HDMI audio (if HDMI sound is on in the firmware's settings).
* **Note:** which outputs are silent, distortion, clicks, hum.

## 9. Joysticks

```
10 PRINT JOYSTK(0);JOYSTK(1);JOYSTK(2);JOYSTK(3);PEEK(65280) AND 3
20 GOTO 10
```
* **Success:** with no stick all four values are 31 or 32 and the last is 3.
  The **left** Next connector is the Dragon's **right** joystick: values 1
  and 2 (JOYSTK(0) x, JOYSTK(1) y) go to 0 / 63 for left/right and up/down,
  fire (B, C or A) makes the last value 2. The right connector moves
  JOYSTK(2)/(3), fire makes the last value 1. BREAK to stop.
* **Note:** stick type (Atari / MD 3 / MD 6 button), which directions or
  buttons don't respond (diagnostics `JOY` bits).

## 10. Media menu

Press **F11** (or hold NMI and press M). The Dragon pauses and a blue menu
covers the picture: `Drive 1`..`Drive 4`, `Tape`, `Cart` with their files
(`-` = none), and `Rewind tape`. Up/Down choose a line; **Enter** opens the
file browser (cards first: `Internal` / `External`; it starts on the
external card); Enter on a file mounts it on that line and returns;
**Backspace** (or Left / Delete / membrane DELETE) on a line ejects it; Esc
or F11 closes the menu and the Dragon carries on where it stopped.

* **Success:** the menu opens and closes cleanly, the picture around it
  stays steady (no rolling, the TV/monitor doesn't resync), the Dragon
  continues exactly where it was (e.g. a running `FOR` loop or a flashing
  cursor).
* **Note:** which cards are listed (`Internal`, `External`; a missing card
  is simply not shown) and whether the names match the slots on your KS3:
  the CS-to-slot mapping is still a guess (`fw/board_cfg.h`).
  Our test media are on the internal card under `machines/dragon/`.

## 11. Cartridge

Menu, `Cart`, Enter, choose `carts/TESTAUTO.ROM`.

* **Success:** the menu says `Cartridge loaded, reset`; after closing it the
  cartridge starts by itself (~2-3 s): a cleared screen with a title and a
  row of graphics blocks; pressing keys shows their code. Diagnostics:
  `CART 1`, `DOS 0`.
* Then `carts/TESTEXEC.ROM` the same way: BASIC starts normally;
  `EXEC 49152` prints a message and returns to `OK`.
* Backspace on `Cart` removes it: the Dragon resets with DragonDOS again.
* If you have real Dragon cartridge images (4, 8 or 16 KiB), try one and note
  the result.

## 12. DragonDOS disk

No cartridge (DragonDOS in the slot). Menu, `Drive 1`, Enter, choose
`disks/TEST.DSK`; close the menu.

```
DIR
LOAD "HELLO"
RUN
SAVE "NEW"
DIR
```
* **Success:** DIR lists `HELLO.BAS` and `DATA.BIN` and free space; RUN
  prints `LOADED OK 42`; SAVE works and the second DIR also lists `NEW.BAS`.
  Diagnostics: `DOS 1`, `DRIVES 1`.
* **Write-back:** wait 3 s, then go back to the Next (F1) and look at
  `TEST.DSK` on the card (e.g. in a PC emulator, or start the core again and
  `DIR`): `NEW.BAS` must be there. The core writes changed sectors back
  about 2 s after the last disk write, when a disk is ejected or replaced,
  and before F1 / RESET-held returns to the Next. Read-only files (DOS
  attribute) and write-protected VDKs are never written (`RO` in the menu).
* **Remount:** restart the core: `Drive 1` still shows `TEST.DSK`
  (`machines/dragon/d32next.cfg` on the internal card).
* Try drives 2-4 (`DIR2` etc.), 360/720 KiB and VDK images of your own; a
  file of another size is refused with a message.
* **Note:** error messages (`?IO ERROR`, `?NE ERROR` ...), how long mounting
  a 720 KiB image takes, photos.

## 12a. Video timing: Stewart Orchard's tmgtest (optional)

Only if you have `tmgtest_v1_3.dsk` (Stewart Orchard's PAL Dragon video
timing tests, 2014; not shipped). Put it on the card, DragonDOS in the slot,
Dragon 32 and then Dragon 64: menu, `Drive 1`, choose it, close the menu.

```
LOAD "TMGTEST.BIN"
EXEC
```
* A menu (1-5). Press a digit, then any key for each next test page; after
  the last page of a group the menu comes back. `0` returns to BASIC.
* **Success:** on every page the area drawn in the other colour set (orange
  instead of green; a square or a vertical stripe) covers the checkerboard
  test pattern exactly: no green cells inside it, no orange outside it.
  Expected exceptions (also in XRoar and the simulator): in group 3, the
  pages marked `(IRQ SUPPRESSED - NO ALIGNMENT)` ("8.6", "9.1" to "9.6")
  show no orange at all; group 4 is for the Dragon 32 and does not
  align on the 64, group 5 is for the Dragon 64 and (except "11.6") does not
  align on the 32.
* The simulator shows exactly this, identical to XRoar (sim/system
  `make tmgtest`). Photograph any other page that does not align (its title
  is at the top).

## 13. Cassette from the SD card

Menu, `Tape`, Enter, choose `tapes/TEST.CAS`; close the menu.

```
CLOAD "HELLO"
RUN
CLOADM "BYTES"
?PEEK(12288),PEEK(12543)
```
* **Success:** `F HELLO`, `OK`; RUN prints `TAPE OK 42`; CLOADM shows
  `F BYTES`, `OK`; the PEEKs print `0 255`. Diagnostics: `TAPE 1`.
* A disk and a tape can be mounted together. Tapes up to 400 KiB.
* The tape plays while the Dragon's motor relay is on and keeps its position
  across a Dragon reset (as a real recorder); `Rewind tape` in the menu
  rewinds it (it takes effect when the menu closes).
* **Note:** where it stops (no `F HELLO` = file not found; `?IO ERROR`).

## 13a. New disk and formatting (menu "New disk", DragonDOS DSKINIT)

* F11, choose **New disk**: name `FMT`, 40 tracks, 1 side, drive 1. Close
  the menu. The card's external slot gets `FMT.VDK`.
* Type `DSKINIT1` (about 30 s; the drive light/`DRIVES` field is busy), then
  `SAVE"A"`, `DIR`. **Success:** DIR lists `A`.
* Optional: `DSKINIT1,2` on that disk grows it to double-sided (DragonDOS 1.2a
  syntax; with 1.0 use a fresh 2-sided New disk).
* Wait 3 s, F1 back to the Next; on a PC the file `FMT.VDK` is ~180 KiB
  (360 KiB double-sided) and XRoar can read `A` from it.
* **Note:** any error number DSKINIT prints, and whether DIR works after.

## 13b. Tape recording (menu "New tape" / "Record")

* F11, choose **New tape**: name `REC`. Close the menu.
* `10 PRINT "HI"`, then `CSAVE "P"`. **Success:** `OK` after a few seconds.
* Wait 3 s (the file is written to the card), F11, eject the record slot,
  mount `REC.CAS` in **Tape**, close the menu, `NEW`, `CLOAD "P"`, `RUN`.
  **Success:** `F P`, `OK`, `HI`.
* **Note:** any "Recording: data lost" message, and whether CLOAD finds it.

## 14. Cassette through EAR / MIC (optional)

* EAR: play a Dragon tape (or a WAV of one) into the EAR socket, type
  `CLOAD` (or `CLOADM`). The diagnostics screen's `EAR` / `CAS IN` bits
  flicker while audio plays; `MOTOR` is 1 while the Dragon waits for tape.
  **Success:** `F name`, `OK`, the program runs. **Note:** volume needed,
  whether it loads at all, at which point it fails.
* MIC: `CSAVE "T"` with a recorder on MIC, then CLOAD it back through EAR
  (or check the recording in Audacity: a 1200/2400 Hz square wave).
* **Result (tester, 29 Nov, RC3a):** original Dragon tapes load perfectly
  through the Next's EAR socket. MIC (tester, 30 Nov): saved to a cassette
  recorder and recorded on a Linux PC; both loaded back, from a two-line
  program to a long typed-in game.

## 15. Reset

* **RESET button short press**, **F4**, **F12**, **NMI + 4**: Dragon reset.
  **Success:** back to `OK` quickly **without** the RAM test, and `LIST`
  still shows your program (warm start, as a real Dragon's reset button).
* **Note:** anything that isn't a clean warm start (garbage, the program
  gone, a cold start).

## 15a. CPU debug monitor (F9; M11 builds)

`d32mon.bin` must be in `machines/dragon/` (the package has it). At the `OK`
prompt:

* **F9** (or **NMI + 9**): the monitor opens over the Dragon's border
  ("D32MON  BREAK", registers, a disassembly at PC, memory). **Note:** if
  it doesn't open, or row 23 says "monitor not installed".
* Type `b bbcc` Enter, then `g` Enter: the monitor closes and opens again at
  once ("BP0", `>BBCC  39  RTS`). The picture must not roll or lose lock on
  either transition.
* `r y=1234` Enter: Y shows 1234; `r y=b39b` Enter puts it back.
* `m 400 = 48 49` Enter: the memory pane shows `0400 48 49 ...`; `v` Enter
  hides the OSD: the Dragon's screen starts with `HI` (any key returns).
* `s` Enter, then Enter a few times (steps); `n`, `fin`, `fr 50` (one
  second of Dragon time).
* `save "MON.BIN" 8000 80ff` Enter: "saved 256 bytes, BIN"; then `load
  "MON.BIN" 3000` and `cmp 3000 30ff 8000`: "same". The file is on the
  external card.
* Phase 2 (builds from 17 Nov): `a 3000` Enter, then `LDA #'A`, `STA $0402`,
  `RTS`, each Enter: the message line shows `3000: 86 41`, `3002: B7 04
  02`, `3005: 39`; an empty Enter ends. `d 3000` lists the three lines.
  `w 402 402 w`, `r pc=3000`, `s 9`: it stops with "watch 0 W 0402=41 by
  3002" (and an `A` on the Dragon's screen); `s`, then `hist 5`: the last
  instructions with their cycles (LDA 2, STA 5); any key; `wc *`. `io`:
  the decoded lines (IRQ, sound, VDG, SAM) make sense for BASIC (HS/FS on,
  sound DAC on, text mode).
* Phase 2b (builds from 17 Nov): `e 3000` Enter: the editor fills the
  screen; type `41`, Tab, `Hi`: the first bytes become `41 48 69` and the
  character column shows `AHi`; cursor keys, PgDn / PgUp (on the membrane
  TRUE / INV VIDEO, Tab = EXTEND) move; Esc; `m 3000` shows the same bytes.
  `cols 80` Enter: smaller characters, disassembly and memory side by side,
  all readable on HDMI and VGA (15 kHz: soft but legible?); `?`, `io`,
  `hist 5`, `e 3000` in 80 columns; `cols 40`. HDMI fallback build (-fb):
  `cols 80` says "not in this build"; `v` shows the last picture (not just
  the border); `g`: the picture goes on without a jump or a flash.
* `bc *` Enter, `g` Enter: BASIC runs on and takes keys normally (no stray
  Enter). Also try PS/2 symbols (`"`, `$`, `=`) and on the membrane SYMBOL
  SHIFT + P / L / J.
* **Success:** all of the above, the Dragon unharmed afterwards (`LIST`,
  `PRINT 1+1`). **Note:** anything odd, especially video glitches at a stop
  or a resume, and keys the monitor doesn't take.

## 16. Back to the Next

* **F1**, **NMI + 1**, or **hold RESET for 1 s**: the Next restarts into its
  own core / menu (after writing pending disk changes to the card; if the
  core's helper doesn't answer, after 9 s anyway). **Note:** if it hangs or
  starts something else, or how long it takes with a disk mounted.

## 17. Builds B, C, D

If time allows, repeat steps 1-3 and 7 with build B even if A worked (it
tells us whether B is a safe fallback on this monitor), and steps 1-2 with C
(the diagnostics `BUILD` line must say `STANDALONE`, the ROM CRC E3879310).

## 18. ROMs from the SD card (M5d builds only, not the first test)

Builds from M5d on load the Dragon's ROMs from `machines/dragon/` themselves;
the firmware's `resource=` lines in core.cfg are optional. Media menu: F11.

a. **With the resource lines** (as packaged): start the core. **Success:** it
   starts exactly as in step 1; the menu's last row reads `ROMs  d32.rom +
   ddos10.rom`, rows 20-21 are empty. `DIR` with no disk answers with a
   DragonDOS error (it may take a few seconds), not `?SN ERROR`.
b. **Without them:** on a PC, delete the two `resource=` lines from
   `machines/dragon/core.cfg` (or use a card packaged with `RESOURCES=0`),
   start the core. **Success:** the same Dragon screen, perhaps a fraction of
   a second later; same menu row. **Note:** how long until the picture
   appears, compared with a.
c. **Choose the DOS** (only if `ddos12a.rom` is on the card): menu, Down to
   `ROMs`, Enter: a list `none`, `ddos10.rom`, `ddos12a.rom` (8 KiB files).
   Enter on `ddos12a.rom`. **Success:** the Dragon restarts from its RAM test
   (a cold start: any program is gone), `DIR` works, the row reads `d32.rom +
   ddos12a.rom`. Power off and on (with the resource lines back, as in a):
   the Dragon starts once, directly with DragonDOS 1.2a (no second restart,
   although the firmware loaded ddos10). **Note:** how long until the picture
   appears, compared with a, and any restart (one would mean the card took
   longer than 1.5 s).
d. Choose `none`: the Dragon restarts without DOS; `DIR` gives `?SN ERROR`.
   Choose `ddos10.rom` again to restore.
e. **Missing ROM:** without the resource lines (b), rename `d32.rom` on the
   card (on a PC) and start the core. **Success:** the menu opens by itself:
   `No BASIC ROM in 0:/machines/dragon/`, `d32.rom: missing`; Esc closes it
   (the Dragon screen behind may be garbage), F11 opens it again. Rename the
   file back. **Note:** anything that hangs.

## 18f. Machine change: Dragon 64 and back (package 2 builds)

From package 2 the board runs each machine on its own crystal: Dragon 32 at
2 x 14.31818 MHz (output 50.32 Hz), Dragon 64 at 2 x 14.218 MHz (49.97 Hz).
The clock switches inside the restart that changes the machine, so the
picture has to come back by itself. Needs `d64_1.rom` and `d64_2.rom` in
`machines/dragon/` on the card. Build A, HDMI and then VGA.

a. Menu (F11), Down to `Machine`, Enter. **Success:** the Dragon restarts as
   a Dragon 64 (the row reads `Dragon 64`); the picture goes black or the
   monitor re-syncs for at most a few seconds, then comes back stable, with
   no rolling, tearing or "unsupported". **Note:** how long the picture is
   gone, what the monitor's info button now reports (refresh rate), and
   whether the sound (beep, `SOUND 100,10`) still plays on HDMI and on the
   jack.
b. Enter on `Machine` again: back to a Dragon 32, same checks (the picture
   re-locks; the monitor may report ~50.3 Hz). Repeat a-b three times.
   **Note:** any switch after which the picture stays black or the monitor
   says "no signal"; whether pressing Enter on `Machine` again recovers it.
c. Leave it on Dragon 64, power off and on. **Success:** the core starts once,
   directly as a Dragon 64 (one picture, no second restart). Set it back to
   Dragon 32 afterwards.
d. Build B (HDMI fallback), and with build A the 15 kHz RGB mode (F2, only
   with a SCART TV / 15 kHz monitor): a and b once each. **Success:** as
   above; build B always reports 50 Hz.

## 19. Tandy CoCo core (M7 package, machines/coco)

Start "Tandy CoCo 1/2" from the extra-cores menu (machines/coco/, ROMs
extbas11.rom, bas13.rom, disk11.rom in that folder).
1. HDMI shows 720x480 at 60 Hz (the TV's info: 480p/59.9 Hz); the banner
   reads DISK EXTENDED COLOR BASIC 1.1 and OK.  Photograph it.  If HDMI shows
   nothing, try the CoCo HDMI-FB build (machines/cocofb).
2. VGA: 31 kHz and, after F2, 15.7 kHz RGB (262 lines).
3. Type `PRINT 1+1` (2), and a line using every key (letters, digits,
   `!"#$%&'()*+,-./:;<=>?@`): the characters must match the legends as on the
   Dragon core.  Esc = BREAK, Home = CLEAR.
4. Artefact colours: `PMODE 4,1:PCLS:SCREEN 1,1:LINE(0,0)-(255,191),PSET` and
   `CIRCLE(128,96),60`: diagonal lines show red/blue fringes; the menu row
   "Artefacts" switches off / blue-red / red-blue (photograph each).
5. Disk: menu "New disk" (35 tracks) on drive 1, `DSKINI0`, then
   `10 PRINT"DISK OK"`, `SAVE"HELLO"`, `DIR`, `LOAD"HELLO"`, `RUN`.  Power
   cycle: the disk is remounted and `DIR` still lists HELLO.
6. Tape: tapes/TESTMC.CAS on the Tape slot, `CLOADM`, `EXEC` -> MC LOADED OK.
   Record: "New tape", `CSAVE"A"`; eject; mount it on Tape; `CLOAD"A"`.
7. Cartridge carts/TESTAUTO.ROM starts by itself (keys shown on screen).
8. HDMI sound with `SOUND 100,10`.

## 19a. Becker port and Pi UART (in development; accelerated KS3 with a Pi)

First run the Pi check (GUIDE section 18) and send pi-report.txt.  Then,
only if the report shows how to free the Pi's serial port (and you are happy
to do so until the next Pi reboot):
1. On the Pi: stop what holds the serial port (as the report says), then
   `stty -F /dev/serial0 921600 raw -echo -crtscts; cat /dev/serial0 | od -c`.
2. Dragon core with DragonDOS: menu row "Becker" -> Pi.  In BASIC:
   `POKE &HFF4A,65:POKE &HFF4A,66` -> the Pi shows `A B`.
3. On the Pi, in a second shell: `printf Z > /dev/serial0`.  In BASIC:
   `?PEEK(&HFF49)` -> 2, `?PEEK(&HFF4A)` -> 90, `?PEEK(&HFF49)` -> 0.
4. Menu row "Becker" -> off: `?PEEK(&HFF49)` no longer reads 0 or 2 (the
   port is gone; DragonDOS works as before).
CoCo core: the same with RS-DOS at &HFF42 (data) and &HFF41 (status).

## Summary to send back

1. Firmware version, how the core was started, builds used.
2. The PASS/FAIL list with notes, monitor/keyboard/joystick models.
3. Photos: diagnostics screen (at least one per build), BASIC screen,
   graphics screens, anything that failed.
