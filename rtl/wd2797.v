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
// multiple, E delay, read address, force interrupt; read track = XRoar's
// immediate INTRQ).  Not supported (reported by $display in simulation):
// write track (format), 128/512/1024-byte transfers, deleted data marks,
// single density (no IDAM is ever found, as XRoar with a DD disk), and an
// event falling due at the tick of the access that schedules it.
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
//   beyond dsk_size read as 0 and are not written.  Up to 255 cylinders.
//   Write protect (XRoar write_protect_state): dsk_wp[d] | the VDK flag of
//   the selected drive with a disk, taken at every update_signals (insert,
//   eject, drive select, side select, step, DOS reset); a dsk_wp change shows
//   at the next of those, as XRoar's UI write-enable toggle.
`default_nettype none

module wd2797 (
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
    output reg         drq = 1'b0,     // CART (PIA1 CB1)
    output reg         dsk_req = 1'b0,
    output reg         dsk_we = 1'b0,
    output reg  [1:0]  dsk_drv = 2'd0,
    output reg  [21:0] dsk_addr = 22'd0,
    output reg  [7:0]  dsk_wdata = 8'd0,
    input  wire [7:0]  dsk_rdata,
    input  wire        dsk_ack,
    input  wire [3:0]  dsk_present,
    input  wire [3:0]  dsk_wp,
    input  wire [87:0] dsk_size,       // {drive 3, 2, 1, 0} x 22 bits
    output wire [3:0]  dsk_ins,        // drive has a disk (header decoded, image valid)
    output wire [3:0]  dsk_bad         // image header decoded and not loadable
);

localparam [31:0] TPER = 32'd2872576;      // (6400-128) * 458: one revolution
localparam [31:0] TRIDX = 32'd28396;       // index pulse width (6272/100)*458
localparam [31:0] MS30 = 32'd429545, MS200 = 32'd2863636;

// states (wd279x.h; the zero-time ones are not stored)
localparam [4:0] S_T11 = 5'd1, S_T12 = 5'd2, S_T13 = 5'd3, S_V1 = 5'd4, S_V2 = 5'd5, S_T21 = 5'd6, S_T22 = 5'd7,
                 S_RS1 = 5'd8, S_RS2 = 5'd9, S_RS3 = 5'd10, S_WS1 = 5'd11, S_WS2 = 5'd12,
                 S_WS3 = 5'd13, S_WS4 = 5'd14, S_WS5 = 5'd15, S_WS6 = 5'd16, S_T31 = 5'd17,
                 S_RA1 = 5'd18, S_RA2 = 5'd19, S_RA3 = 5'd20;
// schedule kinds
localparam [1:0] K_NONE = 2'd0, K_DT = 2'd1, K_HEAD = 2'd2, K_IDX = 2'd3;

// ---------------------------------------------------------------------------
// Image geometry (sequencer below, every clk)

// D32Next M5b: per drive {3, 2, 1, 0}; g_ok = header decoded
reg [3:0]  g_ok = 4'd0, g_bad = 4'd0, g_wp = 4'd0, g_nh2 = 4'd0, g_nh0 = 4'd0;
reg [31:0] g_ncyl = 32'd0;
reg [63:0] g_base = 64'd0;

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
// disk data: request (head position) -> offset next clk
reg        fr_go = 1'b0, fr_we = 1'b0, f_zero = 1'b0;
reg [4:0]  fr_k = 5'd0, f_k = 5'd0;  reg [8:0] fr_r = 9'd0, f_r = 9'd0;
reg [7:0]  fr_wd = 8'd0;
// precomputed from the registers (one clk behind cyl/side/head)
reg [22:0] trk_off = 23'd0;
reg [15:0] idc = 16'd0;

// next-state copies
reg [31:0] n_idx_at, n_ridx_at, n_tstart, n_m_now;
reg [7:0]  n_st, n_tr, n_sr, n_dr, n_cr, n_tmp, n_cyl;
reg [4:0]  n_state, n_hk, n_rk, n_m_st, n_m_rk;
reg [8:0]  n_hr, n_rr, n_rrem, n_m_rr;
reg        n_ev_q, n_dir, n_side, n_dden, n_type1, n_int_idx, n_int_imm, n_is_step;
reg [1:0]  n_sdel, n_sel;
reg [9:0]  n_bl;
reg [2:0]  n_holes;
reg        n_nmi, n_drq, n_idx_st, n_idx_q, n_ridx_q, n_fdc_first, n_nmi_en, n_wps;
reg [3:0]  n_pres;
reg        n_m_v, n_fr_go, n_fr_we;
reg [4:0]  n_fr_k;  reg [8:0] n_fr_r;
reg [7:0]  n_fr_wd;
reg        nmi_cpu;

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

// sector number in slot k-1 (interleave 2)
function [4:0] secno(input [4:0] k);
    reg [4:0] s;
    begin
        s = k - 5'd1;
        secno = s[0] ? {1'b0, s[4:1]} + 5'd10 : {1'b0, s[4:1]} + 5'd1;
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
// the selected drive (D32Next M5b)
wire [7:0]  cyl = cyls[{sel, 3'd0} +: 8];
wire [7:0]  c_ncyl = g_ncyl[{sel, 3'd0} +: 8];
wire [15:0] c_base = g_base[{sel, 4'd0} +: 16];
wire [21:0] c_size = dsk_size[sel * 22 +: 22];
wire        c_nh2 = g_nh2[sel], c_nh0 = g_nh0[sel];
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
reg         warn_unsup, warn_miss, warn_retrig, warn_order;

// SET_INTRQ (dragondos set_intrq -> CPU NMI if the latch enables it)
task set_intrq;
    begin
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
        nid_ok = rdy && dden && trk_ok && nid_k <= 5'd18;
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

always @* begin
    n_idx_at = idx_at; n_ridx_at = ridx_at; n_tstart = tstart; n_m_now = m_now;
    n_st = st; n_tr = tr; n_sr = sr; n_dr = dr; n_cr = cr; n_tmp = tmp; n_cyl = cyl;
    n_state = state; n_hk = hk; n_hr = hr; n_rk = rk; n_rr = rr; n_rrem = rrem;
    n_ev_q = ev_q; n_dir = dir; n_side = side; n_dden = dden; n_type1 = type1;
    n_int_idx = int_idx; n_int_imm = int_imm; n_is_step = is_step; n_sdel = sdel; n_sel = sel;
    n_bl = bl; n_holes = holes; n_nmi = nmi_q; n_drq = drq; n_idx_st = idx_st; n_idx_q = idx_q;
    n_ridx_q = ridx_q; n_fdc_first = fdc_first; n_nmi_en = nmi_en; n_pres = pres; n_wps = wps;
    n_m_v = 1'b0; n_m_st = m_st; n_m_rk = m_rk; n_m_rr = m_rr;
    n_fr_go = 1'b0; n_fr_we = fr_we; n_fr_k = fr_k; n_fr_r = fr_r; n_fr_wd = fr_wd;
    rz = 1'b0; nw = m_v ? m_now : tick1;
    sk = K_NONE; sk_dt = 32'd0; sk_k = 5'd0; sk_r = 9'd0; sk_x = 9'd0;
    nid_k = 5'd0; nid_ok = 1'b0; tk = 5'd0; tr9 = 9'd0; fdata = 8'd0;
    e_hk = hk; e_hr = hr;
    warn_unsup = 1'b0; warn_miss = 1'b0; warn_retrig = 1'b0; warn_order = 1'b0;
    a_dr = 1'b0; a_latch = 1'b0; a_force = 1'b0; imm_set = 1'b0;

    // ---- A: the CPU access at t ----
    if (access) begin
        if (m_v) warn_order = 1'b1;                       // the CPU sees a chain step
        if (a[3:2] == 2'b00) begin
            a_dr = a[1:0] == 2'd3;
            if (rnw) begin
                if (a[1:0] == 2'd0) begin                // status
                    if (!int_imm) n_nmi = 1'b0;
                    n_st[7] = 1'b0;                      // READY tied high
                    if (type1) begin n_st[2] = tr00; n_st[1] = idx_st; end
                end
            end else case (a[1:0])
            2'd0: begin
                n_cr = din;
                if (din[7:4] == 4'hd) begin              // FORCE INTERRUPT
                    a_force = 1'b1;
                    n_int_idx = din[2]; n_int_imm = din[3];
                    if (!st[0]) n_type1 = 1'b1;
                    n_ev_q = 1'b0;
                    n_st[0] = 1'b0;
                    if (din[3]) set_intrq;
                end else if (!st[0]) begin               // accepted: the chain starts next clk
                    n_m_v = 1'b1; n_m_st = 5'd0; n_m_now = tick; n_m_rk = rk; n_m_rr = rr;
                    if (!int_imm) n_nmi = 1'b0;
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
        end else if (a[3] && !rnw) begin                  // latch
            a_latch = 1'b1;
            n_sel = din[1:0]; n_dden = !din[3]; n_nmi_en = din[5];   // set_drive: next clk
        end
    end
    nmi_cpu = n_nmi | (imm_set & nmi_en);
    if (lw_d) upd(tick - 32'd1, rdy, c_wp);                     // latch written at t-1: update_signals
    if (sr_d) begin                                       // dragondos_reset (at t-1)
        n_ev_q = 1'b0; n_m_v = 1'b0;
        n_st = 8'd0; n_tr = 8'd0; n_sr = 8'd0; n_dr = 8'd0; n_cr = 8'd0;
        n_dir = 1'b0; n_side = 1'b0;
        n_sel = 2'd0; n_dden = 1'b1; n_nmi_en = 1'b0;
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
            n_side = cr[1];                               // SET_SIDE -> update_signals
            upd(m_now, rdy, c_wp);
            if (cr[2]) begin sk = K_DT; sk_dt = MS30; n_state = cr[6] ? S_T31 : S_T21; end
            else cont(cr[6] ? S_T31 : S_T21);
        end
    end
    S_T11: begin
        if (dr == tr) cont(S_V1);
        else begin n_dir = dr > tr; cont(S_T12); end
    end
    S_T12: begin
        n_tr = dir ? tr + 8'd1 : tr - 8'd1;
        cont(S_T13);
    end
    S_T13: begin
        sk = K_DT;
        sk_dt = sdel == 2'd0 ? 32'd85909 : sdel == 2'd1 ? 32'd171818 : sdel == 2'd2 ? 32'd286363 : MS30;
        if (tr00 && !dir) begin
            n_tr = 8'd0; n_state = S_V1;
        end else begin
            if (rdy && (dir || cyl != 8'd0))
                n_cyl = dir ? (cyl == 8'hff ? 8'hff : cyl + 8'd1) : cyl - 8'd1;
            upd(nw, rdy, c_wp);
            n_state = is_step ? S_V1 : S_T11;
        end
    end
    S_V1: begin
        if (!cr[2]) done;
        else begin n_holes = 3'd0; ttni(S_V2); end
    end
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
            if (!cr[3]) begin n_bl = 10'd512; warn_unsup = 1'b1; end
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
        default: if (wps) begin n_st[6] = 1'b1; done; end
                 else warn_unsup = 1'b1;                  // write track
        endcase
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
    if (rz) begin
        n_rk = 5'd0; n_rr = 9'd233; n_rrem = tick1[8:0] - n_tstart[8:0];
    end else begin
        n_rk = rk1 == 5'd31 ? 5'd30 : rk1; n_rr = rr1; n_rrem = r_wrap ? 9'd0 : rrem + 9'd1;
    end
end

assign nmi = access ? nmi_cpu : nmi_q;
assign dout_en = a[3:2] == 2'b00;
always @* begin
    case (a[1:0])
    2'd0: dout = {1'b0, st[6:3], type1 ? {tr00, idx_st} : st[2:1], st[0]};
    2'd1: dout = tr;
    2'd2: dout = sr;
    default: dout = dr;
    endcase
end

wire [9:0]  trk_n = c_nh2 ? {1'b0, cyl, side} : {2'd0, cyl};
wire [15:0] idc_n = crc_b(crc_b(crc_b(crc_b(16'hb230, cyl), {7'd0, side}), {3'd0, secno(hk)}), 8'h01);
wire [22:0] fr_off = trk_off + {10'd0, secno(fr_k) - 5'd1, 8'd0} + {14'd0, fr_r} - 23'd56;
wire        fr_ok = fr_off < (c_size == 22'd0 ? 23'h40000 : {1'b0, c_size});
wire [31:0] p_at = p_kind == K_DT ? p_now + p_dt : p_kind == K_IDX ? p_ix :
                   $signed(p_tmh - p_now) > 0 ? p_tmh : p_now + 32'd1;

`ifdef VERILATOR
reg trace = 1'b0;
initial trace = $test$plusargs("fdctrace") != 0;
`endif
always @(posedge clk)
    if (reset) begin
        tick <= 32'd0;
        st <= 8'd0; tr <= 8'd0; sr <= 8'd0; dr <= 8'd0; cr <= 8'd0; tmp <= 8'd0;
        state <= 5'd0; ev_q <= 1'b0; ev_at <= 32'd0; ev_rdy <= 1'b0;
        p1 <= 1'b0; p2 <= 1'b0; p3 <= 1'b0; ev_dr <= 1'b0; idx_dr <= 1'b0; ridx_dr <= 1'b0;
        dir <= 1'b0; side <= 1'b0; dden <= 1'b1; type1 <= 1'b0; int_idx <= 1'b0; int_imm <= 1'b0;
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
        sel <= n_sel; nmi_en <= n_nmi_en; pres <= n_pres; wps <= n_wps;
        m_v <= n_m_v; m_st <= n_m_st; m_now <= n_m_now; m_rk <= n_m_rk; m_rr <= n_m_rr;
        // events due at the tick after next (their times are final by then)
        ev_dr <= ev_at == tick + 32'd2 && ev_rdy;
        idx_dr <= idx_at == tick + 32'd2;
        ridx_dr <= ridx_at == tick + 32'd2;
        // time pipeline: q = 338*k + r; track_start + (q-233)*458 + x; clamp
        ev_rdy <= sk != K_NONE ? 1'b0 : ev_rdy | p3;
        p1 <= sk != K_NONE;
        p_kind0 <= sk; p_k <= sk_k; p_r <= sk_r; p_x0 <= sk_x; p_dt0 <= sk_dt; p_now0 <= nw;
        p2 <= p1 && sk == K_NONE;
        if (p1) begin
            p_ts <= tstart; p_ix <= idx_at;
            p_kind <= p_kind0; p_x <= p_x0; p_dt <= p_dt0; p_now <= p_now0;
        end
        if (p1) p_q <= {p_k, 8'd0} + {2'd0, p_k, 6'd0} + {4'd0, p_k, 4'd0} + {7'd0, p_k, 1'b0} + {4'd0, p_r};
        p3 <= p2 && sk == K_NONE;
        if (p2) p_tmh <= p_ts + {11'd0, p_q, 8'd0} + {12'd0, p_q, 7'd0} + {13'd0, p_q, 6'd0} + {16'd0, p_q, 3'd0}
                       + {18'd0, p_q, 1'b0} - 32'd106714 + {23'd0, p_x};   // q*458, as adds
        if (p3) ev_at <= p_at;
        // disk data requests: offset computed from the head position
        fr_go <= n_fr_go; fr_we <= n_fr_we; fr_k <= n_fr_k; fr_r <= n_fr_r; fr_wd <= n_fr_wd;
        if (fr_go) begin
            if (fr_ok) begin f_tog <= ~f_tog; f_we <= fr_we; f_drv <= sel; f_off <= fr_off[21:0]; f_wd <= fr_wd; end
            f_zero <= !fr_ok; f_k <= fr_k; f_r <= fr_r;
        end
        // precomputed from the registers
        trk_off <= {7'd0, c_base} + {1'b0, trk_n, 12'd0} + {4'd0, trk_n, 9'd0};   // trk*18*256
        idc <= idc_n;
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
`endif
    end

// ---------------------------------------------------------------------------
// Disk port (every clk; not ce-only): image header reads after an insertion,
// then the FDC's requests.  Geometry as vdisk_load_vdk / do_load_jvc, decoded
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

always @(posedge clk) begin
    dsk_req <= 1'b0;
    if (reset) f_done <= 1'b0;
    case (q_st)
    4'd0: if (h_new != 4'd0) begin                    // new image: read the header bytes
        h_d <= h_dn; h_i <= 4'd0;
        dsk_req <= 1'b1; dsk_we <= 1'b0; dsk_drv <= h_dn; dsk_addr <= 22'd0; q_st <= 4'd2;
    end else if (pend) begin
        dsk_req <= 1'b1; dsk_we <= f_we; dsk_drv <= f_drv; dsk_addr <= f_off; dsk_wdata <= f_wd; q_st <= 4'd1;
    end
    4'd1: if (dsk_ack) begin f_q <= dsk_rdata; f_done <= f_tog; q_st <= 4'd0; end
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
    4'd7: begin                                       // store for drive h_d
        for (h_j = 0; h_j < 4; h_j = h_j + 1)
            if (h_d == h_j[1:0]) begin
                g_bad[h_j] <= h_bad; g_wp[h_j] <= h_wp; g_nh2[h_j] <= h_nh2; g_nh0[h_j] <= h_nh0;
                g_ncyl[h_j*8 +: 8] <= h_cyl > 10'd255 ? 8'd255 : h_cyl[7:0];
                g_base[h_j*16 +: 16] <= h_base;
            end
        q_st <= 4'd0;
    end
    default: q_st <= 4'd0;
    endcase
    // eject: forget the header (a decode running for it ends without g_ok)
    h_pres <= (q_st == 4'd0 && h_new != 4'd0 ? h_pres | (4'd1 << h_dn) : h_pres) & dsk_present;
    g_ok <= (q_st == 4'd7 ? (g_ok & ~(4'd1 << h_d)) | ({3'd0, h_pres[h_d]} << h_d) : g_ok) & dsk_present;
end

endmodule

`default_nettype wire
