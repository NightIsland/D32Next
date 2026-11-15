# Investigation: M14 serial (and printing) out of the Next

15 Nov 2026 (research thread). Docs only: nothing here was simulated.

Short answer:
- **The KS3's USB ports are not the Next's.** The rear USB openings belong to
  the optional Raspberry Pi Zero accelerator (its micro-USB ports); the
  quick-start card marks them "don't plug USB peripherals in"
  ([retrocombs quick start](https://retrocombs.com/zx-spectrum-next-quick-start)).
  The FPGA has no USB pins at all (`rtl/board/ks3.xdc`). USB serial out of
  the Next therefore always goes through the Pi.
- **The FPGA does have three UART routes:** the ESP8266 (`esp_tx_o`,
  `esp_rx_i`, RTR/CTS), the Pi's UART pins (GPIO14/15 on `accel_io`), and
  the joystick ports, which the Next core can switch to a UART (output on
  pin 7, input on pin 9, up to 2 Mbps; Next core changelog 3.01.04-3.01.10).
  All are logic level, not RS-232.
- **Printing is the cheap win, and it isn't serial.** Dragon printers were
  parallel, on the PIA printer port, and XRoar emulates exactly that, to a
  file or a pipe (`-lp-file`, `-lp-pipe`). A "printer to a text file on the
  SD card" costs ~8-12 h and is XRoar-exact.
- **A working Dragon 64 6551 departs from our reference.** XRoar's MOS6551
  is "completely non-functional" (`mos6551.c`; our core copies that stub,
  `dragon_core.v` "MOS6551 ACIA"), and its manual says the D64 serial port is
  "not yet emulated". A real 6551 model is worth building only as M15's
  path to the ESP. The Pi and joystick routes are small extras on top.
- **Recommendation:** do the SD printer file after v1.0. Build the 6551 with
  M15, behind a menu option that defaults to XRoar's stub. Skip physical
  printers unless someone asks.

## 1. What the connectors connect to

| connector | connects to | usable for Dragon serial? |
|---|---|---|
| rear USB openings (KS3 case) | the Pi Zero accelerator's micro-USB ports (one data/OTG, one power), only when a Pi Zero is fitted | only via the Pi: Linux USB gadget serial (the PC sees a COM port) or USB host for a USB-serial adaptor or a USB printer |
| Pi accelerator header (`accel_io[27:0]`) | Pi GPIO; GPIO14/15 are the Pi's UART | yes: FPGA UART <-> Pi UART (the Next core routes its second UART there) |
| ESP8266 module | `esp_tx_o`/`esp_rx_i` + `esp_cts_n_o`/`esp_rtr_n_i` (`ks3_top.v` drives them idle today) | yes: M15 |
| joystick ports | `joyp1..9`; `joyp7_o` is an output (Sega select), `joyp9_i` an input | yes, Next-style "UART on joystick": pin 7 TX, pin 9 RX, logic level; a MAX3232 lead makes it RS-232; that port then can't take a joystick |
| expansion edge connector | Spectrum bus | no (needs custom hardware) |
| PS/2, EAR/MIC, VGA, HDMI, audio | — | no |

Not confirmed on the user's board: whether a Pi Zero is fitted (only the
"+ Accelerator"/accelerated models have one), and the exact case openings.
The [Wikipedia model list](https://en.wikipedia.org/wiki/ZX_Spectrum_Next)
gives 4 MB RAM, RTC and Wi-Fi on every KS3 model, and the Pi only on the
accelerated ones. The quick-start article says Pi Zero or Zero W, not the
Zero 2 W.

## 2. What the Dragons have

- **Parallel printer port** (Dragon 32 and 64): data on PIA0 port B (shared
  with the keyboard columns), STROBE on PIA1 PA1, BUSY into PIA1 PB0, ACK into
  PIA1 CA1. XRoar 1.12.1 (`dragon/dragon.c`, `printer.c`): a rising STROBE
  writes the PIA0 PB byte to the stream and pulses ACK low for 7 us; BUSY is 1
  while no stream is open. BASIC's LLIST and PRINT #-2 use it.
- **MOS6551 ACIA** (Dragon 64 only) at $FF04-$FF07, 1.8432 MHz crystal (50 to
  19200 baud from the internal rate generator). OS-9 uses it as /t1
  (NitrOS-9 `level1/d64/modules/sc6551dragon.asm`); HDB-DOS has a DriveWire
  flavour for it (ToolShed `hdbdw3dg`, 6551 at $FF04). XRoar: stub only.
- **CoCo 1/2:** the bit-banger serial port on the PIA. XRoar emulates only a
  ROM intercept for printing, so we would have no reference. Not costed.

## 3. Options

### A. Printer to a file on the SD card (XRoar `-lp-file`)
- Core: on a rising PIA1 PA1, push the PIA0 PB byte into a small ring (the
  tape recorder already has a ring-in-SRAM pattern, pages 0-2) and pulse CA1
  as XRoar does; BUSY low while the helper has a printer file open, high
  (as today: no printer) otherwise.
- Helper: a menu row "Printer: off / file", appending to e.g.
  `1:/dragon/printer.txt`, flushed after 2 s idle and before a reboot (same
  rules as disk write-back). Turned off by default, so every gate is unchanged.
- Test: a sim/system run of `LLIST` against XRoar with `-lp-file`, comparing
  the bytes and the bus trace.
- **8-12 h.** Works on D32 and D64. Useful today: program listings and
  printed output end up as files on the PC.

### B. Printing to a real printer
- No parallel port on the Next. Through the Pi: text from A sent to CUPS (USB
  printer on the Pi's OTG port, or a network printer if the Pi has Wi-Fi).
  Needs M8 (Pi transport) and Pi-side software. **~10-20 h on top of A + M8.**
  Few users, and Dragon printer control codes (Epson-ish, Tandy) would need
  filtering.

### C. A working 6551 routed to a real UART
- RTL: a 6551 from the datasheet (transmit/receive shift timing at the
  programmed baud, TDRE/RDRF/overrun/framing, IRQ, DCD/DSR/CTS modem lines,
  echo modes), plus one board UART (~150 LUT, docs/investigations/
  next-components.md). The board UART can run faster than the Dragon's
  rate (115200 to the ESP); a FIFO and the 6551's own bit timing keep the
  Dragon's view at its programmed baud. **15-25 h** with tests. No XRoar
  reference: tests from the datasheet and from real software (OS-9 /t1, a
  BASIC terminal loop).
- A menu row "Serial: off (XRoar) / ESP / Pi / joystick 2": off keeps today's
  stub exactly, so the reference rule holds by default.
- Routes:
  - ESP: M15's whole point (terminal, telnet, DriveWire to a server).
  - Pi UART: **+3-5 h** FPGA side. With `g_serial` on the Pi, the PC sees a
    USB serial port on the Pi's data socket; Pi image work not costed.
  - Joystick pin 7/9: **+2-3 h**; needs a level-shifter lead for RS-232.

## 4. Is it worth it?

- **A yes:** small, XRoar-exact, useful on both Dragons, no extra hardware.
- **C only as part of M15.** On its own, RS-232 from a Dragon 64 to a PC has
  little audience in 2026. As the ESP link it gives OS-9 terminals and
  networking. Once C exists, the Pi and joystick routes are cheap.
- **B no**, unless users ask: it needs a Pi, M8 and printer filtering.

## 5. Recommendation (opinion)

1. After v1.0: **printer to SD file** (A, ~8-12 h), off by default.
2. With M15: **6551 model + board UART** (C, ~15-25 h), default "off
   (XRoar)"; add the joystick route (+2-3 h) and, after M8, the Pi route
   (+3-5 h).
3. Don't build B. Revisit if people ask for real printing.
