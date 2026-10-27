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
  Each folder has `core.bit` (and an identical `core2.bit`), `core.cfg`,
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
b. The firmware asks for a **cartridge**, a **disk** and a **tape**: press
   SPACE (none) for all three this first time.
   * **Success:** within ~3 s a green screen with
     `(C) 1982 DRAGON DATA LTD`, `16K BASIC INTERPRETER 1.0`,
     `(C) 1982 BY MICROSOFT`, then `OK` and a flashing cursor (the RAM test
     takes ~1 s before the text appears). DragonDOS is in the cartridge slot
     by default, so a DragonDOS line may follow.
   * **On failure:** what the firmware printed (photo), which step of the
     menu failed, any error text. If the core starts but the screen is
     black: go to step 2 (diagnostics) before anything else.
c. If the firmware refuses (e.g. "Only supported on issue 2") or there is
   no extra-cores menu: note the firmware version (shown at boot) and use
   build **C/D** by whatever means you have to load a bitstream (JTAG, the
   firmware's core updater). C/D need no ROM files.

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
  * `LOADER CONFIG 1` (0 with C/D is fine), `CART`, `DOS`, `DISK`, `TAPE`
    flags (1 = loaded/chosen), `ROM CRC32 E3879310` (anything else: the
    ROM in SRAM is wrong or was overwritten), `CART/DOS CRC32`
    (`6DB4B13A` = DragonDOS 1.0; with a cartridge chosen: that cartridge's
    CRC; `00000000` = nothing).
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
* Build B only: by design one frame is shown twice about every 31 s (a tiny
  hitch in moving pictures). Report anything worse: tearing lines, judder
  every second, a picture that jumps.

## 4. Video on VGA (and RGB 15 kHz)

* Connect the VGA monitor. **Success:** the same picture at 31 kHz.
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

## 10. Cartridge

Restart the core (F1 to the Next, start Dragon 32 again) and choose
`carts/TESTAUTO.ROM` at the cartridge question.

* **Success:** the cartridge starts by itself (~2-3 s after the RAM test): a
  cleared screen with a title and a row of graphics blocks; pressing keys
  shows their code. Diagnostics: `CART 1`, `DOS 0`.
* Then with `carts/TESTEXEC.ROM`: BASIC starts normally; `EXEC 49152` prints
  a message and returns to `OK`.
* If you have real Dragon cartridge images (16 KiB; double 8 KiB ones), try
  one and note the result.

## 11. DragonDOS disk

Restart the core, no cartridge, choose `disks/TEST.DSK` as the disk, no tape.

```
DIR
LOAD "HELLO"
RUN
SAVE "NEW"
DIR
```
* **Success:** DIR lists `HELLO.BAS` and `DATA.BIN` and free space; RUN
  prints `LOADED OK 42`; SAVE works and the second DIR also lists `NEW.BAS`.
  Diagnostics: `DOS 1`, `DISK 1`. (Changes stay in the Next's memory only
  and are lost when the core restarts; the file on the SD card is not
  changed.)
* **Note:** error messages (`?IO ERROR`, `?NE ERROR` ...), how long DIR takes,
  photos. Try your own 180 KiB `.DSK`/`.VDK` images too.

## 12. Cassette from the SD card

All builds have the tape player. Restart the core, no cartridge, no disk,
choose `tapes/TEST.CAS` as the tape (DragonDOS stays in the cartridge slot;
that is fine, it sees no disk).

```
CLOAD "HELLO"
RUN
CLOADM "BYTES"
?PEEK(12288),PEEK(12543)
```
* **Success:** `F HELLO`, `OK`; RUN prints `TAPE OK 42`; CLOADM shows
  `F BYTES`, `OK`; the PEEKs print `0 255`. Diagnostics: `TAPE 1`, `DISK 0`.
* Choose **one** of disk and tape: they share the same memory, and with both
  the tape wins. Tapes larger than 192 KiB don't fit (the diagnostics ROM CRC
  or `CONFIG` would then be wrong).
* The tape plays only while the Dragon's motor relay is on, from the start
  of the file each time the core starts. A Dragon reset keeps the tape
  position (as a real recorder); to rewind, restart the core (F1, start
  Dragon 32 again).
* **Note:** where it stops (no `F HELLO` = file not found; `?IO ERROR`).

## 13. Cassette through EAR / MIC (optional)

* EAR: play a Dragon tape (or a WAV of one) into the EAR socket, type
  `CLOAD` (or `CLOADM`). The diagnostics screen's `EAR` / `CAS IN` bits
  flicker while audio plays; `MOTOR` is 1 while the Dragon waits for tape.
  **Success:** `F name`, `OK`, the program runs. **Note:** volume needed,
  whether it loads at all, at which point it fails.
* MIC: `CSAVE "T"` with a recorder on MIC, then CLOAD it back through EAR
  (or check the recording in Audacity: a 1200/2400 Hz square wave).

## 14. Reset

* **RESET button short press**, **F4**, **F12**, **NMI + 4**: Dragon reset.
  **Success:** back to `OK` quickly **without** the RAM test, and `LIST`
  still shows your program (warm start, as a real Dragon's reset button).
* **Note:** anything that isn't a clean warm start (garbage, the program
  gone, a cold start).

## 15. Back to the Next

* **F1**, **NMI + 1**, or **hold RESET for 1 s**: the Next restarts into its
  own core / menu. **Note:** if it hangs or starts something else.

## 16. Builds B, C, D

If time allows, repeat steps 1-3 and 7 with build B even if A worked (it
tells us whether B is a safe fallback on this monitor), and steps 1-2 with C
(the diagnostics `BUILD` line must say `STANDALONE`, the ROM CRC E3879310).

## Summary to send back

1. Firmware version, how the core was started, builds used.
2. The PASS/FAIL list with notes, monitor/keyboard/joystick models.
3. Photos: diagnostics screen (at least one per build), BASIC screen,
   graphics screens, anything that failed.
