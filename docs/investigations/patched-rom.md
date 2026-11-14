# M10.4 — turbo-only patched BASIC ROM, applied at load time (investigation, 14 Nov 2026)

Branch `m104` (from master de113d8). Question (user, 7 Nov): can the FP
multiply patch be applied when the core loads (the helper already loads the
ROMs from the card into SRAM), keeping both copies and switching with turbo,
instead of patching at package time? No RTL or firmware was changed; the
patch was prototyped in XRoar with patched ROM copies kept in the session
scratchpad (no ROM bytes are in this repo or this note).

## Summary / recommendation

* **Yes: patch at load time, keep both copies, switch in hardware.** The
  helper reads `fastfp.pat` from `0:/machines/<family>/`, checks the CRC-32
  of the ROM it has just loaded, copies the ROM page to a spare SRAM page,
  applies the patch's bytes and checks the result's CRC. The core reads ROM 0
  from the patched page while the turbo *setting* is above 1x, and from the
  original page otherwise. A machine reset with turbo at 1x never sees the
  patched copy, so 1x stays bit-identical to XRoar (every gate runs at 1x).
* **The swap must not happen at an arbitrary moment.** The patched code is a
  different layout of the same ROM addresses: swapping it while a multiply is
  running (PC or a return address inside the patched range, also under an
  IRQ) crashes BASIC. In `fp`, 60 % of the time is inside the multiply, so a
  swap on the menu change itself would usually hit it. The core swaps only at
  a **safe point**: the first opcode fetch at the BASIC statement-dispatch
  loop (an address given by the patch file, per ROM), or a cold reset. No FP
  routine is ever active there. The latency is one BASIC statement.
* **The ROM cache must be cleared at the swap.** The M10.2 cache (`xm_tc`, 32K
  x {valid, byte}, one write port) holds bytes of whichever copy filled it.
  Reuse the cold-reset clear (32768 clks = 1.15 ms with the CPU held) at the
  swap. 0 BRAM. The other option is +1 tag bit, which needs +1 RAMB36.
* **Gain (measured, XRoar, Dragon 32 BASIC, 1x cycles between markers):**

  | variant | patch | fp | arith |
  |---|---|---|---|
  | ROM | - | 3,213,731 | 2,143,165 |
  | in place, ROM's caller kept (**recommended**, all three ROMs) | 94 B at $9279-$92D6 | 2,003,428 (**x1.60**) | 2,097,165 (x1.022) |
  | in place, looped caller | 85 B | 2,103,197 (x1.53) | 2,120,465 (x1.011) |
  | D32 only: unrolled step in the free area $BE80 | 3 + 66 B | 1,848,287 (**x1.74**) | 2,088,465 (x1.026) |

  hotspot-jit.md estimated x1.9 for a fully unrolled 16-MUL multiply. That
  routine needs ~200 bytes, and only the Dragon 32 ROM has that much free
  space (371 bytes of $00 at $BE7F-$BFF1). The other workloads (for, print,
  str, gfx, sort) do 0-3 % multiplies, so they gain 0-1 %. On top of 16x turbo,
  fp goes from 15.85x to ~25x (in place) or ~27x (D32 unrolled), *if* the ratio
  holds in turbo; to measure in sim/system (phase 3).
* **Results are bit-identical** by construction (proof below) and by test.
  Only timing differs, and only while turbo is on.
* **Cost:** RTL ~30-40 LUT, ~25 FF, 0 BRAM, plus one spare SRAM page.
  Firmware ~300-400 bytes of code. The 4 KiB stack guard has 8 bytes left, so
  phase 1 lowers the guard first (measured high-water 936 B, below).
  Effort ~10-14 agent-hours in total.
* **Package-time patching** (a tools script writes a patched ROM file) saves
  only the firmware patcher. It still needs the same RTL switch and two ROM
  files on the card. Otherwise the patched ROM also runs at 1x and 1x is no
  longer XRoar-exact. It also puts a ROM-derived file on the user's card that
  they had to make on a PC. Not recommended, except as the tool that *builds*
  `fastfp.pat` from our assembler source (below).

## 1. Where the ROMs live at run time

* SRAM pages (16 KiB; fw/media.c map, docs/BOARD.md): page 12 = BASIC (D32
  `d32.rom`; D64 IC17 `d64_1.rom`; CoCo `extbas11.rom` + `bas13.rom` as one
  16 KiB page), page 13 = DOS (8 KiB), page 15 = D64 IC18 `d64_2.rom`. Pages
  16, 18 and 21 are used by the Next firmware while it loads. 17, 19 and 20
  are free after that (distro-26.11.md 5.). Only even 256 KiB blocks survive a
  core reboot, but the helper re-creates the patched page at every load, so
  that does not matter. **Patched copy: page 19** (one page covers D32, D64
  IC17 and the CoCo page). The 4 MiB SRAM has room for any number of copies.
  The space is not the limit.
* The core runs the ROMs in place from SRAM (XROM = 1, M5h). Each ROM/cart
  read of a SAM cycle goes out on `xm_*` with
  `xm_addr = {rom_hi ? xm_rom1 : xm_rom0, a[13:0]}`, and ks3_board ties
  `xm_rom0 = ROM_PAGE`. **The switch is a 7-bit mux on that page number**
  (`!rom_hi && fp_on ? PATCH_PAGE : ROM_PAGE`). It sits in the xm request
  register, not in the CPU path.
* The M10.2 ROM cache `xm_tc[a[14:0]]` (8 RAMB36, one write port with a muxed
  address, cleared during a cold reset through `rclr_a`) is read every clk in
  turbo. It is filled by every ROM read of a SAM cycle that carries the CPU's
  access (`xm_tf`: only `!rom_hi`, so D64 ROM 1 is never cached). After a swap
  its entries for the patched range are stale, so it is cleared then (section 2).
* **Overlay vs whole copy:** a small address-range overlay (remap only
  $9279-$92D8 to the patched page) costs the same mux plus a range compare,
  and it saves nothing: SRAM is plentiful, and a whole-page copy needs no
  per-ROM ranges in the RTL. **Whole page, switched as one.** The patch
  *file* is still an overlay (only our bytes), so the firmware writes a full
  copy and then ~100 bytes.
* **Dragon 64:** 32K mode (IC17) is patched like the D32 (same routine at the
  same addresses; only 39 free bytes, so the in-place variant). **64K mode runs
  BASIC from a RAM copy of IC18** (made by the ROM at the switch to 64K mode).
  The page mux affects only ROM 0, so IC18 and its RAM copy stay original: no
  gain in 64K mode, and no risk. Patching IC18 would leave a patched RAM copy
  running after turbo goes back to 1x. Not done.
* **CoCo:** the multiply is in Colour BASIC 1.3 (`bas13.rom`, $BAD0-$BB2E,
  same Microsoft code; its zero-byte test is a 2-byte BEQ, which leaves 2 more
  bytes). Extended BASIC 1.1 has no multiply and no free space. In-place
  variant. A program that copies the ROM to RAM (64K mode) while turbo is on
  takes the patched code with it. The results stay identical, only the timing
  at 1x differs (document it).

## 2. Turbo on/off while a program runs

* Turbo changes in the menu (core paused, `HW_TURBO`). The core also drops
  to 1x on its own for tape/disk (`tw`). The patch follows the **menu
  setting** (`turbo[2:0] != 0`), not `tw`: auto-1x during I/O keeps the
  patched code, which is harmless there.
* Not safe: swapping at the menu change, or at any instruction boundary.
  Patched and original code have different instruction boundaries and return
  addresses in $9279-$92D8. The byte step is BSR'd from the caller and calls
  $91E0. An IRQ taken inside the multiply returns into it with RTI. Pausing
  the CPU does not help, because the danger is on the stack, not only in PC.
* **Safe point = the opcode fetch at the statement-dispatch loop**: the
  interpreter's main loop, between statements. Every FP routine is called from
  inside a statement (EVAL), and none of them runs a statement. Errors inside
  the FP code (?OV, ?/0) reset the stack before they get back there. Dragon
  and CoCo BASIC have no ON-interrupt statements. A machine-code program
  (EXEC/USR) does not pass the loop until it returns. So at that fetch no FP
  routine is on the stack. RTL: `want = fp_ok && turbo != 0`; on
  `want != fp_on` and (LIC, next fetch address == `fp_safe`) or a cold reset:
  hold the CPU, clear the cache with the existing `rclr_a` sweep (1.15 ms),
  set `fp_on = want`, release. `fp_safe` (16 bits) and `fp_ok` come from a
  media register written by the helper. The address is per ROM, in the patch
  file. Phase 2 finds it in the profiles (the interpreter group $8000-$90FF)
  and proves it: in every XRoar run, no return address into the patched range
  is on the stack at that fetch.
* Latency: one statement while a program runs; at once at the prompt (the
  prompt also passes the dispatch loop for each command). A program that sits
  in a machine-code routine keeps the old state until it returns to BASIC.
* **XRoar equivalence:** with turbo at 1x from reset, `fp_on` stays 0 and
  the machine is exactly today's (all gates). Turbo itself is not
  cycle-exact, so in turbo the claim is that results are bit-identical,
  proved below. After turbo goes from on to off mid-program, the patched code
  runs until the next statement, which is at most one statement of fast
  multiplies at 1x.

## 3. Bit-exactness of the MUL multiply

The ROM multiplies the FPA0 mantissa (B = $50-$53) by the FPA1 mantissa
(M = $5D-$60), one multiplier byte at a time from $53 to $50, into a 40-bit
accumulator ($13-$16 plus the sub-byte $63). Each nonzero byte b runs 8 steps
of acc = (acc + bit * M<<8) >> 1, and the bits shifted out of $63 are lost.
The floors nest (floor(floor(x/2) + y)/2 = floor((x + 2y)/4) for an integer
y), so one byte step is exactly **acc = (acc >> 8) + b * M**. That is what
the patch computes with 4 MULs (the hi byte is at most $FE01 + $FF + $FF, so
it does not overflow). A zero byte still goes to the ROM's own shift at
$91E0, which also shifts the fill byte $5B into $13. The MSB call still skips
the zero test, as the ROM does. Every byte the ROM writes ($13-$16, $63,
$AB-$AE) gets the same value. The registers differ only where the ROM
overwrites them anyway (X by $93B6, B by $9165), and the stack goes 1 byte
deeper (PSHS B).

Test (XRoar, `win.sh` in the scratchpad): products of random operands over
10^-10..10^10 times ±2^-20..2^20 (many zero mantissa bytes), x(1+1/256),
squares, SIN*SQR and small integers. Each product's 5 bytes are written to
a mailbox address ($05FE) and the sequences of all variants are compared:
**500 products (2,500 bytes): identical for the ROM, in-place and unrolled
variants** (the whole program also runs 1.20x / 1.23x faster). Phase 2 replaces this with the exhaustive form used for
M10.2: a 6809 harness ROM that runs the ROM routine and the patch on millions
of operand pairs in XRoar, including random $5B values, and compares every
byte above.

The in-place routine (prototype; the patch source is our own code, GPLv3):

```
        ; $9279: the ROM's unrolled caller, with the clear shortened to
        ; CLRA/CLRB/STD <$13/STD <$15 (4 bytes saved); BSRs to byte/nz
byte    lbeq $91e0          ; zero byte: the ROM's shift (fills $13 from $5B)
nz      pshs b              ; b
        lda <$60            ; m3
        mul
        addb <$16
        stb <$63            ; new sub-byte
        adca #0
        ldx #$5f
bl      sta -$49,x          ; carry kept in the byte it ends up next to
        lda ,x              ; m2, m1, m0
        ldb ,s
        mul
        addb -$4a,x         ; old acc byte
        adca #0
        addb -$49,x         ; carry in
        adca #0
        stb -$49,x
        leax -1,x
        cmpx #$5c
        bne bl
        sta <$13
        puls b,pc
```

## 4. Patch file

`0:/machines/dragon/fastfp.pat`, `0:/machines/coco/fastfp.pat` (next to the
ROMs, ROM_DIR). It holds only our bytes, so it can ship in the public package
under GPLv3. Binary, little-endian, so that the firmware does not parse text:

```
"D32P" u8 version=1 u8 nsect
per section:  u32 rom_crc    CRC-32 (zlib) of the ROM file as loaded (D32 e3879310;
                             D64 IC17 84f68bf9 / 60a4634c; CoCo bas13 d8f4d15e, the
                             patch then applies at +8 KiB of the CoCo page)
              u32 out_crc    CRC-32 of the patched 16 KiB page
              u16 safe_pc    statement-dispatch fetch address (section 2)
              u8  nrec, then nrec x { u16 cpu_addr, u8 len, len bytes }
```

The firmware looks for a section whose `rom_crc` equals the CRC that
`media_roms` has just computed for that file (it already computes it). If
none matches, the ROM is unknown and nothing is patched: "Fast FP: ROM not
supported". It then copies page 12 to page 19, writes the records (each one
must lie inside the 16 KiB), runs the CRC over page 19 and requires
`out_crc`. Only after that is `fp_ok` set. A bad or short file gives a menu
message and no patch. `tools/fastfp/` (phase 2) builds the file from the .s
sources with lwasm and computes `out_crc` from the user's own ROMs at build
time. The ROMs never leave the build machine; the expected CRCs are already
public in XRoar's crclists.

## 5. Firmware budget (measured 14 Nov, master de113d8)

* `make`: text 32,275, data 133, bss 4,444 of `MEM_KB = 40`. The stack area
  is 4,104 bytes against link.ld's `ASSERT(__stack_size >= 4096)`: **8 bytes
  spare**. The assert is a reservation, not the real use: crt0 paints the
  stack and sim/board prints the high-water mark, which is **448-936 bytes**
  over every logged board run (most 608-784).
* The patcher is about 300-400 bytes: open/read the file into the 2 KiB
  transfer buffer, a section match, a 16 KiB SRAM-to-SRAM copy, the records,
  and a CRC that reuses `media_roms`' nibble table and loop (inside
  `media_roms`, not a new helper). So space is needed first. Options:
  1. **Lower the guard to 3 KiB** (still more than 3x the measured high-water),
     after one board run that also exercises the patcher path and the
     deepest FatFs path (mount + LFN open + write-back), with the mark
     printed. 0 BRAM. **Recommended.**
  2. `MEM_KB = 44`: +1 RAMB36 (38.5 -> 39.5 of 50); helper.v and ks3_board
     HELPER_KB change too.
  3. Move rarely used code into an SRAM overlay like `d32mon.bin`: too much
     machinery for 400 bytes.

## 6. Load time vs package time

| | load time (helper) | package time (tools script, user's PC) |
|---|---|---|
| what the user copies | `fastfp.pat` (ours, GPL, public) | runs a script, copies a patched ROM file |
| unknown ROM | refused at load (CRC) | refused by the script |
| turbo off = ROM | yes, the same RTL switch | only with the same RTL switch and two ROM files |
| firmware | +300-400 B, guard lowered first | +~100 B (load a second file into page 19) |
| RTL | ~30-40 LUT, 0 BRAM | the same |
| ROM-derived files on the card | none (made in SRAM) | yes, the user's own |
| D64 / CoCo | the same file, one section per ROM | one patched file per ROM |

Load time wins: no PC step for Next users, nothing ROM-derived outside SRAM,
and the extra firmware is small once the guard is lowered. The tools script
is still needed, but only to build `fastfp.pat`.

## 7. Plan (phases with gates)

Phase 1 (this note): the user decides. **Phase 2-4 only after approval.**

1. **Phase 2 — patch + proof, no RTL (~4 h).** `tools/fastfp/`: the .s
   sources (D32/D64 IC17 in place, CoCo bas13 in place, optionally the D32
   unrolled variant), the builder for `fastfp.pat`, and the exhaustive
   equivalence harness in XRoar (millions of pairs, random $5B; zero diffs).
   Find and prove `safe_pc` per ROM (no return address into the patched
   range at that fetch over all m12 workloads). Gate: harness 0 diffs; fp and
   arith windows in XRoar re-measured for all three ROMs.
2. **Phase 3 — RTL (~3-4 h).** dragon_core: `fp_ok`/`fp_safe` media register,
   page mux on `xm_rom0`, safe-point swap with the CPU held for the
   `rclr_a` sweep; ks3_board PATCH_PAGE = 19. Default off: with no patch
   loaded the RTL is unchanged in behaviour. Gates: the targeted system/board
   short gates for the ROM/turbo area + `sh tools/gates.sh smoke` (all 1x:
   unchanged), plus a new short sim/system turbo test: the fp program with
   the patch, turbo toggled mid-run several times (each swap at a safe point,
   mailbox bytes = 1x XRoar's), and fp/arith speed at 16x. Vivado: WNS still
   positive, LUT delta within ~50.
3. **Phase 4 — firmware (~3 h).** First lower the stack guard (separate
   commit, with a board run printing the high-water mark), then the patcher in
   `media_roms` and the menu message. Gates: board media-short + a board run
   with `fastfp.pat` on the internal card (patched page CRC, swap seen),
   smoke, and a run with a wrong-CRC file (refused).
4. Hardware check by the user (16x fp, toggle turbo during a program).

## Open questions for the user

1. Is it OK that turbo on/off takes effect for the FP patch at the next BASIC
   statement (at once for the turbo speed itself)? A program running a long
   machine-code routine keeps the old state until it returns.
2. Should the in-place variant be used everywhere (x1.60 fp), or the D32 get
   the faster unrolled variant in its free ROM area (x1.74), at the cost of
   two D32 patch sources?
3. Menu: no new row (patch used whenever `fastfp.pat` matches and turbo > 1x,
   shown as "16x +FP"), or a setting `fastfp=0/1`?
4. Lower the firmware stack guard to 3 KiB (recommended), or +1 BRAM for
   the helper?
5. Later, the same mechanism could carry an FP divide or scroll patch
   (arith 25 % divide, print 39 % scroll): in scope for M10.4, or later?
