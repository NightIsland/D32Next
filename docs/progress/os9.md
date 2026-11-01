# M9.1 agent progress (OS-9 on the Dragon 64) — branch os9

Worktree /home/claude/os9 (from master 07615d7). Don't touch /home/claude/d32next
(master) or /home/claude/m7 (CoCo agent). Gates need `D32_REF=/home/claude/ref`;
roms/ is a symlink to /home/claude/d32next/roms (git-ignored; d64_1.rom is now
84F68BF9). Disk images: $D32_REF/os9 (user's, never commit). Max 2 heavy sims
shared with the M7 agent: run ours one at a time (J=1).

## Resume after interruption
1. `rm -rf sim/*/build` (container restart: -march=native objects).
2. `git log --oneline -3`; read sim/gates/summary.txt (gate run) and
   sim/system/out_os9/*.log (scenario results, one per scenario; `make os9`
   skips scenarios whose log already says PASS; delete a partial one's log).
3. Restart what is missing, e.g.
   `cd sim/system && setsid nohup make J=1 os9 OS9S='nitro b09' > out_os9/run.log 2>&1 &`
   or the gate run `GATES='sim/system:os9 sim/board:os9' setsid nohup sh tools/gates.sh > sim/gates/run.log 2>&1 &`
   (skips gates already PASS).

## Disks ($D32_REF/os9; LSN0 / boot track / module scan)
| file | what | boots |
|---|---|---|
| OS9-1.DSK = OS9-2.DSK (identical) | OS-9 Level One V1.2 (Dragon Data), 40T SS | DragonDOS `BOOT` ("OS" at T0 S3) |
| NITR09.DSK = NITROS64.DSK | NitrOS-9/6809 Level 1 V03.02.05, 32 cols (CO32), 40T DS 360K headerless | `BOOT` |
| NITR0951.DSK = NITR5164.DSK | the same with CO51 (51-column graphics) | `BOOT` |
| BASIC09.DSK | BASIC09 (Dragon Data) application disk, no boot | under OS-9 |
| DYNACALC.DSK | Dynacalc 4.7 for the Dragon 64, no boot | under OS-9 |
| OS9-RMS.DSK | RMS database, no boot | under OS-9 |
| OS9-C-1/-2.DSK | Microware C compiler (cc1, RMA), no boot | under OS-9 |
| OS9-3, OS9-131, OS9-132, OS9-200.DSK | **not OS-9**: Compusense FLEX disks (FLEX boot track, FLEX COPYRIGHT COMPUSENSE) | `BOOT` |
| FLEXV132.DSK | Compusense FLEX 1.2.0 for the Dragon 64 | `BOOT` |
No OS-9 v2.0 disk among them (the Dragon only had V1.2 from Dragon Data).
DragonDOS 1.0 has no `DOS` command; `BOOT` reads T0 S3-18 to $2600, checks "OS".

## Tests
- sim/system `make os9` (OS9S='v12 nitro nitro51 b09 flex'), XRoar -machine
  dragon64 + DragonDOS 1.0 vs RTL: bus, frames (HAZARD mask), disk images.
  Key times found with XRoar so that each command is typed with the screen idle
  (keys typed during OS-9 disk I/O are lost on both: IRQ masked).
  Traces written gzip'd through FIFOs (run.sh --gzip-live): ~1.2 MB/frame raw.
  tracediff now streams frames (memory O(frame)), same output.
- sim/board `make os9` (os9.script): menu mounts OS9-1 as TEST.DSK on drive 1
  (cfg machine=d64), BOOT, TIME, COPY STARTUP X, DIR, idle write-back; card
  image vs XRoar after the same commands; WD2797 accesses. tb: `vbase <hex>`
  (OS-9 screen at $B800), PS/2 '/' and '.'.
- tools/gates_os9.sh (replaced by tools/gates.sh, 1 Nov): every gate + os9, one lane; GFMT=1 added the fmt gates.

## Results
| scenario | frames | cycles | RTL time | result |
|---|---|---|---|---|
| flex | 1700 | 30 249 159 | 869 s | PASS (bus, frames, image unchanged) |
| v12 (old wd2797) | 3160 | 56 213 799 | 1999 s | FAIL at cycle 51 142 716 (status read at a T11 event tick, below); frames + image identical |
| nitro (old wd2797) | 3835 | 68 217 999 | 1664 s | FAIL at cycle 28 844 041 (1 line: status 05 vs 01, TR00 after a chain step to track 0); frames + image identical |
| seek (old wd2797) | 540 | 9 619 719 | | FAIL at cycle 4 182 018 (TR read 09 vs 08): the regression catches bug 1 |
| seek (fixed) | 540 | 9 619 719 | 392 s | PASS |
| v12 (fixed) | 3160 | 56 213 799 | 2078 s | PASS (bus, frames, image written + identical) |
| nitro (fixed) | 3835 | 68 217 999 | 1577 s | PASS (bus, frames, image written + identical) |
| nitro51 (fixed) | 3340 | 59 414 919 | 1432 s | bus + image identical; frames FAIL f396 (52 bytes) = XRoar late GM0 fetch (bug 2 below); PASS with patch 0007 (frames 0-397 re-checked) |
| b09 (fixed) | 2490 | 44 298 519 | 1134 s | PASS (both images unchanged: OS-9 V1.2 + BASIC09 LOAD/run/DIR/MEM/$DIR/BYE) |
| flex (fixed) | 1700 | 30 249 159 | 723 s | PASS |
| sim/board os9 | 2440 | | ~48 min | PASS: card image written back = XRoar's, 44 000 WD2797 accesses = XRoar's |
| gate run 1 | | | | tools/gates_os9.sh 19:25-23:30: sim/system cmp..d64 PASS (summary.txt); fmt FAIL 0 s (FMT=1 leaked into make's FMT list: now GFMT=1); container restart during sim/system os9 (seek, v12, nitro PASS, logs kept) |
| gate run 2 | | | | DONE 01 Nov 08:30: every gate PASS (table below); unit sims re-run once (XROAR leaked into their source-dir variable: gates_os9.sh unsets it for them) |

## Bug 1 (fixed in c7242f4, being verified): event chain visible to a status read
XRoar runs T11 -> V1 -> done (or T11 -> T12 -> T13) zero-time at the event
tick T; wd2797.v ran one chain state per clk, so a CPU status read at T saw
BUSY still set (XRoar 04, RTL 05).  DragonDOS never reads status then (NMI);
OS-9 V1.2's driver polls $FF40 every 320 ticks during a seek.  Fix: state T11
runs V1 / T12+T13 in its own clk (tasks t13, v1).  Regression: os9 `seek`
(mkdisk.py --seekpoll BOOT disk).  Old binary kept in the scratchpad for the
before/after run.

## Gate run (tools/gates_os9.sh GFMT=1, sim/gates/summary.txt)
sim/system: cmp 30 s, m2 61, cart 215, warm 104, ghost 72, cputest 223, tape 912,
dos 1203, media 2443, fmt 10 228, rec 1432, cue 1394, rate 334, d64 1562,
os9 6254 (seek v12 nitro nitro51 b09 flex).  sim/board: lint 3, all 1665, e2e
1897, fmt 5513, rec 1195, roms 1077, os9 2856, ce-mutant 22, synth 277, depth
228.  sim/vdg 58, sim/hdmi 4, sim/pia 49, sim/sam 55.  All PASS.

## State: M9.1 DONE on branch os9 (ready to merge; see ISSUES M9.1 #4 for the
xroar-build rebuild at merge).

## Bug 2 (XRoar artefact, masked): fetches XRoar makes late with a new GM0
See ISSUES M9.1 #4.  xroar-ref patch 0007 tags them HAZARD gm0; built in
$D32_REF/xroar-build-os9 (`build.sh $D32_REF/xroar-1.12.1 $D32_REF/xroar-build-os9`);
gates_os9.sh exported XROAR to it.  Since the merge $D32_REF/xroar-build has 0001-0007
(tools/gates.sh uses it).

## Other changes
- sim/board rom64.script: d64_1.rom CRC 84f68bf9 (XRoar's preferred IC17), crc line e6f290da.

## Pitfalls
- Typing during disk activity drops keys; plan new key scripts with XRoar first
  (screen idle detection: frame hashes), then run the RTL.
- OS-9 V1.2 `/D1/CMDS/BASIC09` from a path gives #207 (memory full) on XRoar
  too; `LOAD` it first.
- XRoar's write-back of a modified DS headerless image adds a JVC header:
  images are compared after len % 256 header bytes.
