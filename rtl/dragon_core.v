// dragon_core.v - Dragon 32 / Dragon 64 machine glue (D32Next, GPLv3).
//
// Board-agnostic Dragon 32 (unexpanded, 32K) and Dragon 64 (input d64, M6)
// built from mc6809i, sam6883, vdg6847 and two pia6821, wired as XRoar
// 1.12.1 dragon/dragon.c + dragon32.c / dragon64.c (c) Ciaran Anscomb, with
// XRoar's machine configs "dragon32" (ram 32) and "dragon64" (ram 64).
// Reference: docs/ARCHITECTURE.md sections 4-6.
//
// Clocking: everything on clk, qualified by ce = one crystal tick (sim: ce=1).
// Tick numbering (as tools/xroar-ref): the first ce clk after reset is tick 0
// (the VDG is at scanline 0, pos 0).  The SAM is held for that one tick, so
// its first cycle covers ticks 1..16 and ends (e_fall) at tick 16.
//
// CPU cycle (XRoar cpu_cycle): the SAM decodes A at cycle start; the e_fall
// clk is the cycle end T: all tick-T events have happened (combinationally,
// in the modules), the CPU's IRQ/FIRQ pipeline takes the PIA outputs of that
// clk (see the D32Next notes in mc6809i.v), then the transfer happens:
//   read : S0 RAM (bank 0 only; RAS1 = absent bank -> $FF), S1/S2 ROM,
//          S3 cartridge ROM (A13..0) if fitted, S4/S5 PIA0/PIA1 (A2
//          ignored: relaxed decode, unexpanded D32), S3 without a cartridge,
//          S6 (P2: a ROM cartridge doesn't drive it) and S7: data bus
//          unchanged (XRoar leaves CPU->D as it was).
//          D64: S4/S5 decode A2 (relaxed decode off): S4 with A2 = 1 is the
//          ACIA, S5 with A2 = 1 leaves the bus unchanged.
//   write: S1/S2 (and S3 with a cartridge) put the ROM byte on the bus
//          (XRoar write_byte with unexpanded_dragon32; not on the D64, whose
//          bus keeps the CPU's byte), S4/S5 PIA write (D64: A2 = 0; S4 with
//          A2 = 1: ACIA); RAM written when the SAM drives nWE low with RAS0,
//          with the bus value.
// cyc_* outputs report each cycle in the e_fall clk: the value actually
// transferred (XRoar CPU->D after the cycle).
//
// Memory: 64 KiB dual-port RAM array (D32: 32K used, index {Zcol[6:0],
// Zrow}, as ram.c with RAM_ORG_32Kx1; A15 mirrors in M=2 maps.  D64: all
// 64K, index {Zcol, Zrow}, RAM_ORG_64Kx1, one bank: RAS1 is still absent).
// Port A (CPU) reads every clk with the SAM's held Zrow/Zcol (data ready by
// e_fall, cycles are >= 8 ticks) and writes at e_fall; port B is addressed
// by Vrow/Vcol in the vdg_fetch clk, data in the next clk.  BASIC ROM (D32:
// 16 KiB; D64: 2 x 16 KiB, below) and 16 KiB cartridge ROM: XROM = 0, in
// BRAM, each with a load port; XROM = 1 (D32Next M5h, the KS3 board's
// firmware builds), read from the board's SRAM through the xm_* port
// (below).  RAM_CLEAR = 1 (the KS3 board): a cold reset held >= 32768 clks
// (D64: 65536) also fills the RAM with XRoar's power-on pattern, so every
// cold reset is XRoar's hard reset (M5d).
//
// Dragon 64 (d64 = 1, D32Next M6; XRoar dragon64.c): 64K RAM as above;
// ROM 0 (rom_addr 0-16383, IC17 "32K BASIC") or ROM 1 (16384-32767, IC18
// "64K BASIC") at $8000-$BFFF, chosen by PIA_VALUE_B(PIA1) bit 2 (1: ROM 0)
// at every moment (dragon64_pia1b_data_postwrite runs on every port B
// state update, reset included); PB2 has a pull-up (in_source), where the
// D32 ties it low (RAM size sense, in_sink); MOS6551 ACIA at $FF04-$FF07
// (mirrored through $FF00-$FF1F by A2 = 1) as XRoar's mos6551.c register
// stub: no serial device, status reads $10, command/control registers,
// programmed reset; reset by every machine reset (hard and soft); its IRQ
// is not connected (XRoar doesn't connect it either); VDG pal_hs_inhibit
// (XRoar sets it for every PAL dragon64): no HS during the PAL padding
// (parameter D64_HS_INHIBIT = 0: HS during padding, as the Dragon 32).
// d64 is static: change it only while reset is held (a cold reset).
// Parameter D64 = 0 drops the Dragon 64 (16 KiB ROM array, d64 ignored).
//
// Tandy CoCo 1/2 (parameter COCO = 1, D32Next M7; XRoar coco.c, machine
// "cocous", "coco" with COCO_PAL = 1): 64K RAM as the Dragon 64 (one
// RAM_ORG_64Kx1 bank), SAM '783 (XRoar uses the '785 only for 16Kx4 RAM);
// ROM $8000-$BFFF = Extended Colour BASIC (rom_addr 0-8191) then Colour
// BASIC (8192-16383): XRoar's two 8K slots are one 16 KiB image here; no
// D64 ROM banking, no ACIA, d64 ignored; relaxed PIA decode (A2 ignored) and
// writes to S1-S3 keep the CPU's byte (no unexpanded_dragon32); PIA1 PB0
// unconnected (no printer BUSY pull-up), PIA1 PB2 <-> PIA0 PB6 linked
// (64K CoCo: each port B read sees the other PIA's output bit, XRoar
// pia0b/pia1b_data_preread_coco64k); keys[] stays in Dragon DSCAN codes and
// is wired to the CoCo matrix (dkbd.c: row (r + 4) % 6 for rows 0-5).
// NTSC (COCO_PAL = 0): no PAL padding, 262-line frames.  COCO_PAL = 1:
// vdg_pal with stop/delay 16/24 and 256/26, HS inverted to PIA0 CA1 (XRoar
// hs_invert).  VDG_T1 = 1: MC6847T1 (XRoar coco2b/coco2bus).  cart_dos = the
// RS-DOS cartridge (WD2793, see below) instead of DragonDOS.
//
// Ports
//   rom_we/rom_addr/rom_din  ROM loader (XROM = 0; any time; BASIC at
//                 $8000-$BFFF; D64: ROM 0 at 0-16383, ROM 1 at 16384-32767)
//   d64           Dragon 64 (see above); 0 = Dragon 32
//   cart_we/cart_addr/cart_din  cartridge ROM loader (XROM = 0; any time;
//                 $C000-$FEFF via S=3, A13..0; an 8 KiB image must be loaded
//                 twice, as XRoar mirrors it)
//   xm_*          XROM = 1 (M5h): ROM/cartridge reads from external memory
//                 (the board's SRAM), one request per cycle with S = 1, 2 or
//                 3 (3: with cart_present), reads and writes alike (a D32
//                 write puts the ROM byte on the bus).  In the clk after
//                 cycle_start the core raises xm_req with xm_addr (SRAM byte
//                 address) and holds both until xm_ack (one clk, with
//                 xm_rdata); xm_req drops after the ack clk.  The ack must
//                 come before the cycle's e_fall clk: with ce every other clk
//                 (the board) and the shortest cycle (8 ticks), <= 12 clks
//                 after xm_req is first seen; ce = 1 (sim/system): <= 4.
//                 The byte is then the one the BRAM would give at e_fall:
//                 the CPU address and the D64 ROM select are stable from the
//                 clk after cycle_start to e_fall.  xm_addr: ROM {xm_rom0
//                 (D64 ROM 1: xm_rom1; M10.4 fast FP: xm_romp while fp_on),
//                 A13..0}; cartridge {xm_cart, A13..0}
//                 with A13 = 0 when xm_cart8k (an 8 KiB ROM mirrored, the
//                 DragonDOS page).  Pages are 16 KiB SRAM pages; they may
//                 change only while reset is held.  Not reset by `reset` (a
//                 request in flight completes).  The board serves it at top
//                 priority (ks3_board.v "SRAM arbiter"); the MMU (M9) is to
//                 use the same port (adding a write).
//   cart_present  a ROM cartridge is fitted (XRoar cart type "rom"; EXTMEM
//                 never asserted, P2/S=6 not decoded)
//   cart_autorun  its CART line drives PIA1 CB1 as XRoar's autorun model: set
//                 to 0, 1, 0, 1, ... at ticks k*1431818 (k >= 1, EVENT_MS(100))
//                 counted from the cold reset; else CART stays low
//   cart_dos      the cartridge is a DragonDOS cartridge (COCO: RS-DOS) (XRoar cart type
//                 "dragondos", needs cart_present and the DOS ROM in the cart
//                 port; cart_autorun must be 0, as XRoar's default for it):
//                 WD2797 + latch on P2 (S=6, $FF40-$FF5F), INTRQ -> NMI (gated
//                 by the latch), DRQ -> CART (PIA1 CB1).  See wd2797.v.
//   pause         stops the machine (D32Next M5b): ce is gated for the whole
//                 machine, so the Dragon sees time stop (bus trace = the
//                 unpaused trace with the paused clks removed).  The every-clk
//                 parts keep running: media port, register port, header
//                 decode, tape prefetch, keyboard matrix, reset_warm request.
//   turbo         M10.2 CPU turbo: 0 = 1x (the machine above, exactly), 1..4 =
//                 2/4/8/16x (CPU only; video, SAM and devices keep 1x time;
//                 auto 1x while the cassette motor runs or the FDC is busy).
//                 Any time; it takes effect at a SAM cycle boundary.  Needs ce
//                 at most every other clk (the board).  See "CPU turbo".
//                 M10.4: with FASTFP set, turbo != 0 also selects the
//                 patched BASIC page (see "Fast FP multiply").
//   fast_media    M10.3: the user's fast media option: the FDC finds a
//                 read/write sector's sector without waiting for the disk
//                 (wd2797.v "fast media"), in turbo and (fd1x, 16 Nov) at 1x;
//                 while on, 1x is not cycle-exact (0: the machine above).
//   mmu           M9.2 i-MMU-nity: 0 none, 1 512K, 2 2 MB of board RAM, taken
//                 at reset (see "MMU"); its RAM through xm_* (xm_we, xm_wdata)
//   becker        P1 Becker port on the DOS cartridge (XRoar dragondos.c /
//                 rsdos.c with becker_port, becker.c), needs cart_dos: DragonDOS
//                 $FF49 status / $FF4A data (decoded with A3 = 1: also $FF4D/E,
//                 $FF59/A, $FF5D/E), RS-DOS $FF41/$FF42 (A3 = 0); the latch
//                 then takes only writes with A1..0 = 0.  Status reads $02
//                 while a received byte is waiting, else $00; a data read
//                 takes it (none: $00); a data write queues a byte to send
//                 (dropped when the 1023-byte queue is full).  0 = the machine
//                 above exactly (both queues held empty).  Any time.
//   bk_tx_*       bytes the Dragon sent: bk_tx_data valid with bk_tx_valid,
//                 taken in a clk with bk_tx_ready
//   bk_rx_*       bytes for the Dragon: one taken in each clk with bk_rx_valid
//                 (dropped when the queue is full); bk_rx_ready = >= 16 bytes
//                 free (flow control, e.g. the UART's RTS).  Both run on every
//                 clk (not ce, not reset by pause); the queues are emptied by
//                 reset and while becker = 0.  See "Becker port".
//   med_*         media SRAM port (one request in flight): med_req (one clk)
//                 with med_we, med_addr (SRAM byte address = medium base +
//                 offset, 22 bits) and med_wdata; med_ack (one clk, any
//                 latency >= 1 clk; < 64 clks keeps the tape and the FDC far
//                 inside their margins) with med_rdata.  The core arbitrates
//                 the WD2797 (drives 0-3, read/write) and the CAS player (read
//                 only) onto it; both may be active together.  Runs on every
//                 clk (not ce-only) and is not reset by `reset` (a request in
//                 flight completes; the requester ignores the answer).
//                 M5f: the tape recorder writes its record ring through it
//                 too (lowest priority, after the FDC and the CAS player).
//   mr_*          media register port, written/read by the board (helper):
//                 mr_req (one clk) with mr_we, mr_addr, mr_wdata; mr_ack (one
//                 clk) with mr_rdata for reads, 1 clk after mr_req for the
//                 registers, <= 5 clks for the dirty bitmap.  A register
//                 write takes effect in the clk of mr_req; a new mr_req may
//                 follow at once for registers, after mr_ack for the bitmap
//                 (a bitmap request while one is pending is ignored).  Not
//                 reset by `reset`; power-on values 0.  32-bit words:
//     mr_addr     reg        bits
//     0x000       CTRL  rw   [3:0] drive d present, [4] tape present,
//                            [5] tape recording (M5f: 0 -> 1 arm = XRoar
//                            tape_open_writing, 1 -> 0 = tape_close_writing),
//                            [11:8] drive d write protect
//     0x001       STAT  r    [3:0] drive d inserted (header decoded, image
//                            valid: the FDC sees a disk), [11:8] drive d
//                            image not loadable (seen as no disk), [15:12]
//                            drive d's image grew (= GEOM d [11]),
//                            recorder (M5f): [16] busy (records not yet in
//                            SRAM), [17] overflow (records dropped since the
//                            arm), [18] tape motor, [19] armed (disarm: wait
//                            for [19] and [16] to clear)
//     0x004+d     GEOM  r    drive d's geometry (M5e; valid while inserted):
//                            [7:0] cylinders, [9:8] sides (0-2), [10] split
//                            layout (side 1 at header + 368640), [11] grown:
//                            a write track (format) extended the image since
//                            the insertion (vdisk_extend_disk); its extent is
//                            then header + cylinders x sides x 4608 bytes
//                            (split: header + 737280), the new tracks hold 0
//                            where nothing was written.  See wd2797.v.
//     0x010+2m    BASE  rw   [21:0] SRAM byte address of medium m's image
//     0x011+2m    SIZE  rw   [21:0] image size in bytes (0 = unknown)
//                            m = 0..3: drives 0-3, m = 4: tape
//     0x01A       RBASE rw   [21:0] SRAM byte address of the record ring (4-aligned)
//     0x01B       RSIZE rw   [21:0] its size in bytes (multiple of 4)
//     0x01C       RWP   r    [21:0] ring offset of the next record (bytes;
//                            0 at the arm; a record is in SRAM once RWP has
//                            passed it)
//     0x01D       RRP   rw   [21:0] the helper's read offset (records up to
//                            it are free; 0 before the arm)
//     0x021       FASTFP rw  M10.4 (see "Fast FP multiply"): [15:0] safe_pc,
//                            [16] the patched page xm_romp is valid; read
//                            [17]: fp_on (ROM 0 reads come from xm_romp)
//     0x01E       CUE   rw   [21:0] M5g: offset of the tape's CUE table from
//                            the tape BASE, 0 = none (plain .CAS); taken at
//                            the tape's insert and at a cold reset (see
//                            cas_player.v)
//                 Records (32-bit, little-endian; see "TAPE RECORDER" and
//                 fw/caswr.h): [31:30] 0 pulse_out(t), 1 silence (commit_data
//                 + add_silence(t)), 2 cas_motor_off ([29] after a final
//                 pulse_out(t), [28] a close: the file is opened again);
//                 [23:0] t in ticks.  Change RBASE/RSIZE/RRP only while
//                 disarmed.
//     0x200+w     DIRTY r    bit b = 256-byte SRAM block 32*w+b (SRAM bytes
//                            [256*i, 256*i+255], i = 32*w+b) was written
//                            by the core since the bit was last cleared;
//                 DIRTY w    write 1 = clear that bit (write-1-to-clear: a
//                            core write after the read sets it again)
//                 Medium semantics (as XRoar's insert/eject): a drive's
//                 present 0 -> 1 = insert (header read and decoded, then the
//                 FDC sees the disk at the next tick; STAT shows it), 1 -> 0 =
//                 eject at the next tick.  Change BASE/SIZE only while the
//                 medium is not present; after clearing present, wait for its
//                 STAT bit to clear before setting it again.  Write protect =
//                 CTRL bit | the VDK header flag, taken by the FDC at its next
//                 update_signals (see wd2797.v).  Tape present 0 -> 1 / 1 -> 0
//                 = insert / eject, both rewind (see cas_player.v); change
//                 tapes with the motor off or the core paused.  The bitmap
//                 marks every byte the FDC writes (sector writes); a sector
//                 at an unaligned image offset (VDK header) marks 2 blocks.
//                 Writes to undecoded addresses are ignored, reads give 0.
//                 With cart_dos = 0 the drives are empty (headers not read).
//     DEBUG       (M11, DEBUG = 1: the CPU debug unit, "CPU debug unit" below;
//                 words 0x080-0x0FF, ack 1 clk after mr_req; with DEBUG = 0
//                 they are not answered)
//     0x080       DCTL  W    [0] BRK: stop at the next boundary (no boundary
//                            for a frame, 284544 ticks: at the next cycle end,
//                            "mid-instruction"), [1] GO (only while stopped:
//                            resume, the current boundary is skipped), [2]
//                            STEP (stop when DCOUNT instructions have
//                            started), [3] TBP (stop at PC = TBP [15:0]), [4]
//                            with [3]: only if S >= TBP [31:16], [5] FINISH
//                            (stop at the first boundary with S > FINS), [6]
//                            TICK (stop at the first boundary at tick >=
//                            TSTOP), [7] clear CYC, [8] cancel [0], [2]-[6]
//                            and SNAP (one-shots; any stop also cancels them)
//                 DCTL  R    [0] stopped, [1] at a boundary (registers
//                            writable), [2] `pause` input, [7:4] reason (1
//                            BRK, 2 BP, 3 STEP, 4 TBP, 5 FINISH, 7 TICK, 8
//                            mid-instruction, 6 WP, 9 SNAP), [10:8] breakpoint or
//                            watchpoint, [15:12] CPU
//                            id (0 = 6809), [16] 1 (DEBUG built in), [29:24]
//                            armed {SNAP, TICK, FINISH, TBP, STEP, BRK}
//     0x081       DCOUNT rw  [15:0] step count
//     0x082       TBP   rw   [15:0] address, [31:16] S value
//     0x083       FINS  rw   [15:0] S0
//     0x084-08A   D, X, Y, U, S, PC, {DP, CC}  rw (written only while stopped
//                            at a boundary; a CC write re-decides interrupts)
//     0x090-097   BP0-7 rw   [15:0] address, [16] enable
//     0x098-09F   WP0-3 rw   0x098 + 2n: [15:0] first, [31:16] last address
//                            (inclusive); 0x099 + 2n: [0] reads, [1] writes
//                            (0: off).  Every CPU cycle is checked (dead
//                            $FFFF cycles too, as XRoar's cpu_cycle); a hit
//                            stops at the next boundary (reason 6).  The
//                            first hit since the last stop is latched:
//     0x0A0       WHIT  r    [15:0] address, [23:16] data, [24] 1 = read,
//                            [26:25] watchpoint
//     0x0A1       WPC   r    [15:0] PC of the instruction that made it (the
//                            last boundary before the hit)
//     0x0A2/0A3   TSTOP rw   [31:0] / [39:32] tick stop value
//     0x0A4       CYC   r    CPU cycles (CPU strobes: at 1x the e_falls; in
//                            turbo every CPU bus cycle, so it counts faster
//                            than the SAM's cycles) since the last clear
//     0x0A5/0A6   TICK  r    [31:0] / [39:32] ticks since the cold reset
//                            (machine time: the crystal, in turbo too; at a
//                            stop: XRoar's trace tick of that boundary, in
//                            turbo the tick of the CPU strobe that ended the
//                            instruction (DEAD1: a strobe in a clk without ce
//                            counts as the tick before))
//     0x0A8       RADDR rw   [15:0] RAM index (port A: {col[7] & 64K, col[6:0],
//                            row}, as the SAM selects it)
//     0x0A9       RDATA rw   RAM byte at RADDR; a read or write increments
//                            RADDR; only while stopped (port A has RADDR then)
//     0x0B0-0B3   PIA0 A, PIA0 B, PIA1 A, PIA1 B  r  {pins (PIA_VALUE), CR
//                            with flags, OR, DDR}: no side effects
//     0x0B4       r    {vmode, SAM CR}
//     0x0B5/0B6   r    WD2797 {DR, SR, TR, ST} / CR
//     0x0B7       r    [7:0] ACIA command, [15:8] control, [16] Dragon 64,
//                      [17] COCO, [18] cartridge, [19] DOS, [20] D64 ROM 1,
//                      [21] XROM
//     0x0C0       HIDX  R    trace ring (512 entries, one RAMB18): [8:0] next
//                            entry to write, [9] wrapped (all 512 valid)
//                       W    [8:0] read index
//     0x0C1       HDATA r    the entry at the read index (then +1): [15:0] PC
//                            of a boundary (written when the CPU reaches it,
//                            stopped there or not; once per boundary, again
//                            after a register edit there), [18:16]
//                            a vector fetched since the previous entry
//                            (address [3:1]: 1 SWI3 .. 3 FIRQ, 4 IRQ, 5 SWI,
//                            6 NMI, 7 RESET; 0 none), [31:19] CPU cycles since
//                            the previous entry (8191 = more).  Cleared by a
//                            cold reset.
//     0x0C4       SCTL  W    snapshots (snap1; docs/investigations/snapshots.md):
//                            [2] SNAP: stop at the next snap-safe boundary
//                            (reason 9; a one-shot, cancelled by DCTL [8];
//                            turbo is off while armed), [0] shift 32 (only
//                            while stopped by SNAP; it starts once the media
//                            port is idle and ends with [0] of the read), [1]
//                            with [0]: rotate (the bits leaving the chain
//                            re-enter it: a read that leaves the machine
//                            unchanged; else SDATA's bits go in)
//                       R    [0] shifting, [1] rotate, [2] SNAP armed, [3]
//                            stopped by SNAP (the chain may shift), [15:4]
//                            chain length in bits (SNAP_LEN, a multiple of
//                            32), [31:16] layout id (SNAP_ID)
//     0x0C5       SDATA rw   the 32 chain bits shifted out last (bit i = the
//                            i-th out; the first word out holds the chain's
//                            last 32 bits); written: the 32 bits shifted in
//                            next (bit 0 first).  The field layout:
//                            tools/snap/snap_layout.h (tools/snap/chain.py).
//                            Snap-safe: 1x with no posted write, the VDG in
//                            vertical blank (the line being built and the
//                            one being shown not active), the FDC quiet, the
//                            tape motor off and fast tape idle, no warm
//                            reset pending, the recorder disarmed and idle,
//                            the Becker queues empty.  DCTL R [29]: SNAP
//                            armed; DCTL reason 9: SNAP.
//   dbg_stop      the debug unit holds the machine (combinational: high in the
//                 first held ce clk already; ks3_board times its video
//                 replacement stream on it)
//   warm          the warm reset is applied in this clk (tick R in "Warm reset": the
//                 VDG re-phases; ks3_board keeps the genlock across it)
//   reset_warm    the Dragon reset button = XRoar machine reset(soft): at the
//                 end of the CPU cycle in which it is high (or the next cycle
//                 end, if it pulses between them) the CPU, both PIAs, the
//                 SAM and the VDG (soft reset: line re-phased) are reset;
//                 RAM, ROMs, the CART timer and the sound state are kept.  The next bus cycle is the reset dead
//                 cycle ($FFFF), then the vector fetch, as after a cold boot.
//                 Held high, it resets at every cycle end.  See "Warm reset".
//   keys[r*8+c]   1 = key at PIA0 PA row r, PB column c pressed (Dragon
//                 layout: XRoar scan code = r*8+c, e.g. SHIFT = 55)
//   joy_axis      4 x 16-bit XRoar axis values {port1 y, port1 x, port0 y,
//                 port0 x}; 16'd32767 = XRoar with no joystick
//   joy_fire      fire buttons (pull PA0/PA1 rows)
//   cas_in        cassette level >= 0.5 (XRoar with no tape: 0.5 -> 1), ANDed
//                 with the CAS player's level (1 when no tape is present)
//   pixel..hs_n   VDG outputs (see vdg6847.v)
//   dac, sbs_*, mux_*, cas_motor  audio/cassette state as XRoar's sound and
//                 tape hooks see it (cas_motor = XRoar's tape motor state)
// Tape output (M5f): what XRoar's .CAS writer sees (PIA1 PA7 while the
// motor runs) is recorded as pulse records into an SRAM ring (CTRL [5],
// RBASE..RRP above); the helper turns them into the .CAS file
// (fw/caswr.c).  Playback (cas_player) is independent: a tape can be played
// and another recorded at the same time, as XRoar's separate input and
// output tapes.
`default_nettype none

module dragon_core #(
    parameter RAM_INIT = "",           // sim: $readmemh image of the 32K bank (loaded to both halves)
    parameter RAM_CLEAR = 0,           // 1: reset clears the RAM as XRoar's hard reset (below)
    parameter D64 = 1,                 // 1: Dragon 64 available (input d64)
    parameter D64_HS_INHIBIT = 1,      // D64: no HS in PAL padding (XRoar dragon64); 0: HS as the D32
    parameter XROM = 1,                // 1: ROM/cartridge via xm_* (external memory); 0: BRAM + load ports
    parameter COCO = 0,                // 1: Tandy CoCo 1/2, 64K (M7, see above)
    parameter COCO_PAL = 0,            // COCO: 1 = PAL CoCo (XRoar "coco"), 0 = NTSC ("cocous")
    parameter VDG_T1 = 0,              // 1: MC6847T1 VDG (XRoar coco2b/coco2bus)
    parameter DEBUG = 1,               // 1: CPU debug unit (M11, below); 0: none
    parameter DEAD1 = 0,               // 1: M10.2b turbo dead cycles in 1 clk (CPU strobes in any clk; see "CPU turbo")
    parameter MMU = 1                  // 1: M9.2 i-MMU-nity available (input mmu; see "MMU"); 0: none
) (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,
    input  wire        reset_warm,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire        rom_we,         // (XROM = 0 only)
    input  wire [14:0] rom_addr,       // (bit 14 unused with D64 = 0)
    input  wire [7:0]  rom_din,
    input  wire        cart_we,
    input  wire [13:0] cart_addr,
    input  wire [7:0]  cart_din,
    input  wire [7:0]  xm_rom0,        // (XROM = 1 only)
    input  wire [7:0]  xm_rom1,
    input  wire [7:0]  xm_romp,        // M10.4: the patched copy of xm_rom0's page
    input  wire [7:0]  xm_cart,
    input  wire        xm_cart8k,
    /* verilator lint_on UNUSEDSIGNAL */
    output reg         xm_req = 1'b0,
    output reg  [21:0] xm_addr = 22'd0,
    output reg         xm_we = 1'b0,
    output reg  [7:0]  xm_wdata = 8'd0,
    input  wire [7:0]  xm_rdata,
    input  wire        xm_ack,
    input  wire        cart_present,
    input  wire        cart_autorun,
    input  wire        cart_dos,
    input  wire        d64,
    input  wire        pause,
    input  wire [2:0]  turbo,
    input  wire        fast_media,
    input  wire [1:0]  mmu,
    input  wire        becker,
    output wire [7:0]  bk_tx_data,
    output wire        bk_tx_valid,
    input  wire        bk_tx_ready,
    input  wire [7:0]  bk_rx_data,
    input  wire        bk_rx_valid,
    output wire        bk_rx_ready,
    output reg         med_req = 1'b0,
    output reg         med_we = 1'b0,
    output reg  [21:0] med_addr = 22'd0,
    output reg  [7:0]  med_wdata = 8'd0,
    input  wire [7:0]  med_rdata,
    input  wire        med_ack,
    input  wire        mr_req,
    input  wire        mr_we,
    input  wire [9:0]  mr_addr,
    input  wire [31:0] mr_wdata,
    output reg  [31:0] mr_rdata = 32'd0,
    output reg         mr_ack = 1'b0,
    input  wire [55:0] keys,
    input  wire [63:0] joy_axis,
    input  wire [1:0]  joy_fire,
    input  wire        cas_in,
    output wire [3:0]  pixel,
    output wire        pix_valid,
    output wire        line_start,
    output wire        frame_start,
    output wire        burst,
    output wire        pix_blank,
    output wire        in_padding,
    output wire        hs_n,
    output wire        fs_n,
    output wire [5:0]  dac,
    output wire        sbs_enabled,
    output wire        sbs_level,
    output wire        mux_enabled,
    output wire [1:0]  mux_source,
    output wire        cas_motor,
    output wire        cyc_end,
    output wire [15:0] cyc_addr,
    output wire        cyc_rnw,
    output wire [7:0]  cyc_data,
    output wire        irq,
    output wire        firq,
    output wire [15:0] sam_cr,
    output wire [7:0]  vmode,
    output wire        dbg_stop,
    output wire        warm
);

// ---------------------------------------------------------------------------
// Reset phasing: the SAM (and so the CPU) starts one tick after the VDG.
// The CPU gets extra e_fall strobes during reset (nRESET=0) and at tick 0
// (nRESET=1), leaving it in its RESET state with /RESET latched high, so its
// first bus cycle is the $FFFF dead cycle ending at tick 16.

// pause (D32Next M5b) and the debug unit's stop (M11, dbg_hold): the
// machine's tick enable
wire dbg_hold;
wire cep = ce & ~(pause | dbg_hold);

reg started = 1'b0;
always @(posedge clk)
    if (reset) started <= 1'b0;
    else if (cep) started <= 1'b1;

// snapshot state chain (docs/investigations/snapshots.md; the controller is in
// the debug unit, "Snapshots"): sn_i -> cpu -> sam -> pia0 -> pia1 -> vdg ->
// fdc -> tape -> the glue's segments (sn_k) -> sn_o -> SDATA
wire       sn_sh, sn_i, sn_o, sn_c1, sn_c2, sn_c3, sn_c4, sn_c5, sn_c6, sn_c7;
reg  [7:0] sn_k = 8'd0;
reg        dbg_snap = 1'b0;            // SNAP armed: stop at the next snap-safe boundary (turbo off meanwhile)
wire       vdg_vb, fdc_quiet, fdc_idle;


wire        e_fall, q_fall, cycle_start;
wire [2:0]  s;
wire        ram_we_n, ras0, ras1_unused;
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0]  zrow, zcol, vrow, vcol;    // Zcol/Vcol bit 7: beyond the 32K bank
/* verilator lint_on UNUSEDSIGNAL */
wire        vdg_fetch;
wire [15:0] a;
wire        rnw;
wire [7:0]  cpu_dout;
reg  [7:0]  rd0;                       // read data (tapefast: before its substitution)
wire [7:0]  rd;
reg  [7:0]  dbus = 8'hff;              // XRoar CPU->D

// Bus state of the current cycle, captured at cycle start (A, R/W and the
// write data are valid from then on).  The transfer logic uses these
// registers rather than the CPU outputs so that there is no combinational
// path CPU -> SAM/PIA -> CPU D input (Verilator UNOPTFLAT).
reg  [3:0]  a_cyc = 4'd0;
reg         rnw_cyc = 1'b1;
reg  [7:0]  dout_cyc = 8'd0;
reg  [2:0]  s_cyc = 3'd2;
reg         ras0_cyc = 1'b0;

// D64 (M6): PIA0/PIA1 only with A2 = 0 (XRoar relaxed_pia0/1_decode = 0);
// S4 with A2 = 1 is the ACIA
wire m64   = D64 != 0 && COCO == 0 && d64;
wire r64   = m64 || COCO != 0;          // 64K RAM, writes to S1-S3 keep the CPU's byte
wire io_a2 = m64 && a_cyc[2];
wire p0_cs = s_cyc == 3'd4 && !io_a2;
wire p1_cs = s_cyc == 3'd5 && !io_a2;

// Warm reset (XRoar dragon_reset(soft) after a CPU step, i.e. after the cycle
// ending at tick R): mc6821_reset x2, mc6883_reset, mc6809_reset,
// mc6847_reset.
//   VDG: soft_reset in the clk of R (mc6847_reset: scanline 0, line re-phased
//        to R).  The MC6847 has no reset pin, but on a real Dragon the reset
//        button also resets the SAM, which stops the VDG clock.
//   CPU: nRESET is low at the e_fall of R (the cycle completes and latches as
//        usual, rnRESET <= 0), then one extra e_fall in the next ce clk with
//        nRESET high puts it in its RESET state with /RESET latched high (as
//        the cold path does).  That clk is also the SAM's next cycle start,
//        which still sees the old state's address, so the bus is forced to
//        the reset dead cycle ($FFFF read) there.  warm_d is held from R to
//        that ce clk, so the CPU only ever changes on ce clks (the
//        multicycle constraint in rtl/board/ks3_timing.xdc relies on it).
//   SAM: reset in the clk of R; its next cycle starts at R+1.
//   PIA: reset in the clk of R (after XRoar's events at R; the PIA output
//        registers then change for R+1, which the VDG treats as a change at R),
//        except when the cycle at R read that PIA: XRoar's read side effects
//        (flag clear) come before the reset, and pia6821.v gives reset
//        priority over the access, so that PIA is reset at the next tick.
reg        warm_req = 1'b0, warm_d = 1'b0;
reg  [1:0] pia_late = 2'b00;
assign     warm  = e_fall & (warm_req | reset_warm) & ~tm;   // (turbo first drops to 1x: tw)
wire [1:0] pia_rd = {p1_cs, p0_cs} & {2{rnw_cyc}};
always @(posedge clk) begin
    warm_req <= !reset && (warm_req | reset_warm) && !(e_fall && !tm);
    warm_d   <= warm | (warm_d & ~cep);
    if (warm) pia_late <= pia_rd;
    else if (cep) pia_late <= 2'b00;
end

// ---------------------------------------------------------------------------
// MMU (D32Next M9.2; docs/investigations/mmu-2mb.md): Jim Brain's i-MMU-nity
// as XRoar 1.12.1 dragon/immunity.c models it (GPL, (c) Jim Brain), with
// XRoar's upstream fix 8c7d3751 (only the $FFxx page of block $3F is the
// board's RAM), the external RAM in the board's SRAM through the xm_* port.
// mmu = 0: absent (the machine above, exactly); 1: 512K, 2: 2 MB of board RAM
// (XRoar: 2 MB; 512K aliases blocks n and n + 64*k).  Taken at reset (mmu_q:
// a multicycle flop, so the long CPU -> SAM address path through the map
// starts from flops of the set only).
//   $FFA0-$FFAF  R/W page registers, 8 bits: task (A3) x segment (A2..0 = the
//                CPU's A15..13).  Not reset (power-on 0), as XRoar.
//   $FF90 init0  R/W: [6] MMU on, [3] $FExx pinned to block $3F, [7] 0 =
//                alternate vectors ($FFE0-$FFFF from the board's RAM).
//                Reset (cold and warm) to $80, the only reset.
//   $FF91 init1  R/W: [0] task.  Not reset.
// A register access, MMU on or off, is the board's: the SAM is given a read
// of $FFFF (cycle length, no device, no RAM write) and the read gives the
// register.  MMU on: $FFxx (and $FExx with [3]) is block $3F, the rest
// block = register[{task, A15..13}]; blocks $38-$3F are the motherboard
// 64K: the SAM gets {block & 7, A12..0} (and the device/ROM decode as for
// that address; the PIAs etc. see the CPU's A1..0, the same); every other
// block, the top page of block $3F ($1Fxx) unless it is the I/O page, and
// the alternate vectors are the board's RAM ({block ^ $38, A12..0}, SRAM
// pages 128-255; 512K: 224-255), on a SAM read of $FFFF.  An external read
// replaces the bus; an external write keeps the CPU's byte (on a Dragon 32
// XRoar's write_byte would put the ROM byte on the bus: not modelled).
// Turbo (M10.2): an access is fast only if it is not the board's and its
// SAM address is the CPU's (an identity block); MMU register writes are not
// posted (they change the CPU's map, like the SAM's P/R/M/TY bits).
reg  [1:0]  mmu_q = 2'd0;
always @(posedge clk) if (reset) mmu_q <= mmu;
wire        mm = MMU != 0 && mmu_q != 2'd0;
reg [127:0] mmu_tr = 128'd0;             // page registers, {task, segment} * 8
reg  [7:0]  mmu_i0 = 8'h80, mmu_i1 = 8'h00;
reg         mmu_x = 1'b0;                // this cycle is the board's RAM (from cycle_start)
reg         mmu_rg = 1'b0, mmu_w9 = 1'b0;   // $FFA0-$FFAF / $FF90-$FF91
reg  [20:0] mmu_xa = 21'd0;              // its address
// for CPU address x: {identity (the SAM address is x), MMU register, board
// RAM, SAM address, board RAM address (512K: wrapped)}.  The SAM address is
// x, $FFFF (register or board RAM) or {block, x[12:0]}: one mux after the
// decode, and a SAM register write ($FFC0-$FFDF) maps to itself, so the SAM
// decodes those from a_sel itself (sam6883 wa/wrnw: its long register-write
// cone does not start behind the map; M10 timing).
function [39:0] mmu_map(input [15:0] x);
    reg reg_, ff, io, on, ext;
    reg [7:0] b;
    begin
        reg_ = mm && (x[15:4] == 12'hffa || x[15:1] == 15'h7fc8);
        on = mm && mmu_i0[6];
        ff = x[15:8] == 8'hff;
        io = ff && !(x[15:5] == 11'h7ff && !mmu_i0[7]);
        b  = (ff || (x[15:8] == 8'hfe && mmu_i0[3]) ? 8'h3f : mmu_tr[{mmu_i1[0], x[15:13], 3'b000} +: 8]) ^ 8'h38;
        ext = on && !reg_ && (b[7:3] != 5'd0 || (b[2:0] == 3'd7 && x[12:8] == 5'h1f && !io));
        mmu_map = {!reg_ && !ext && (!on || b[2:0] == x[15:13]), reg_, ext,
                   reg_ || ext ? 16'hffff : on ? {b[2:0], x[12:0]} : x,
                   ext ? {mmu_q == 2'd1 ? {2'b11, b[5:0]} : b, x[12:0]} : 21'd0};
    end
endfunction
/* verilator lint_off UNUSEDSIGNAL */
wire [39:0] t_map = mmu_map(a);          // turbo: the CPU's access (identity, register only)
/* verilator lint_on UNUSEDSIGNAL */
wire        t_mreg = t_map[38];
wire        t_id   = t_map[39];          // the SAM sees the CPU's address

// ---------------------------------------------------------------------------
// CPU turbo (D32Next M10.2; docs/investigations/speed.md, hotspot-jit.md).
// turbo = 0: 1x, the CPU strobe cs is the SAM's e_fall and everything below
// is inert (tm = 0): the machine is the 1x machine.  turbo = 1..4 (2/4/8/16x):
// while tw holds, the CPU runs on its own strobes, at most one every
// 16 >> turbo ticks (ce clks only): RAM reads/writes through port A at the
// SAM's translation of the CPU address (ts/tz: the second decoder, with the
// latched register), ROM/cartridge reads from rom_q/cart_q (XROM = 0) or the
// ROM cache (XROM = 1, below).  Meanwhile the SAM keeps its own schedule
// (video, refresh, rate) on $FFFF reads.  Every other access (PIA, FDC, SAM
// registers, $FFxx below the vectors, D32 ROM-area writes, the absent RAS1
// bank, cache misses) waits for the next SAM cycle_start and takes that
// whole SAM cycle as at 1x (sc: strobe at its e_fall).  Posted writes: a
// write to $FF00-$FFDF (not the SAM's P, R, M, TY bits: they change the
// CPU's map) is buffered at the CPU's strobe and the CPU goes on; up to 4
// (M10.2c: BASIC's mode set writes 6 in a row), each takes the next SAM
// cycle, oldest first (pd); the CPU waits only when all 4 are full.  A slow access waits until the
// buffer has drained, so the devices see every I/O access in program order;
// on the Dragon 64 ROM reads wait too (a PIA1 write may switch the ROM).
// Auto 1x (tw = 0): cassette motor on, FDC busy (RS-DOS: or HALT armed), a warm
// reset request.  Back to 1x: every access is slow, and the first SAM cycle
// that takes one (take) clears tm; to turbo: at a 1x e_fall.  So a SAM cycle
// is never cut short, and with tm = 0 nothing differs from the 1x core.
// Every flop here changes only in cep clks (ks3_timing.xdc multicycle set);
// take (the SAM's a_bus select) is a function of these flops only (tq: the
// slow access is registered a tick after it is known, with its address,
// R/W and data in tq_*), so the CPU -> SAM paths (the BRAM address, the
// register-write cone) gain one mux, the ROM cache output (BRAM) never
// reaches the SAM, and in turbo the SAM never sees the CPU's outputs
// directly (M10.2b relies on it).
// M10.2b (DEAD1 = 1): a read of $FFFF (the 6809's dead/VMA cycles, and the
// vector byte) is answered from fq, a copy of what the last ordinary $FFFF
// read returned (ROM: constant; D64: tagged with the ROM select), so its
// strobe may come 1 clk after the previous one; a memory cycle still needs
// (32 >> turbo) clks (tclk).  The CPU then strobes in any clk, not only ce
// clks: the CPU, tclk, fq, the posted-write buffer, dbus and the debug
// unit's strobe-driven flops leave the multicycle set, and the CPU -> SAM
// paths keep 2 clks by the argument above (ks3_timing.xdc, DEAD1 block).
wire        fdc_busy;
wire [2:0]  ts;
wire        tras0;
wire [15:0] tz;
reg         tm = 1'b0;                 // turbo: the CPU runs on cs_t
reg         sc = 1'b0;                 // the SAM cycle carries the CPU's own access (to its e_fall)
reg         tq = 1'b0;                 // turbo: the CPU's access waits for a SAM cycle
reg         pd = 1'b0;                 // the oldest posted write is in this SAM cycle
reg  [2:0]  pw_n = 3'd0;               // posted writes buffered (M10.2c: up to 4, in order)
reg  [1:0]  pw_r = 2'd0;               // the oldest's entry
reg  [63:0] pw_a = 64'd0;              // entries: address, data
reg  [31:0] pw_d = 32'd0;
wire        pw  = pw_n != 3'd0;
wire [1:0]  pw_w = pw_r + pw_n[1:0];   // the next free entry
wire [1:0]  pw_r1 = pw_r + 2'd1;
reg  [3:0]  tdiv = 4'd0;               // ticks since the last CPU strobe
reg  [8:0]  xm_tq = 9'd0;              // ROM cache entry at a (XROM = 1): {valid, byte}
reg         tw = 1'b0;                 // turbo wanted (registered: its inputs include ports and every-clk flops)
reg  [2:0]  tstep = 3'd0;
reg  [15:0] tq_a = 16'd0;              // the waiting access (a SAM cycle takes it)
reg         tq_r = 1'b1;
reg  [7:0]  tq_d = 8'd0;
reg  [4:0]  tclk = 5'd0;               // DEAD1: clks since the last CPU strobe
reg  [8:0]  fq = 9'd0;                 // DEAD1: {valid, what $FFFF reads}
reg         pq = 1'b0;                 // DEAD1: pw as of the last cep (the buffer as the SAM side sees it)
reg  [15:0] pq_a = 16'd0;
reg  [7:0]  pq_d = 8'd0;
wire        pv  = DEAD1 != 0 ? pq : pw;       // (DEAD1: pw may change in any clk; the SAM side uses ce flops)
wire [15:0] pv_a = DEAD1 != 0 ? pq_a : pw_a[{pw_r, 4'd0} +: 16];
wire [7:0]  pv_d = DEAD1 != 0 ? pq_d : pw_d[{pw_r, 3'd0} +: 8];
reg         fq_h = 1'b0;               // DEAD1: fq's D64 ROM select
reg         fp_on /*verilator public_flat_rd*/ = 1'b0;   // M10.4: ROM 0 from xm_romp ("Fast FP multiply")
reg         fp_tc = 1'b0, fp_clr = 1'b0;   // the copy the ROM cache holds; its sweep
reg  [16:0] fp_cfg = 17'd0;            // FASTFP (0x021): {valid, safe_pc}
wire [7:0]  cpu_d;                     // the CPU's D input
wire        t_io  = a[15:8] == 8'hff && a[7:5] != 3'd7;                    // $FF00-$FFDF
wire        t_pst = !rnw && t_io && !(a[7:5] == 3'd6 && a[4:1] >= 4'd10) && !t_mreg;   // postable
wire        t_rom = rnw && (ts == 3'd1 || ts == 3'd2 || (ts == 3'd3 && cart_present));
wire        t_hit = XROM == 0 || (!rom_hi && xm_tq[8] && !fp_clr && fp_on == fp_tc);
wire        t_ram = tras0 && (rnw || r64 || !a[15]);   // RAM (S = 0 read, S = 7 write; 64K: any RAM write)
wire        t_dead = DEAD1 != 0 && a == 16'hffff && rnw && fq[8] && fq_h == rom_hi && t_id;
wire        t_slow = !tw || !t_id || !(t_ram || (t_rom && (t_hit || t_dead)) || t_pst);
wire        t_fast = tm && !t_slow && !sc && !tq && !((pw_n[2] && t_pst) || (pw && t_rom && m64));
wire        t_slot = DEAD1 != 0 ? tm && !(pause | dbg_hold) && (t_dead || tclk >= (5'd31 >> tstep))
                                : tm && cep && tdiv >= (4'd15 >> tstep);
wire        cs_t  = t_fast && t_slot;
wire        t_we  = t_slot && tw && !sc && !tq && !rnw && t_ram && t_id;   // = cs_t && !rnw && t_ram, shallower (BRAM WE)
wire        cs    = tm ? cs_t | (e_fall & sc) : e_fall;   // the CPU strobe
wire        take  = tm && !pv && tq;   // at cycle_start: the SAM cycle takes the CPU's access (flops only)
wire [7:0]  t_rd  = t_dead ? fq[7:0] : ts == 3'd0 ? ram_q : XROM != 0 ? xm_tq[7:0] : ts == 3'd3 ? cart_q : rom_q;
wire [7:0]  t_val = rnw ? t_rd : cpu_dout;
integer pw_i;
always @(posedge clk)
    if (reset) begin
        tm <= 1'b0; sc <= 1'b0; tq <= 1'b0; pw_n <= 3'd0; pw_r <= 2'd0; pd <= 1'b0; tdiv <= 4'd0; tw <= 1'b0;
        tclk <= 5'd0; fq[8] <= 1'b0; pq <= 1'b0;
    end else begin
        if (DEAD1 != 0) begin
            tclk <= cs ? 5'd0 : tclk + {4'd0, tclk != 5'd31};
            if (cs && a == 16'hffff && rnw && !(cs_t && t_dead) && t_id) begin fq <= {1'b1, cpu_d}; fq_h <= rom_hi; end
        end
        if (cep) begin
            tw <= turbo != 3'd0 && started && !cas_motor && !(cart_dos && fdc_busy) && !warm_req && !reset_warm && !dbg_snap;
            tstep <= turbo;
            tq <= tm && t_slow && !cs && !sc && !(cycle_start && take);
            pq <= pw; pq_a <= pw_a[{pw_r, 4'd0} +: 16]; pq_d <= pw_d[{pw_r, 3'd0} +: 8];
            if (!tq) begin tq_a <= a; tq_r <= rnw; tq_d <= cpu_dout; end
            tdiv <= cs ? 4'd0 : tdiv + {3'd0, tdiv != 4'd15};
        end
        for (pw_i = 0; pw_i < 4; pw_i = pw_i + 1)   // (a loop, as mmu_tr)
            if (cs_t && t_pst && pw_w == pw_i[1:0]) begin pw_a[pw_i*16 +: 16] <= a; pw_d[pw_i*8 +: 8] <= cpu_dout; end
        pw_n <= pw_n + {2'd0, cs_t && t_pst} - {2'd0, e_fall && pd};
        if (cycle_start) begin
            sc <= !warm_d && (!tm || take);
            pd <= tm && pv;
            if (take && !tw) tm <= 1'b0;
        end
        if (e_fall) begin
            sc <= 1'b0;
            if (pd) begin   // drained; the SAM side sees the next one at once
                pd <= 1'b0; pw_r <= pw_r1;
                pq <= pw_n > 3'd1; pq_a <= pw_a[{pw_r1, 4'd0} +: 16]; pq_d <= pw_d[{pw_r1, 3'd0} +: 8];
            end
            if (!tm && tw) tm <= 1'b1;
        end
    end

(* keep = "true" *) wire [15:0] a_sel   = warm_d ? 16'hffff : !tm ? a : take ? tq_a : pv ? pv_a : 16'hffff;   // the CPU address of the SAM cycle
(* keep = "true" *) wire        rnw_sel = warm_d | (!tm ? rnw : take ? tq_r : !pv);
/* verilator lint_off UNUSEDSIGNAL */
wire [39:0] c_map = mmu_map(a_sel);
/* verilator lint_on UNUSEDSIGNAL */
(* keep = "true" *) wire [15:0] a_bus   = c_map[36:21];   // (MMU absent or off: a_sel)
(* keep = "true" *) wire        rnw_bus = rnw_sel | c_map[37] | c_map[38];   // (a register or the board's RAM: a read)
always @(posedge clk)
    if (cycle_start) begin
        a_cyc <= a_sel[3:0]; rnw_cyc <= rnw_sel; dout_cyc <= !tm ? cpu_dout : take ? tq_d : pv_d;
        s_cyc <= s; ras0_cyc <= ras0;
        mmu_x <= c_map[37]; mmu_xa <= c_map[20:0];
        mmu_rg <= mm && a_sel[15:4] == 12'hffa; mmu_w9 <= mm && a_sel[15:1] == 15'h7fc8;
    end
// MMU register writes at the cycle end (XRoar immunity_cpu_cycle); a reset
// sets init0 only (immunity_reset)
integer mmu_i;
always @(posedge clk) begin
    if (reset || warm) mmu_i0 <= 8'h80;
    else if (e_fall && !rnw_cyc) begin
        for (mmu_i = 0; mmu_i < 16; mmu_i = mmu_i + 1)   // (a loop: a variable part-select write gives yosys an unnamed mask flop)
            if (mmu_rg && a_cyc == mmu_i[3:0]) mmu_tr[mmu_i*8 +: 8] <= dout_cyc;
        if (mmu_w9 && !a_cyc[0]) mmu_i0 <= dout_cyc;
        if (mmu_w9 && a_cyc[0]) mmu_i1 <= dout_cyc;
    end
    if (sn_sh) {mmu_tr, mmu_i0, mmu_i1, sn_k[0]} <= {sn_c7, mmu_tr, mmu_i0, mmu_i1};
end
// SNAP-SKIP: mmu_q (the mmu setting, taken at reset); mmu_i (loop variable)
// SNAP-SKIP: a_cyc rnw_cyc dout_cyc s_cyc ras0_cyc mmu_x mmu_xa mmu_rg mmu_w9 (the cycle's bus state: loaded at the cycle start after a boundary)

assign cpu_d = tm && !sc ? t_val : rnw_cyc ? rd : dout_cyc;

// D32Next TEST ONLY: scripted CPU lines {HALT, NMI, FIRQ, IRQ} (1 = asserted),
// written by sim/system/tb.cpp through Verilator's public access (cputest
// stimulus, matching tools/xroar-ref patch 0003).  Nothing in the RTL drives
// it, so it is constant 0 in synthesis and the core is unchanged.
reg [3:0] tst_lines /*verilator public_flat_rw*/ = 4'd0;

// (ce & ... & ~pause) = cep, spelt out for sim/board's ce-mutant pattern
/* verilator lint_off PINCONNECTEMPTY */
mc6809i cpu (
    .D(cpu_d), .DOut(cpu_dout), .ADDR(a), .RnW(rnw),
    .clk(clk), .e_fall(cs | reset | ((ce & (~started | warm_d)) & ~(pause | dbg_hold))), .q_fall(q_fall),
    .BS(), .BA(), .nIRQ(~(irq | tst_lines[0])), .nFIRQ(~(firq | tst_lines[1])), .nNMI(~(tst_lines[2] | dos_nmi)),
    .AVMA(), .BUSY(), .LIC(), .nHALT(~(tst_lines[3] | (dos_halt & cart_dos))), .nRESET(~(reset | warm)), .nDMABREQ(1'b1),
    .RegData(dbg_regs), .BOUNDARY(dbg_bnd), .dbg_we(dbg_we), .dbg_sel(dbg_sel), .dbg_wd(mr_wdata[15:0]),
    .sn_sh(sn_sh), .sn_i(sn_i), .sn_o(sn_c1));

sam6883 sam (
    .clk(clk), .ce(cep), .reset(reset | ~started | warm),
    .a(a_bus), .rnw(rnw_bus), .s(s), .wa(a_sel), .wrnw(rnw_sel),
    .cycle_start(cycle_start), .e_fall(e_fall), .q_fall(q_fall), .e(), .q(),
    .ram_we_n(ram_we_n), .ras0(ras0), .ras1(ras1_unused), .zrow(zrow), .zcol(zcol),
    .vdg_fetch(vdg_fetch), .vrow(vrow), .vcol(vcol),
    .hs_n(hs_n), .fs_n(fs_n), .cr(sam_cr),
    .ta(a), .trnw(rnw), .ts(ts), .tras0(tras0), .tz(tz),
    .sn_sh(sn_sh), .sn_i(sn_c1), .sn_o(sn_c2));
/* verilator lint_on PINCONNECTEMPTY */

// ---------------------------------------------------------------------------
// Memories

reg [7:0] ram [0:65535];
localparam RAW = D64 != 0 ? 15 : 14;         // ROM address bits
reg [7:0] ram_q, vdata;
initial if (RAM_INIT != "") begin
    $readmemh(RAM_INIT, ram, 0, 32767);
    $readmemh(RAM_INIT, ram, 32768, 65535);   // XRoar's 64K pattern = the 32K one twice
end
wire rom_hi;                                  // D64: ROM 1 (PIA1 PB2 low)
/* verilator lint_off UNUSEDSIGNAL */
wire [14:0] rom_ra = {rom_hi, a[13:0]};       // (bit 14 unused with D64 = 0)
/* verilator lint_on UNUSEDSIGNAL */

wire       cart_s = s_cyc == 3'd3 && cart_present;
wire       rom_s  = s_cyc == 3'd1 || s_cyc == 3'd2;
// ROM / cartridge data at e_fall.  XROM = 0: BRAM read every clk.  XROM = 1
// (M5h): the xm_* request goes out in the clk after cycle_start (xm_go),
// when s_cyc is known and the CPU address and ROM select hold until e_fall;
// the answer is kept in rom_q and cart_q.  Only for real cycles: while the
// SAM is held (reset, tick 0) it strobes cycle_start every tick, which
// would keep the port busy and starve the board's loader.
reg [7:0] rom [0:(1 << RAW) - 1];             // XROM = 0 only
reg [7:0] cart [0:16383];
reg [7:0] rom_q = 8'd0, cart_q = 8'd0;
reg       xm_go = 1'b0;
// M10.2 ROM cache (XROM = 1): what the CPU reads at $8000 + index (a[14:0];
// TY = 0, D64 ROM 0), filled by every ROM/cartridge read of a SAM cycle that
// carries the CPU's access (1x and turbo), read every clk at the CPU address
// for turbo.  Cleared during a cold reset (>= 32768 clks on the board; the
// pages change only then); sim: the power-on zeros.
// One write port with a muxed address: two writes with different addresses
// make Vivado infer two write ports and build the array from LUTs (7 Nov).
(* ram_style = "block" *) reg [8:0] xm_tc [0:32767];
reg [14:0] xm_ti = 15'd0;
reg        xm_tf = 1'b0;
wire       fp_fill = xm_ack && xm_tf;     // (a fill goes before the M10.4 sweep's clear)
always @(posedge clk)
    if (XROM != 0) begin
        xm_tq <= xm_tc[a[14:0]];
        if (reset || fp_fill || fp_clr) xm_tc[reset || !fp_fill ? rclr_a[14:0] : xm_ti] <= reset || !fp_fill ? 9'd0 : {1'b1, xm_rdata};
    end
always @(posedge clk)
    if (XROM == 0) begin
        rom_q <= rom[rom_ra[RAW-1:0]];
        if (rom_we) rom[rom_addr[RAW-1:0]] <= rom_din;
        cart_q <= cart[a[13:0]];
        if (cart_we) cart[cart_addr] <= cart_din;
    end else if (xm_ack) begin rom_q <= xm_rdata; cart_q <= xm_rdata; end
// the xm_* request: ROM/cartridge (XROM = 1) or an external MMU access (M9.2)
reg [7:0] xm_q = 8'd0;                        // the answer (an MMU read uses it)
always @(posedge clk)
    if (XROM != 0 || MMU != 0) begin
        xm_go <= cycle_start && started && !reset;   // (the SAM held in reset strobes cycle_start every tick)
        if (xm_ack) begin xm_req <= 1'b0; xm_q <= xm_rdata; end
        if (xm_go && (mmu_x || (XROM != 0 && (rom_s || cart_s)))) begin
            xm_req <= 1'b1; xm_we <= mmu_x && !rnw_cyc; xm_wdata <= dout_cyc;
            xm_addr <= mmu_x ? {1'b1, mmu_xa} : rom_s ? {rom_hi ? xm_rom1 : fp_on ? xm_romp : xm_rom0, a[13:0]} : {xm_cart, a[13] & ~xm_cart8k, a[12:0]};
            xm_ti <= a[14:0]; xm_tf <= sc && !rom_hi && !mmu_x;
        end
    end
wire [7:0] xfer = r64 || mmu_x ? dout_cyc : rom_s ? rom_q : cart_s ? cart_q : dout_cyc;   // write cycle bus value
`ifdef VERILATOR
// sim check (XROM = 1): xm_late counts requests still open at their cycle's
// e_fall (must stay 0); xm_lmax = the most clks from cycle_start to an ack
reg [31:0] xm_late /*verilator public_flat_rd*/ = 32'd0;
reg [7:0]  xm_lmax /*verilator public_flat_rd*/ = 8'd0;
reg [7:0]  xm_lat = 8'd0;
always @(posedge clk) begin
    xm_lat <= cycle_start ? 8'd1 : xm_lat + {7'd0, xm_lat != 8'hff};
    if (xm_ack && xm_lat > xm_lmax) xm_lmax <= xm_lat;
    if ((XROM != 0 || MMU != 0) && e_fall && (xm_req || xm_go) && (mmu_x || (XROM != 0 && (rom_s || cart_s)))) xm_late <= xm_late + 32'd1;
end
`endif

// RAM_CLEAR (D32Next M5d): a cold reset is XRoar's hard reset, which clears
// the RAM (dragon_reset -> ram_clear, ram_init "pattern": 4-byte groups of
// 00/FF, the value inverted after every group except those at a multiple of
// 256).  Port A writes one byte per clk while reset is high (the board holds
// it >= 32768 clks, D64 65536); the counter wraps (D32: at 32K), so the
// pattern holds at any length (the 64K pattern is the 32K one twice).
reg  [15:0] rclr_a = 16'd0;
wire        rclr = RAM_CLEAR != 0 && reset;
always @(posedge clk)                       // (also the ROM cache clear, and the M10.4 sweep)
    if (reset) rclr_a <= rclr_a + 16'd1;
    else if (fp_on != fp_tc) rclr_a <= 16'd0;   // (a new swap restarts a sweep)
    else if (fp_clr && !fp_fill) rclr_a <= rclr_a + 16'd1;
wire [15:0] ra = rclr ? {rclr_a[15] & r64, rclr_a[14:0]} : DEBUG != 0 && dbg_stopped ? dbgx_ra :
                tm && !sc ? {tz[15] & r64, tz[14:0]} : {zcol[7] & r64, zcol[6:0], zrow};

always @(posedge clk) begin
    ram_q <= ram[ra];
    vdata <= ram[{vcol[7] & r64, vcol[6:0], vrow}];
    if (rclr) ram[ra] <= {8{rclr_a[8] ^ (|rclr_a[7:2] & ~rclr_a[2])}};
    else if (e_fall && !ram_we_n && ras0 && (!tm || sc)) ram[ra] <= xfer;
    else if (t_we) ram[ra] <= cpu_dout;
    else if (dbg_rw) ram[ra] <= mr_wdata[7:0];
end

// CART line (XRoar cart_rom_attach/do_firq, autorun): a toggle every
// EVENT_MS(100) = 1431818 ticks from machine creation (= our cold reset),
// starting with level 0.  Register values hold the level for the current tick.
localparam [20:0] CART_T = 21'd1431818;
reg [20:0] cart_cnt = 21'd0;
reg        cart_tgl = 1'b0, cart_lvl = 1'b0;
always @(posedge clk) begin
    if (reset) begin
        cart_cnt <= 21'd0; cart_tgl <= 1'b0; cart_lvl <= 1'b0;
    end else if (cep) begin
        cart_cnt <= cart_cnt == CART_T - 21'd1 ? 21'd0 : cart_cnt + 21'd1;
        if (cart_cnt == CART_T - 21'd1) begin
            cart_tgl <= 1'b1;
            if (cart_tgl) cart_lvl <= ~cart_lvl;
        end
    end
    if (sn_sh) {cart_cnt, cart_tgl, cart_lvl, sn_k[1]} <= {sn_k[0], cart_cnt, cart_tgl, cart_lvl};
end
wire cart_firq = cart_lvl & cart_autorun & cart_present;

// ---------------------------------------------------------------------------
// Media (D32Next M5b): register port, descriptors, the SRAM port arbiter and
// the dirty bitmap.  Every clk, not ce-only (rtl/board/ks3_timing.xdc
// ce_excl: mp_*, med_*, mr_*), not reset by `reset`.

reg  [3:0]   mp_dp = 4'd0, mp_wp = 4'd0;   // CTRL: drive present, write protect
reg          mp_tp = 1'b0;                 // CTRL: tape present
reg          mp_ra = 1'b0;                 // CTRL: tape recording wanted (M5f)
reg  [21:0]  mp_rbase = 22'd0, mp_rsize = 22'd0, mp_rwp = 22'd0, mp_rrp = 22'd0;   // record ring
reg  [21:0]  mp_cue = 22'd0;               // CUE: tape CUE table offset (M5g)
// tape recorder state (see TAPE RECORDER below)
localparam [23:0] RC_THR   = 24'd143181;    // TICKS_PER_SECOND / 100
localparam [22:0] RC_FLUSH = 23'd7159090;   // EVENT_MS(500)
reg         mp_rarm = 1'b0;                 // a tape output is open
reg         mp_rlvl = 1'b1;                 // last_tape_output bit 7
reg         mp_rmot = 1'b0;                 // tip->motor
reg         mp_rsv = 1'b0, mp_rs = 1'b0;    // cas sense set, value
reg  [23:0] mp_rpt = 24'd0;                 // pulse_ticks
reg  [23:0] mp_rcnt = 24'd0;                // ticks since last_write_cycle (saturating)
reg         mp_rflq = 1'b0;                 // flush event queued
reg  [22:0] mp_rfl = 23'd0;                 // ticks since it was queued
reg         mp_rneed = 1'b0;                // a motor-off would change the file
reg  [4:0]  mp_rpd = 5'd0;                  // pending {DW, PR, CL, DX, MO}
reg         mp_rmw = 1'b0;                  // the pending MO is a reset's: motor 0
reg         mp_rdk = 1'b0, mp_rdv = 1'b0;   // DW: CRA (else PA) write, CA2 / new PA7
reg         mp_rov = 1'b0, mp_rst = 1'b0;   // overflow; reset seen
reg  [27:0] mp_rff [0:15];                  // FIFO {kind, pulse, close, ticks}
reg  [3:0]  mp_rfw = 4'd0, mp_rfr = 4'd0;
reg         mp_rq = 1'b0, mp_rbz = 1'b0;    // byte request to the arbiter; record being written
reg  [1:0]  mp_rbn = 2'd0;
reg  [31:0] mp_rbw = 32'd0;
reg  [21:0] mp_rnw = 22'd0;                 // RWP after this record
wire        rc_busy = mp_rpd != 5'd0 || mp_rfw != mp_rfr || mp_rbz;
reg  [109:0] mp_base = 110'd0, mp_size = 110'd0;   // {tape, drive 3..0} x 22 bits
wire [3:0]   dsk_ins, dsk_bad;
wire [47:0]  dsk_geom;
integer      mp_j;
wire         mr_reg = mr_addr[9:5] == 5'd0 || mr_addr[9:1] == 9'h010;
reg  [2:0]   tf_cfg = 3'd0;                         // tapefast: {64K enable, short leader, enable} (0x020)
wire [2:0]   mr_m = mr_addr[3:1];          // medium of BASE/SIZE (0x10-0x19)
wire         mr_bs = mr_addr[9:4] == 6'd1 && mr_m <= 3'd4;

always @(posedge clk) begin
    mr_ack <= 1'b0;
    if (mr_req && mr_we) begin
        if (mr_addr == 10'd0) begin
            mp_dp <= mr_wdata[3:0]; mp_tp <= mr_wdata[4]; mp_ra <= mr_wdata[5]; mp_wp <= mr_wdata[11:8];
        end
        if (mr_addr == 10'h01a) mp_rbase <= mr_wdata[21:0];
        if (mr_addr == 10'h01b) mp_rsize <= mr_wdata[21:0];
        if (mr_addr == 10'h01d) mp_rrp <= mr_wdata[21:0];
        if (mr_addr == 10'h01e) mp_cue <= mr_wdata[21:0];
        if (mr_addr == 10'h020) tf_cfg <= mr_wdata[2:0];
        if (mr_addr == 10'h021) fp_cfg <= mr_wdata[16:0];
        for (mp_j = 0; mp_j < 5; mp_j = mp_j + 1)
            if (mr_bs && mr_m == mp_j[2:0]) begin
                if (!mr_addr[0]) mp_base[mp_j*22 +: 22] <= mr_wdata[21:0];
                else             mp_size[mp_j*22 +: 22] <= mr_wdata[21:0];
            end
    end
    if (mr_req && mr_reg) begin
        mr_ack <= 1'b1;
        mr_rdata <= mr_addr == 10'd0 ? {20'd0, mp_wp, 2'd0, mp_ra, mp_tp, mp_dp} :
                    mr_addr == 10'd1 ? {12'd0, mp_rarm, mp_rmot, mp_rov, rc_busy,
                                        dsk_geom[47], dsk_geom[35], dsk_geom[23], dsk_geom[11],
                                        dsk_bad, 4'd0, dsk_ins} :
                    mr_addr[9:1] == 9'h00d ? {10'd0, mr_addr[0] ? mp_rsize : mp_rbase} :
                    mr_addr[9:1] == 9'h00e ? {10'd0, mr_addr[0] ? mp_rrp : mp_rwp} :
                    mr_addr == 10'h01e ? {10'd0, mp_cue} :
                    mr_addr == 10'h020 ? {29'd0, tf_cfg} :
                    mr_addr == 10'h021 ? {14'd0, fp_on, fp_cfg} :
                    mr_addr[9:2] == 8'd1 ? {20'd0, dsk_geom[mr_addr[1:0] * 12 +: 12]} :
                    !mr_bs ? 32'd0 : {10'd0, mr_addr[0] ? mp_size[mr_m * 22 +: 22] : mp_base[mr_m * 22 +: 22]};
    end
    if (mp_dst == 2'd2 && mp_dop) begin mr_ack <= 1'b1; mr_rdata <= mp_dq; end
    if (mr_req && dbg_mr) begin mr_ack <= 1'b1; mr_rdata <= dbg_q; end
end

// SRAM port: requests from the FDC (registered strobe) and the CAS player
// (ce-qualified strobe) wait in mp_fq / mp_tq; one goes out when the port is
// idle (FDC first).  The base is added on the way in.
wire        fdc_req, fdc_we, tape_req;
wire [1:0]  fdc_drv;
wire [21:0] fdc_addr, tape_addr;
wire [7:0]  fdc_wdata;
reg         mp_fq = 1'b0, mp_tq = 1'b0, mp_fw = 1'b0, mp_busy = 1'b0;
reg  [1:0]  mp_own = 2'd0;                // request in flight: 0 FDC, 1 CAS player, 2 recorder
reg  [21:0] mp_fa = 22'd0, mp_ta = 22'd0;
reg  [7:0]  mp_fd = 8'd0;
// dirty bitmap: one bit per 256-byte SRAM block, 512 x 32 (one BRAM)
reg  [31:0] mp_dmap [0:511];
reg  [31:0] mp_dq = 32'd0, mp_hm = 32'd0;
reg  [8:0]  mp_da = 9'd0, mp_ha = 9'd0;
reg  [1:0]  mp_dst = 2'd0;
reg         mp_dop = 1'b0, mp_sp = 1'b0, mp_hp = 1'b0, mp_hw = 1'b0;
reg  [13:0] mp_si = 14'd0;
integer     mp_i;
initial for (mp_i = 0; mp_i < 512; mp_i = mp_i + 1) mp_dmap[mp_i] = 32'd0;

always @(posedge clk) begin
    // dirty bitmap: read-modify-write; a core write's mark before a helper op
    mp_dq <= mp_dmap[mp_da];
    case (mp_dst)
    2'd0: if (mp_sp) begin mp_da <= mp_si[13:5]; mp_dop <= 1'b0; mp_dst <= 2'd1; end
          else if (mp_hp) begin mp_da <= mp_ha; mp_dop <= 1'b1; mp_dst <= 2'd1; end
    2'd1: mp_dst <= 2'd2;
    default: begin
        if (!mp_dop) begin mp_dmap[mp_da] <= mp_dq | (32'd1 << mp_si[4:0]); mp_sp <= 1'b0; end
        else begin
            if (mp_hw) mp_dmap[mp_da] <= mp_dq & ~mp_hm;
            mp_hp <= 1'b0;
        end
        mp_dst <= 2'd0;
    end
    endcase
    if (mr_req && mr_addr[9] && !mp_hp) begin
        mp_hp <= 1'b1; mp_hw <= mr_we; mp_ha <= mr_addr[8:0]; mp_hm <= mr_wdata;
    end
    // SRAM port
    med_req <= 1'b0;
    if (fdc_req) begin
        mp_fq <= 1'b1; mp_fw <= fdc_we; mp_fd <= fdc_wdata;
        mp_fa <= mp_base[fdc_drv * 22 +: 22] + fdc_addr;
    end
    if (tape_req) begin mp_tq <= 1'b1; mp_ta <= mp_base[88 +: 22] + tape_addr; end
    if (med_ack) mp_busy <= 1'b0;
    else if (!mp_busy && mp_fq) begin
        med_req <= 1'b1; med_we <= mp_fw; med_addr <= mp_fa; med_wdata <= mp_fd;
        mp_fq <= 1'b0; mp_own <= 2'd0; mp_busy <= 1'b1;
        if (mp_fw) begin mp_sp <= 1'b1; mp_si <= mp_fa[21:8]; end
    end else if (!mp_busy && mp_tq) begin
        med_req <= 1'b1; med_we <= 1'b0; med_addr <= mp_ta;
        mp_tq <= 1'b0; mp_own <= 2'd1; mp_busy <= 1'b1;
    end else if (!mp_busy && mp_rq) begin
        med_req <= 1'b1; med_we <= 1'b1; med_addr <= mp_rbase + mp_rwp + {20'd0, mp_rbn}; med_wdata <= mp_rbw[mp_rbn * 8 +: 8];
        mp_own <= 2'd2; mp_busy <= 1'b1;
    end
end

// DragonDOS cartridge (XRoar dragondos.c): FDC + latch on P2, drives 0-3.
// CoCo (M7): the RS-DOS cartridge (rsdos.c, WD2793): DRQ/INTRQ drive HALT.
wire       dos_nmi, dos_drq, dos_den, dos_halt;
wire [7:0] dos_dout;
wd2797 #(.RSDOS(COCO)) fdc (
    .clk(clk), .ce(cep), .reset(reset), .soft_reset(warm & cart_dos),
    .access(e_fall && s_cyc == 3'd6 && cart_dos), .rnw(rnw_cyc), .a(a_cyc), .din(dout_cyc),
    .dout(dos_dout), .dout_en(dos_den), .nmi(dos_nmi), .drq(dos_drq), .halt(dos_halt),
    .dsk_req(fdc_req), .dsk_we(fdc_we), .dsk_drv(fdc_drv), .dsk_addr(fdc_addr), .dsk_wdata(fdc_wdata),
    .dsk_rdata(med_rdata), .dsk_ack(med_ack && mp_own == 2'd0),
    .becker(becker), .dsk_present(mp_dp & {4{cart_dos}}), .dsk_wp(mp_wp), .dsk_size(mp_size[87:0]),
    .dsk_ins(dsk_ins), .dsk_bad(dsk_bad), .dsk_geom(dsk_geom), .regs(fdc_regs),
    .fast(fast_media), .busy(fdc_busy),
    .sn_sh(sn_sh), .sn_i(sn_c5), .sn_o(sn_c6), .quiet(fdc_quiet), .idle(fdc_idle));

// Becker port (P1; XRoar becker.c on the DOS cartridge, see "becker" in the
// header): two 1 KiB byte queues in one 2048 x 8 true dual-port RAM (one
// RAMB18).  Port A (machine side): a CPU data write at its cycle end, else
// the read of the receive queue's head into bk_qa; port B (outside): a
// received byte, else the read of the send queue's head into bk_qb.
// bk_rok/bk_tok: the head register holds the byte at the read pointer (set
// one clk after an undisturbed read, so a byte written in clk n is seen from
// n+2; CPU accesses are >= 2 clks apart).  XRoar reads the socket on every
// status read (wall-clock arrival), so only the byte streams compare.
reg  [7:0]  bk_mem [0:2047];
reg  [9:0]  bk_twp = 10'd0, bk_trp = 10'd0, bk_rwp = 10'd0, bk_rrp = 10'd0;
reg  [7:0]  bk_qa = 8'd0, bk_qb = 8'd0;
reg         bk_rok = 1'b0, bk_tok = 1'b0;
wire        bk_sel = becker && cart_dos && s_cyc == 3'd6 && a_cyc[3] == (COCO == 0);
wire        bk_st  = bk_sel && a_cyc[1:0] == 2'd1;
wire        bk_dt  = bk_sel && a_cyc[1:0] == 2'd2;
wire        bk_tw  = e_fall && bk_dt && !rnw_cyc && bk_twp + 10'd1 != bk_trp;
wire        bk_rr  = e_fall && bk_dt && rnw_cyc && bk_rok;
wire        bk_rw  = bk_rx_valid && becker && bk_rwp + 10'd1 != bk_rrp;
wire        bk_tr  = bk_tx_ready && bk_tok;
wire [10:0] bk_aa  = bk_tw ? {1'b0, bk_twp} : {1'b1, bk_rrp};
wire [10:0] bk_ab  = bk_rw ? {1'b1, bk_rwp} : {1'b0, bk_trp};
wire [9:0]  bk_free = bk_rrp - bk_rwp - 10'd1;
assign bk_tx_data  = bk_qb;
assign bk_tx_valid = bk_tok;
assign bk_rx_ready = becker && bk_free >= 10'd16;
always @(posedge clk)
    if (bk_tw) bk_mem[bk_aa] <= dout_cyc;
    else bk_qa <= bk_mem[bk_aa];
always @(posedge clk)
    if (bk_rw) bk_mem[bk_ab] <= bk_rx_data;
    else bk_qb <= bk_mem[bk_ab];
always @(posedge clk)
    if (reset || !becker) begin
        bk_twp <= 10'd0; bk_trp <= 10'd0; bk_rwp <= 10'd0; bk_rrp <= 10'd0;
        bk_rok <= 1'b0; bk_tok <= 1'b0;
    end else begin
        if (bk_tw) bk_twp <= bk_twp + 10'd1;
        if (bk_tr) bk_trp <= bk_trp + 10'd1;
        if (bk_rw) bk_rwp <= bk_rwp + 10'd1;
        if (bk_rr) bk_rrp <= bk_rrp + 10'd1;
        bk_rok <= !bk_tw && !bk_rr && bk_rwp != bk_rrp;
        bk_tok <= !bk_rw && !bk_tr && bk_twp != bk_trp;
    end

// ---------------------------------------------------------------------------
// PIAs

wire [7:0] p0_dout, p0_pa_out_sink, p0_pb_out_source, p0_pb_out_sink;
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0] p1_dout, p1_pa_out_sink, p1_pb_out_source, p1_pb_out_sink;   // PA1-0, PB2/PB0 outputs unused
/* verilator lint_on UNUSEDSIGNAL */
wire       p0_ca2, p0_cb2_src, p0_cb2_snk, p1_cb2_src, p1_cb2_snk;
wire       tape_level;                // TAPE: CAS player level
wire       p0_irqa, p0_irqb, p1_irqa, p1_irqb;
wire [7:0] p0_pa_in_sink, p0_pb_in_source, p0_pb_in_sink;
wire [7:0] p1_pb_in_source, p1_pb_in_sink;
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0] p1_ddra, p1_ora, p1_cra;       // recorder: PA7 after a PA write
wire [7:0] p0_ddra, p0_ora, p0_cra, p0_ddrb, p0_orb, p0_crb, p1_ddrb, p1_orb, p1_crb;   // debug shadows
/* verilator lint_on UNUSEDSIGNAL */

// CB1 = FS.  XRoar's PIA0 CB1 latch is 0 at power-on and its first FS event
// is the fall at 209760, which is therefore not an edge: present FS to the
// PIA only once it has been low.  CA1 = HS: XRoar's latch rises at tick 64
// (mc6847_unpause); here it rises at tick 1, which nothing can observe.
reg fs_seen_low = 1'b0;
always @(posedge clk) begin
    if (reset) fs_seen_low <= 1'b0;
    else if (cep && !fs_n) fs_seen_low <= 1'b1;
    if (sn_sh) {fs_seen_low, sn_k[2]} <= {sn_k[1], fs_seen_low};
end

/* verilator lint_off PINCONNECTEMPTY */
pia6821 pia0 (
    .clk(clk), .ce(cep), .reset(reset | (warm & ~pia_rd[0]) | pia_late[0]),
    .access(e_fall && p0_cs), .rnw(rnw_cyc), .rs(a_cyc[1:0]), .din(dout_cyc), .dout(p0_dout),
    .pa_in_sink(p0_pa_in_sink), .pa_out_sink(p0_pa_out_sink),
    .pb_in_source(p0_pb_in_source), .pb_in_sink(p0_pb_in_sink),
    .pb_out_source(p0_pb_out_source), .pb_out_sink(p0_pb_out_sink),
    .ca1((hs_n ^ (COCO_PAL != 0)) & started), .cb1(fs_n & fs_seen_low),   // PAL CoCo: hs_invert
    .ca2_in_sink(1'b1), .cb2_in_source(1'b0), .cb2_in_sink(1'b1),
    .ca2_out_sink(p0_ca2), .cb2_out_source(p0_cb2_src), .cb2_out_sink(p0_cb2_snk),
    .irqa(p0_irqa), .irqb(p0_irqb),
    .pa_preread(), .pb_preread(), .pa_postwrite(), .pb_postwrite(),
    .ca_postwrite(), .cb_postwrite(),
    .ddra(p0_ddra), .ora(p0_ora), .cra(p0_cra), .ddrb(p0_ddrb), .orb(p0_orb), .crb(p0_crb),
    .sn_sh(sn_sh), .sn_i(sn_c2), .sn_o(sn_c3));

pia6821 pia1 (
    .clk(clk), .ce(cep), .reset(reset | (warm & ~pia_rd[1]) | pia_late[1]),
    .access(e_fall && p1_cs), .rnw(rnw_cyc), .rs(a_cyc[1:0]), .din(dout_cyc), .dout(p1_dout),
    .pa_in_sink({7'h7f, ~(cas_in & tape_level)}), .pa_out_sink(p1_pa_out_sink),
    .pb_in_source(p1_pb_in_source), .pb_in_sink(p1_pb_in_sink),
    .pb_out_source(p1_pb_out_source), .pb_out_sink(p1_pb_out_sink),
    .ca1(1'b0), .cb1(cart_dos && COCO == 0 ? dos_drq : cart_firq),   // printer ACK: none; CART
    .ca2_in_sink(1'b1), .cb2_in_source(1'b0), .cb2_in_sink(1'b1),
    .ca2_out_sink(), .cb2_out_source(p1_cb2_src), .cb2_out_sink(p1_cb2_snk),
    .irqa(p1_irqa), .irqb(p1_irqb),
    .pa_preread(), .pb_preread(), .pa_postwrite(), .pb_postwrite(),
    .ca_postwrite(), .cb_postwrite(),
    .ddra(p1_ddra), .ora(p1_ora), .cra(p1_cra), .ddrb(p1_ddrb), .orb(p1_orb), .crb(p1_crb),
    .sn_sh(sn_sh), .sn_i(sn_c3), .sn_o(sn_c4));
/* verilator lint_on PINCONNECTEMPTY */

assign irq  = p0_irqa | p0_irqb;
assign firq = p1_irqa | p1_irqb;

// PIA_VALUE_CA2/CB2 with the Cx2 inputs above
wire p0_ca2_v = p0_ca2;
wire p0_cb2_v = p0_cb2_src & p0_cb2_snk;
wire p1_cb2_v = p1_cb2_src & p1_cb2_snk;

// ---------------------------------------------------------------------------
// Keyboard (XRoar dragon_keyboard_update + keyboard_read_matrix, ghosting
// included) and joystick comparator (joystick_update).
//
// keyboard_read_matrix's two "repeat until no change" loops compute the least
// fixed point, from the PIA's initial row/column lows, of the two rules
//   A: row r low and key (r,c) down -> column c low, and every row with a key
//      down in column c low;
//   B: column c low and key (r,c) down -> row r low, and every column with a
//      key down in row r low.
// (Loop 1 closes under A; loop 2 then closes under B, and a row it lowers also
// gets all its key columns lowered, which is A's effect, so the result is
// closed under both, and every change is forced, so it is the least fixed
// point.)  Its final "sink" pass is then a no-op and its "source" pass is one
// level of propagation.  The least fixed point does not depend on evaluation
// order, so it is computed here by parallel half-steps, four per clk
// (columns, rows, columns, rows), from registered inputs: a shortest path in
// the 7+8 node row/column graph has at most 14 hops, which takes at most 4
// clks (3 hops in the first if it starts at a column).
//
// Latency: an input change first seen in clk X (a PIA0 output register
// written at e_fall W shows in clk W+1; keys/fire change any time) restarts
// the iteration; the result registers hold the final value from clk X+5.  A
// PIA0 read is at least one CPU cycle after the write, >= 8 ticks: >= 8 clks
// with ce = 1, 16 on the board.  So every read after a PIA write sees XRoar's
// value.  (XRoar recomputes before every read with the key state of that
// moment; keys changing less than 5 clks before a read are seen late, which
// only a scripted key change at the very tick of a read could show.)
localparam KIN = 56 + 2 + 8 + 8 + 8;
// CoCo: keys[] in Dragon DSCAN codes onto the CoCo matrix (row (r + 4) % 6, row 6 kept)
wire [55:0] keys_m = COCO != 0 ? {keys[55:48], keys[15:0], keys[47:16]} : keys;
wire [KIN-1:0] kin_now = {keys_m, joy_fire, p0_pa_out_sink, p0_pb_out_source, p0_pb_out_sink};
reg  [KIN-1:0] kin = {KIN{1'b0}};
reg  [6:0] r_low = 7'd0, row_lo = 7'd0;     // 1 = row/column pulled low
reg  [7:0] c_low = 8'd0, col_lo = 8'd0, col_src = 8'd0;

function [7:0] cstep(input [6:0] rl, input [7:0] cl, input [55:0] k);
    integer c, r;
    begin
        cstep = cl;
        for (c = 0; c < 8; c = c + 1)
            for (r = 0; r < 7; r = r + 1)
                if (rl[r] && k[r*8 + c]) cstep[c] = 1'b1;
    end
endfunction
function [6:0] rstep(input [6:0] rl, input [7:0] cl, input [55:0] k);
    integer c, r;
    begin
        rstep = rl;
        for (r = 0; r < 7; r = r + 1)
            for (c = 0; c < 8; c = c + 1)
                if (cl[c] && k[r*8 + c]) rstep[r] = 1'b1;
    end
endfunction

wire        k_new = kin_now != kin;
wire [55:0] k_keys = k_new ? kin_now[KIN-1 -: 56] : kin[KIN-1 -: 56];
wire [6:0]  rl0 = k_new ? ~kin_now[22:16] | {5'd0, kin_now[25:24]} : r_low;
wire [7:0]  cl0 = k_new ? ~kin_now[7:0] : c_low;
wire [7:0]  cl1 = cstep(rl0, cl0, k_keys);
wire [6:0]  rl1 = rstep(rl0, cl1, k_keys);
wire [7:0]  cl2 = cstep(rl1, cl1, k_keys);
wire [6:0]  rl2 = rstep(rl1, cl2, k_keys);

// source pass (from the registered inputs): rows sourced by sourcing columns,
// then columns sourced by the sourcing rows
reg  [7:0] row_src_n, col_src_n;
integer    si, sj;
always @* begin
    row_src_n = kin[23:16];
    for (si = 0; si < 8; si = si + 1)
        for (sj = 0; sj < 7; sj = sj + 1)
            if (kin[8 + si] && kin[KIN-56 + sj*8 + si]) row_src_n[sj] = 1'b1;
    col_src_n = kin[15:8];
    for (sj = 0; sj < 7; sj = sj + 1)
        for (si = 0; si < 8; si = si + 1)
            if (row_src_n[sj] && kin[KIN-56 + sj*8 + si]) col_src_n[si] = 1'b1;
end

always @(posedge clk) begin
    kin <= kin_now;
    r_low <= rl2;
    c_low <= cl2;
    row_lo <= r_low;
    col_lo <= c_low;
    col_src <= col_src_n;
end

wire [15:0] js_value  = joy_axis[{p0_cb2_v, p0_ca2_v}*16 +: 16];
wire [15:0] dac_value = {p1_pa_out_sink[7:2], 2'b10, 8'h00};
assign p0_pa_in_sink   = {js_value >= dac_value, ~row_lo};
// 64K CoCo: PB6 reads PIA1's PB2 output (pia0b_data_preread_coco64k)
wire   p1_pb2 = p1_pb_out_source[2] & p1_pb_out_sink[2];
assign p0_pb_in_source = COCO != 0 ? {col_src[7], p1_pb2, col_src[5:0]} : col_src;
assign p0_pb_in_sink   = COCO != 0 ? {~col_lo[7], p1_pb2, ~col_lo[5:0]} : ~col_lo;

// ---------------------------------------------------------------------------
// PIA1 port B inputs: PB0 printer BUSY (pull-up source; no printer = not
// busy = sink), PB1 single-bit sound feedback, PB2 RAM size (32K: sink;
// D64: ROMSEL output with a pull-up, source).
//
// Feedback (sound.c sound_update -> single_bit_feedback): pin pulled low
// when sbs_enabled || bus_level >= 0.3, else pulled high.  bus_level is a
// pure function of the sound state except with mux and SBS both disabled,
// where it holds.  XRoar recomputes it on every change of that state, so
// evaluating it every tick is equivalent.  Before the first sound_update
// with the feedback delegate attached (first FS rise, or first change) the
// pin has XRoar's default connection (no source, no sink).  Thresholds
// computed with XRoar's float arithmetic.
assign dac         = p1_pa_out_sink[7:2];
assign sbs_enabled = !(p1_pb_out_source[1] ^ p1_pb_out_sink[1]);
assign sbs_level   = p1_pb_out_source[1] & p1_pb_out_sink[1];
assign mux_enabled = p1_cb2_v;
assign mux_source  = {p0_cb2_v, p0_ca2_v};

// tapefast (rtl/cas_fast.v, instance below the debug unit): its hold and
// fast-forward of the player, and the substituted code on the CPU's reads
wire        tf_hold, tf_ffgo, tf_ffbusy, tf_active, tf_sub;
wire [23:0] tf_ffn;
wire [22:0] tf_cnt;
wire [7:0]  tf_d;

// ---------------------------------------------------------------------------
// TAPE: CAS player (rtl/cas_player.v).  XRoar's tape motor follows PIA1 CA2
// at each CRA write (pia1a_control_postwrite); the value is decoded here from
// the write data so the player acts in the write's own e_fall clk:
// CA2 = 0 only for CRA[5:3] = 110 (output, reset).
cas_player tape (
    .clk(clk), .ce(cep), .reset(reset), .warm(warm),
    .present(mp_tp), .size(mp_size[88 +: 22]), .cue(mp_cue),
    .cra_wr(e_fall && p1_cs && a_cyc[1:0] == 2'd1 && !rnw_cyc),
    .ca2_new(!(dout_cyc[5] & dout_cyc[4] & !dout_cyc[3])),
    .hold(tf_hold), .ff_go(tf_ffgo), .ff_n(tf_ffn), .ff_busy(tf_ffbusy), .active_o(tf_active), .cnt_o(tf_cnt),
    .level(tape_level), .motor(cas_motor),
    .rd_req(tape_req), .rd_addr(tape_addr), .rd_data(med_rdata), .rd_ack(med_ack && mp_own == 2'd1),
    .sn_sh(sn_sh), .sn_i(sn_c6), .sn_o(sn_c7));

// ---------------------------------------------------------------------------
// TAPE RECORDER (D32Next M5f): XRoar 1.12.1 tape.c tape_update_output /
// update_motor / flush_output / tape_close_writing and the front of
// tape_cas.c cas_sample_out / cas_motor_off, tick-exact.  The rest of the
// .CAS writer (pulse analysis, bits, CUE data) is C code on the helper
// (fw/caswr.c), fed with the records written here into an SRAM ring.
//
// XRoar's view: last_tape_output = PIA1 PA out_sink & $FC, of which the CAS
// writer only uses bit 7 (sense = sample >= $80): mp_rlvl.  tape_update_output
// is called at every PIA1 DDRA/PRA write (data_postwrite, with the new value)
// and CRA write (control_postwrite, after tape_set_motor), by the flush event
// every EVENT_MS(500) from motor-on, and by mc6821_reset; when the motor is on
// and a tape is being written it passes (old level, ticks since the last such
// call) to cas_sample_out, whose sense / pulse_ticks / silence loop are here:
//   sense unset            -> sense = level, then as "same"
//   same level             -> pulse_ticks += ticks; if >= 143181: S record
//                             (commit_data + add_silence(pulse_ticks)), 0
//   level changed          -> P record (pulse_out(pulse_ticks)), pulse_ticks
//                             = ticks, sense = level
// Motor off (a CRA write with CA2 0 while recording) = cas_motor_off: an M
// record carrying the "flush last pulse" pulse_out(pulse_ticks) if the sense
// was set; then sense unset.  Motor on (CA2 1) queues the flush event if it
// isn't (XRoar: also restarts last_write_cycle, so the call has 0 ticks).
// A reset (warm or cold: dragon_reset -> mc6821_reset, tape_reset) closes
// the output as XRoar's tape_close_writing: PIA reset call, close call
// (level 1), cas_motor_off, motor 0.  D32Next then re-opens the same file at
// once (the M record has the close flag; the helper re-runs the open), where
// XRoar stops writing until the user attaches a file again.  Disarm (CTRL
// [5] 1 -> 0) = tape_close_writing; arm (0 -> 1) = tape_open_writing: sense
// unset, flush event not queued, ticks counted from the arm.
//
// Calls at the same tick (flush + CPU write; a write, then the reset's calls)
// are done in successive clks, the later ones with 0 ticks (mp_rpd: pending
// deferred write, PIA-reset call, close call, disarm call, close motor-off);
// nothing else happens to the recorder within those few clks.  Records go
// through a 16-entry FIFO to the media port (lowest priority), 4 bytes each,
// little-endian, at ring BASE + RWP; RWP wraps at SIZE; a record that would
// reach RRP (the helper's read offset), or a full FIFO, is dropped and sets
// the overflow flag (STAT [17], cleared by an arm).  Record word: [31:30]
// kind (0 P, 1 S, 2 M), [29] M with a pulse, [28] M is a close, [23:0] ticks.
// All state is mp_r* (every clk; ce-only parts are enabled by cep).
wire rc_pa   = e_fall && p1_cs && a_cyc[1:0] == 2'd0 && !rnw_cyc;
wire rc_cra  = e_fall && p1_cs && a_cyc[1:0] == 2'd1 && !rnw_cyc;
wire rc_rst  = warm | (reset & !mp_rst);
wire rc_fl   = cep && mp_rflq && mp_rfl == RC_FLUSH;
wire rc_live = rc_fl | rc_pa | rc_cra;
// the op of this clk: flush, CPU write (live or deferred), PIA reset call
// (at once when the reset is the only event), close call, disarm call, close
wire op_fl = rc_fl;
wire op_w  = (!rc_fl & (rc_pa | rc_cra)) | (!rc_live & mp_rpd[4]);
wire op_pr = !rc_live & ((rc_rst & mp_rpd == 5'd0) | (mp_rpd[4:3] == 2'b01));
wire op_cl = !rc_live & !rc_rst & mp_rpd[4:2] == 3'b001;
wire op_dx = !rc_live & !rc_rst & mp_rpd[4:1] == 4'b0001;
wire op_mo = !rc_live & !rc_rst & mp_rpd == 5'b00001;
wire w_cra = rc_live ? rc_cra : mp_rdk;
wire w_val = rc_live ? (rc_cra ? !(dout_cyc[5] & dout_cyc[4] & !dout_cyc[3])
                               : p1_cra[2] ? dout_cyc[7] | ~p1_ddra[7] : p1_ora[7] | ~dout_cyc[7])
                     : mp_rdv;
wire w_fresh = op_w & w_cra & w_val & mp_rarm & !mp_rflq;   // motor on: flush queued, ticks restart
wire w_moff  = op_w & w_cra & !w_val & mp_rarm;             // motor off: cas_motor_off
// the call (cas_sample_out) and its ticks
wire        c_do = mp_rarm & (op_fl | (op_w & (w_cra ? w_val : mp_rmot)) | ((op_pr | op_cl | op_dx) & mp_rmot));
wire [23:0] c_l  = (w_fresh | (op_w & !rc_live) | (op_pr & !rc_rst) | op_cl) ? 24'd0 : mp_rcnt;
wire        c_df = mp_rsv && mp_rlvl != mp_rs;
wire [24:0] c_sm = {1'b0, mp_rpt} + {1'b0, c_l};
wire        c_si = !c_df && c_sm >= {1'b0, RC_THR};
wire        m_do = w_moff | (op_mo & mp_rarm);
wire        r_push = (c_do & (c_df | c_si)) | (m_do & (op_mo | mp_rneed));
wire [27:0] r_rec  = m_do ? {2'd2, mp_rsv, op_mo, mp_rpt} : c_df ? {4'd0, mp_rpt} : {4'd4, c_sm[23:0]};
wire        rc_ffull = mp_rfw + 4'd1 == mp_rfr;
wire [21:0] rc_nwp = mp_rwp + 22'd4 == mp_rsize ? 22'd0 : mp_rwp + 22'd4;

always @(posedge clk) begin
    mp_rst <= reset;
    // ticks since the last call / since the flush event was queued
    if (cep) mp_rcnt <= ((c_do & rc_live) | w_fresh ? 24'd0 : mp_rcnt) + {23'd0, ~&mp_rcnt};
    if (cep) mp_rfl <= rc_fl | w_fresh ? 23'd1 : mp_rfl + 23'd1;
    // pending ops
    if (rc_live) begin
        if (rc_fl & (rc_pa | rc_cra)) begin
            mp_rpd[4] <= 1'b1; mp_rdk <= rc_cra; mp_rdv <= w_val;
        end
    end else if (op_w) mp_rpd[4] <= 1'b0;
    if (rc_rst) begin
        mp_rpd[3:0] <= {rc_live, 1'b1, 1'b0, 1'b1};
        mp_rmw <= 1'b1;
        mp_rflq <= 1'b0;                    // tape_close_writing dequeues the flush event
    end else begin
        if (op_pr) mp_rpd[3] <= 1'b0;
        if (op_cl) mp_rpd[2] <= 1'b0;
        if (op_dx) mp_rpd[1] <= 1'b0;
        if (op_mo) mp_rpd[0] <= 1'b0;
    end
    if (op_pr) mp_rlvl <= 1'b1;             // mc6821_reset: out_sink $FF
    if (op_w) begin
        if (w_cra) mp_rmot <= w_val; else mp_rlvl <= w_val;
    end
    if (op_mo & mp_rmw) mp_rmot <= 1'b0;    // tape_reset
    if (w_fresh) mp_rflq <= 1'b1;
    if (m_do) mp_rflq <= 1'b0;
    // the call
    if (c_do) begin
        mp_rsv <= 1'b1; mp_rs <= mp_rlvl; mp_rneed <= 1'b1;
        mp_rpt <= c_df ? c_l : c_si ? 24'd0 : c_sm[23:0];
    end
    if (m_do) begin
        mp_rsv <= 1'b0; mp_rpt <= 24'd0; mp_rneed <= 1'b0;
        if (op_mo & !mp_ra) mp_rarm <= 1'b0;    // disarm done
    end
    // arm / disarm (CTRL [5]), between ops
    if (!rc_live && !rc_rst && mp_rpd == 5'd0) begin
        if (mp_ra && !mp_rarm) begin
            mp_rarm <= 1'b1; mp_rsv <= 1'b0; mp_rpt <= 24'd0; mp_rneed <= 1'b1; mp_rflq <= 1'b0;
            mp_rcnt <= 24'd0; mp_rwp <= 22'd0; mp_rov <= 1'b0;
        end else if (!mp_ra && mp_rarm) begin
            mp_rpd[1:0] <= 2'b11; mp_rmw <= 1'b0;
        end
    end
    // FIFO and ring writer
    if (r_push) begin
        if (rc_ffull) mp_rov <= 1'b1;
        else begin mp_rff[mp_rfw] <= r_rec; mp_rfw <= mp_rfw + 4'd1; end
    end
    if (med_req && mp_own == 2'd2) mp_rq <= 1'b0;
    if (!mp_rbz && mp_rfw != mp_rfr) begin
        mp_rfr <= mp_rfr + 4'd1;
        mp_rbw <= {mp_rff[mp_rfr][27:24], 4'd0, mp_rff[mp_rfr][23:0]};
        mp_rnw <= rc_nwp;
        if (rc_nwp == mp_rrp) mp_rov <= 1'b1;
        else begin mp_rbz <= 1'b1; mp_rbn <= 2'd0; mp_rq <= 1'b1; end
    end
    if (med_ack && mp_own == 2'd2) begin
        mp_rbn <= mp_rbn + 2'd1;
        if (mp_rbn == 2'd3) begin mp_rbz <= 1'b0; mp_rwp <= mp_rnw; end
        else mp_rq <= 1'b1;
    end
end

wire [10:0] snd_state = {sbs_enabled, sbs_level, mux_enabled,
                         mux_enabled ? mux_source : 2'd0,
                         (mux_enabled && mux_source == 2'd0) ? dac : 6'd0};
reg  [10:0] snd_prev = 11'd0;
reg         snd_valid = 1'b0, bus_hi = 1'b0, fs_prev = 1'b1;
reg         bus_hi_new;
always @* begin
    bus_hi_new = bus_hi;
    if (mux_enabled)
        case (mux_source)
        2'd0:    bus_hi_new = !sbs_enabled ? dac >= 6'd17 : sbs_level ? dac >= 6'd3 : dac >= 6'd28;
        2'd1:    bus_hi_new = 1'b1;           // tape (any level)
        default: bus_hi_new = 1'b0;           // cartridge / AY: silent
        endcase
    else if (sbs_enabled)
        bus_hi_new = sbs_level;
end
wire fb_low = sbs_enabled | bus_hi;

always @(posedge clk) begin
    if (reset) begin
        snd_prev <= 11'd0; snd_valid <= 1'b0; bus_hi <= 1'b0; fs_prev <= 1'b1;
    end else if (cep) begin
        snd_prev <= snd_state;
        fs_prev <= fs_n;
        bus_hi <= bus_hi_new;
        if (snd_state != snd_prev || (fs_n && !fs_prev)) snd_valid <= 1'b1;
    end
    if (sn_sh) {snd_prev, snd_valid, bus_hi, fs_prev, sn_k[3]} <= {sn_k[2], snd_prev, snd_valid, bus_hi, fs_prev};
end

// CoCo: PB0 unconnected; PB2 reads PIA0's PB6 output (pia1b_data_preread_coco64k)
wire   p0_pb6 = p0_pb_out_source[6] & p0_pb_out_sink[6];
assign p1_pb_in_source = {5'd0, COCO != 0 ? p0_pb6 : m64, snd_valid & ~fb_low, COCO == 0};
assign p1_pb_in_sink   = {5'h1f, COCO != 0 ? p0_pb6 : m64, ~(snd_valid & fb_low), COCO != 0};
// D64 ROM select: PIA_VALUE_B bit 2 = out_sink[2] with the pull-up above
assign rom_hi = m64 && !p1_pb_out_sink[2];

// ---------------------------------------------------------------------------
// MOS6551 ACIA (Dragon 64; XRoar mos6551.c, "completely non-functional"):
// status $10 (TDRE; bit 7 is never set, so the read's clear does nothing),
// receive data 0, writes: transmit ignored, $FF05 = programmed reset
// (command bits 4-0 = 00010), command, control.  Reset at every machine
// reset (dragon64_reset -> mos6551_reset); a write in the cycle of a warm
// reset is overwritten by it (XRoar resets after the cycle).
reg  [7:0] acia_cmd = 8'd0, acia_ctl = 8'd0;
wire [7:0] acia_q = a_cyc[1:0] == 2'd1 ? 8'h10 : a_cyc[1:0] == 2'd2 ? acia_cmd :
                    a_cyc[1:0] == 2'd3 ? acia_ctl : 8'h00;
always @(posedge clk) begin
    if (reset || warm) begin acia_cmd <= 8'd0; acia_ctl <= 8'd0; end
    else if (e_fall && s_cyc == 3'd4 && io_a2 && !rnw_cyc)
        case (a_cyc[1:0])
        2'd1:    acia_cmd <= {acia_cmd[7:5], 5'h02};
        2'd2:    acia_cmd <= dout_cyc;
        2'd3:    acia_ctl <= dout_cyc;
        default: ;
        endcase
    if (sn_sh) {acia_cmd, acia_ctl, sn_k[4]} <= {sn_k[3], acia_cmd, acia_ctl};
end

// ---------------------------------------------------------------------------
// VDG: mode from PIA1 PB7..3 (dragon_update_vdg_mode), ¬INT/EXT = GM0 inside

assign vmode = {p1_pb_out_source[7:3] & p1_pb_out_sink[7:3], 3'd0};

vdg6847 #(.T1(VDG_T1),
    .PAL_STOP0(COCO != 0 ? 9'd16 : 9'd262), .PAL_DELAY0(COCO != 0 ? 5'd24 : 5'd25),
    .PAL_STOP1(COCO != 0 ? 9'd256 : 9'd254), .PAL_DELAY1(COCO != 0 ? 5'd26 : 5'd25)) vdg (
    .clk(clk), .ce(cep), .reset(reset), .soft_reset(warm),
    .gm(vmode[6:4]), .ag(vmode[7]), .css(vmode[3]),
    .vdg_fetch(vdg_fetch), .vdata(vdata),
    .hs_n(hs_n), .fs_n(fs_n),
    .pixel(pixel), .pix_valid(pix_valid), .line_start(line_start),
    .frame_start(frame_start), .burst(burst), .pix_blank(pix_blank),
    .in_padding(in_padding), .pal(COCO == 0 || COCO_PAL != 0), .pal_hs_inhibit(m64 && D64_HS_INHIBIT != 0),
    .sn_sh(sn_sh), .sn_i(sn_c4), .sn_o(sn_c5), .vb(vdg_vb));

// ---------------------------------------------------------------------------
// Data transfer at cycle end

always @* begin
    case (s_cyc)
    3'd0:    rd0 = ras0_cyc ? ram_q : 8'hff;   // RAS1: bank absent on a 32K machine
    3'd1,
    3'd2:    rd0 = rom_q;
    3'd3:    rd0 = cart_present ? cart_q : dbus;
    3'd4:    rd0 = io_a2 ? acia_q : p0_dout;
    3'd5:    rd0 = io_a2 ? dbus : p1_dout;   // D64: nothing at $FF24-$FF27 etc.
    3'd6:    rd0 = bk_st ? {6'd0, bk_rok, 1'b0} : bk_dt ? (bk_rok ? bk_qa : 8'd0) :   // P2: Becker port,
                  cart_dos && dos_den ? dos_dout : dbus;                         // DragonDOS FDC
    default: rd0 = dbus;                   // P2 (S6) / no device
    endcase
    if (mmu_x) rd0 = xm_q;                 // MMU: the board's RAM
    else if (mmu_rg) rd0 = mmu_tr[{a_cyc, 3'b000} +: 8];
    else if (mmu_w9) rd0 = a_cyc[0] ? mmu_i1 : mmu_i0;
end
assign rd = tf_sub ? tf_d : rd0;        // tapefast: a trapped ROM routine's substitute

always @(posedge clk) begin
    if (cs) dbus <= cyc_data;
    if (sn_sh) {dbus, sn_k[5]} <= {sn_k[4], dbus};
end

// the CPU's cycles (turbo: also the fast ones; a posted write at its strobe)
assign cyc_end  = cs;
assign cyc_addr = a;
assign cyc_rnw  = cs_t ? rnw : rnw_cyc;
assign cyc_data = cs_t ? t_val : rnw_cyc ? rd : xfer;

// ---------------------------------------------------------------------------
// CPU debug unit (D32Next M11, DEBUG = 1; docs/investigations/debug-monitor.md
// section 1; register map in the header, "DEBUG").  It stops the whole machine
// through cep, at XRoar's instruction_hook point: the CPU's BOUNDARY (FETCH_I1
// fetching an opcode, interrupt check passed) in the window from the clk
// after an e_fall up to the next tick (dbg_bwin), before the SAM starts the
// opcode fetch cycle.  From the Dragon's view time stops, as with `pause`.
// hit is combinational from the CPU registers (they change only at e_fall),
// so the stop is in the first tick of the window; dbg_stopped keeps it (an
// edit that ends the boundary, e.g. CC.I cleared with an IRQ pending, does
// not restart the machine).  GO clears it and sets dbg_skip, which masks
// the current boundary until the CPU's next e_fall.  The one-shot stops
// (BRK, STEP, TBP, FINISH, TICK) are cleared by any stop.  Every dbg_*
// flop changes only in ce clks, so the paths through hit and cep (into the
// SAM's register-write cone, among others) stay multicycle: a register write
// in a clk without ce waits one clk in dbgx_* (ks3_timing.xdc ce_excl, with
// the RAM window index dbgx_ra).  The CPU registers change through the
// write port only while stopped at a boundary (sim/board ce check
// exception), thousands of clks before the next tick.  Not reset by
// `reset`, except the stop state and the counters, so breakpoints survive a
// cold reset.  With nothing armed dbg_hold = 0, dbg_we = 0 and the RAM port
// has the SAM address: normal operation is unchanged.
/* verilator lint_off UNUSEDSIGNAL */
wire [111:0] dbg_regs;                     // mc6809i RegData {pc, dp, cc, u, s, y, x, b, a}
wire [39:0]  fdc_regs;                     // wd2797 {cr, dr, sr, tr, st}
/* verilator lint_on UNUSEDSIGNAL */
wire         dbg_bnd;
wire [15:0]  dbg_pc = dbg_regs[111:96], dbg_s = dbg_regs[63:48];

// ---------------------------------------------------------------------------
// Fast FP multiply (D32Next M10.4; docs/investigations/patched-rom.md).  The
// helper puts a copy of the BASIC page with our multiply (tools/fastfp/
// fastfp.s) at xm_romp and sets FASTFP (0x021) {valid, safe_pc}.  While fp_on,
// ROM 0 reads (not D64 ROM 1) come from that copy.  fp_on follows fp_want =
// valid && turbo != 0, so at 1x from a cold reset the machine is the 1x
// machine; it changes only at a cold reset or at the CPU's opcode fetch of
// safe_pc (BASIC's statement executor), because the two copies have
// different instruction boundaries and return addresses in the patched
// range: there no FP routine is on the stack.  The ROM cache holds bytes of
// copy fp_tc: when fp_on differs from it (a swap, a snapshot load), it is
// swept (rclr_a over all 32768 entries, a fill goes first; ~1.2 ms on the
// board) and not used meanwhile (t_hit: the CPU reads through SAM cycles).
// fp_on is chained (a snapshot keeps which copy runs; the helper re-creates
// the copy and FASTFP before a load resumes).
wire fp_want = fp_cfg[16] && turbo != 3'd0;
always @(posedge clk) begin
    if (reset) fp_on <= fp_want;
    else if (cs && dbg_bnd && a == fp_cfg[15:0]) fp_on <= fp_want;
    if (reset) begin fp_tc <= fp_want; fp_clr <= 1'b0; end
    else if (fp_on != fp_tc) begin fp_tc <= fp_on; fp_clr <= 1'b1; end
    else if (!fp_fill && rclr_a[15]) fp_clr <= 1'b0;
    if (sn_sh) {fp_on, sn_k[6]} <= {sn_k[5], fp_on};
end
wire         dbg_aw;                       // a register write applies in this (ce) clk
wire [6:0]   dbg_wa;
wire [31:0]  dbg_wv;
reg          dbg_bwin = 1'b0, dbg_stopped = 1'b0, dbg_skip = 1'b0;
reg          dbg_brk = 1'b0, dbg_step = 1'b0, dbg_tbp = 1'b0, dbg_tbs = 1'b0, dbg_fin = 1'b0, dbg_tick = 1'b0;
reg  [3:0]   dbg_why = 4'd0;               // stop reason: 1 BRK, 2 BP, 3 STEP, 4 TBP, 5 FINISH, 7 TICK, 8 mid-instr
reg  [2:0]   dbg_idx = 3'd0;               // breakpoint of a BP stop
reg  [15:0]  dbg_cnt = 16'd0, dbg_tba = 16'd0, dbg_tbv = 16'd0, dbg_fs = 16'd0, dbgx_ra = 16'd0;
reg          dbgx_p = 1'b0;                // a register write from a clk without ce, applied in the next ce clk
reg  [6:0]   dbgx_a = 7'd0;
reg  [31:0]  dbgx_d = 32'd0;
reg  [135:0] dbg_bp = 136'd0;              // 8 x {enable, address}
reg  [39:0]  dbg_tk = 40'd0, dbg_tstop = 40'd0;
reg  [31:0]  dbg_cyc = 32'd0;
reg  [18:0]  dbg_age = 19'd0;              // ticks since BRK without a boundary
localparam [18:0] DBG_MID = 19'd284544;    // one PAL frame
// Snapshots (snap1; docs/investigations/snapshots.md): SCTL/SDATA (header,
// DEBUG 0x0C4/0x0C5) shift the state chain 32 bits at a time while the
// machine is stopped by SNAP (reason 9).  The chain moves only in ce clks
// (sn_sh), so its flops stay in the multicycle set; a shift waits until the
// media port and the FDC's disk port are idle (sn_iq: no answer can arrive
// while the chain moves).  snap_ok is made of ce flops only (the every-clk
// conditions are sampled into sn_ok), like the other stop conditions.
// BEGIN SNAP_LAYOUT (generated by tools/snap/chain.py)
localparam [11:0] SNAP_LEN = 12'd1824;      // chain length in bits (a multiple of 32)
localparam [15:0] SNAP_ID  = 16'h80b7;     // layout id (CRC-16 of the field list)
localparam        SNAP_PAD = 7;            // pad bits that make SNAP_LEN a multiple of 32
// END SNAP_LAYOUT
reg  [5:0]   sn_cnt = 6'd0;                // shifts left
reg          sn_rot = 1'b0;                // rotate: the bits leaving the chain re-enter it
reg  [31:0]  sn_dat = 32'd0;               // SDATA: bit i = the i-th bit out (or in)
reg          sn_ok = 1'b0, sn_iq = 1'b0;   // every-clk parts of snap_ok / of the shift start, sampled at ce
reg  [SNAP_PAD-1:0] sn_pad = {SNAP_PAD{1'b0}};
reg  [7:0]   dbg_bpm;
reg  [2:0]   dbg_bpi;
// phase 2: watchpoints and the trace ring.  The flops loaded at the CPU
// strobe cs (dbg_wh*, dbg_wpc, dbg_hc, dbg_hv, dbg_hw) are in ks3_dead1.xdc's
// set with dbg_cyc: in turbo a strobe can come in a clk without ce.
reg  [135:0] dbg_wp = 136'd0;              // 4 x {W, R, last, first}
reg          dbg_wh = 1'b0;                // a hit since the last stop
reg  [26:0]  dbg_whit = 27'd0;             // {wp, rnw, data, address} of the first one
reg  [15:0]  dbg_wpc = 16'd0, dbg_ipc = 16'd0;   // its instruction's PC; the last boundary's
reg  [3:0]   dbg_wpm;
reg  [1:0]   dbg_wpi;
reg  [31:0]  dbg_ring [0:511];             // trace ring (one RAMB18)
reg  [31:0]  dbgx_hq = 32'd0;
reg  [8:0]   dbg_hwp = 9'd0, dbgx_hri = 9'd0;
reg          dbg_hwrap = 1'b0, dbg_hw = 1'b0;  // dbg_hw: this boundary's entry is written
reg  [12:0]  dbg_hc = 13'd0;               // cycles since the last entry (saturating)
reg  [2:0]   dbg_hv = 3'd0;                // vector fetched since the last entry
integer      dbg_i, dbg_j;
always @* begin
    dbg_bpi = 3'd0;
    for (dbg_i = 7; dbg_i >= 0; dbg_i = dbg_i - 1) begin
        dbg_bpm[dbg_i] = dbg_bp[dbg_i*17 + 16] && dbg_bp[dbg_i*17 +: 16] == dbg_pc;
        if (dbg_bpm[dbg_i]) dbg_bpi = dbg_i[2:0];
    end
    dbg_wpi = 2'd0;
    for (dbg_i = 3; dbg_i >= 0; dbg_i = dbg_i - 1) begin
        dbg_wpm[dbg_i] = (cyc_rnw ? dbg_wp[dbg_i*34 + 32] : dbg_wp[dbg_i*34 + 33]) && cyc_addr >= dbg_wp[dbg_i*34 +: 16] && cyc_addr <= dbg_wp[dbg_i*34 + 16 +: 16];
        if (dbg_wpm[dbg_i]) dbg_wpi = dbg_i[1:0];
    end
end
wire dbg_at  = dbg_bwin && dbg_bnd;        // at a boundary (registers writable when stopped)
wire dbg_b   = dbg_at && !dbg_skip;
wire h_bp    = dbg_b && |dbg_bpm;
wire h_tbp   = dbg_b && dbg_tbp && dbg_pc == dbg_tba && (!dbg_tbs || dbg_s >= dbg_tbv);
wire h_fin   = dbg_b && dbg_fin && dbg_s > dbg_fs;
wire h_step  = dbg_b && dbg_step && dbg_cnt == 16'd0;
wire h_tick  = dbg_b && dbg_tick && dbg_tk >= dbg_tstop;
wire h_brk   = dbg_b && dbg_brk;
wire h_wp    = dbg_b && dbg_wh;
wire h_mid   = dbg_bwin && !dbg_skip && dbg_brk && dbg_age == DBG_MID;
// SNAP: a boundary in the snap-safe window (docs/investigations/snapshots.md
// section 2): 1x with no posted write, vertical blank (vdg_vb), FDC quiet,
// fast tape idle (no trap; the tape motor may be on: the player's running
// pulse and prefetched unit are in the chain), no warm reset, and (sn_ok) the recorder
// disarmed and idle, the Becker queues empty
// D32Next TEST ONLY (as tst_lines): sim/system tb --snap-vbmut sets it, the
// mutant that drops the vertical-blank rule; constant 0 in synthesis
reg  tb_vbmut /*verilator public_flat_rw*/ = 1'b0;
wire snap_ok = !tm && pw_n == 3'd0 && !tq && (vdg_vb | tb_vbmut) && fdc_quiet && !tf_hold && !warm_d && started && sn_ok;
wire h_snap  = dbg_b && dbg_snap && snap_ok;
wire dbg_hit = DEBUG != 0 && (h_bp | h_tbp | h_fin | h_step | h_tick | h_brk | h_wp | h_mid | h_snap);
wire sn_stop = dbg_stopped && dbg_why == 4'd9;   // stopped by SNAP: the chain may shift
assign sn_sh = DEBUG != 0 && ce && sn_cnt != 6'd0 && sn_iq && sn_stop;
assign sn_i  = sn_rot ? sn_o : sn_dat[0];
assign sn_o  = sn_k[7];
assign dbg_hold = dbg_hit | dbg_stopped;
assign dbg_stop = dbg_hold;
`ifdef VERILATOR
// sim/system tb --dbg check: the first tick after a stop starts the opcode fetch cycle
wire        tb_cs /*verilator public_flat_rd*/ = cycle_start;
wire [15:0] tb_a  /*verilator public_flat_rd*/ = tm ? a : a_sel;
wire        tb_tm /*verilator public_flat_rd*/ = tm;
wire        tb_tw /*verilator public_flat_rd*/ = tw;
wire [111:0] tb_regs /*verilator public_flat_rd*/ = dbg_regs;   // tb --tape-fast: the registers after a trap
// tb --turbo: the I/O accesses as the devices see them (SAM cycles that
// carry the CPU's access or a posted write), to check their order
reg  [15:0] tb_ac /*verilator public_flat_rd*/ = 16'd0;
always @(posedge clk) if (cycle_start) tb_ac <= a_sel;
wire        tb_io /*verilator public_flat_rd*/ = e_fall && (sc || pd) && tb_ac[15:8] == 8'hff && tb_ac[7:5] != 3'd7;
wire        tb_iorw /*verilator public_flat_rd*/ = rnw_cyc;
wire [7:0]  tb_iod /*verilator public_flat_rd*/ = rnw_cyc ? rd : xfer;
`endif

// ---------------------------------------------------------------------------
// tapefast (D32Next, 1 Dec): XRoar's tape "fast" ROM intercepts (rtl/cas_fast.v,
// docs/investigations/tape-fast.md).  Media register 0x020 (rw): [0] enable,
// [1] short leader, [2] enable in 64K mode; the helper firmware sets them
// from the BASIC ROMs' CRC-32 (only a ROM XRoar has these symbols for: [0]
// the 32K BASIC page, [2] the D64's IC18 64K BASIC, 17893a42) and the tape's
// leader.  The addresses are XRoar's symtab.c "dragon" / "bas10".."bas13"
// (COCO) in SAM map type 0 with ROM 0, and in 64K mode (D64, map type 1,
// ROM 1 selected: PIA1 PB2 low, as XRoar's dragon64.c picks the BASIC)
// "d64_2" (tools/xroar-ref 0012: the 32K routines moved to $FC9E-$FD16 in
// the RAM copy at $C000).  64K BASIC runs from RAM, so there the routine's
// first opcode byte, as fetched, must be BASIC's (`ops`), else no trap
// (cas_fast.v).  Traps only with a tape present, the motor on, at 1x.
// enable = 0: no trap, the player and the CPU's read data are as without it.
wire        tf_64 = m64 && sam_cr[15] && rom_hi;   // 64K mode (m64: D64 build, Dragon 64 selected)
/* verilator lint_off PINCONNECTEMPTY */
cas_fast tfast (
    .clk(clk), .ce(cep), .reset(reset | warm),
    .allow(mp_tp && cas_motor && !tm && (tf_64 ? tf_cfg[2] : tf_cfg[0] && !sam_cr[15] && !rom_hi)),
    .short_ldr(tf_cfg[1]), .dragon(COCO == 0), .chk(tf_64), .ops(40'h86_8d_8d_8d_9e),
    .pcs(tf_64 ? 80'hfcb2_fcaa_fc9e_fcf2_fcdc :                                      // CBIN BITIN p0_wait_p1 sync_leader motor_on_delay
         COCO != 0 ? 80'ha749_a755_a769_a782_a7d1 : 80'hbdad_bda5_bd99_bded_bdd7),
    .vas(COCO != 0 ? 56'h8a_90_91_8f_84_82_83 : 56'h95_94_93_92_84_83_82),          // motor_delay maxpw minpw mincw bphase bcount pwcount
    .bw(dbg_bwin), .bnd(dbg_bnd), .pc(dbg_pc), .a_in(dbg_regs[7:0]), .cc_in(dbg_regs[87:80]), .x_in(dbg_regs[31:16]),
    .cs(cs), .rnw(rnw_cyc), .addr(a), .rdat(rd0), .sub(tf_sub), .sub_d(tf_d),
    .hold(tf_hold), .ff_go(tf_ffgo), .ff_n(tf_ffn), .ff_busy(tf_ffbusy), .p_active(tf_active), .p_level(tape_level), .p_cnt(tf_cnt));
/* verilator lint_on PINCONNECTEMPTY */

// register port: words 0x080-0x0FF
wire        dbg_mr = DEBUG != 0 && mr_addr[9:7] == 3'd1;
wire        dbg_w  = mr_req && mr_we && dbg_mr;
wire        dbg_we = dbg_w && mr_addr[6:0] >= 7'h04 && mr_addr[6:0] <= 7'h0a && dbg_stopped && dbg_at;
wire [2:0]  dbg_sel = mr_addr[2:0] - 3'd4;
wire        dbg_rw = dbg_w && mr_addr[6:0] == 7'h29 && dbg_stopped;
assign      dbg_aw = ce && (dbg_w || dbgx_p);
assign      dbg_wa = dbg_w ? mr_addr[6:0] : dbgx_a;
assign      dbg_wv = dbg_w ? mr_wdata : dbgx_d;
wire [7:0]  p0_pa = p0_pa_out_sink & p0_pa_in_sink;
wire [7:0]  p0_pb = (p0_pb_out_source | p0_pb_in_source) & p0_pb_out_sink & p0_pb_in_sink;
wire [7:0]  p1_pa = p1_pa_out_sink & {7'h7f, ~(cas_in & tape_level)};
wire [7:0]  p1_pb = (p1_pb_out_source | p1_pb_in_source) & p1_pb_out_sink & p1_pb_in_sink;
reg  [31:0] dbg_q;
always @* case (mr_addr[6:0])
    7'h00:   dbg_q = {2'd0, dbg_snap, dbg_tick, dbg_fin, dbg_tbp, dbg_step, dbg_brk, 7'd0, 1'b1, 4'd0,
                      1'b0, dbg_idx, dbg_why, 1'b0, pause, dbg_at, dbg_stopped};
    7'h01:   dbg_q = {16'd0, dbg_cnt};
    7'h02:   dbg_q = {dbg_tbv, dbg_tba};
    7'h03:   dbg_q = {16'd0, dbg_fs};
    7'h04:   dbg_q = {16'd0, dbg_regs[7:0], dbg_regs[15:8]};        // D = {A, B}
    7'h05:   dbg_q = {16'd0, dbg_regs[31:16]};                      // X
    7'h06:   dbg_q = {16'd0, dbg_regs[47:32]};                      // Y
    7'h07:   dbg_q = {16'd0, dbg_regs[79:64]};                      // U
    7'h08:   dbg_q = {16'd0, dbg_s};
    7'h09:   dbg_q = {16'd0, dbg_pc};
    7'h0a:   dbg_q = {16'd0, dbg_regs[95:88], dbg_regs[87:80]};     // {DP, CC}
    7'h10, 7'h11, 7'h12, 7'h13, 7'h14, 7'h15, 7'h16, 7'h17:
             dbg_q = {15'd0, dbg_bp[mr_addr[2:0]*17 +: 17]};
    7'h18, 7'h1a, 7'h1c, 7'h1e:
             dbg_q = dbg_wp[mr_addr[2:1]*34 +: 32];
    7'h19, 7'h1b, 7'h1d, 7'h1f:
             dbg_q = {30'd0, dbg_wp[mr_addr[2:1]*34 + 32 +: 2]};
    7'h20:   dbg_q = {5'd0, dbg_whit};
    7'h21:   dbg_q = {16'd0, dbg_wpc};
    7'h22:   dbg_q = dbg_tstop[31:0];
    7'h23:   dbg_q = {24'd0, dbg_tstop[39:32]};
    7'h24:   dbg_q = dbg_cyc;
    7'h25:   dbg_q = dbg_tk[31:0];
    7'h26:   dbg_q = {24'd0, dbg_tk[39:32]};
    7'h28:   dbg_q = {16'd0, dbgx_ra};
    7'h29:   dbg_q = {24'd0, ram_q};
    7'h30:   dbg_q = {p0_pa, p0_cra, p0_ora, p0_ddra};
    7'h31:   dbg_q = {p0_pb, p0_crb, p0_orb, p0_ddrb};
    7'h32:   dbg_q = {p1_pa, p1_cra, p1_ora, p1_ddra};
    7'h33:   dbg_q = {p1_pb, p1_crb, p1_orb, p1_ddrb};
    7'h34:   dbg_q = {8'd0, vmode, sam_cr};
    7'h35:   dbg_q = fdc_regs[31:0];
    7'h36:   dbg_q = {24'd0, fdc_regs[39:32]};
    7'h37:   dbg_q = {10'd0, XROM != 0, rom_hi, cart_dos, cart_present, COCO != 0, m64, acia_ctl, acia_cmd};
    7'h40:   dbg_q = {22'd0, dbg_hwrap, dbg_hwp};
    7'h41:   dbg_q = dbgx_hq;
    7'h44:   dbg_q = {SNAP_ID, SNAP_LEN, sn_stop, dbg_snap, sn_rot, sn_cnt != 6'd0};
    7'h45:   dbg_q = sn_dat;
    default: dbg_q = 32'd0;
endcase

always @(posedge clk) begin
    dbg_bwin <= !reset && (cs || (dbg_bwin && !cep));
    if (cs) dbg_skip <= 1'b0;
    if (cep) dbg_tk <= dbg_tk + 40'd1;
    if (cs) dbg_cyc <= dbg_cyc + 32'd1;
    if (dbg_at && cep && dbg_step) dbg_cnt <= dbg_cnt - 16'd1;   // an instruction starts
    if (ce) begin
        if (!dbg_brk || dbg_stopped) dbg_age <= 19'd0;
        else if (cep && dbg_age != DBG_MID) dbg_age <= dbg_age + 19'd1;
    end
    if (dbg_hit && !dbg_stopped && ce) begin
        dbg_stopped <= 1'b1;
        dbg_why <= h_snap ? 4'd9 : h_bp ? 4'd2 : h_tbp ? 4'd4 : h_fin ? 4'd5 : h_step ? 4'd3 : h_tick ? 4'd7 : h_brk ? 4'd1 : h_wp ? 4'd6 : 4'd8;
        dbg_idx <= h_bp ? dbg_bpi : {1'b0, dbg_whit[26:25]};
        {dbg_brk, dbg_step, dbg_tbp, dbg_fin, dbg_tick, dbg_snap} <= 6'd0;
        dbg_wh <= 1'b0;
    end
    // watchpoints: the first hit since the last stop, at the CPU strobe
    if (dbg_at && cep) dbg_ipc <= dbg_pc;
    if (cs && |dbg_wpm && !dbg_wh) begin
        dbg_wh <= 1'b1;
        dbg_whit <= {dbg_wpi, cyc_rnw, cyc_data, cyc_addr};
        dbg_wpc <= dbg_ipc;
    end
    // trace ring: an entry when the CPU reaches a boundary (not again for the
    // boundary a GO skips); cycles and the vector fetch since the last entry
    if (cs) begin
        dbg_hw <= 1'b0;
        if (dbg_hc != 13'h1fff) dbg_hc <= dbg_hc + 13'd1;
        if (cyc_rnw && cyc_addr[15:4] == 12'hfff && cyc_addr[3:1] != 3'd0 && !cyc_addr[0]) dbg_hv <= cyc_addr[3:1];
    end
    if (DEBUG != 0 && dbg_b && !dbg_hw && ce) begin
        dbg_ring[dbg_hwp] <= {dbg_hc, dbg_hv, dbg_pc};
        dbg_hwp <= dbg_hwp + 9'd1;
        if (&dbg_hwp) dbg_hwrap <= 1'b1;
        dbg_hw <= 1'b1; dbg_hc <= 13'd0; dbg_hv <= 3'd0;
    end
    if (dbg_aw && dbg_wa >= 7'h04 && dbg_wa <= 7'h0a) dbg_hw <= 1'b0;   // a register edit: the boundary again (PC)
    if (dbg_w && mr_addr[6:0] == 7'h40) dbgx_hri <= mr_wdata[8:0];
    if (mr_req && dbg_mr && mr_addr[6:0] == 7'h41) dbgx_hri <= dbgx_hri + 9'd1;
    dbgx_hq <= dbg_ring[dbg_w && mr_addr[6:0] == 7'h40 ? mr_wdata[8:0] : mr_req && dbg_mr && mr_addr[6:0] == 7'h41 ? dbgx_hri + 9'd1 : dbgx_hri];
    if (dbg_w && !ce) begin dbgx_p <= 1'b1; dbgx_a <= mr_addr[6:0]; dbgx_d <= mr_wdata; end
    else if (ce) dbgx_p <= 1'b0;
    if (dbg_aw)
        case (dbg_wa)
        7'h00: begin
            if (dbg_wv[8]) {dbg_brk, dbg_step, dbg_tbp, dbg_fin, dbg_tick, dbg_snap} <= 6'd0;
            if (dbg_wv[0]) dbg_brk <= 1'b1;
            if (dbg_wv[1] && dbg_stopped) begin dbg_stopped <= 1'b0; dbg_skip <= 1'b1; end
            if (dbg_wv[2]) dbg_step <= 1'b1;
            if (dbg_wv[3]) begin dbg_tbp <= 1'b1; dbg_tbs <= dbg_wv[4]; end
            if (dbg_wv[5]) dbg_fin <= 1'b1;
            if (dbg_wv[6]) dbg_tick <= 1'b1;
            if (dbg_wv[7]) dbg_cyc <= 32'd0;
        end
        7'h01: dbg_cnt <= dbg_wv[15:0];
        7'h02: {dbg_tbv, dbg_tba} <= dbg_wv;
        7'h03: dbg_fs <= dbg_wv[15:0];
        7'h22: dbg_tstop[31:0] <= dbg_wv;
        7'h23: dbg_tstop[39:32] <= dbg_wv[7:0];
        7'h44: begin                                   // SCTL
            if (dbg_wv[2]) dbg_snap <= 1'b1;
            if (dbg_wv[0] && sn_stop && sn_cnt == 6'd0) begin sn_cnt <= 6'd32; sn_rot <= dbg_wv[1]; end
        end
        7'h45: if (sn_cnt == 6'd0) sn_dat <= dbg_wv;   // SDATA
        default: ;
        endcase
    for (dbg_j = 0; dbg_j < 8; dbg_j = dbg_j + 1)
        if (dbg_aw && dbg_wa == 7'h10 + dbg_j[6:0]) dbg_bp[dbg_j*17 +: 17] <= dbg_wv[16:0];
    for (dbg_j = 0; dbg_j < 4; dbg_j = dbg_j + 1) begin
        if (dbg_aw && dbg_wa == 7'h18 + 2 * dbg_j[6:0]) dbg_wp[dbg_j*34 +: 32] <= dbg_wv;
        if (dbg_aw && dbg_wa == 7'h19 + 2 * dbg_j[6:0]) dbg_wp[dbg_j*34 + 32 +: 2] <= dbg_wv[1:0];
    end
    if (dbg_w && mr_addr[6:0] == 7'h28) dbgx_ra <= mr_wdata[15:0];
    if (mr_req && dbg_mr && mr_addr[6:0] == 7'h29 && dbg_stopped) dbgx_ra <= dbgx_ra + 16'd1;   // RDATA read or write
    // snapshots: the sampled conditions, the shift
    if (ce) begin
        sn_ok <= !warm_req && !reset_warm && !mp_ra && !mp_rarm && !rc_busy &&
                 bk_twp == bk_trp && bk_rwp == bk_rrp && !bk_rok && !bk_tok;
        sn_iq <= fdc_idle && !mp_busy && !mp_fq && !mp_tq && !mp_rq && !tape_req;
    end
    if (sn_sh) begin sn_cnt <= sn_cnt - 6'd1; sn_dat <= {sn_o, sn_dat[31:1]}; end
    if (ce && !dbg_stopped) sn_cnt <= 6'd0;
    if (reset) begin
        dbg_stopped <= 1'b0; dbg_skip <= 1'b0; dbg_tk <= {40{1'b1}}; dbg_cyc <= 32'd0;
        dbg_wh <= 1'b0; dbg_hwp <= 9'd0; dbg_hwrap <= 1'b0;
    end
    if (sn_sh) {dbg_tk, sn_pad, sn_k[7]} <= {sn_k[6], dbg_tk, sn_pad};
end
// SNAP-SKIP: started (1 at every snap point: snap_ok)
// SNAP-SKIP: warm_req warm_d pia_late (no warm reset pending at a snap point: snap_ok)
// SNAP-SKIP: tm sc tq pd pw_n pw_r pw_a pw_d tdiv tw tstep tq_a tq_r tq_d tclk fq fq_h pq pq_a pq_d xm_tq pw_i (turbo: snap_ok needs tm = 0 and no posted write; turbo is not exact by design, the rest is reloaded)
// SNAP-SKIP: ram_q vdata rom_q cart_q xm_q xm_go xm_req xm_addr xm_we xm_wdata xm_ti xm_tf (memory read registers and the ROM port: per cycle)
// SNAP-SKIP: ram (the RAM_ chunk, through RADDR/RDATA)
// SNAP-SKIP: rom cart xm_tc (ROM images and the turbo ROM cache: settings)
// SNAP-SKIP: rclr_a (counts during a cold reset only)
// SNAP-SKIP: fp_tc fp_clr (the ROM cache's copy and its sweep: as xm_tc; a snapshot load that changes fp_on sweeps it)
// SNAP-SKIP: mp_* med_* mr_* tf_cfg fp_cfg (media port and helper registers: settings and handshakes, every clk; the recorder is disarmed at a snap point)
// SNAP-SKIP: bk_* (Becker port: both queues empty at a snap point)
// SNAP-SKIP: kin r_low c_low row_lo col_lo col_src (keyboard matrix: recomputed every clk from the keys and PIA0, settled 5 clks after a load)
// SNAP-SKIP: dbg_* dbgx_* (debug unit: user settings, the stop state, the trace ring; dbg_tk, the TICK, is chained)
// SNAP-SKIP: sn_cnt sn_rot sn_dat sn_ok sn_iq (the chain's controller)

endmodule

`default_nettype wire
