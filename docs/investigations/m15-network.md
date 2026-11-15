# Investigation: M15 networking via the ESP8266

15 Nov 2026 (research thread; Phoebus's idea). Docs only: nothing here was
simulated.

Short answer:
- **Use DriveWire over the Becker port as the Dragon-side interface, not
  the ACIA.** XRoar has a Becker port on the DragonDOS cartridge
  ($FF49 status, $FF4A data), NitrOS-9 has the DriveWire modules (`rbdw`,
  `dwio` with `BECKER`, `scdwv` virtual serial, `clock2_dw`), and it works on
  the Dragon 32 too (no ACIA there). The helper is the DriveWire server: disk
  images from the SD card, and virtual serial channels relayed to TCP through
  the ESP's AT firmware.
- **The ACIA <-> ESP path is for terminal software on the Dragon 64 only.**
  It needs a working 6551 (M14 option C, ~15-25 h; XRoar has only a stub)
  plus modem emulation in the helper. Worth it later, for OS-9 /t1 and BASIC
  terminal programs.
- **The 6809 does no TCP/TLS/HTTP itself.** Text services (telnet BBSes,
  simple text feeds, file fetch to the SD card) fit the Dragon's memory and
  speed. TLS only through the Pi (the ESP's TLS in AT firmware is weak and
  memory-starved).
- **Effort:** Becker port + helper DriveWire disk server ~25-35 h (shared
  with M17/M18); DriveWire virtual channels -> ESP TCP ~20-30 h more;
  ACIA -> ESP terminal path ~25-40 h (with M14's 6551).
- **Recommendation:** after M17 streaming, build the Becker port and the
  helper DriveWire server (disks first), then the network channels. Leave
  the ACIA path and anything TLS for later or for the Pi (M8).

## 1. Hardware we have

- **ESP8266** on its own UART: `esp_tx_o`, `esp_rx_i`, `esp_cts_n_o`,
  `esp_rtr_n_i` (flow control is wired from issue 4 on; Next core changelog
  3.02.00), plus GPIO0/GPIO2. `rtl/board/ks3_top.v` holds them idle today.
  The Next ships it with Espressif's AT firmware; on KS2 the module is
  soldered on and a failed update can brick it
  ([retrocombs quick start](https://retrocombs.com/zx-spectrum-next-quick-start)),
  so **we don't reflash it**: we use the stock AT command set
  ([Espressif ESP8266 AT instruction set](https://docs.espressif.com/projects/esp-at/en/release-v2.1.0.0_esp8266/AT_Command_Set/Basic_AT_Commands.html):
  `AT+CWJAP` join, `AT+CIPSTART` TCP/UDP/SSL, `AT+CIPMODE=1` transparent
  mode, `AT+UART_CUR` baud), 2.4 GHz only.
- **Pi Zero** (accelerated models only): UART on `accel_io` 14/15, and the
  planned M8 SPI block protocol.
- **Board UART:** none yet; one module (~150 LUT, docs/investigations/
  next-components.md) serves the ESP, the Pi UART and the joystick route
  (M14).

## 2. Dragon side: what fits

- **Speed:** 0.89 MHz at 1x. A polled Becker read is about 15-20 cycles per
  byte, so a 256-byte DriveWire sector moves in a few ms (tens of KB/s),
  and turbo makes it faster: Becker polling is CPU work, and the core only
  drops to 1x for the FDC and the cassette. A 6551 at 19200 baud moves
  1.9 KB/s, which is fine for text.
- **Memory:** Dragon 32 BASIC has ~24 KB free with a DOS, the D64 more in
  64K mode; NitrOS-9 Level 1 on a D64 leaves room for a terminal and
  `scdwv` windows. That is enough for telnet-style text and small file
  transfers. A web browser, TLS or HTML rendering is not realistic: one TLS
  handshake (RSA/ECC) would take minutes and more RAM than the machine has.
- **So the split is:** the Dragon sends simple requests (connect host:port,
  send/receive bytes, fetch URL to file, mount image) over a byte or block
  protocol; the helper, ESP or Pi does TCP, DNS and (on the Pi) TLS/HTTP.

## 3. Options

### A. DriveWire over the Becker port, helper as server (recommended)

- **Core:** a Becker port in the DragonDOS cartridge decode, exactly as XRoar
  1.12.1 `dragondos.c`: with it on, reads of $FF49 = status (bit 1: byte
  waiting), $FF4A = data; writes to $FF4A send; only $FF48 still reaches the
  latch. Two small FIFOs to the helper. A menu option, off by default, so
  every gate stays as it is. RS-DOS (CoCo) uses $FF41/$FF42, as XRoar's
  `becker` profile does. **4-6 h** with a sim test where the testbench plays
  the server.
- **Helper:** a DriveWire 4 server
  ([spec](https://github.com/boisy/DriveWire/wiki/DriveWire-Specification)):
  OP_INIT/OP_DWINIT, OP_READEX/OP_WRITE (256-byte sectors, 24-bit LSN,
  16-bit checksum), OP_TIME (Next RTC), OP_NAMEOBJ_MOUNT; drives = image
  files on the SD card (the M17 slot cache). **15-25 h.**
- **NitrOS-9:** the DriveWire modules assemble for any 6809 port;
  `dwread_becker.asm` takes `BECKBASE` ($FF41 default; $FF49 for the
  Dragon). The current NitrOS-9 tree has no Dragon DriveWire recipe (d64
  bootlists: `ddisk`/`rb1773` only), though D64 DriveWire builds were made
  in the community ([World of Dragon thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13100):
  in XRoar the Becker port moves to $FF49/$FF4A when a DragonDOS ROM is
  in use). A recipe and a boot test in XRoar with pyDriveWire: **4-8 h**.
- **Network:** DriveWire 4 has 30 virtual serial channels with a
  Hayes-style virtual modem and `tcp connect/listen`. The helper maps a
  channel to an ESP TCP link (`AT+CIPSTART`, `AT+CIPSEND`/`+IPD` framing, up
  to 5 links in multi-connection mode). OS-9 sees `/N1`... through `scdwv`;
  telnet, a BBS client or a simple `wget` to the SD card run on the Dragon.
  **20-30 h** (AT client, link state, flow control, Wi-Fi setup in the menu).
- **Under BASIC:** DriveWire needs a DOS that speaks it. HDB-DOS for the
  Dragon exists (community builds, e.g.
  [this thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=10774)),
  but it is a Microsoft Disk BASIC derivative: users may bring their own,
  we can't ship it. Our own path is NextDOS (M17). Pere's DOSPlus extender
  also drives DriveWire/Becker
  ([thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13970)).
- **XRoar:** fully supported (`-becker`, `-becker-ip`, `-becker-port`), so
  everything Dragon-side can be run in XRoar against pyDriveWire. Reply
  timing is real time in both (TCP there, helper here), so programs poll.

### B. ACIA (6551) <-> ESP AT firmware (Dragon 64)

- Needs M14 option C (working 6551 + board UART, ~15-25 h), departing from
  XRoar's stub behind a menu option.
- Raw AT commands are usable from a terminal program, but awkward and
  fragile (echo, `OK`/`ERROR` lines, `+IPD` framing outside transparent
  mode). Better: the helper sits between ACIA and ESP as a modem emulator
  (`ATDT host:port`, `+++`, `ATH`, as WiModem/Zimodem do) and runs the
  transparent link. **+10-15 h.**
- Baud: the Dragon side runs at its 6551 rate (<= 19200); the ESP link at
  115200 with RTR/CTS. Telnet option negotiation (IAC) is filtered in the
  helper.
- Use: OS-9 /t1 (`sc6551dragon`) and Dragon 64 terminal software.

### C. Pi as the network engine (M8)

- The Pi has full Linux: TLS, HTTP, DNS, a real DriveWire server
  (pyDriveWire runs on it). The Becker FIFO could be bridged to the Pi over
  the M8 SPI link or its UART, so the Pi is the DriveWire server instead of
  the helper. Best for TLS/HTTP fetches; needs a fitted Pi and the M8 work.
  Not costed here.

## 4. Shared plumbing

| piece | used by |
|---|---|
| Becker port FIFO (core) | M15 network, M17 NextDOS SD features, M18 DriveWire hard disks |
| helper DriveWire server + SD slot cache | M15, M17, M18 |
| board UART | M14 (Pi, joystick), M15 (ESP), M8 (Pi UART fallback) |
| 6551 model | M14 C, M15 B |

**Risk: helper firmware space.** After the tidy branch the helper firmware
is ~1 KB over its 3 KiB stack guard in 48 KiB BRAM (ROADMAP R v1.0). A
DriveWire server plus an AT client won't fit as is: run them as an SRAM
overlay (as the debug monitor `d32mon.bin` does) or give the helper more
BRAM.

## 5. Effort

| item | hours |
|---|---|
| Becker port in the core + sim test | 4-6 |
| helper DriveWire disk server (+ firmware space work) | 15-25 (+4-8) |
| NitrOS-9 Dragon DriveWire recipe, XRoar boot test | 4-8 |
| DriveWire virtual channels -> ESP TCP, Wi-Fi menu | 20-30 |
| ACIA path: 6551 + board UART (M14 C) + modem emulation | 25-40 |
| **A total (disk + network)** | **~45-75** |

## 6. Recommendation (opinion)

1. Build the **Becker port and the helper DriveWire disk server** right after
   M17 streaming (~25-35 h). It is XRoar-supported, works on both Dragons
   and the CoCo, and gives M18 hard disks too.
2. Then the **DriveWire network channels through the ESP** (~20-30 h): OS-9
   telnet/BBS and file fetches. This is where M15 delivers what Phoebus
   suggested.
3. **ACIA -> ESP later**, only if Dragon 64 terminal software is wanted.
4. **TLS/HTTP only via the Pi** (M8); don't build TLS on the ESP or the helper.
