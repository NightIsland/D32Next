// wd2797.v - DragonDOS cartridge: WD2797 FDC, virtual drives 0-3, $FF48 latch
// (D32Next, GPLv3).
//
// Port of XRoar 1.12.1 wd279x.c (type WD2797), vdrive.c, the vdisk.c track
// layout and dragondos.c, (c) Ciaran Anscomb.  Registers: $FF40-$FF43 (A3..2
// = 0) FDC status/command, track, sector, data; $FF48-$FF4F (A3 = 1, writes)
// the latch: D1..0 drive select, D2 motor, D3 density (1 = single), D4
// precomp, D5 NMI enable.  Reads of $FF44-$FF4F leave the bus unchanged.
//
// Time.  XRoar runs everything from an event queue; here the clk of tick t
// (ce) applies the CPU access whose cycle ends at t, then the vdrive index
// events and the FDC state event due at t+1 (XRoar's FIFO order among
// same-tick events), so registers show "events at T from tick T".  Zero-time
// state chains run one state per clk with XRoar's now frozen; the time of the
// next event goes through a pipeline (see "Pipelining" below for the
// details and the cases reported as not modelled).  nmi (to the CPU) is
// combinational so that a cycle-end access that raises or clears INTRQ is
// seen by the CPU's e_fall sample of that cycle (XRoar latches NMI at the
// start of the next cycle, after the transfer).  drq (CART, PIA1 CB1) is
// registered: an access that clears DRQ at t shows at t+1 (a falling CB1
// edge; DragonDOS uses the rising edge).  The warm reset and the latch's
// update_signals take effect one clk after their cycle end (nothing can
// observe the difference unless an event is due right then: reported).
//
// Track model (vdisk_format_track, double density, 18 x 256-byte sectors,
// interleave 2, as XRoar formats JVC/VDK images, then vdisk_write_sector):
// head position q = head_pos + 105 = 338*k + r.  k = 0: pre-index gap
// (r >= 233); sector slot k-1 for k = 1..18: IDAM (FE) at r = 11, ID bytes
// 12..17, DAM (FB) at 55, data 56..311, data CRC 312..313, FE at 314.  Slot s
// holds sector s/2+1 (s even) or (s-1)/2+10 (s odd).  Byte b of a track is
// read at tick track_start + (head_pos-128)*458.  Only the data bytes live in
// the image (disk port); every other byte is known, CRCs are always valid.
//
// Supported: every command DragonDOS uses (restore, seek, step/in/out with
// or without verify, read/write sector with 256-byte sectors, single or
// multiple, E delay, read address, write track (D32Next M5e), force
// interrupt; read track = XRoar's immediate INTRQ).  Not supported (reported
// by $display in simulation): 128/512/1024-byte transfers, deleted data
// marks, single density (no IDAM is ever found, as XRoar with a DD disk),
// and an event falling due at the tick of the access that schedules it.
//
// Write track (D32Next M5e; XRoar write_track_1..3, vdrive_write/_write_idam,
// vdisk_extend_disk, and the sector extraction of vdisk_save_*): the bytes
// go onto the track from the index (head_pos 128) on, with XRoar's DRQ,
// lost-data, F5/F6/F7/FE handling and end at the next index.  The track is
// not stored raw.  Its sector data go into the image by ID field: after an
// IDAM (FE) with sector s (1..18, first IDAM of s on the track), the 256
// bytes after the first FB within IDAM+7..+49 are sector s (as XRoar's
// vdisk_read_sector finds it when it saves); sectors without one are zeroed
// afterwards (in the background).  The track's layout is kept as one value
// per track (lay, drives x cylinders 0-127 x sides): the shift s of its
// IDAMs against the standard layout above (IDAM j at q = 338j + 11 + s),
// or "no IDAM" (unformatted).  A written track is "regular" if it has 18
// IDAMs 338 bytes apart, ID = (cylinder, side, sector of slot j, 1), the ID
// CRC from F7 right after the ID, FB at IDAM+44 and the data CRC from F7
// right after 256 bytes; DragonDOS DSKINIT writes s = -6.  Anything else
// (reported) keeps the shift of its first IDAM: the image is still filled
// as above, but later accesses to that track run on the standard slot
// timing (docs/ISSUES.md M5e).  Head and IDAM positions in the FDC are in
// shifted coordinates (q - s, same slot model); ttni converts the rotation
// into them and the time pipeline adds s back.
// Growth (vdisk_extend_disk): the first byte of a write track to a track the
// image doesn't have (cylinder >= cylinders, or side >= sides) extends it
// to cylinder + 1 cylinders / side + 1 sides; the new tracks are
// unformatted (no IDAM) and their image bytes must be 0 (the board clears
// the drive's SRAM region beyond the file).  Image layout: as loaded
// (linear: track c*sides + side), except that a single-sided image that gets
// a second side keeps side 0 where it is and puts side 1 at header + 368640
// + c*4608 ("split", at most 80 cylinders).  An extension that would not fit
// DRV_MAX bytes (the drive's SRAM region) or 128 cylinders is refused
// (reported; the track stays missing).  dsk_geom reports the geometry and
// whether it grew, for the helper's write-back.
//
// Disk port (one requester; dragon_core arbitrates it with the tape):
//   dsk_req one clk with dsk_drv/dsk_addr/dsk_we/dsk_wdata (dsk_addr = byte
//   offset in drive dsk_drv's image); dsk_ack one clk later (>= 1 clk, the
//   fetch must be back before the byte's event, >= 458 ticks) with dsk_rdata
//   for reads.  One request at a time.
// Drives 0-3 (D32Next M5b), XRoar vdrive.c: each drive has its own head
//   cylinder (kept across eject/insert, cleared by a cold reset); the index
//   pulse, rotation and head byte position are the interface's, as XRoar's.
//   Drive select = latch D1..0, side = the WD2797 SSO (command bit 1), as
//   dragondos.c (the latch has no side bit).
//   dsk_present[d] = the board has an image for drive d (dsk_size[d], bytes,
//   0 = unknown: a raw image is then taken as 40 x 1 and bytes past 256 KiB
//   read as 0).  On a rising dsk_present[d] the sequencer reads and decodes
//   the image header (any clk, also during reset and pause); then the drive
//   is inserted (dsk_ins[d]) and the FDC sees it at the next tick, as XRoar's
//   vdrive_insert_disk (update_signals: ready, rotation restart if the index
//   event isn't running).  An image XRoar would not load (dsk_bad) is no
//   disk.  A falling dsk_present[d] ejects at the next tick
//   (vdrive_eject_disk).  A cold reset re-inserts every inserted drive at
//   tick 0 (XRoar -load-fdN at start-up); the headers are not read again.
//   Geometry as vdisk.c: VDK ("dk" header: header length, cylinders, heads,
//   write protect), else JVC (header = size % 128: 18 sectors/256 bytes/first
//   sector 1 only), with XRoar's headerless OS-9 check, cylinders = size /
//   bytes per cylinder (+1 for a partial one of >= 1 sector), and XRoar's
//   ">= 88 single-sided cylinders = a double-sided 720K disk" rule.  Bytes
//   beyond dsk_size (taken at the header decode; after a growth, the grown
//   image's extent) read as 0 and are not written.  Up to 255 cylinders.
//   dsk_geom[12d +: 12] = {grown, split, sides (0-2), cylinders} of drive d
//   (valid while inserted; grown = a write track extended it since the
//   insertion).
//   Write protect (XRoar write_protect_state): dsk_wp[d] | the VDK flag of
//   the selected drive with a disk, taken at every update_signals (insert,
//   eject, drive select, side select, step, DOS reset); a dsk_wp change shows
//   at the next of those, as XRoar's UI write-enable toggle.
//
// RS-DOS (parameter RSDOS = 1, D32Next M7; XRoar rsdos.c and the WD2793
// variant of wd279x.c): registers at $FF48-$FF4B (A3 = 1, mirrored at
// $FF4C-$FF4F); writes with A3 = 0 go to the latch: D0/D1/D2/D6 drive
// select 0/1/2/3 (the first set bit; none = 0), D6 side (SSO; not when it
// selects drive 3), D5 double density and NMI enable (rsdos.c inverts it),
// D7 HALT enable, D3 motor and D4 precomp ignored; reads with A3 = 0 leave
// the bus unchanged.  WD2793: no SSO (the side comes from the latch; the
// command's S bit is only an ID compare with C set, not modelled: RS-DOS
// doesn't use it), no sector length flag (always 256 bytes).  HALT
// (halt, to the CPU, combinational like nmi) = HALT enable & !DRQ; the
// enable is taken at a latch write (D7 & !INTRQ) and cleared when INTRQ
// rises; a latch write enabling NMI with INTRQ set raises NMI.  DRQ does not
// drive CART.  Sectors are laid out with XRoar's CoCo interleave 5 (slot s
// holds sector (11 s mod 18) + 1).  The reset (rsdos_reset) leaves single
// density, drive 0, side 0, NMI and HALT disabled.
`default_nettype none

module wd2797 #(
    parameter [22:0] DRV_MAX = 23'd753664,    // bytes per drive image (fw/media.c DRV_MAX)
    parameter        RSDOS   = 0              // 1: RS-DOS cartridge, WD2793 (M7, above)
) (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,
    input  wire        soft_reset,     // ce clk of the cycle end R (warm reset)
    input  wire        access,         // ce clk: cycle end with P2 (S=6) on the bus
    input  wire        rnw,
    input  wire [3:0]  a,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,
    output wire        dout_en,        // the read drives the bus (FF40-FF43)
    output wire        nmi,            // to the CPU (combinational, see above)
    output reg         drq = 1'b0,     // CART (PIA1 CB1; DragonDOS)
    output wire        halt,           // RS-DOS: to the CPU's HALT (combinational, see above)
    output reg         dsk_req = 1'b0,
    output reg         dsk_we = 1'b0,
    output reg  [1:0]  dsk_drv = 2'd0,
    output reg  [21:0] dsk_addr = 22'd0,
    output reg  [7:0]  dsk_wdata = 8'd0,
    input  wire [7:0]  dsk_rdata,
    input  wire        dsk_ack,
    input  wire        becker,         // P1 Becker port fitted: the latch takes A1..0 = 0 only (dragon_core)
    input  wire [3:0]  dsk_present,
    input  wire [3:0]  dsk_wp,
    input  wire [87:0] dsk_size,       // {drive 3, 2, 1, 0} x 22 bits
    output wire [3:0]  dsk_ins,        // drive has a disk (header decoded, image valid)
    output wire [3:0]  dsk_bad,        // image header decoded and not loadable
    output wire [47:0] dsk_geom,       // {drive 3..0} x {grown, split, sides[1:0], cylinders[7:0]}
    output wire [39:0] regs,           // M11 debug shadow: {CR, DR, SR, TR, ST} (no side effects)
    input  wire        fast,           // M10.3 fast media: no rotational latency (see "Fast media")
    output wire        busy,           // M10.2 auto-1x: a command runs (ST busy) or HALT (RS-DOS) enabled (DragonDOS leaves NMI enabled)
    // snapshot state chain (docs/investigations/snapshots.md): the ce-side
    // state shifts while sn_sh (the machine is stopped: ce = 0).  quiet: no
    // command, zero-time chain or time pipeline running (ce flops); idle: the
    // disk port side has nothing pending (every-clk flops)
    input  wire        sn_sh,
    input  wire        sn_i,
    output wire        sn_o,
    output wire        quiet,
    output wire        idle
);
reg sn_q = 1'b0;

localparam [31:0] TPER = 32'd2872576;      // (6400-128) * 458: one revolution
localparam [31:0] TRIDX = 32'd28396;       // index pulse width (6272/100)*458
localparam [31:0] MS30 = 32'd429545, MS200 = 32'd2863636;

// states (wd279x.h; the zero-time ones are not stored)
localparam [4:0] S_T11 = 5'd1, S_T12 = 5'd2, S_T13 = 5'd3, S_V1 = 5'd4, S_V2 = 5'd5, S_T21 = 5'd6, S_T22 = 5'd7,
                 S_RS1 = 5'd8, S_RS2 = 5'd9, S_RS3 = 5'd10, S_WS1 = 5'd11, S_WS2 = 5'd12,
                 S_WS3 = 5'd13, S_WS4 = 5'd14, S_WS5 = 5'd15, S_WS6 = 5'd16, S_T31 = 5'd17,
                 S_RA1 = 5'd18, S_RA2 = 5'd19, S_RA3 = 5'd20, S_WT2 = 5'd21, S_WT2B = 5'd22, S_WT3 = 5'd23;
// schedule kinds
localparam [1:0] K_NONE = 2'd0, K_DT = 2'd1, K_HEAD = 2'd2, K_IDX = 2'd3;

// ---------------------------------------------------------------------------
// Image geometry (sequencer below, every clk)

// D32Next M5b: per drive {3, 2, 1, 0}; g_ok = header decoded
reg [3:0]  g_ok = 4'd0, g_bad = 4'd0, g_wp = 4'd0, g_nh2 = 4'd0, g_nh0 = 4'd0;
reg [31:0] g_ncyl = 32'd0;
reg [63:0] g_base = 64'd0;
// D32Next M5e: split layout, grown since the insertion, byte limit
reg [3:0]  g_split = 4'd0, g_grown = 4'd0;
reg [91:0] g_lim = 92'd0;
// track layouts (see the header): {drive, cylinder[6:0], side}; 8'h80 = no IDAM
localparam [7:0] NOIDAM = 8'h80;
reg [7:0]  lay [0:1023];
integer    lay_i;
initial for (lay_i = 0; lay_i < 1024; lay_i = lay_i + 1) lay[lay_i] = 8'd0;

// ---------------------------------------------------------------------------
// State (ce)

reg [31:0] tick = 32'd0;                   // tick of this clk
reg [7:0]  st = 8'd0, tr = 8'd0, sr = 8'd0, dr = 8'd0, cr = 8'd0, tmp = 8'd0;
reg [4:0]  state = 5'd0;
reg        ev_q = 1'b0;
reg [31:0] ev_at = 32'd0;
reg        dir = 1'b0, side = 1'b0, dden = 1'b1, type1 = 1'b0, int_idx = 1'b0, int_imm = 1'b0;
reg        is_step = 1'b0;
reg [1:0]  sdel = 2'd0;
reg [9:0]  bl = 10'd0;
reg [2:0]  holes = 3'd0;
reg        nmi_q = 1'b0;
reg        idx_st = 1'b0, idx_q = 1'b0, ridx_q = 1'b0, fdc_first = 1'b0;
reg [31:0] idx_at = 32'd0, ridx_at = 32'd0, tstart = 32'd0;
reg [4:0]  hk = 5'd0;  reg [8:0] hr = 9'd233;       // head position
reg [4:0]  rk = 5'd0;  reg [8:0] rr = 9'd233;       // rotation at this tick
reg [8:0]  rrem = 9'd0;
reg [31:0] cyls = 32'd0;                  // head cylinder of drives {3, 2, 1, 0}
reg [1:0]  sel = 2'd0;
reg        nmi_en = 1'b0, wps = 1'b0;
reg        hen = 1'b0, iq = 1'b0;          // RS-DOS: HALT enable, INTRQ (M7)
reg [3:0]  pres = 4'd0;                    // drives with a disk, as the FDC sees them
// disk port, ce side: request (toggle) and its parameters
reg        f_tog = 1'b0, f_we = 1'b0;
reg [1:0]  f_drv = 2'd0;
reg [21:0] f_off = 22'd0;
reg [7:0]  f_wd = 8'd0;
// disk port, clk side
reg        f_done = 1'b0;
reg [7:0]  f_q = 8'd0;

// zero-time state chain ("continue" in wd279x_state_machine), one state per clk
reg        m_v = 1'b0;
reg [4:0]  m_st = 5'd0;
reg [31:0] m_now = 32'd0;                           // XRoar's now for the chain
reg [4:0]  m_rk = 5'd0;  reg [8:0] m_rr = 9'd233;    // rotation at m_now
// registered "event due at t+1"
reg        ev_dr = 1'b0, idx_dr = 1'b0, ridx_dr = 1'b0;
reg        sr_d = 1'b0, lw_d = 1'b0;                 // soft_reset, latch write: one clk late
// schedule pipeline
reg        p1 = 1'b0, p2 = 1'b0, p3 = 1'b0, ev_rdy = 1'b0;
reg [1:0]  p_kind = 2'd0;
reg [4:0]  p_k = 5'd0;  reg [8:0] p_r = 9'd0, p_x = 9'd0;
reg [1:0]  p_kind0 = 2'd0;
reg [8:0]  p_x0 = 9'd0;
reg [31:0] p_dt0 = 32'd0, p_now0 = 32'd0;
reg [31:0] p_dt = 32'd0, p_now = 32'd0, p_ts = 32'd0, p_ix = 32'd0, p_tmh = 32'd0;
reg [12:0] p_q = 13'd0;
reg [7:0]  p_s0 = 8'd0;                    // the track's shift (M5e) for a K_HEAD time
// disk data: request (head position) -> offset next clk
reg        fr_go = 1'b0, fr_we = 1'b0, f_zero = 1'b0;
reg [4:0]  fr_k = 5'd0, f_k = 5'd0;  reg [8:0] fr_r = 9'd0, f_r = 9'd0;
reg [7:0]  fr_wd = 8'd0;
// write track (M5e): byte index from the index, parser (see wt_byte), requests to the clk side
reg [12:0] wt_i = 13'd0, wt_p1 = 13'd0, wt_nx = 13'd0;
reg [8:0]  wt_rel = 9'd0, wt_dj = 9'd0;
reg [4:0]  wt_nid = 5'd0, wt_dcrc = 5'd0;
reg [7:0]  wt_sec = 8'd0;
reg        wt_reg = 1'b0, wt_dam = 1'b0, wt_tg = 1'b0, wt_sh0 = 1'b0;
reg [18:1] wt_seen = 18'd0, wt_got = 18'd0;
reg        fr_wt = 1'b0;
reg [4:0]  fr_sec = 5'd0;
reg [7:0]  fr_j = 8'd0;
reg        gr_tog = 1'b0, lay_tog = 1'b0, z_tog = 1'b0;   // toggles: grow, layout write, zero fill
reg [1:0]  gr_d = 2'd0;  reg [7:0] gr_c = 8'd0;  reg gr_h = 1'b0;
reg [9:0]  lay_wa = 10'd0;  reg [7:0] lay_wd = 8'd0;
reg [1:0]  z_drv = 2'd0;  reg [22:0] z_base = 23'd0;  reg [18:1] z_mask = 18'd0;
// precomputed from the registers (one clk behind cyl/side/head)
reg [22:0] trk_off = 23'd0;
reg [15:0] idc = 16'd0;
// M10.3 fast media (fast = 1: the user's option, at any turbo).  A read or
// write sector search (ttni towards S_T22) on a track that has the wanted
// sector (TR = cylinder, SR = 1..18, formatted, double density; the first
// search of a command, from S_T21, so a miss still ends by index holes) does not
// wait for the disk: the rotation is restarted so that the head is 2 bytes
// before that sector's IDAM (track_start and the index event move with it;
// index pulses keep coming once per revolution from there).  The rest of
// the command (ID and data bytes, DRQ timing, CRCs, lost data) is the
// normal model, so the sectors read and written are the same; only the
// rotational latency (on average half a revolution, 100 ms, per sector) is
// gone.  w_*: the restart, precomputed one clk ahead from SR and the
// track's shift (used only while they still match).  fast = 0: unused.
reg [31:0] w_ts = 32'd0;                  // track_start for it
reg [4:0]  w_k = 5'd0;  reg [8:0] w_r = 9'd0;   // the rotation then (physical)
reg [7:0]  w_sr = 8'd0, w_sh = 8'd0;
reg        wz;                            // fast media restart in this clk

// next-state copies
reg [31:0] n_idx_at, n_ridx_at, n_tstart, n_m_now;
reg [7:0]  n_st, n_tr, n_sr, n_dr, n_cr, n_tmp, n_cyl;
reg [4:0]  n_state, n_hk, n_rk, n_m_st, n_m_rk;
reg [8:0]  n_hr, n_rr, n_rrem, n_m_rr;
reg        n_ev_q, n_dir, n_side, n_dden, n_type1, n_int_idx, n_int_imm, n_is_step;
reg [1:0]  n_sdel, n_sel;
reg [9:0]  n_bl;
reg [2:0]  n_holes;
reg        n_nmi, n_drq, n_idx_st, n_idx_q, n_ridx_q, n_fdc_first, n_nmi_en, n_wps, n_hen, n_iq;
reg [3:0]  n_pres;
reg        n_m_v, n_fr_go, n_fr_we;
reg [4:0]  n_fr_k;  reg [8:0] n_fr_r;
reg [7:0]  n_fr_wd;
reg [12:0] n_wt_i, n_wt_p1, n_wt_nx;
reg [8:0]  n_wt_rel, n_wt_dj;
reg [4:0]  n_wt_nid, n_wt_dcrc;
reg [7:0]  n_wt_sec;
reg        n_wt_reg, n_wt_dam, n_wt_tg, n_wt_sh0;
reg [18:1] n_wt_seen, n_wt_got;
reg        n_fr_wt;  reg [4:0] n_fr_sec;  reg [7:0] n_fr_j;
reg        n_gr, n_lay, n_z;
reg [7:0]  n_lay_wd;
reg        nmi_cpu, halt_cpu;

// ---------------------------------------------------------------------------
// Helpers

function [15:0] crc_b(input [15:0] c, input [7:0] v);   // crc16_ccitt_byte
    reg [7:0] x;
    begin
        x = c[15:8] ^ v;
        x = x ^ (x >> 4);
        crc_b = {c[7:0], 8'd0} ^ {x[3:0], 12'd0} ^ {3'd0, x, 5'd0} ^ {8'd0, x};
    end
endfunction

// sector number in slot k-1 (interleave 2; RS-DOS: 5, slot s = sector 11 s mod 18 + 1)
function [4:0] secno(input [4:0] k);
    reg [4:0] s;
    reg [7:0] m;
    begin
        s = k - 5'd1;
        m = {3'd0, s} * 8'd11;
        m = m >= 8'd144 ? m - 8'd144 : m;
        m = m >= 8'd72 ? m - 8'd72 : m;
        m = m >= 8'd36 ? m - 8'd36 : m;
        m = m >= 8'd18 ? m - 8'd18 : m;
        secno = RSDOS != 0 ? m[4:0] + 5'd1 : s[0] ? {1'b0, s[4:1]} + 5'd10 : {1'b0, s[4:1]} + 5'd1;
    end
endfunction

// ---------------------------------------------------------------------------
// Pipelining (keeps every path shallow; XRoar's order and times are kept).
// * An access is applied in the clk of its cycle end t (phase A: register
//   writes and side effects only).
// * In the same clk, at most one state of the FDC state machine runs
//   (phase E), its decisions taken from the registers: either the next state
//   of a zero-time chain ("continue": the command written at t-1, or the
//   steps after an event), with XRoar's now frozen at the chain's start, or
//   else the state event of t+1 (now = t+1), with the vdrive index events of
//   t+1 around it in XRoar's queue order.  An event of t+1 sees only the DRQ
//   handshake of an access at t (status bit 1, data register), which is what
//   DragonDOS does next to byte events; an access at t that changes anything
//   else an event of t+1 reads (TR, SR, CR, latch, force interrupt), an event
//   or index pulse falling due while a chain is still running, and a chain
//   step observed by the CPU are reported in simulation.  A chain takes at
//   most 4 clks.  The immediate INTRQ cases of a command are predicted for
//   the CPU's NMI view at its cycle end.
// * The time of a NEXT_STATE (track_start + (head_pos-128)*458 + x, or a
//   delay) goes through a three-clk pipeline; events DragonDOS causes are at
//   least 286 ticks ahead (the warning reports one that isn't).
// * Disk bytes: the offset of a fetch/write is computed the clk after the
//   request.

wire [31:0] tick1 = tick + 32'd1;
wire        fsel = RSDOS != 0 ? a[3] : a[3:2] == 2'b00;   // FDC registers (else the latch)
// the selected drive (D32Next M5b)
wire [7:0]  cyl = cyls[{sel, 3'd0} +: 8];
wire [7:0]  c_ncyl = g_ncyl[{sel, 3'd0} +: 8];
wire [15:0] c_base = g_base[{sel, 4'd0} +: 16];
wire [22:0] c_lim = g_lim[sel * 23 +: 23];
wire        c_nh2 = g_nh2[sel], c_nh0 = g_nh0[sel], c_split = g_split[sel];
// the current track's layout (M5e): shift sh in head coordinates, or no IDAM
wire [7:0]  c_lay = cyl[7] ? 8'd0 : lay[{sel, cyl[6:0], side}];
wire        noidam = c_lay == NOIDAM;
wire        c_wp = dsk_wp[sel] | g_wp[sel];
assign      dsk_ins = dsk_present & g_ok & ~g_bad;
assign      dsk_bad = dsk_present & g_ok & g_bad;
wire        rdy = pres[sel];                                       // the selected drive has a disk
wire        trk_ok = (cyl < c_ncyl) && !c_nh0 && !(side && !c_nh2);
wire        tr00 = cyl == 8'd0;
wire        ev_due = ev_dr && ev_q && !m_v;
wire        idx_due = idx_dr && idx_q;
wire        ridx_due = ridx_dr && ridx_q;
// rotation at t+1 (no restart): the head is under byte (rk1, rr1)
wire        r_wrap = rrem == 9'd457;
wire [4:0]  rk1 = r_wrap && rr == 9'd337 ? rk + 5'd1 : rk;
wire [8:0]  rr1 = !r_wrap ? rr : rr == 9'd337 ? 9'd0 : rr + 9'd1;
wire [4:0]  run = m_v ? m_st : ev_due ? state : 5'd31;          // state to run (31: none)

reg         rz;                    // track_start restarted (n_tstart) in this clk
reg  [31:0] nw;                    // XRoar's now in phase E
reg         a_dr, a_latch, a_force;
reg  [1:0]  sk;                    // schedule kind
reg  [31:0] sk_dt;
reg  [4:0]  sk_k;  reg [8:0] sk_r, sk_x;
reg  [4:0]  nid_k; reg nid_ok;     // next IDAM after the head
reg  [4:0]  tk;    reg [8:0] tr9;
reg  [4:0]  e_hk;  reg [8:0] e_hr;
reg         imm_set;
reg  [7:0]  fdata;
reg         warn_unsup, warn_miss, warn_retrig, warn_order, warn_irreg;
reg  [9:0]  t_d;                   // ttni: rotation minus the shift
reg  [7:0]  wv, sh;
reg  [12:0] t_s;

// SET_INTRQ (dragondos set_intrq -> CPU NMI if the latch enables it;
// rsdos set_intrq also disables HALT)
task set_intrq;
    begin
        n_iq = 1'b1; n_hen = 1'b0;
        if (n_nmi_en) begin
            if (n_nmi) warn_retrig = 1'b1;
            n_nmi = 1'b1;
        end
    end
endtask

// vdrive set_index_state(1) -> wd279x_index_pulse(1)
task index_on;
    begin
        if (!n_idx_st) begin
            n_idx_st = 1'b1;
            if (n_holes != 3'd7) n_holes = n_holes + 3'd1;
            if (n_int_idx) begin n_ev_q = 1'b0; set_intrq; end
        end
    end
endtask

// vdrive update_signals: restart the rotation at time x if the index event
// isn't running and the drive is ready
task upd(input [31:0] x, input r, input w);
    begin
        n_wps = r & w;                                    // set_write_protect_state
        if (r && !n_idx_q) begin
            n_hk = 5'd0; n_hr = 9'd233; e_hk = 5'd0; e_hr = 9'd233;
            n_tstart = x;
            n_idx_at = x + TPER; n_idx_q = 1'b1;
            n_m_rk = 5'd0; n_m_rr = 9'd233;
            rz = 1'b1;
        end
    end
endtask

// do_index_pulse / do_reset_index_pulse at t+1
task do_idx;
    begin
        n_idx_q = 1'b0;
        index_on;
        if (rdy) begin
            n_hk = 5'd0; n_hr = 9'd233; e_hk = 5'd0; e_hr = 9'd233;
            n_tstart = tick1;
            n_idx_at = tick1 + TPER; n_idx_q = 1'b1;
            n_ridx_at = tick1 + TRIDX; n_ridx_q = 1'b1;
            n_fdc_first = n_ev_q;
            rz = 1'b1;
        end
    end
endtask
task do_ridx;
    begin
        n_ridx_q = 1'b0;
        n_idx_st = 1'b0;
    end
endtask

// next IDAM strictly after head (k, r) on this track
task nid(input [4:0] k, input [8:0] r);
    begin
        nid_k = k == 5'd0 ? 5'd1 : r < 9'd11 ? k : k + 5'd1;
        nid_ok = rdy && dden && trk_ok && !noidam && nid_k <= 5'd18;
    end
endtask

// SET_STATE + continue: the next state runs in the next clk, same now
task cont(input [4:0] s);
    begin
        n_m_v = 1'b1; n_m_st = s;
        if (!m_v) begin
            n_m_now = tick1;
            if (rz) begin n_m_rk = 5'd0; n_m_rr = 9'd233; end
            else begin n_m_rk = rk1; n_m_rr = rr1; end
        end
    end
endtask

// time_to_next_idam (resynchronises the head) + NEXT_STATE
task ttni(input [4:0] s);
    begin
        if (!rdy) begin
            sk = K_DT; sk_dt = MS200;
        end else begin
            if (m_v) begin tk = rz ? 5'd0 : m_rk; tr9 = rz ? 9'd233 : m_rr; end
            else if (rz) begin tk = 5'd0; tr9 = 9'd233; end
            else begin tk = rk1; tr9 = rr1; end
            if (fast && run == S_T21 && dden && trk_ok && !noidam && tr == cyl && sr >= 8'd1 && sr <= 8'd18 &&
                w_sr == sr && w_sh == sh) begin   // M10.3: the wanted IDAM comes next
                wz = 1'b1; tk = w_k; tr9 = w_r;
                n_tstart = w_ts; n_idx_at = w_ts + TPER; n_idx_q = 1'b1;
                n_m_rk = w_k; n_m_rr = w_r;
            end
            // physical (rotation) -> shifted head coordinates (M5e)
            t_d = {1'b0, tr9} - {{2{sh[7]}}, sh};
            if (t_d[9]) begin tk = tk - 5'd1; tr9 = t_d[8:0] + 9'd338; end
            else if (t_d >= 10'd338) begin tk = tk + 5'd1; tr9 = t_d[8:0] - 9'd338; end
            else tr9 = t_d[8:0];
            n_hk = tk; n_hr = tr9;
            nid(tk, tr9);
            if (nid_ok) begin sk = K_HEAD; sk_k = nid_k; sk_r = 9'd11; sk_x = 9'd0; end
            else sk = K_IDX;
        end
        n_state = s;
    end
endtask

// time_to_next_byte + NEXT_STATE (head in e_hk/e_hr)
task tnb(input [4:0] s, input [8:0] x);
    begin
        n_hk = e_hk; n_hr = e_hr;
        sk = K_HEAD; sk_k = e_hk; sk_r = e_hr; sk_x = x; n_state = s;
    end
endtask

task head_add(input [8:0] n);
    begin
        if (e_hr + n >= 9'd338) begin e_hk = e_hk + 5'd1; e_hr = e_hr + n - 9'd338; end
        else e_hr = e_hr + n;
    end
endtask

task done;   // command complete: BUSY off, INTRQ
    begin
        n_st[0] = 1'b0;
        set_intrq;
    end
endtask

// type I states T13 (step, then the step delay) and V1 (verify or done).
// D32Next M9.1: state T11 runs them in its own clk instead of continuing
// into them (XRoar's chain T11 -> V1 or T11 -> T12 -> T13 is zero-time; one
// state per clk left an event's chain visibly unfinished to a status read at
// the event's tick: OS-9's driver polls status during a seek, ISSUES M9.1).
task t13(input d);
    begin
        sk = K_DT;
        sk_dt = sdel == 2'd0 ? 32'd85909 : sdel == 2'd1 ? 32'd171818 : sdel == 2'd2 ? 32'd286363 : MS30;
        if (tr00 && !d) begin
            n_tr = 8'd0; n_state = S_V1;
        end else begin
            if (rdy && (d || cyl != 8'd0))
                n_cyl = d ? (cyl == 8'hff ? 8'hff : cyl + 8'd1) : cyl - 8'd1;
            upd(nw, rdy, c_wp);
            n_state = is_step ? S_V1 : S_T11;
        end
    end
endtask
task v1;
    begin
        if (!cr[2]) done;
        else begin n_holes = 3'd0; ttni(S_V2); end
    end
endtask

task fetch;  // look-ahead read of the data byte under the head (e_hk, e_hr)
    begin
        n_fr_go = 1'b1; n_fr_we = 1'b0; n_fr_k = e_hk; n_fr_r = e_hr;
    end
endtask
task get_data;   // the byte under the head (hk, hr)
    begin
        if (f_k != hk || f_r != hr || fr_go || (f_tog != f_done && !f_zero)) begin
            fdata = 8'd0; warn_miss = 1'b1;
        end else fdata = f_zero ? 8'd0 : f_q;
    end
endtask

// write track: one byte v from the CPU (write_track_3, double density) at
// byte index wt_i; F7 = the two CRC bytes.  Parser (regular layout, see the
// header) and the image write of sector data.
task wt_byte(input [7:0] v);
    reg [8:0] r;
    begin
        r = wt_rel;                                    // position after the last IDAM (511: none)
        if (v == 8'hfe) begin                          // vdrive_write_idam
            if (wt_nid == 5'd0) n_wt_p1 = wt_i;
            else if (wt_i != wt_nx) n_wt_reg = 1'b0;
            if (wt_nid >= 5'd18) n_wt_reg = 1'b0;
            n_wt_nx = wt_i + 13'd338;
            if (wt_nid != 5'd31) n_wt_nid = wt_nid + 5'd1;
            n_wt_rel = 9'd1; n_wt_dam = 1'b0; n_wt_tg = 1'b0;
        end else begin
            if (r == 9'd1 && v != cyl) n_wt_reg = 1'b0;
            if (r == 9'd2 && v != {7'd0, side}) n_wt_reg = 1'b0;
            if (r == 9'd3) begin                       // sector: data goes to the first IDAM of it
                n_wt_sec = v;
                if (v != {3'd0, secno(wt_nid)}) n_wt_reg = 1'b0;
                n_wt_tg = v >= 8'd1 && v <= 8'd18 && !wt_seen[v[4:0]];
                if (n_wt_tg) n_wt_seen[v[4:0]] = 1'b1;
            end
            if (r == 9'd4) begin n_wt_sh0 = v[1:0] == 2'd0; if (v != 8'd1) n_wt_reg = 1'b0; end
            if (r == 9'd5 && v != 8'hf7) n_wt_reg = 1'b0;
            if (r >= 9'd7 && r <= 9'd49 && !wt_dam && (v == 8'hfb || v == 8'hf8)) begin
                if (r != 9'd44 || v == 8'hf8) n_wt_reg = 1'b0;
                if (v == 8'hfb) begin                  // vdisk_read_sector's DAM
                    n_wt_dam = 1'b1; n_wt_dj = 9'd0;
                    if (wt_tg) n_wt_got[wt_sec[4:0]] = 1'b1;
                end
            end else if (wt_dam && !wt_dj[8]) begin    // sector data
                if (v == 8'hf7) begin n_wt_reg = 1'b0; warn_irreg = 1'b1; end   // CRC bytes in data: not stored
                else if (wt_tg) begin                  // (a 128-byte sector: the rest is 0)
                    n_fr_go = 1'b1; n_fr_we = 1'b1; n_fr_wt = 1'b1;
                    n_fr_sec = wt_sec[4:0]; n_fr_j = wt_dj[7:0];
                    n_fr_wd = wt_sh0 && wt_dj[7] ? 8'd0 : v == 8'hf5 ? 8'ha1 : v == 8'hf6 ? 8'hc2 : v;
                end
                n_wt_dj = wt_dj + (v == 8'hf7 ? 9'd2 : 9'd1);
            end else if (wt_dam) begin                 // data CRC
                n_wt_dam = 1'b0;
                if (v == 8'hf7) n_wt_dcrc = wt_dcrc + 5'd1; else n_wt_reg = 1'b0;
            end
            n_wt_rel = r >= 9'd509 ? 9'd511 : r + (v == 8'hf7 ? 9'd2 : 9'd1);
        end
    end
endtask

// write track ends (or is aborted): the track's layout, zero the sectors it
// didn't write
task wt_fin;
    begin
        t_s = wt_p1 - 13'd116;
        if (!wt_reg || wt_nid != 5'd18 || wt_dcrc != 5'd18 ||
            ($signed(t_s) < -13'sd104 || $signed(t_s) > 13'sd107)) warn_irreg = 1'b1;
        n_lay_wd = wt_nid == 5'd0 ? NOIDAM : $signed(t_s) < -13'sd104 ? -8'sd104 :
                   $signed(t_s) > 13'sd107 ? 8'sd107 : t_s[7:0];
        n_lay = trk_ok && !cyl[7];
        n_z = trk_ok && wt_got != 18'h3ffff;
    end
endtask

always @* begin
    n_idx_at = idx_at; n_ridx_at = ridx_at; n_tstart = tstart; n_m_now = m_now;
    n_st = st; n_tr = tr; n_sr = sr; n_dr = dr; n_cr = cr; n_tmp = tmp; n_cyl = cyl;
    n_state = state; n_hk = hk; n_hr = hr; n_rk = rk; n_rr = rr; n_rrem = rrem;
    n_ev_q = ev_q; n_dir = dir; n_side = side; n_dden = dden; n_type1 = type1;
    n_int_idx = int_idx; n_int_imm = int_imm; n_is_step = is_step; n_sdel = sdel; n_sel = sel;
    n_bl = bl; n_holes = holes; n_nmi = nmi_q; n_drq = drq; n_idx_st = idx_st; n_idx_q = idx_q;
    n_ridx_q = ridx_q; n_fdc_first = fdc_first; n_nmi_en = nmi_en; n_pres = pres; n_wps = wps;
    n_hen = hen; n_iq = iq;
    n_m_v = 1'b0; n_m_st = m_st; n_m_rk = m_rk; n_m_rr = m_rr;
    n_fr_go = 1'b0; n_fr_we = fr_we; n_fr_k = fr_k; n_fr_r = fr_r; n_fr_wd = fr_wd;
    rz = 1'b0; wz = 1'b0; nw = m_v ? m_now : tick1;
    sk = K_NONE; sk_dt = 32'd0; sk_k = 5'd0; sk_r = 9'd0; sk_x = 9'd0;
    nid_k = 5'd0; nid_ok = 1'b0; tk = 5'd0; tr9 = 9'd0; fdata = 8'd0;
    e_hk = hk; e_hr = hr;
    warn_unsup = 1'b0; warn_miss = 1'b0; warn_retrig = 1'b0; warn_order = 1'b0;
    a_dr = 1'b0; a_latch = 1'b0; a_force = 1'b0; imm_set = 1'b0;
    n_wt_i = wt_i; n_wt_p1 = wt_p1; n_wt_nx = wt_nx; n_wt_rel = wt_rel; n_wt_dj = wt_dj;
    n_wt_nid = wt_nid; n_wt_dcrc = wt_dcrc; n_wt_sec = wt_sec; n_wt_reg = wt_reg; n_wt_dam = wt_dam;
    n_wt_tg = wt_tg; n_wt_sh0 = wt_sh0; n_wt_seen = wt_seen; n_wt_got = wt_got;
    n_fr_wt = 1'b0; n_fr_sec = fr_sec; n_fr_j = fr_j;
    n_gr = 1'b0; n_lay = 1'b0; n_z = 1'b0; n_lay_wd = lay_wd; warn_irreg = 1'b0;
    t_d = 10'd0; t_s = 13'd0; wv = 8'd0;
    sh = run == S_WT3 || noidam ? 8'd0 : c_lay;        // shift of the current track (0 while writing it)

    // ---- A: the CPU access at t ----
    if (access) begin
        if (m_v) warn_order = 1'b1;                       // the CPU sees a chain step
        if (fsel) begin
            a_dr = a[1:0] == 2'd3;
            if (rnw) begin
                if (a[1:0] == 2'd0) begin                // status
                    if (!int_imm) begin n_nmi = 1'b0; n_iq = 1'b0; end
                    n_st[7] = 1'b0;                      // READY tied high
                    if (type1) begin n_st[2] = tr00; n_st[1] = idx_st; end
                end
            end else case (a[1:0])
            2'd0: begin
                n_cr = din;
                if (din[7:4] == 4'hd) begin              // FORCE INTERRUPT
                    a_force = 1'b1;
                    if (st[0] && (m_v ? m_st : state) == S_WT3) wt_fin;   // write track aborted
                    n_int_idx = din[2]; n_int_imm = din[3];
                    if (!st[0]) n_type1 = 1'b1;
                    n_ev_q = 1'b0;
                    n_st[0] = 1'b0;
                    if (din[3]) set_intrq;
                end else if (!st[0]) begin               // accepted: the chain starts next clk
                    n_m_v = 1'b1; n_m_st = 5'd0; n_m_now = tick; n_m_rk = rk; n_m_rr = rr;
                    if (!int_imm) begin n_nmi = 1'b0; n_iq = 1'b0; end
                    imm_set = (din[7:4] == 4'h1 && dr == tr && !din[2]) ||
                              (din[7:6] == 2'b10 && !din[2] && din[5] && wps) ||
                              ((din & 8'hf9) == 8'he0 && !din[2]) ||
                              ((din & 8'hf9) == 8'hf0 && !din[2] && wps);
                end
            end
            2'd1: n_tr = din;
            2'd2: n_sr = din;
            2'd3: n_dr = din;
            endcase
            if (a_dr) begin n_st[1] = 1'b0; n_drq = 1'b0; end   // RESET_DRQ
        end else if (!rnw && (RSDOS != 0 || a[3]) && !(becker && a[1:0] != 2'd0)) begin  // latch
            a_latch = 1'b1;
            if (RSDOS == 0) begin
                n_sel = din[1:0]; n_dden = !din[3]; n_nmi_en = din[5];   // set_drive: next clk
            end else begin                                // rsdos.c latch_write (D5 inverted)
                n_sel = din[0] ? 2'd0 : din[1] ? 2'd1 : din[2] ? 2'd2 : din[6] ? 2'd3 : 2'd0;
                n_side = din[6] && din[2:0] != 3'd0;      // set_sso, update_signals: next clk
                n_dden = din[5]; n_nmi_en = din[5];
                n_hen = din[7] && !iq;
                if (din[5] && iq) n_nmi = 1'b1;
            end
        end
    end
    nmi_cpu = n_nmi | (imm_set & nmi_en);
    // RS-DOS HALT as the CPU sees it after this access; a command that sets
    // INTRQ (imm_set) or DRQ (write track, no E) at once does so in its access
    halt_cpu = n_hen && !n_drq && !imm_set && !((din & 8'hf9) == 8'hf0 && fsel && a[1:0] == 2'd0 && !rnw && !st[0]);
    if (lw_d) upd(tick - 32'd1, rdy, c_wp);                     // latch written at t-1: update_signals
    if (sr_d) begin                                       // dragondos_reset (at t-1)
        n_ev_q = 1'b0; n_m_v = 1'b0;
        n_st = 8'd0; n_tr = 8'd0; n_sr = 8'd0; n_dr = 8'd0; n_cr = 8'd0;
        n_dir = 1'b0; n_side = 1'b0;
        n_sel = 2'd0; n_dden = RSDOS == 0; n_nmi_en = 1'b0;   // rsdos_reset: latch_write(0), single density
        n_hen = 1'b0; n_iq = 1'b0;
        upd(tick - 32'd1, pres[0], dsk_wp[0] | g_wp[0]);
        n_nmi = 1'b0;                                     // mc6809_reset clears cpu->nmi
    end
    if (dsk_ins != pres) begin                            // insert / eject (any drive)
        n_pres = dsk_ins;
        upd(tick, dsk_ins[sel], c_wp);
    end
    if ((ev_due || idx_due || ridx_due) &&
        (a_latch || a_force || sr_d || (access && !rnw && a[3:2] == 2'b00 && a[1:0] != 2'd3)))
        warn_order = 1'b1;
    if ((ev_dr && ev_q || idx_due || ridx_due) && m_v) warn_order = 1'b1;

    // ---- E: one state: a chain step, else the events of t+1 ----
    if (!m_v) begin
        if (idx_due) do_idx;
        if (ridx_due && !(fdc_first && ev_due)) do_ridx;
        if (ev_due) n_ev_q = 1'b0;                        // dispatched
    end
    case (run)
    5'd0: begin                                           // accept_command (CR from the access)
        if (!cr[7]) begin
            n_type1 = 1'b1; n_st[0] = 1'b1; n_st[4] = 1'b0; n_st[3] = 1'b0;
            n_st[1] = 1'b0; n_drq = 1'b0;
            n_sdel = cr[1:0];
            n_is_step = cr[6:5] != 2'b00;
            if (cr[6:5] == 2'b10) n_dir = 1'b1;
            if (cr[6:5] == 2'b11) n_dir = 1'b0;
            if (cr[6:5] != 2'b00) cont(cr[4] ? S_T12 : S_T13);
            else begin
                if (cr[7:4] == 4'h0) begin n_tr = 8'hff; n_dr = 8'h00; end
                cont(S_T11);
            end
        end else if (cr[7:6] == 2'b10 || (cr & 8'hf9) == 8'hc0 || (cr & 8'hf9) == 8'he0 ||
                     (cr & 8'hf9) == 8'hf0) begin
            n_type1 = 1'b0; n_st[0] = 1'b1;
            n_st[2] = 1'b0; n_st[4] = 1'b0; n_st[5] = 1'b0;
            if (cr[7:6] == 2'b10) n_st[6] = 1'b0;
            if (cr[7:6] == 2'b10 || cr[7:4] == 4'hf) begin n_st[1] = 1'b0; n_drq = 1'b0; end
            if (RSDOS == 0) begin                         // SET_SIDE -> update_signals (WD2793: no SSO)
                n_side = cr[1];
                upd(m_now, rdy, c_wp);
            end
            if (cr[2]) begin sk = K_DT; sk_dt = MS30; n_state = cr[6] ? S_T31 : S_T21; end
            else cont(cr[6] ? S_T31 : S_T21);
        end
    end
    S_T11: begin                 // M9.1: V1 / T12+T13 in the same clk (see t13)
        if (dr == tr) v1;
        else begin n_dir = dr > tr; n_tr = dr > tr ? tr + 8'd1 : tr - 8'd1; t13(dr > tr); end
    end
    S_T12: begin
        n_tr = dir ? tr + 8'd1 : tr - 8'd1;
        cont(S_T13);
    end
    S_T13: t13(dir);
    S_V1: v1;
    S_V2: begin
        nid(hk, hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; end
        else if (rdy) index_on;
        if (n_holes >= 3'd5) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok || tr != cyl) ttni(S_V2);
        else begin n_hr = 9'd18; n_st[3] = 1'b0; done; end
    end
    S_T21: begin
        if (cr[5] && wps) begin n_st[6] = 1'b1; done; end
        else begin n_holes = 3'd0; ttni(S_T22); end
    end
    S_T22: begin
        nid(hk, hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; e_hk = nid_k; end
        else if (rdy) index_on;
        if (n_holes >= 3'd5) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok || tr != cyl || sr != {3'd0, secno(nid_k)}) ttni(S_T22);
        else begin
            n_bl = 10'd256;
            if (!cr[3] && RSDOS == 0) begin n_bl = 10'd512; warn_unsup = 1'b1; end   // WD2793: no length flag
            if (!cr[5]) begin
                e_hr = 9'd56;
                fetch;
                tnb(S_RS1, 9'd0);
            end else begin
                e_hr = 9'd20;
                tnb(S_WS1, 9'd0);
            end
        end
    end
    S_RS1, S_RS2: begin
        if (run == S_RS1 || bl != 10'd0) begin
            if (run == S_RS2 && n_st[1]) n_st[2] = 1'b1;  // DRQ not serviced: LOST DATA
            get_data;
            n_dr = fdata; n_bl = bl - 10'd1;
            n_st[1] = 1'b1; n_drq = 1'b1;
            head_add(9'd1);
            if (bl != 10'd1) fetch;
            tnb(S_RS2, 9'd0);
        end else begin
            head_add(9'd2);
            tnb(S_RS3, 9'd0);
        end
    end
    S_RS3, S_WS6: begin
        if (run == S_WS6) begin head_add(9'd1); n_hk = e_hk; n_hr = e_hr; end
        if (cr[4]) begin n_sr = sr + 8'd1; cont(S_T21); end
        else done;
    end
    S_WS1: begin
        n_st[1] = 1'b1; n_drq = 1'b1;
        head_add(9'd8);
        tnb(S_WS2, 9'd0);
    end
    S_WS2: begin
        if (n_st[1]) begin
            n_st[1] = 1'b0; n_drq = 1'b0; n_st[2] = 1'b1; done;
        end else begin
            head_add(9'd1);
            tnb(S_WS3, 9'd0);
        end
    end
    S_WS3: begin
        if (!dden) warn_unsup = 1'b1;
        head_add(9'd23);
        tnb(S_WS4, 9'd0);
    end
    S_WS4: begin
        if (cr[0]) warn_unsup = 1'b1;                    // deleted data mark
        head_add(9'd4);
        tnb(S_WS5, 9'd0);
    end
    S_WS5: begin
        n_fr_go = 1'b1; n_fr_we = 1'b1; n_fr_k = hk; n_fr_r = hr;
        n_fr_wd = n_dr;
        if (n_st[1]) begin n_fr_wd = 8'd0; n_st[2] = 1'b1; n_st[1] = 1'b0; n_drq = 1'b0; end
        head_add(9'd1);
        n_bl = bl - 10'd1;
        if (bl != 10'd1) begin
            n_st[1] = 1'b1; n_drq = 1'b1;
            tnb(S_WS5, 9'd0);
        end else begin
            head_add(9'd2);
            tnb(S_WS6, 9'd286);
        end
    end
    S_T31: begin
        case (cr[7:4])
        4'hc: begin n_holes = 3'd0; ttni(S_RA1); end
        4'he: set_intrq;                                  // read track: XRoar's stub
        default: begin                                    // write track: write_track_1
            if (wps) begin n_st[6] = 1'b1; done; end
            else begin n_st[1] = 1'b1; n_drq = 1'b1; sk = K_DT; sk_dt = 32'd2748; n_state = S_WT2; end
        end
        endcase
    end
    S_WT2: begin
        if (n_st[1]) begin n_st[1] = 1'b0; n_drq = 1'b0; n_st[2] = 1'b1; done; end
        else begin n_holes = 3'd0; ttni(S_WT2B); end
    end
    S_WT2B: begin
        if (n_holes == 3'd0) ttni(S_WT2B);
        else begin                                        // at the index: write from head_pos 128
            n_holes = 3'd0;
            n_wt_i = 13'd0; n_wt_nid = 5'd0; n_wt_dcrc = 5'd0; n_wt_rel = 9'd511; n_wt_reg = 1'b1;
            n_wt_dam = 1'b0; n_wt_tg = 1'b0; n_wt_seen = 18'd0; n_wt_got = 18'd0;
            cont(S_WT3);
        end
    end
    S_WT3: begin
        if (n_holes != 3'd0) begin n_st[1] = 1'b0; n_drq = 1'b0; done; wt_fin; end
        else begin
            wv = dr;
            if (n_st[1]) begin wv = 8'd0; n_st[2] = 1'b1; end   // DRQ not serviced: LOST DATA, 0 written
            n_st[1] = 1'b1; n_drq = 1'b1;
            if (!dden) warn_unsup = 1'b1;
            if (wt_i == 13'd0 && !trk_ok && rdy) n_gr = 1'b1;  // vdisk_extend_disk
            wt_byte(wv);
            n_wt_i = wt_i + (wv == 8'hf7 ? 13'd2 : 13'd1);
            head_add(wv == 8'hf7 ? 9'd2 : 9'd1);
            if (n_wt_i >= 13'd6272) index_on;             // head_pos reached the track length
            tnb(S_WT3, 9'd0);
        end
    end
    S_RA1: begin
        nid(hk, hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; end
        else if (rdy) index_on;
        if (n_holes >= 3'd6) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok) ttni(S_RA1);
        else begin e_hk = nid_k; e_hr = 9'd12; tnb(S_RA2, 9'd0); end
    end
    S_RA2, S_RA3: begin
        case (hr)
        9'd12:   fdata = cyl;
        9'd13:   fdata = {7'd0, side};
        9'd14:   fdata = {3'd0, secno(hk)};
        9'd15:   fdata = 8'h01;
        9'd16:   fdata = idc[15:8];
        default: fdata = idc[7:0];
        endcase
        if (run == S_RA2 || bl != 10'd0) begin
            n_bl = run == S_RA2 ? 10'd5 : bl - 10'd1;
            n_dr = fdata;
            if (run == S_RA2) n_tmp = fdata;
            n_st[1] = 1'b1; n_drq = 1'b1; head_add(9'd1); tnb(S_RA3, 9'd0);
        end else begin
            n_sr = tmp; done;
        end
    end
    default: ;
    endcase

    // vdrive events of t+1 after a chain step / the FDC event
    if (m_v && idx_due) do_idx;
    if (ridx_due && (m_v || (fdc_first && ev_due))) do_ridx;

    // NEXT_STATE: the time goes into the pipeline
    if (sk != K_NONE) begin n_ev_q = 1'b1; n_fdc_first = 1'b0; end

    // rotation counter for tick t+1
    if (wz) begin
        n_rk = w_k; n_rr = w_r; n_rrem = 9'd0;
    end else if (rz) begin
        n_rk = 5'd0; n_rr = 9'd233; n_rrem = tick1[8:0] - n_tstart[8:0];
    end else begin
        n_rk = rk1 == 5'd31 ? 5'd30 : rk1; n_rr = rr1; n_rrem = r_wrap ? 9'd0 : rrem + 9'd1;
    end
end

assign nmi = access ? nmi_cpu : nmi_q;
// (a write track's first byte, the chain step WT2B -> WT3 at the index, runs
// one clk after its tick: its DRQ is the CPU's view at that tick already)
assign halt = RSDOS != 0 && (access ? halt_cpu : hen && !drq && !(m_v && m_st == S_WT3));
assign dout_en = fsel;
always @* begin
    case (a[1:0])
    2'd0: dout = {1'b0, st[6:3], type1 ? {tr00, idx_st} : st[2:1], st[0]};
    2'd1: dout = tr;
    2'd2: dout = sr;
    default: dout = dr;
    endcase
end

wire [9:0]  trk_n = c_nh2 && !c_split ? {1'b0, cyl, side} : {2'd0, cyl};
wire [15:0] idc_n = crc_b(crc_b(crc_b(crc_b(16'hb230, cyl), {7'd0, side}), {3'd0, secno(hk)}), 8'h01);
wire [22:0] fr_off = fr_wt ? trk_off + {10'd0, fr_sec - 5'd1, fr_j}
                           : trk_off + {10'd0, secno(fr_k) - 5'd1, 8'd0} + {14'd0, fr_r} - 23'd56;
wire        fr_ok = fr_off < c_lim;
// M10.3: SR's slot (secno inverted), its IDAM - 2 bytes in physical (rotation) coordinates
wire [4:0]  w_sm = sr[4:0] - 5'd1;
wire [6:0]  w_s5 = {2'd0, w_sm} * 7'd5;          // RS-DOS: s = 5 (n - 1) mod 18
/* verilator lint_off UNUSEDSIGNAL */
wire [6:0]  w_s7 = RSDOS != 0 ? (w_s5 >= 7'd72 ? w_s5 - 7'd72 : w_s5 >= 7'd54 ? w_s5 - 7'd54 :
                                 w_s5 >= 7'd36 ? w_s5 - 7'd36 : w_s5 >= 7'd18 ? w_s5 - 7'd18 : w_s5)
                              : {2'd0, w_sm < 5'd9 ? {w_sm[3:0], 1'b0} : {w_sm[3:0] - 4'd9, 1'b1}};
/* verilator lint_on UNUSEDSIGNAL */
wire [4:0]  w_s = w_s7[4:0];
wire [9:0]  w_r9 = 10'd9 + {{2{sh[7]}}, sh};
wire [4:0]  w_k0 = w_s + 5'd1 - {4'd0, w_r9[9]};
wire [8:0]  w_r0 = w_r9[9] ? w_r9[8:0] + 9'd338 : w_r9[8:0];
wire [12:0] w_b = {w_k0, 8'd0} + {2'd0, w_k0, 6'd0} + {4'd0, w_k0, 4'd0} + {7'd0, w_k0, 1'b0} + {4'd0, w_r0} - 13'd233;   // q - 233
wire [31:0] p_at = p_kind == K_DT ? p_now + p_dt : p_kind == K_IDX ? p_ix :
                   $signed(p_tmh - p_now) > 0 ? p_tmh : p_now + 32'd1;

`ifdef VERILATOR
reg trace = 1'b0;
initial trace = $test$plusargs("fdctrace") != 0;
`endif
always @(posedge clk) begin
    if (reset) begin
        tick <= 32'd0;
        st <= 8'd0; tr <= 8'd0; sr <= 8'd0; dr <= 8'd0; cr <= 8'd0; tmp <= 8'd0;
        state <= 5'd0; ev_q <= 1'b0; ev_at <= 32'd0; ev_rdy <= 1'b0;
        p1 <= 1'b0; p2 <= 1'b0; p3 <= 1'b0; ev_dr <= 1'b0; idx_dr <= 1'b0; ridx_dr <= 1'b0;
        dir <= 1'b0; side <= 1'b0; dden <= RSDOS == 0; type1 <= 1'b0; int_idx <= 1'b0; int_imm <= 1'b0;
        hen <= 1'b0; iq <= 1'b0;
        is_step <= 1'b0; sdel <= 2'd0; bl <= 10'd0; holes <= 3'd0;
        nmi_q <= 1'b0; drq <= 1'b0; idx_st <= 1'b0; idx_q <= 1'b0; ridx_q <= 1'b0; fdc_first <= 1'b0;
        idx_at <= 32'd0; ridx_at <= 32'd0; tstart <= 32'd0;
        hk <= 5'd0; hr <= 9'd233; rk <= 5'd0; rr <= 9'd233; rrem <= 9'd0;
        cyls <= 32'd0; sel <= 2'd0; nmi_en <= 1'b0; wps <= 1'b0; pres <= 4'd0; m_v <= 1'b0;
        f_tog <= 1'b0; f_we <= 1'b0; f_drv <= 2'd0; f_off <= 22'd0; f_wd <= 8'd0; fr_go <= 1'b0;
    end else if (ce) begin
        tick <= tick1;
        sr_d <= soft_reset;
        lw_d <= a_latch;
        st <= n_st; tr <= n_tr; sr <= n_sr; dr <= n_dr; cr <= n_cr; tmp <= n_tmp;
        state <= n_state; ev_q <= n_ev_q;
        dir <= n_dir; side <= n_side; dden <= n_dden; type1 <= n_type1;
        int_idx <= n_int_idx; int_imm <= n_int_imm; is_step <= n_is_step; sdel <= n_sdel;
        bl <= n_bl; holes <= n_holes; nmi_q <= n_nmi; drq <= n_drq;
        idx_st <= n_idx_st; idx_q <= n_idx_q; ridx_q <= n_ridx_q; fdc_first <= n_fdc_first;
        idx_at <= n_idx_at; ridx_at <= n_ridx_at; tstart <= n_tstart;
        hk <= n_hk; hr <= n_hr; rk <= n_rk; rr <= n_rr; rrem <= n_rrem;
        for (di = 0; di < 4; di = di + 1) if (sel == di[1:0]) cyls[di*8 +: 8] <= n_cyl;
        sel <= n_sel; nmi_en <= n_nmi_en; pres <= n_pres; wps <= n_wps; hen <= n_hen; iq <= n_iq;
        m_v <= n_m_v; m_st <= n_m_st; m_now <= n_m_now; m_rk <= n_m_rk; m_rr <= n_m_rr;
        // events due at the tick after next (their times are final by then)
        ev_dr <= ev_at == tick + 32'd2 && ev_rdy;
        idx_dr <= idx_at == tick + 32'd2;
        ridx_dr <= ridx_at == tick + 32'd2;
        // time pipeline: q = 338*k + r; track_start + (q-233)*458 + x; clamp
        ev_rdy <= sk != K_NONE ? 1'b0 : ev_rdy | p3;
        p1 <= sk != K_NONE;
        p_kind0 <= sk; p_k <= sk_k; p_r <= sk_r; p_x0 <= sk_x; p_dt0 <= sk_dt; p_now0 <= nw; p_s0 <= sh;
        p2 <= p1 && sk == K_NONE;
        if (p1) begin
            p_ts <= tstart; p_ix <= idx_at;
            p_kind <= p_kind0; p_x <= p_x0; p_dt <= p_dt0; p_now <= p_now0;
        end
        if (p1) p_q <= {p_k, 8'd0} + {2'd0, p_k, 6'd0} + {4'd0, p_k, 4'd0} + {7'd0, p_k, 1'b0} + {4'd0, p_r}
                       + {{5{p_s0[7]}}, p_s0};
        p3 <= p2 && sk == K_NONE;
        if (p2) p_tmh <= p_ts + {11'd0, p_q, 8'd0} + {12'd0, p_q, 7'd0} + {13'd0, p_q, 6'd0} + {16'd0, p_q, 3'd0}
                       + {18'd0, p_q, 1'b0} - 32'd106714 + {23'd0, p_x};   // q*458, as adds
        if (p3) ev_at <= p_at;
        // disk data requests: offset computed from the head position
        fr_go <= n_fr_go; fr_we <= n_fr_we; fr_k <= n_fr_k; fr_r <= n_fr_r; fr_wd <= n_fr_wd;
        fr_wt <= n_fr_wt; fr_sec <= n_fr_sec; fr_j <= n_fr_j;
        // write track (M5e)
        wt_i <= n_wt_i; wt_p1 <= n_wt_p1; wt_nx <= n_wt_nx; wt_rel <= n_wt_rel; wt_dj <= n_wt_dj;
        wt_nid <= n_wt_nid; wt_dcrc <= n_wt_dcrc; wt_sec <= n_wt_sec; wt_reg <= n_wt_reg;
        wt_dam <= n_wt_dam; wt_tg <= n_wt_tg; wt_sh0 <= n_wt_sh0; wt_seen <= n_wt_seen; wt_got <= n_wt_got;
        if (n_gr) begin gr_tog <= ~gr_tog; gr_d <= sel; gr_c <= cyl; gr_h <= side; end
        if (n_lay) begin lay_tog <= ~lay_tog; lay_wa <= {sel, cyl[6:0], side}; lay_wd <= n_lay_wd; end
        if (n_z) begin z_tog <= ~z_tog; z_drv <= sel; z_base <= trk_off; z_mask <= ~wt_got; end
        if (fr_go) begin
            if (fr_ok) begin f_tog <= ~f_tog; f_we <= fr_we; f_drv <= sel; f_off <= fr_off[21:0]; f_wd <= fr_wd; end
            f_zero <= !fr_ok; f_k <= fr_k; f_r <= fr_r;
        end
        // precomputed from the registers
        trk_off <= {7'd0, c_base} + {1'b0, trk_n, 12'd0} + {4'd0, trk_n, 9'd0}     // trk*18*256
                   + (c_split && side ? 23'd368640 : 23'd0);
        idc <= idc_n;
        w_sr <= sr; w_sh <= sh; w_k <= w_k0; w_r <= w_r0;
        w_ts <= tick + 32'd2 - ({11'd0, w_b, 8'd0} + {12'd0, w_b, 7'd0} + {13'd0, w_b, 6'd0} + {16'd0, w_b, 3'd0}
                                + {18'd0, w_b, 1'b0});   // the rotation at tick + 2 = tick1 next clk: q, byte start
`ifdef VERILATOR
        if (p3 && $signed(p_at - tick) < 3 && ev_q)
            $display("wd2797: tick %0d: event at %0d scheduled too close", tick, p_at);
        if (trace && ev_due) $display("%0d FDC s=%0d CR=%02x ST=%02x TR=%02x SR=%02x DR=%02x hk=%0d hr=%0d",
                                      tick1, state, cr, st, tr, sr, dr, hk, hr);
        if (trace && m_v && m_st == 5'd0) $display("%0d FDCW 0 %02x", m_now, cr);
        if (trace && idx_due) $display("%0d IDX", tick1);
        if (trace && n_drq != drq) $display("%0d CART %0d", n_drq ? tick1 : tick, n_drq);
        if (trace && n_nmi != nmi_q) $display("%0d NMI %0d", tick, n_nmi);
        if (warn_unsup)  $display("wd2797: tick %0d: unsupported case (state %0d CR %02x)", tick, run, cr);
        if (warn_miss)   $display("wd2797: tick %0d: data byte not fetched in time", tick);
        if (warn_retrig) $display("wd2797: tick %0d: INTRQ set again while NMI high", tick);
        if (warn_order)  $display("wd2797: tick %0d: access/event ordering not modelled", tick);
        if (warn_irreg)  $display("wd2797: tick %0d: write track: irregular track layout (cyl %0d side %0d, %0d IDAMs, first at %0d)",
                                  tick, cyl, side, wt_nid, wt_p1);
        if (trace && n_lay) $display("%0d FDC layout drive %0d cyl %0d side %0d = %0d", tick1, sel, cyl, side, $signed(n_lay_wd));
`endif
    end
    // SNAP-SKIP: p_kind0 p_k p_r p_x0 p_dt0 p_now0 p_s0 p_ts p_ix p_kind p_x p_dt p_now p_q p_tmh (time pipeline: empty when quiet, reloaded before use)
    // SNAP-SKIP: fr_go fr_we fr_k fr_r fr_wd fr_wt fr_sec fr_j f_zero f_k f_r (disk byte requests: none when quiet)
    // SNAP-SKIP: wt_* (write track: no command when quiet; set up by the next write track)
    // SNAP-SKIP: f_tog f_we f_drv f_off f_wd gr_tog gr_d gr_c gr_h lay_tog lay_wa lay_wd z_tog z_drv z_base z_mask (disk port handshakes: settled when idle)
    // SNAP-SKIP: trk_off idc w_sr w_sh w_k w_r w_ts (recomputed every tick from the registers; used by a running command or fast media)
    if (sn_sh) {tick, st, tr, sr, dr, cr, tmp, state, ev_q, ev_at, ev_rdy, p1, p2, p3, ev_dr, idx_dr, ridx_dr,
                dir, side, dden, type1, int_idx, int_imm, hen, iq, is_step, sdel, bl, holes, nmi_q, drq,
                idx_st, idx_q, ridx_q, fdc_first, idx_at, ridx_at, tstart, hk, hr, rk, rr, rrem, cyls, sel,
                nmi_en, wps, pres, m_v, m_st, m_now, m_rk, m_rr, sr_d, lw_d, sn_q}
            <= {sn_i, tick, st, tr, sr, dr, cr, tmp, state, ev_q, ev_at, ev_rdy, p1, p2, p3, ev_dr, idx_dr, ridx_dr,
                dir, side, dden, type1, int_idx, int_imm, hen, iq, is_step, sdel, bl, holes, nmi_q, drq,
                idx_st, idx_q, ridx_q, fdc_first, idx_at, ridx_at, tstart, hk, hr, rk, rr, rrem, cyls, sel,
                nmi_en, wps, pres, m_v, m_st, m_now, m_rk, m_rr, sr_d, lw_d};
end
assign sn_o  = sn_q;
assign quiet = !st[0] && !hen && !m_v && !p1 && !p2 && !p3 && !fr_go;

// ---------------------------------------------------------------------------
// Disk port (every clk; not ce-only): image header reads after an insertion,
// then the FDC's requests, then the zero fill of a written track's missing
// sectors (M5e).  Also here (M5e): growth (vdisk_extend_disk) and the
// layout table writes (a written track; sweeps: all 0 after an insertion,
// "no IDAM" for the tracks a growth added).  Geometry as vdisk_load_vdk / do_load_jvc, decoded
// into h_* and then stored for drive h_d (D32Next M5b: drives 0-3, 80T/DS).
// Not reset by a cold reset: a request in flight is completed (its answer is
// ignored, f_done follows the reset f_tog) and a header decode runs to its
// end, so a drive inserted before the reset is inserted at tick 0.

reg  [3:0]  q_st = 4'd0;           // 0 idle, 1 wait ack, 2..: header sequencer
reg  [3:0]  h_i = 4'd0;
reg  [7:0]  h [0:12];              // bytes 0,1,2,3,4,5,8,9,10,11,16,17,18
integer     h_j, di;
reg  [3:0]  h_pres = 4'd0;         // header read started for this insertion
reg  [1:0]  h_d = 2'd0;            // drive being decoded
reg  [21:0] h_rem = 22'd0;
reg  [9:0]  h_cyl = 10'd0;
reg         h_bad = 1'b0, h_wp = 1'b0, h_nh2 = 1'b0, h_nh0 = 1'b0;
reg  [15:0] h_base = 16'd0;
wire [3:0]  h_new = dsk_present & ~h_pres;
wire [1:0]  h_dn = h_new[0] ? 2'd0 : h_new[1] ? 2'd1 : h_new[2] ? 2'd2 : 2'd3;
wire [21:0] h_size = dsk_size[h_d * 22 +: 22];
wire [6:0]  hs = h_size[6:0];
wire [3:0]  h_n = h_i + 4'd1;
wire [4:0]  h_off = h_n < 4'd6 ? {1'b0, h_n} : h_n < 4'd10 ? {1'b0, h_n} + 5'd2 : {1'b0, h_n} + 5'd6;
wire       pend = f_tog != f_done;
// M5e: toggles seen, layout sweep, zero fill job, growth
reg        gr_done = 1'b0, lay_done = 1'b0, z_done = 1'b0;
reg        sw_act = 1'b0, sw_ins = 1'b0;
reg  [1:0] sw_d = 2'd0, sw_oh = 2'd0;
reg  [7:0] sw_i = 8'd0, sw_oc = 8'd0;
reg        z_act = 1'b0;
reg  [4:0] z_s = 5'd1;
reg  [7:0] z_j = 8'd0;
reg  [1:0] zq_drv = 2'd0;
reg [22:0] zq_base = 23'd0;
reg [18:1] zq_mask = 18'd0;
// growth of drive gr_d to hold (gr_c, gr_h)
wire [7:0]  go_c = g_ncyl[gr_d * 8 +: 8];
wire [1:0]  go_h = g_nh0[gr_d] ? 2'd0 : g_nh2[gr_d] ? 2'd2 : 2'd1;
wire [8:0]  gn_c = {1'b0, gr_c} >= {1'b0, go_c} ? {1'b0, gr_c} + 9'd1 : {1'b0, go_c};
wire [1:0]  gn_h = gr_h ? 2'd2 : go_h == 2'd0 ? 2'd1 : go_h;
wire        gn_sp = g_split[gr_d] || (go_h == 2'd1 && gn_h == 2'd2);
wire [22:0] gn_ext = {7'd0, g_base[gr_d * 16 +: 16]} +
                     (gn_sp ? 23'd737280 : {2'd0, gn_c, 12'd0} + {5'd0, gn_c, 9'd0} +
                                         (gn_h == 2'd2 ? {2'd0, gn_c, 12'd0} + {5'd0, gn_c, 9'd0} : 23'd0));
wire        gn_ok = gn_c <= 9'd128 && (!gn_sp || gn_c <= 9'd80) && gn_ext <= DRV_MAX;
wire [22:0] gn_lim = gn_ext > g_lim[gr_d * 23 +: 23] ? gn_ext : g_lim[gr_d * 23 +: 23];
wire [22:0] z_off = zq_base + {10'd0, z_s - 5'd1, z_j};
wire        z_ok = z_off < g_lim[zq_drv * 23 +: 23];

always @(posedge clk) begin
    dsk_req <= 1'b0;
    if (reset) f_done <= 1'b0;
    case (q_st)
    4'd0: if (h_new != 4'd0) begin                    // new image: read the header bytes
        h_d <= h_dn; h_i <= 4'd0;
        dsk_req <= 1'b1; dsk_we <= 1'b0; dsk_drv <= h_dn; dsk_addr <= 22'd0; q_st <= 4'd2;
    end else if (pend) begin
        dsk_req <= 1'b1; dsk_we <= f_we; dsk_drv <= f_drv; dsk_addr <= f_off; dsk_wdata <= f_wd; q_st <= 4'd1;
    end else if (z_act) begin                         // zero fill: sector z_s byte z_j
        if (zq_mask[z_s] && z_ok) begin
            dsk_req <= 1'b1; dsk_we <= 1'b1; dsk_drv <= zq_drv; dsk_addr <= z_off[21:0]; dsk_wdata <= 8'd0;
            q_st <= 4'd8;
        end
        z_j <= z_j + 8'd1;
        if (z_j == 8'd255) begin z_s <= z_s + 5'd1; if (z_s == 5'd18) z_act <= 1'b0; end
    end
    4'd1: if (dsk_ack) begin f_q <= dsk_rdata; f_done <= f_tog; q_st <= 4'd0; end
    4'd8: if (dsk_ack) q_st <= 4'd0;                  // zero fill write done
    4'd2: if (dsk_ack) begin                          // header byte h_i
        h[h_i] <= dsk_rdata;
        if (h_i == 4'd12) q_st <= 4'd3;
        else begin
            h_i <= h_i + 4'd1;
            dsk_req <= 1'b1; dsk_addr <= {17'd0, h_off};
        end
    end
    4'd3: begin                                       // decode
        h_wp <= 1'b0; h_nh0 <= 1'b0; h_bad <= 1'b0;
        if (h[0] == 8'h64 && h[1] == 8'h6b) begin     // VDK
            // h[6..9] = bytes 8..11: cylinders, heads, flags, name length/compression
            h_bad <= h[5] > 8'h10 || h[9][2:0] != 3'd0 || h[7] > 8'd2;
            h_base <= {h[3], h[2]};
            h_cyl <= {2'd0, h[6]}; h_nh2 <= h[7] == 8'd2; h_nh0 <= h[7] == 8'd0; h_wp <= h[8][0];
            q_st <= 4'd7;
        end else begin                                // JVC (DSK)
            h_base <= {9'd0, hs};
            h_nh2 <= 1'b0;
            if (hs != 7'd0) begin
                h_bad <= h[0] != 8'd18 || (hs >= 7'd2 && h[1] != 8'd1 && h[1] != 8'd2) ||
                         (hs >= 7'd3 && h[2][1:0] != 2'd1) || (hs >= 7'd4 && h[3] != 8'd1) ||
                         (hs >= 7'd5 && h[4] != 8'd0);
                h_nh2 <= hs >= 7'd2 && h[1] == 8'd2;
            end else if (h_size != 22'd0 && {h[0], h[1], h[2], 8'd0} >= {10'd0, h_size} &&
                         {8'd0, h[3]} == {h[11], h[12]} && h[3] != 8'd0) begin   // OS-9
                h_bad <= h[3] != 8'd18;
                h_nh2 <= h[10][0];
            end
            h_cyl <= 10'd0;
            h_rem <= h_size - {15'd0, hs};
            q_st <= h_size == 22'd0 ? 4'd5 : 4'd4;
        end
    end
    4'd4: begin                                       // cylinders = size / bytes per cylinder
        if (h_rem >= (h_nh2 ? 22'd9216 : 22'd4608)) begin
            h_rem <= h_rem - (h_nh2 ? 22'd9216 : 22'd4608);
            h_cyl <= h_cyl + 10'd1;
        end else q_st <= 4'd6;
    end
    4'd6: begin                                       // >= 88 single-sided: 720K; partial cylinder
        if (!h_nh2 && h_cyl >= 10'd88) begin
            h_nh2 <= 1'b1;
            h_cyl <= {1'b0, h_cyl[9:1]} + {9'd0, h_cyl[0] || h_rem >= 22'd256};
        end else if (h_rem >= 22'd256) h_cyl <= h_cyl + 10'd1;
        q_st <= 4'd7;
    end
    4'd5: begin h_cyl <= 10'd40; q_st <= 4'd7; end
    4'd7: if (!sw_act) begin                          // store for drive h_d, then clear its layouts
        for (h_j = 0; h_j < 4; h_j = h_j + 1)
            if (h_d == h_j[1:0]) begin
                g_bad[h_j] <= h_bad; g_wp[h_j] <= h_wp; g_nh2[h_j] <= h_nh2; g_nh0[h_j] <= h_nh0;
                g_ncyl[h_j*8 +: 8] <= h_cyl > 10'd255 ? 8'd255 : h_cyl[7:0];
                g_base[h_j*16 +: 16] <= h_base;
                g_split[h_j] <= 1'b0; g_grown[h_j] <= 1'b0;
                g_lim[h_j*23 +: 23] <= h_size == 22'd0 ? 23'h40000 : {1'b0, h_size};
            end
        sw_act <= 1'b1; sw_ins <= 1'b1; sw_d <= h_d; sw_i <= 8'd0;
        q_st <= 4'd0;
    end
    default: q_st <= 4'd0;
    endcase
    // eject: forget the header (a decode running for it ends without g_ok)
    h_pres <= (q_st == 4'd0 && h_new != 4'd0 ? h_pres | (4'd1 << h_dn) : h_pres) & dsk_present;
    g_ok <= (q_st == 4'd7 && !sw_act ? g_ok & ~(4'd1 << h_d) :
             sw_act && sw_ins && sw_i == 8'd255 && lay_tog == lay_done ? g_ok | ({3'd0, h_pres[sw_d]} << sw_d) :
             g_ok) & dsk_present;

    // M5e: layout table writes: a written track first, else the sweep
    if (lay_tog != lay_done) begin
        lay[lay_wa] <= lay_wd; lay_done <= lay_tog;
    end else if (sw_act) begin
        if (sw_ins || sw_i[7:1] >= sw_oc[6:0] && !sw_oc[7] || {1'b0, sw_i[0]} >= sw_oh) lay[{sw_d, sw_i}] <= sw_ins ? 8'd0 : NOIDAM;
        sw_i <= sw_i + 8'd1;
        if (sw_i == 8'd255) sw_act <= 1'b0;
    end
    // growth (not while a header is stored or a sweep runs)
    if (gr_tog != gr_done && q_st != 4'd7 && !sw_act) begin
        gr_done <= gr_tog;
        if (gn_ok) begin
            for (h_j = 0; h_j < 4; h_j = h_j + 1)
                if (gr_d == h_j[1:0]) begin
                    g_ncyl[h_j*8 +: 8] <= gn_c[7:0]; g_nh2[h_j] <= gn_h == 2'd2; g_nh0[h_j] <= 1'b0;
                    g_split[h_j] <= gn_sp; g_grown[h_j] <= 1'b1; g_lim[h_j*23 +: 23] <= gn_lim;
                end
            sw_act <= 1'b1; sw_ins <= 1'b0; sw_d <= gr_d; sw_i <= 8'd0; sw_oc <= go_c; sw_oh <= go_h;
        end
`ifdef VERILATOR
        else $display("wd2797: drive %0d: write track to cylinder %0d side %0d: image can't grow (ignored)", gr_d, gr_c, gr_h);
`endif
    end
    // zero fill job (one at a time; a new one replaces it)
    if (z_tog != z_done) begin
        z_done <= z_tog; z_act <= 1'b1; z_s <= 5'd1; z_j <= 8'd0;
        zq_drv <= z_drv; zq_base <= z_base; zq_mask <= z_mask;
    end
end

// SNAP-SKIP: q_st h h_i h_pres h_d h_rem h_cyl h_bad h_wp h_nh2 h_nh0 h_base f_done f_q dsk_req dsk_we dsk_drv dsk_addr dsk_wdata (disk port: idle; headers decoded again at the insertion)
// SNAP-SKIP: g_ok g_bad g_wp g_nh2 g_nh0 g_ncyl g_base g_split g_grown g_lim (geometry: decoded again when the disk is inserted)
// SNAP-SKIP: lay (track layouts: the LAY_ chunk, phase 3)
// SNAP-SKIP: gr_done lay_done z_done sw_act sw_ins sw_d sw_oh sw_i sw_oc z_act z_s z_j zq_drv zq_base zq_mask (disk port jobs: done when idle)
// SNAP-SKIP: h_j di (loop variables)
assign idle = q_st == 4'd0 && f_tog == f_done && !z_act && !sw_act && gr_tog == gr_done && lay_tog == lay_done;
assign regs = {cr, dr, sr, tr, st};
assign busy = st[0] | hen;
assign dsk_geom = {g_grown[3], g_split[3], g_nh0[3] ? 2'd0 : g_nh2[3] ? 2'd2 : 2'd1, g_ncyl[31:24],
                   g_grown[2], g_split[2], g_nh0[2] ? 2'd0 : g_nh2[2] ? 2'd2 : 2'd1, g_ncyl[23:16],
                   g_grown[1], g_split[1], g_nh0[1] ? 2'd0 : g_nh2[1] ? 2'd2 : 2'd1, g_ncyl[15:8],
                   g_grown[0], g_split[0], g_nh0[0] ? 2'd0 : g_nh2[0] ? 2'd2 : 2'd1, g_ncyl[7:0]};

endmodule

`default_nettype wire
