# M9.2 — MMU + 2 MB for OS-9 Level 2 (investigation, 29 Oct 2026)

Branch `inv`. References are XRoar 1.12.1 (`/home/claude/ref/xroar-1.12.1/src`)
and our RTL at 022e749. No RTL was changed.

## Summary / recommendation

* Build **MOOH semantics (XRoar `mooh.c`) with all 8 bits of the page
  registers kept**: 256 x 8K = 2 MB in KS3 SRAM, as the user decided. Add it as
  glue in `dragon_core` (a machine option, not a cartridge), with one new SRAM
  port for CPU cycles. The SAM, VDG, CPU and internal 64K BRAM stay as they are.
* XRoar 1.12.1 also has a **2 MB GIME-style MMU: iMMUnity** (`dragon/immunity.c`,
  Jim Brain, "initial support" in 1.11, `-machine-opt immunity` or `-ram 2048`).
  It has full 8-bit page registers, 21-bit SRAM and `$FF90/$FF91` readable, so
  it is a ready-made 2 MB reference. Its bus semantics differ from MOOH's in
  ways that are visible on the bus trace (see the table). Pick one per build.
  Recommendation: MOOH-8 first, because a NitrOS-9 Level 2 port for MOOH exists.
  Keep iMMUnity as an option if its NitrOS-9 support turns out to be the better
  one (to check).
* Cycle exactness is kept: in both models the SAM still runs every cycle, and
  for MOOH it sees the CPU's logical address. A fixed-priority SRAM read takes
  at most ~11 clk_sys, and the shortest CPU cycle (8 ticks) has 15 clks before
  `e_fall`.
* **SRAM budget is the real constraint**: 2 MB is half the KS3 SRAM, and drives
  1-4 use pages 72-255 (2.9 MB) today. With the MMU on, the drives must shrink
  (proposal below).
* Effort: **~12-16 agent-hours** for the MMU, the tests and the MOOH-8 XRoar
  reference. **+8-12 h** if NitrOS-9 has to boot from SD through a 65SPI/B, i.e.
  the MOOH build has no DragonDOS floppy driver (to check). LUT cost
  ~200-300, FF ~200, BRAM 0.

## 1. What XRoar models

### MOOH (`mooh.c`, Tormod Volden), a cartridge
| item | XRoar | ref |
|---|---|---|
| size | 64 x 8K = 512K, `TASK_MASK 0x3F` (6-bit registers, writes masked, reads return 6 bits) | mooh.c:42-43, 333-334, 407-408 |
| registers | `$FFA0-$FFA7` task 0, `$FFA8-$FFAF` task 1 (R/W); `$FF90` W: b6 MMU enable, b3 CRM enable; `$FF91` W: b0 task. `$FF90/91` reads not implemented ("not in MOOH fw 1"), so they return the open bus | 333-341, 409-413 |
| reset (hard and soft) | MMU off, CRM off, task 0, **all 16 registers = $3F**; ext RAM random on hard reset only | 285-308 |
| mapped range | MMU on: `A < $FF00`, plus `$FFF0-$FFFF` when CRM is on. `$FF00-$FFEF` is never mapped (I/O, SAM) | 342, 414 |
| block $3F | for `$0000-$DFFF`, **bank $3F = "not mapped"**: the access falls through to the motherboard (internal RAM / BASIC ROM / cart ROM, as the SAM decodes the logical address). In segment 7 (`$E000-$FEFF`) $3F is external RAM | 359, 431 |
| constant page (CRM) | `$FE00-$FEFF` -> ext block $3F offset `$1F00-$1FFF` (A8 forced high); `$FFF0-$FFFF` -> block $3F offset `$1FF0-$1FFF`, so the vectors are the top of the constant page (`$FEF0-$FEFF`) | 347-353, 419-426 |
| ROM | 8K/16K banks of the cart flash at `$C000-$FEFF` (R2) via `rom_conf` at `$FF64` (W, 5 bits; bit 4 locks it until reset). Only seen where the MMU leaves the access to the motherboard | 322-328, 391-392 |
| other I/O | 65SPI/B (SD card) `$FF6C-$FF6F`; optional Becker port on P2; CRT9128 stub | 330, 394-405, 365-374 |
| how it overrides | `cart->read/write` is called first in every cycle and sets `EXTMEM` (`dragon.c:1090-1097`). The internal read is then skipped. **But the internal RAM write still happens**: `dragon_cpu_cycle` writes RAM whenever the SAM drives nWE, whatever EXTMEM says (dragon.c:1110-1115). So every CPU write to a RAM address also lands in the 64K motherboard RAM at the *logical* address, which is also what the VDG shows | dragon.c:1079-1116 |
| SAM | sees the logical address, so cycle lengths and `S` are those of the logical address | dragon.c:1068 |

### iMMUnity (`dragon/immunity.c`), a CPU interposer (2 MB)
| item | XRoar | ref |
|---|---|---|
| size, regs | 2 MB (`RAM_ORG(21,21,0)`); `$FFA0-$FFAF` 8-bit R/W; `$FF90` init0, `$FF91` init1, both **readable** | 89, 160-177 |
| reset | init0 = $80 (MMU off, CoCo-compatible vectors). The page registers and init1 are *not* reset | 147 |
| mapping | MMU on (init0 b6): `$FFxx` and (init0 b3) `$FExx` are forced to page $3F; else page = `dat[init1&1][A>>13]` | 178-202 |
| motherboard | pages **$38-$3F** (bits 3-5 inverted: $38->0 ... $3F->7) are motherboard RAM: the SAM gets the 16-bit address `(page&7)<<13 \| A&$1FFF` (CoCo 3 style: phys $70000-$7FFFF = the 64K). Exception: the top 512 bytes of page $3F (`$FE00-$FFFF`, not I/O) come from the 2 MB SRAM | 204-218, 247 |
| vectors | `$FFE0-$FFFF` from SRAM when init0 b7 = 0 (`altvec`), else via the SAM (ROM) | 193 |
| SRAM cycles | **the SAM is given a read of $FFFF** (`ignore_sam`): no internal RAM write, and the cycle length is that of $FFFF (matters only at R0/R1 fast rate) | 242-244, 262 |
| bus trace | `immunity_cpu_cycle` replaces `cpu_cycle`, so our xroar-ref patch 0002 (hooked in `cpu_cycle`) would trace nothing: it needs a hook there | dragon.c:462-463 |

### SAMx8 / NX32 (not GIME-like; not candidates)
* `samx8.c`: a SAM replacement. 8 x 16K banks, 2 tasks (`$FFD4/5`), 5-bit page map
  at `$FF30-$FF37` -> 512K, common area, VDG base up to 512K (samx8.c:153, 443-475).
  It is not the CoCo 3 layout, so NitrOS-9 L2 doesn't use it.
* `nx32.c`: 32K banks over `$8000-$FEFF`, selected at `$FFBE/F` (nx32.c:236-280). Level 1 only.

## 2. NitrOS-9: what needs checking (no NitrOS-9 source here)

1. **Which port**: the NitrOS-9 Level 2 MOOH port (Tormod Volden) and its boot
   media. MOOH's own ROM boots from SD via the 65SPI/B (XRoar default ROM
   `sdbdos`, mooh.c:256-260). If the L2 build also has a DragonDOS floppy
   driver, we can boot it from our WD2797. XRoar would then need `-cart mpi` with
   MOOH and DragonDOS in two slots (mpi.c ORs EXTMEM, mpi.c:334). If it is SD
   only, we need 65SPI/B + SD-card emulation (spi65.c 237 + spi_sdcard.c 335 lines).
2. **Memory sizing**: does the L2 kernel/init probe blocks up to 256, or stop at
   the MOOH's 64? Check the MOOH platform defs (block count / DAT constants) and
   the init module's memory fields. Also check how the probe treats block $3F
   ("motherboard" on MOOH). The user's finding (NitrOS-9 uses all 8 register
   bits; MOOH stops at 512K only because its upper 2 bits are dropped and the
   probe wraps) implies no cap, but the build's constants must confirm it.
3. **Constant page and vectors**: confirm the build relies on MOOH's
   `$FE00 -> block $3F +$1F00` (A8 high) mapping, not GIME's `+$1E00`.
4. **iMMUnity**: is there a NitrOS-9 build for it (CoCoMEM Jr)? If so, it is the
   2 MB path XRoar already has.
5. Video: on MOOH the motherboard RAM receives every RAM write at the logical
   address (above), so VDG text/graphics work from any mapping. Check that the
   MOOH port's video driver assumes this.

## 3. Where it sits in our design

```
CPU ADDR/RnW/DOut ──┬─> SAM (unchanged: logical address, cycle length, S, Z for BRAM)
                    └─> MMU glue (dragon_core): page regs 2x8x8 bit, enable/CRM/task,
                        decide ext = map(A) at cycle_start -> ext_cyc, ext_addr[20:0]
                        ext request -> new SRAM port (ks3_board arbiter, top priority)
rd mux:  ext_cyc ? ext_q : (existing S-based mux)          BRAM write: unchanged (MOOH shadow write)
```
* **SAM bypass?** No. MOOH keeps the SAM fully in the loop (logical address),
  so `sam6883.v` is untouched and every existing gate still holds with the MMU
  off. (iMMUnity variant: the glue feeds the SAM `$FFFF`/read for ext cycles and
  the translated address for pages $38-$3F. That is a mux in front of
  `a_bus`/`rnw_bus` (dragon_core.v:284-285).)
* **CPU address path**: map = 3-bit segment + task -> 8-bit register (LUTRAM or
  128 FFs) -> compare with $3F and A ranges, about 4-5 LUT levels after `ADDR`.
  It ends in `ext_cyc`/`ext_addr`, loaded at `cycle_start` (a ce clk), so the
  path is in the multicycle-2 set like `a_cyc` (BOARD.md "Timing"). The
  CPU->`sam.b15` path (79.75 levels) is not lengthened.
* **SRAM arbiter** (ks3_board.v:259-330, sram_ctl.v): a read occupies sram_ctl 4
  clks, a write 6. The CPU request is raised at `cycle_start` (address and write
  data are valid then: `a_cyc`/`dout_cyc` are latched at that point,
  dragon_core.v:286-289). With top priority it waits at most for one access in
  flight, so the read data arrives within **<= 6 + 4 + 1 = 11 clks**. Budget: the
  shortest cycle is 8 ticks = 16 clks and `e_fall` is its last, so 15 clks.
  Slow cycles have 31. The ext write can complete before `e_fall`, which no
  other master can observe. The latency doesn't depend on the data, so
  timing is deterministic.
* **Bandwidth**: at most one CPU access per 16 clks (fast rate) or 32 (slow):
  <= 37 % / 19 % of sram_ctl. With the VIDEO_FB writer+reader (< 50 %) in FB
  builds, fast rate + MMU is near the limit; media/helper latency grows. Normal
  builds: no issue. Under OS-9 the machine runs at slow rate.
* **sim/system**: tb.cpp models the ext port as a 2 MB array with a fixed
  latency. sim/board: the real arbiter, plus a latency assertion
  (ack before `e_fall`).
* **SRAM map** (BOARD.md "SRAM loading"): pages 72-255 hold drives 1-4 (46
  pages each). Proposal: MMU RAM = pages **128-255** (byte 2 MB-4 MB, 256 x 8K
  blocks contiguous). With the MMU enabled, pages 72-127 (56 pages, 896K) are
  left for drives: one 720K image (46 pages) or two 360K images (23 pages
  each). The helper's mount code owns this (fw/media.c `M_SLOTS`). With the
  MMU off the map is unchanged. A 1 MB MMU would keep two 720K drives.
* **Cart ROM**: MOOH's own flash ROM (`rom_conf`, up to 64K) would need 16 BRAM
  tiles. Serve it from SRAM through the same ext port instead (see bram.md;
  the same port can serve BASIC/cart ROM and save 8 tiles).

## 4. Cost

| item | LUT | FF | BRAM | timing |
|---|---|---|---|---|
| page regs (16 x 8) + `$FF90/91` + decode | ~60-100 (LUTRAM or FF) | ~140 | 0 | +4-5 levels on CPU->ext_cyc (multicycle) |
| ext port + rd mux | ~40 | ~40 | 0 | ext_q -> CPU: like ram_q (single cycle, met today) |
| arbiter port + mux | ~60-100 | ~30 | 0 | board clk_sys, 4->5 way mux |
| 65SPI/B + SD emulation (only if needed) | ~300-500 | ~200 | 0-0.5 | — |

## 5. Verification plan

1. **XRoar MOOH at 512K, unchanged**: core option `MMU_BITS=6` (mask 6 bits,
   block $3F rule) vs `xroar -cart mooh`. The bus trace hook is in
   `cpu_cycle`, so it works as-is. The trace shows the CPU's D, which is the ext
   data. A new `tools/cputest`-style generator `tools/mmutest/gen.py` writes a
   cart/ROM that walks every register (R/W, masking), both tasks, enable
   toggling, CRM on/off, `$FExx`/`$FFFx` mapping, block $3F fall-through in each
   segment (RAM and ROM), writes that shadow into motherboard RAM (frames show
   them), all 64 blocks, and IRQs (vectors through CRM). The ext RAM is random
   in XRoar, so tests write before they read. Gate: `make mmu` (bus + frames
   identical).
2. **2 MB**: a test-only xroar-ref patch `0007-xref-mooh-8bit.patch`
   (`MEMPAGES 0x100`, `TASK_MASK 0xFF`, reset value kept at `$3F`, not
   `0xFF & mask`) gives the MOOH-8 reference. Same generator with blocks
   $40-$FF and aliasing checks (block n vs n+64 must differ). Core option
   `MMU_BITS=8`.
3. **NitrOS-9 L2 (needs images from the user)**: boot + `mfree`/`mdir`/a
   multitasking shell vs XRoar, bus trace for N frames: first MOOH 512K, then
   MOOH-8 2 MB (expect 2048K reported, or find the cap of §2.2).
4. sim/board: latency assertion + the ce-check covers the new flops
   (`ext_cyc` etc. in the multicycle set; arbiter flops in `ce_excl`).

## 6. Effort (agent-hours)

| step | h |
|---|---|
| RTL glue + ext port + arbiter + tb model | 4-5 |
| xroar-ref 0007 + mmutest generator + `make mmu` (6 and 8 bit) | 4-5 |
| SRAM map / helper mount changes for the MMU build | 1-2 |
| NitrOS-9 boot comparisons, debugging | 3-4 |
| (if SD boot is needed) 65SPI/B + SPI SD card in RTL, image in SRAM | +8-12 |

## 7. As built (M9.2, branch m9, 7-8 Nov 2026)

* **Core** (`dragon_core.v` "MMU", parameter `MMU` = 1, input `mmu[1:0]`):
  0 = absent (bit- and cycle-exact with master: `make mmu` "off" and every
  existing gate), 1 = MOOH 512K (6-bit registers, stock XRoar `-cart-type
  mooh`), 2 = MOOH with 8-bit registers, 2 MB.  MOOH semantics exactly as §1:
  SAM untouched (logical address), shadow writes to the 64K motherboard RAM,
  block $3F falls through in segments 0-6, CRM at block $3F +$1F00 (A8 high),
  `$FF90/$FF91` write-only (open bus), reset (cold and warm) to $3F / off.
  External accesses use the M5h `xm_*` port, now with `xm_we`/`xm_wdata`;
  the decision and block/offset are registered at `cycle_start` (multicycle
  set), the request goes out in the next clk like a ROM read.
* **SRAM**: 2M = pages 128-255 (`{1, page, offset}`), 512K = pages 224-255.
  Firmware (`M_DRIVES`): 2M leaves drive 1 only (its full 736K slot), 512K
  drives 1-3.  Deviation from §3's "one 720K or two 360K": two 23-page slots
  would let an 80-track format in drive 1 run into drive 2's image (and from
  drive 2 into the MMU RAM), so 2M keeps one full slot.
* **Turbo** (M10.2): an external or MMU-register access is slow (it takes a
  SAM cycle); MMU register writes are never posted; the DEAD1 `$FFFF` copy
  is neither used for nor taken from an external read.  With CRM on, every
  6809 dead cycle (`$FFFF`) is an external read, so it takes a SAM cycle:
  turbo gains little under NitrOS-9 L2 (correct, but slow; a later fast
  path could serve `$FFFF` dead cycles from a copy as DEAD1 does).
* **Board**: helper register 0x40 MMU, taken by the core at its cold reset
  (`c_mmu`); arbiter: ROM port writes.  Menu row "MMU" (none / 512K / 2 MB,
  `mmu=` in d32next.cfg); a change ejects the drives it takes, reloads the
  ROMs and cold-resets.  Not in the standalone build.
* **Not modelled**: MOOH's flash ROM/`$FF64`, 65SPI/B (`$FF6C`), Becker port,
  CRT9128.  So no SD boot (the optional +8-12 h was not started).
* **References** (tools/xroar-ref 0009): `XREF_MOOH8` (MOOH 8-bit/2 MB,
  reset value $3F), `XREF_EXTMEM_SET` (external RAM $FF at the hard reset),
  iMMUnity with upstream 8c7d3751 and a bus-trace hook.  XRoar 1.12.1 note:
  `-ram 2048` on `dragon64` leaves its video (and the XREF RAM dump) without
  motherboard RAM; `-machine-opt immunity` keeps the 64K and is what
  `run.sh --mmu immunity` uses.
* **Still open (§2)**: no NitrOS-9 Level 2 image or NitrOS-9 source is
  available here (ref/os9 and the Mac's Resources/OS-9 hold Level 1 only; no
  network), so the 512K-cap question, the boot medium and the constant-page
  assumption of the L2 port are unchecked, and there is no L2 boot gate.
  With an image: run it on XRoar `-cart mpi` (MOOH + DragonDOS) or iMMUnity
  and compare as `make os9` does.
