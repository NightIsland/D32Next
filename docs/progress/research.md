# research agent progress (M14/M15/M17/M18 write-ups) — branch research

Worktree /home/claude/research (from master 93518ae). Docs only: no sims, no
gates. Never touch /home/claude/d32next or /home/claude/rc1.

## Resume after interruption
1. `git -C /home/claude/research log --oneline -5`: which docs are committed.
2. Check docs/investigations/{m17-nextdos,m14-serial,m15-network,m18-harddisk}.md
   exist and end with a "Recommendation" section (done = committed + complete).
3. Continue with the first one not done (order below), then the ROADMAP
   pointers, then the final report.

## Done
- research notes gathered (sources below)
- m17-nextdos.md
- m14-serial.md
- m15-network.md
- m18-harddisk.md
- ROADMAP pointers (M14, M15, M17; new M18 bullet)

## In progress
- final report

## Next
- nothing (merge is the caller's)

## Facts found (so a resume needn't redo the research)
- KS3 rear "USB" holes = the Pi Zero's micro-USB ports (retrocombs quick
  start); no USB at the FPGA (ks3.xdc has none). Pi UART = accel_io 14/15.
- Next joystick ports have a UART mode (pin 7 out, pin 9 in; up to 2 Mbps;
  zxnext changelog 3.01.04-3.01.10).
- XRoar 1.12.1: D64 6551 "completely non-functional" (we copy that stub);
  Becker port on DragonDOS at $FF49 status/$FF4A data (dragondos.c); Glenside
  IDE cart ($FF50, ide-dragon profile, -load-hd0, zero-time); MOOH/NX32 SD;
  printer: PIA1 PA1 strobe, PIA0 PB data, PIA1 PB0 busy, 7 us ACK (-lp-file).
  No CoCo SDC in XRoar.
- SEBU II (Zydhek 1999) foreword: Jeff Vavasour's CoCo 3 emulator "did have a
  Virtual Hard Drive for use in OS-9" = EmuDisk/VHD ($FF80-$FF86; NitrOS-9
  emudsk.asm, Alan DeKok 1996, personal-use licence).
- HDB-DOS = Disk BASIC derivative (toolshed hdbdos.asm); flavours incl.
  hdbdw3dg (6551 at $FF04), Becker, IDE, SCSI (TC^3, Ken-Ton, LR-Tech,
  Disto 4-N-1/HD-II), SDC. NitrOS-9: rbsuper + llide/llscsi/llcocosdc, rbdw.
- Tandy 26-3145 Hard Disk Controller (1985, OS-9 2.0, Multi-Pak slot 3).
- Local clones (scratchpad, not committed): toolshed, nitros9.

## Pitfalls
- Brief says 2 MB SRAM; KS3 has 4 MB (BOARD.md map pages 0-255).
- cocopedia and colorcomputerarchive often refuse fetches; use the archive's
  PDF names as links only.
