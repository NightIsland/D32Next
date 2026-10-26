// wd2797.v - DragonDOS cartridge: WD2797 FDC, virtual drive 0, $FF48 latch
// (D32Next, GPLv3).
//
// Port of XRoar 1.12.1 wd279x.c (type WD2797), vdrive.c, the vdisk.c track
// layout and dragondos.c, (c) Ciaran Anscomb.  Registers: $FF40-$FF43 (A3..2
// = 0) FDC status/command, track, sector, data; $FF48-$FF4F (A3 = 1, writes)
// the latch: D1..0 drive select, D2 motor, D3 density (1 = single), D4
// precomp, D5 NMI enable.  Reads of $FF44-$FF4F leave the bus unchanged.
//
// Time.  XRoar runs everything from an event queue; here the clk of tick t
// (ce) does, in XRoar's order:
//   A  the CPU access whose cycle ends at t (register side effects, the
//      latch), the warm reset (dragondos_reset after the CPU step), disk
//      insertion / ejection;
//   F  a command written at t runs its zero-time state chain (now = t);
//   X  the vdrive index / index-reset events and the FDC state event due at
//      t+1 (now = t+1), in XRoar's queue order (FIFO among same-tick events).
// Registers therefore hold the state after all events <= t+1 at the end of
// the clk of t, i.e. "events at T are visible from tick T".  nmi (to the
// CPU) is combinational so that a cycle-end access that raises or clears
// INTRQ is seen by the CPU's e_fall sample of that cycle (XRoar latches NMI
// at the start of the next cycle, after the transfer).  drq (CART, PIA1 CB1)
// is registered: an access that clears DRQ at t shows at t+1 (a falling CB1
// edge; DragonDOS uses the rising edge).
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
// Disk port (one requester; dragon_core passes it through):
//   dsk_req one clk with dsk_addr/dsk_we/dsk_wdata; dsk_ack one clk later
//   (>= 1 clk, < 64 assumed) with dsk_rdata for reads.  One request at a time.
//   dsk_present = an image is loaded (insertion is seen at the next tick;
//   reset with it high = inserted at tick 0, as XRoar's -load-fd0).
//   dsk_size = image bytes (0 = unknown: a raw image is taken as 40 x 1).
//   Geometry as vdisk.c: VDK ("dk" header: header length, cylinders, heads,
//   write protect), else JVC (header = size % 128: 18 sectors/256 bytes/first
//   sector 1 only), with XRoar's headerless OS-9 check.  Bytes beyond
//   dsk_size read as 0 and are not written.  Only drive 0 has the image.
//   Writes go to the image in place; nothing is saved at power-off.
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
    output reg  [17:0] dsk_addr = 18'd0,
    output reg  [7:0]  dsk_wdata = 8'd0,
    input  wire [7:0]  dsk_rdata,
    input  wire        dsk_ack,
    input  wire        dsk_present,
    input  wire [17:0] dsk_size
);

localparam [31:0] TPER = 32'd2872576;      // (6400-128) * 458: one revolution
localparam [31:0] TRIDX = 32'd28396;       // index pulse width (6272/100)*458
localparam [31:0] MS30 = 32'd429545, MS200 = 32'd2863636;

// states (wd279x.h; the zero-time ones are not stored)
localparam [4:0] S_T11 = 5'd1, S_V1 = 5'd4, S_V2 = 5'd5, S_T21 = 5'd6, S_T22 = 5'd7,
                 S_RS1 = 5'd8, S_RS2 = 5'd9, S_RS3 = 5'd10, S_WS1 = 5'd11, S_WS2 = 5'd12,
                 S_WS3 = 5'd13, S_WS4 = 5'd14, S_WS5 = 5'd15, S_WS6 = 5'd16, S_T31 = 5'd17,
                 S_RA1 = 5'd18, S_RA2 = 5'd19, S_RA3 = 5'd20;
// schedule kinds
localparam [1:0] K_NONE = 2'd0, K_DT = 2'd1, K_HEAD = 2'd2, K_IDX = 2'd3;

// ---------------------------------------------------------------------------
// Image geometry (sequencer below, every clk)

reg        g_bad = 1'b0, g_wp = 1'b0, g_nh2 = 1'b0, g_nh0 = 1'b0;
reg [7:0]  g_ncyl = 8'd0;
reg [15:0] g_base = 16'd0;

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
reg [7:0]  cyl = 8'd0;
reg [1:0]  sel = 2'd0;
reg        nmi_en = 1'b0, pres = 1'b0;
// disk port, ce side: request (toggle) and its parameters
reg        f_tog = 1'b0, f_we = 1'b0;
reg [17:0] f_off = 18'd0;
reg [7:0]  f_wd = 8'd0;
// disk port, clk side
reg        f_done = 1'b0;
reg [7:0]  f_q = 8'd0;

// next-state copies
reg [31:0] n_ev_at, n_idx_at, n_ridx_at, n_tstart;
reg [7:0]  n_st, n_tr, n_sr, n_dr, n_cr, n_tmp, n_cyl;
reg [4:0]  n_state, n_hk, n_rk;
reg [8:0]  n_hr, n_rr, n_rrem;
reg        n_ev_q, n_dir, n_side, n_dden, n_type1, n_int_idx, n_int_imm, n_is_step;
reg [1:0]  n_sdel, n_sel;
reg [9:0]  n_bl;
reg [2:0]  n_holes;
reg        n_nmi, n_drq, n_idx_st, n_idx_q, n_ridx_q, n_fdc_first, n_nmi_en, n_pres;
reg        n_f_tog, n_f_we;
reg [17:0] n_f_off;
reg [7:0]  n_f_wd;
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
// Combinational next state

wire        ready_w = pres & ~g_bad & (sel == 2'd0);
wire [31:0] tick1 = tick + 32'd1;
reg  [31:0] nw;                    // XRoar's "now" for the current phase
reg         ready, rz;             // rz: track_start set in this clk
reg         rz_t1;                 // ... at t+1 (else at t)
reg         cmd, ev_due, idx_due, ridx_due, ridx_late;
reg  [1:0]  sk;                    // schedule kind
reg  [31:0] sk_dt;
reg  [4:0]  sk_k;  reg [8:0] sk_r;
reg  [8:0]  sk_x;                  // extra ticks after time(head)
reg  [4:0]  nid_k; reg nid_ok;     // next IDAM after the head
reg  [4:0]  tk; reg [8:0] tr9;     // ttni rotation
reg         g_t11, g_t12, g_t13, g_v1, g_t21, g_t31;
reg  [7:0]  fdata;
reg  [17:0] off_now;
reg  [15:0] idc;
reg  [31:0] tmh;
reg  [12:0] sk_q;
reg         warn_unsup, warn_miss, warn_retrig;

wire        trk_ok = (cyl < g_ncyl) && !g_nh0 && !(side && !g_nh2);

// SET_INTRQ / RESET_INTRQ (dragondos set_intrq -> CPU NMI)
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

// vdrive update_signals (the part with state): restart the rotation if the
// index event isn't running and the drive is ready
task upd(input at_t1);
    begin
        ready = n_pres & ~g_bad & (n_sel == 2'd0);
        if (ready && !n_idx_q) begin
            n_hk = 5'd0; n_hr = 9'd233;
            n_tstart = at_t1 ? tick1 : tick;
            n_idx_at = n_tstart + TPER; n_idx_q = 1'b1;
            rz = 1'b1; rz_t1 = at_t1;
        end
    end
endtask

// do_index_pulse / do_reset_index_pulse at t+1
task do_idx;
    begin
        n_idx_q = 1'b0;
        index_on;
        if (ready) begin
            n_hk = 5'd0; n_hr = 9'd233;
            n_tstart = tick1;
            n_idx_at = tick1 + TPER; n_idx_q = 1'b1;
            n_ridx_at = tick1 + TRIDX; n_ridx_q = 1'b1;
            n_fdc_first = n_ev_q;
            rz = 1'b1; rz_t1 = 1'b1;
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
        nid_ok = ready && n_dden && trk_ok && nid_k >= 5'd1 && nid_k <= 5'd18;
    end
endtask

// time_to_next_idam (resynchronises the head) + NEXT_STATE
task ttni(input [4:0] s);
    begin
        if (!ready) begin
            sk = K_DT; sk_dt = MS200;
        end else begin
            if (rz) begin tk = 5'd0; tr9 = 9'd233; end
            else if (nw == tick || rrem != 9'd457) begin tk = rk; tr9 = rr; end
            else if (rr == 9'd337) begin tk = rk + 5'd1; tr9 = 9'd0; end
            else begin tk = rk; tr9 = rr + 9'd1; end
            n_hk = tk; n_hr = tr9;
            nid(tk, tr9);
            if (nid_ok) begin sk = K_HEAD; sk_k = nid_k; sk_r = 9'd11; sk_x = 9'd0; end
            else sk = K_IDX;
        end
        n_state = s;
    end
endtask

// time_to_next_byte + NEXT_STATE
task tnb(input [4:0] s, input [8:0] x);
    begin
        sk = K_HEAD; sk_k = n_hk; sk_r = n_hr; sk_x = x; n_state = s;
    end
endtask

task head_add(input [8:0] n);
    begin
        if (n_hr + n >= 9'd338) begin n_hk = n_hk + 5'd1; n_hr = n_hr + n - 9'd338; end
        else n_hr = n_hr + n;
    end
endtask

task done;   // command complete: BUSY off, INTRQ
    begin
        n_st[0] = 1'b0;
        set_intrq;
    end
endtask

// image offset of the data byte under the head (off_ok: inside the image)
reg  [25:0] off_full;
reg         off_ok;
task data_off;
    begin
        off_full = {10'd0, g_base}
                 + {((g_nh2 ? {9'd0, n_cyl, n_side} : {10'd0, n_cyl}) * 18'd18
                    + {13'd0, secno(n_hk)} - 18'd1), 8'd0}
                 + {17'd0, n_hr - 9'd56};
        off_now = off_full[17:0];
        off_ok = off_full < (dsk_size == 18'd0 ? 26'h40000 : {8'd0, dsk_size});
    end
endtask
task fetch;   // look-ahead read of the data byte under the head
    begin
        data_off;
        n_f_tog = ~f_tog; n_f_we = 1'b0; n_f_off = off_now;
    end
endtask
task get_data;
    begin
        data_off;
        if (!off_ok) fdata = 8'd0;
        else if (f_tog == f_done && !f_we && f_off == off_now) fdata = f_q;
        else begin fdata = 8'd0; warn_miss = 1'b1; end
    end
endtask

always @* begin
    n_ev_at = ev_at; n_idx_at = idx_at; n_ridx_at = ridx_at; n_tstart = tstart;
    n_st = st; n_tr = tr; n_sr = sr; n_dr = dr; n_cr = cr; n_tmp = tmp; n_cyl = cyl;
    n_state = state; n_hk = hk; n_hr = hr; n_rk = rk; n_rr = rr; n_rrem = rrem;
    n_ev_q = ev_q; n_dir = dir; n_side = side; n_dden = dden; n_type1 = type1;
    n_int_idx = int_idx; n_int_imm = int_imm; n_is_step = is_step; n_sdel = sdel; n_sel = sel;
    n_bl = bl; n_holes = holes; n_nmi = nmi_q; n_drq = drq; n_idx_st = idx_st; n_idx_q = idx_q;
    n_ridx_q = ridx_q; n_fdc_first = fdc_first; n_nmi_en = nmi_en; n_pres = pres;
    n_f_tog = f_tog; n_f_we = f_we; n_f_off = f_off; n_f_wd = f_wd;
    ready = ready_w; rz = 1'b0; rz_t1 = 1'b0; nw = tick;
    sk = K_NONE; sk_dt = 32'd0; sk_k = 5'd0; sk_r = 9'd0; sk_x = 9'd0;
    nid_k = 5'd0; nid_ok = 1'b0; tk = 5'd0; tr9 = 9'd0; fdata = 8'd0; off_now = 18'd0;
    g_t11 = 1'b0; g_t12 = 1'b0; g_t13 = 1'b0; g_v1 = 1'b0; g_t21 = 1'b0; g_t31 = 1'b0;
    warn_unsup = 1'b0; warn_miss = 1'b0; warn_retrig = 1'b0;
    cmd = 1'b0; idc = 16'd0; tmh = 32'd0; sk_q = 13'd0; off_full = 26'd0; off_ok = 1'b0; nmi_cpu = 1'b0;

    // ---- A: the CPU access at t ----
    if (access) begin
        if (rnw) begin
            if (a[3:2] == 2'b00) case (a[1:0])
            2'd0: begin
                if (!int_imm) n_nmi = 1'b0;
                n_st[7] = 1'b0;                  // READY tied high
                if (type1) begin n_st[2] = cyl == 8'd0 || sel != 2'd0; n_st[1] = idx_st; end
            end
            2'd3: begin n_st[1] = 1'b0; n_drq = 1'b0; end
            default: ;
            endcase
        end else if (a[3:2] == 2'b00) begin
            case (a[1:0])
            2'd0: begin
                n_cr = din;
                if (din[7:4] == 4'hd) begin      // FORCE INTERRUPT
                    n_int_idx = din[2]; n_int_imm = din[3];
                    if (!st[0]) n_type1 = 1'b1;
                    n_ev_q = 1'b0;
                    n_st[0] = 1'b0;
                    if (din[3]) set_intrq;
                end else if (!st[0]) cmd = 1'b1;
            end
            2'd1: n_tr = din;
            2'd2: n_sr = din;
            2'd3: begin n_st[1] = 1'b0; n_drq = 1'b0; n_dr = din; end
            endcase
        end else if (a[3]) begin                  // latch
            n_sel = din[1:0]; n_dden = !din[3]; n_nmi_en = din[5];
            upd(1'b0);
        end
    end
    if (soft_reset) begin                         // dragondos_reset
        cmd = 1'b0;
        n_ev_q = 1'b0;
        n_st = 8'd0; n_tr = 8'd0; n_sr = 8'd0; n_dr = 8'd0; n_cr = 8'd0;
        n_dir = 1'b0; n_side = 1'b0;
        n_sel = 2'd0; n_dden = 1'b1; n_nmi_en = 1'b0;
        upd(1'b0);
        n_nmi = 1'b0;                             // mc6809_reset clears cpu->nmi
    end
    if (dsk_present != pres) begin                // insert / eject
        n_pres = dsk_present;
        upd(1'b0);
    end
    ready = n_pres & ~g_bad & (n_sel == 2'd0);
    nmi_cpu = n_nmi;

    // ---- X1: vdrive events at t+1 before the FDC event ----
    idx_due  = idx_q && idx_at == tick1;
    ridx_due = ridx_q && ridx_at == tick1;
    ev_due   = !cmd && ev_q && ev_at == tick1 && !soft_reset;
    ridx_late = cmd || (fdc_first && ev_due);
    if (idx_due && !cmd) begin nw = tick1; do_idx; end
    if (ridx_due && !ridx_late) do_ridx;

    // ---- F: command chain (now = t) or FDC event (now = t+1) ----
    nw = cmd ? tick : tick1;
    if (ev_due && n_ev_q) n_ev_q = 1'b0;          // dispatched (unless dequeued)
    else ev_due = 1'b0;

    if (cmd) begin                                // accept_command
        if (!int_imm) n_nmi = 1'b0;
        if (!n_cr[7]) begin
            n_type1 = 1'b1; n_st[0] = 1'b1; n_st[4] = 1'b0; n_st[3] = 1'b0;
            n_st[1] = 1'b0; n_drq = 1'b0;
            n_sdel = n_cr[1:0];
            n_is_step = n_cr[6:5] != 2'b00;
            if (n_cr[6:5] == 2'b10) n_dir = 1'b1;
            if (n_cr[6:5] == 2'b11) n_dir = 1'b0;
            if (n_is_step) begin
                if (n_cr[4]) g_t12 = 1'b1; else g_t13 = 1'b1;
            end else begin
                if (n_cr[7:4] == 4'h0) begin n_tr = 8'hff; n_dr = 8'h00; end
                g_t11 = 1'b1;
            end
        end else if (n_cr[7:6] == 2'b10 || (n_cr & 8'hf9) == 8'hc0 || (n_cr & 8'hf9) == 8'he0 ||
                     (n_cr & 8'hf9) == 8'hf0) begin
            n_type1 = 1'b0; n_st[0] = 1'b1;
            if (n_cr[7:6] == 2'b10) begin
                n_st[2] = 1'b0; n_st[4] = 1'b0; n_st[5] = 1'b0; n_st[6] = 1'b0;
                n_st[1] = 1'b0; n_drq = 1'b0;
            end else begin
                n_st[2] = 1'b0; n_st[4] = 1'b0; n_st[5] = 1'b0;
                if (n_cr[7:4] == 4'hf) begin n_st[1] = 1'b0; n_drq = 1'b0; end
            end
            n_side = n_cr[1];
            upd(1'b0);
            if (n_cr[2]) begin
                sk = K_DT; sk_dt = MS30; n_state = n_cr[6] ? S_T31 : S_T21;
            end else if (n_cr[6]) g_t31 = 1'b1;
            else g_t21 = 1'b1;
        end
    end
    if (ev_due) case (state)
        S_T11: g_t11 = 1'b1;
        S_V1:  g_v1 = 1'b1;
        S_T21: g_t21 = 1'b1;
        S_T31: g_t31 = 1'b1;
        default: ;
    endcase

    if (g_t11) begin
        if (n_dr == n_tr) g_v1 = 1'b1;
        else begin n_dir = n_dr > n_tr; g_t12 = 1'b1; end
    end
    if (g_t12) begin
        n_tr = n_dir ? n_tr + 8'd1 : n_tr - 8'd1;
        g_t13 = 1'b1;
    end
    if (g_t13) begin
        sk = K_DT;
        sk_dt = n_sdel == 2'd0 ? 32'd85909 : n_sdel == 2'd1 ? 32'd171818 :
                n_sdel == 2'd2 ? 32'd286363 : MS30;
        if ((n_cyl == 8'd0 || n_sel != 2'd0) && !n_dir) begin
            n_tr = 8'd0; n_state = S_V1;
        end else begin
            if (ready && (n_dir || n_cyl != 8'd0))
                n_cyl = n_dir ? (n_cyl == 8'hff ? 8'hff : n_cyl + 8'd1) : n_cyl - 8'd1;
            upd(!cmd);
            n_state = n_is_step ? S_V1 : S_T11;
        end
    end
    if (g_v1) begin
        if (!n_cr[2]) begin sk = K_NONE; done; end
        else begin n_holes = 3'd0; ttni(S_V2); end
    end
    if (ev_due && state == S_V2) begin
        nid(n_hk, n_hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; end
        else if (ready) index_on;
        if (n_holes >= 3'd5) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok) ttni(S_V2);
        else if (n_tr != n_cyl) begin n_hr = 9'd13; ttni(S_V2); end
        else begin n_hr = 9'd18; n_st[3] = 1'b0; done; end
    end
    if (ev_due && state == S_RS1) begin
        get_data;
        n_dr = fdata; n_bl = n_bl - 10'd1;
        n_st[1] = 1'b1; n_drq = 1'b1;
        head_add(9'd1);
        if (n_bl != 10'd0) fetch;
        tnb(S_RS2, 9'd0);
    end
    if (ev_due && state == S_RS2) begin
        if (n_bl != 10'd0) begin
            if (n_st[1]) n_st[2] = 1'b1;
            get_data;
            n_dr = fdata; n_bl = n_bl - 10'd1;
            n_st[1] = 1'b1; n_drq = 1'b1;
            head_add(9'd1);
            if (n_bl != 10'd0) fetch;
            tnb(S_RS2, 9'd0);
        end else begin
            head_add(9'd2);
            tnb(S_RS3, 9'd0);
        end
    end
    if (ev_due && state == S_RS3) begin
        if (n_cr[4]) begin n_sr = n_sr + 8'd1; g_t21 = 1'b1; end
        else done;
    end
    if (ev_due && state == S_WS1) begin
        n_st[1] = 1'b1; n_drq = 1'b1;
        head_add(9'd8);
        tnb(S_WS2, 9'd0);
    end
    if (ev_due && state == S_WS2) begin
        if (n_st[1]) begin
            n_st[1] = 1'b0; n_drq = 1'b0; n_st[2] = 1'b1; done;
        end else begin
            head_add(9'd1);
            tnb(S_WS3, 9'd0);
        end
    end
    if (ev_due && state == S_WS3) begin
        if (!n_dden) warn_unsup = 1'b1;
        head_add(9'd23);
        tnb(S_WS4, 9'd0);
    end
    if (ev_due && state == S_WS4) begin
        if (n_cr[0]) warn_unsup = 1'b1;           // deleted data mark
        head_add(9'd4);
        tnb(S_WS5, 9'd0);
    end
    if (ev_due && state == S_WS5) begin
        n_f_wd = n_dr;
        if (n_st[1]) begin n_f_wd = 8'd0; n_st[2] = 1'b1; n_st[1] = 1'b0; n_drq = 1'b0; end
        data_off;
        if (off_ok) begin
            n_f_tog = ~f_tog; n_f_we = 1'b1; n_f_off = off_now;
        end
        head_add(9'd1);
        n_bl = n_bl - 10'd1;
        if (n_bl != 10'd0) begin
            n_st[1] = 1'b1; n_drq = 1'b1;
            tnb(S_WS5, 9'd0);
        end else begin
            head_add(9'd2);
            tnb(S_WS6, 9'd286);
        end
    end
    if (ev_due && state == S_WS6) begin
        head_add(9'd1);
        if (n_cr[4]) begin n_sr = n_sr + 8'd1; g_t21 = 1'b1; end
        else done;
    end
    if (g_t21) begin
        if (n_cr[5] && g_wp) begin n_st[6] = 1'b1; done; end
        else begin n_holes = 3'd0; ttni(S_T22); end
    end
    if (ev_due && state == S_T22) begin
        nid(n_hk, n_hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; end
        else if (ready) index_on;
        if (n_holes >= 3'd5) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok || n_tr != n_cyl || n_sr != {3'd0, secno(nid_k)}) ttni(S_T22);
        else begin
            n_bl = 10'd256;
            if (!n_cr[3]) begin n_bl = 10'd512; warn_unsup = 1'b1; end
            if (!n_cr[5]) begin
                n_hr = 9'd56;
                fetch;
                tnb(S_RS1, 9'd0);
            end else begin
                n_hr = 9'd20;
                tnb(S_WS1, 9'd0);
            end
        end
    end
    if (g_t31) begin
        case (n_cr[7:4])
        4'hc: begin n_holes = 3'd0; ttni(S_RA1); end
        4'he: set_intrq;                          // read track: XRoar's stub
        default: warn_unsup = 1'b1;               // write track
        endcase
    end
    if (ev_due && state == S_RA1) begin
        nid(n_hk, n_hr);
        if (nid_ok) begin n_hk = nid_k; n_hr = 9'd11; end
        else if (ready) index_on;
        if (n_holes >= 3'd6) begin n_st[4] = 1'b1; done; end
        else if (!nid_ok) ttni(S_RA1);
        else begin n_hr = 9'd12; tnb(S_RA2, 9'd0); end
    end
    if (ev_due && (state == S_RA2 || state == S_RA3)) begin
        idc = crc_b(crc_b(crc_b(crc_b(16'hb230, n_cyl), {7'd0, n_side}), {3'd0, secno(n_hk)}), 8'h01);
        case (n_hr)
        9'd12:   fdata = n_cyl;
        9'd13:   fdata = {7'd0, n_side};
        9'd14:   fdata = {3'd0, secno(n_hk)};
        9'd15:   fdata = 8'h01;
        9'd16:   fdata = idc[15:8];
        default: fdata = idc[7:0];
        endcase
        if (state == S_RA2) begin
            n_bl = 10'd5; n_dr = fdata; n_tmp = fdata;
            n_st[1] = 1'b1; n_drq = 1'b1; head_add(9'd1); tnb(S_RA3, 9'd0);
        end else if (n_bl != 10'd0) begin
            n_dr = fdata; n_bl = n_bl - 10'd1;
            n_st[1] = 1'b1; n_drq = 1'b1; head_add(9'd1); tnb(S_RA3, 9'd0);
        end else begin
            n_sr = n_tmp; done;
        end
    end
    if (cmd) nmi_cpu = n_nmi;     // the CPU's view at this cycle end

    // ---- schedule (the FDC event of F) ----
    sk_q = {sk_k, 8'd0} + {2'd0, sk_k, 6'd0} + {4'd0, sk_k, 4'd0} + {7'd0, sk_k, 1'b0} + {4'd0, sk_r};
    tmh = n_tstart + {19'd0, sk_q} * 32'd458 - 32'd106714 + {23'd0, sk_x};
    case (sk)
    K_DT:   begin n_ev_q = 1'b1; n_ev_at = (cmd ? tick : tick1) + sk_dt; end
    K_HEAD: begin
        n_ev_q = 1'b1;
        n_ev_at = $signed(tmh - (cmd ? tick : tick1)) > 0 ? tmh : (cmd ? tick : tick1) + 32'd1;
        if (tmh == (cmd ? tick : tick1)) warn_unsup = 1'b1;
    end
    K_IDX:  begin n_ev_q = 1'b1; n_ev_at = n_idx_at; end
    default: ;
    endcase
    if (sk != K_NONE) n_fdc_first = 1'b0;
    if (cmd && sk != K_NONE && n_ev_at == tick1) warn_unsup = 1'b1;   // due at once

    // ---- X2: vdrive events at t+1 after a command written at t / FDC event ----
    nw = tick1;
    if (idx_due && cmd) do_idx;
    if (ridx_due && ridx_late) do_ridx;

    // ---- rotation counter for tick t+1 ----
    if (rz) begin
        n_rk = 5'd0; n_rr = 9'd233; n_rrem = rz_t1 ? 9'd0 : 9'd1;
    end else if (rrem == 9'd457) begin
        n_rrem = 9'd0;
        if (rr == 9'd337) begin n_rr = 9'd0; if (rk != 5'd31) n_rk = rk + 5'd1; end
        else n_rr = rr + 9'd1;
    end else n_rrem = rrem + 9'd1;
end

assign nmi = access ? nmi_cpu : nmi_q;
assign dout_en = a[3:2] == 2'b00;
always @* begin
    case (a[1:0])
    2'd0: dout = {1'b0, st[6:3], type1 ? {cyl == 8'd0 || sel != 2'd0, idx_st} : st[2:1], st[0]};
    2'd1: dout = tr;
    2'd2: dout = sr;
    default: dout = dr;
    endcase
end

`ifdef VERILATOR
reg trace = 1'b0;
initial trace = $test$plusargs("fdctrace") != 0;
`endif
always @(posedge clk)
    if (reset) begin
        tick <= 32'd0;
        st <= 8'd0; tr <= 8'd0; sr <= 8'd0; dr <= 8'd0; cr <= 8'd0; tmp <= 8'd0;
        state <= 5'd0; ev_q <= 1'b0; ev_at <= 32'd0;
        dir <= 1'b0; side <= 1'b0; dden <= 1'b1; type1 <= 1'b0; int_idx <= 1'b0; int_imm <= 1'b0;
        is_step <= 1'b0; sdel <= 2'd0; bl <= 10'd0; holes <= 3'd0;
        nmi_q <= 1'b0; drq <= 1'b0; idx_st <= 1'b0; idx_q <= 1'b0; ridx_q <= 1'b0; fdc_first <= 1'b0;
        idx_at <= 32'd0; ridx_at <= 32'd0; tstart <= 32'd0;
        hk <= 5'd0; hr <= 9'd233; rk <= 5'd0; rr <= 9'd233; rrem <= 9'd0;
        cyl <= 8'd0; sel <= 2'd0; nmi_en <= 1'b0; pres <= 1'b0;
        f_tog <= 1'b0; f_we <= 1'b0; f_off <= 18'd0; f_wd <= 8'd0;
    end else if (ce) begin
        tick <= tick1;
        st <= n_st; tr <= n_tr; sr <= n_sr; dr <= n_dr; cr <= n_cr; tmp <= n_tmp;
        state <= n_state; ev_q <= n_ev_q; ev_at <= n_ev_at;
        dir <= n_dir; side <= n_side; dden <= n_dden; type1 <= n_type1;
        int_idx <= n_int_idx; int_imm <= n_int_imm; is_step <= n_is_step; sdel <= n_sdel;
        bl <= n_bl; holes <= n_holes; nmi_q <= n_nmi; drq <= n_drq;
        idx_st <= n_idx_st; idx_q <= n_idx_q; ridx_q <= n_ridx_q; fdc_first <= n_fdc_first;
        idx_at <= n_idx_at; ridx_at <= n_ridx_at; tstart <= n_tstart;
        hk <= n_hk; hr <= n_hr; rk <= n_rk; rr <= n_rr; rrem <= n_rrem;
        cyl <= n_cyl; sel <= n_sel; nmi_en <= n_nmi_en; pres <= n_pres;
        f_tog <= n_f_tog; f_we <= n_f_we; f_off <= n_f_off; f_wd <= n_f_wd;
`ifdef VERILATOR
        if (trace && ev_due) $display("%0d FDC s=%0d CR=%02x ST=%02x TR=%02x SR=%02x DR=%02x hk=%0d hr=%0d",
                                      tick1, state, cr, st, tr, sr, dr, hk, hr);
        if (trace && cmd) $display("%0d FDCW 0 %02x", tick, n_cr);
        if (trace && idx_due) $display("%0d IDX", tick1);
        if (trace && n_drq != drq) $display("%0d CART %0d", n_drq ? tick1 : tick, n_drq);
        if (trace && n_nmi != nmi_q) $display("%0d NMI %0d", tick, n_nmi);
        if (warn_unsup)  $display("wd2797: tick %0d: unsupported case (state %0d CR %02x)", tick, state, n_cr);
        if (warn_miss)   $display("wd2797: tick %0d: data byte not fetched in time", tick);
        if (warn_retrig) $display("wd2797: tick %0d: INTRQ set again while NMI high", tick);
`endif
    end

// ---------------------------------------------------------------------------
// Disk port (every clk; not ce-only): image header reads after an insertion,
// then the FDC's requests.  Geometry as vdisk_load_vdk / do_load_jvc.

reg  [3:0]  q_st = 4'd0;           // 0 idle, 1 wait ack, 2..: header sequencer
reg  [3:0]  h_i = 4'd0;
reg  [7:0]  h [0:12];              // bytes 0,1,2,3,4,5,8,9,10,11,16,17,18
reg         h_pres = 1'b0;
reg  [17:0] h_rem = 18'd0;
wire [6:0]  hs = dsk_size[6:0];
wire [3:0]  h_n = h_i + 4'd1;
wire [4:0]  h_off = h_n < 4'd6 ? {1'b0, h_n} : h_n < 4'd10 ? {1'b0, h_n} + 5'd2 : {1'b0, h_n} + 5'd6;
wire       pend = f_tog != f_done;

always @(posedge clk) begin
    dsk_req <= 1'b0;
    if (reset) begin
        q_st <= 4'd0; h_pres <= 1'b0; f_done <= 1'b0;
    end else case (q_st)
    4'd0: if (dsk_present && !h_pres) begin           // new image: read the header bytes
        h_pres <= 1'b1; h_i <= 4'd0; g_bad <= 1'b0;
        dsk_req <= 1'b1; dsk_we <= 1'b0; dsk_addr <= 18'd0; q_st <= 4'd2;
    end else if (!dsk_present) h_pres <= 1'b0;
    else if (pend) begin
        dsk_req <= 1'b1; dsk_we <= f_we; dsk_addr <= f_off; dsk_wdata <= f_wd; q_st <= 4'd1;
    end
    4'd1: if (dsk_ack) begin f_q <= dsk_rdata; f_done <= f_tog; q_st <= 4'd0; end
    4'd2: if (dsk_ack) begin                          // header byte h_i
        h[h_i] <= dsk_rdata;
        if (h_i == 4'd12) q_st <= 4'd3;
        else begin
            h_i <= h_i + 4'd1;
            dsk_req <= 1'b1; dsk_addr <= {13'd0, h_off};
        end
    end
    4'd3: begin                                       // decode
        g_wp <= 1'b0; g_nh0 <= 1'b0;
        if (h[0] == 8'h64 && h[1] == 8'h6b) begin     // VDK
            // h[6..9] = bytes 8..11: cylinders, heads, flags, name length/compression
            g_bad <= h[5] > 8'h10 || h[9][2:0] != 3'd0 || h[7] > 8'd2;
            g_base <= {h[3], h[2]};
            g_ncyl <= h[6]; g_nh2 <= h[7] == 8'd2; g_nh0 <= h[7] == 8'd0; g_wp <= h[8][0];
            q_st <= 4'd0;
        end else begin                                // JVC (DSK)
            g_base <= {9'd0, hs};
            g_nh2 <= 1'b0;
            if (hs != 7'd0) begin
                g_bad <= h[0] != 8'd18 || (hs >= 7'd2 && h[1] != 8'd1 && h[1] != 8'd2) ||
                         (hs >= 7'd3 && h[2][1:0] != 2'd1) || (hs >= 7'd4 && h[3] != 8'd1) ||
                         (hs >= 7'd5 && h[4] != 8'd0);
                g_nh2 <= hs >= 7'd2 && h[1] == 8'd2;
            end else if (dsk_size != 18'd0 && {h[0], h[1], h[2], 8'd0} >= {14'd0, dsk_size} &&
                         {8'd0, h[3]} == {h[11], h[12]} && h[3] != 8'd0) begin   // OS-9
                g_bad <= h[3] != 8'd18;
                g_nh2 <= h[10][0];
            end
            g_ncyl <= 8'd0;
            h_rem <= dsk_size - {11'd0, hs};
            q_st <= dsk_size == 18'd0 ? 4'd5 : 4'd4;
        end
    end
    4'd4: begin                                       // cylinders = size / bytes per cylinder
        if (h_rem >= (g_nh2 ? 18'd9216 : 18'd4608)) begin
            h_rem <= h_rem - (g_nh2 ? 18'd9216 : 18'd4608);
            g_ncyl <= g_ncyl + 8'd1;
        end else begin
            if (h_rem >= 18'd256) g_ncyl <= g_ncyl + 8'd1;
            q_st <= 4'd0;
        end
    end
    4'd5: begin g_ncyl <= 8'd40; q_st <= 4'd0; end
    default: q_st <= 4'd0;
    endcase
end

endmodule

`default_nettype wire
