`default_nettype none
// ============================================================================
// vdg6847.v - Motorola MC6847 VDG with the PAL padding interposer (D32Next)
//
// Port of XRoar 1.12.1 src/mc6847/mc6847.c, src/vdg_pal.c (and the Dragon
// vdg_fetch_handler in src/dragon/dragon.c).  XRoar is (C) Ciaran Anscomb,
// GPLv3; this file is GPLv3 too.
//
// Time unit: one `ce` = one crystal tick = 1/4 VDG clock = 1/2 dot.
// "Tick u" below is the clk cycle in which ce=1 for the u-th time; its
// posedge commits tick u.  Lines are 912 ticks, pos 0 = HS fall.
//
// Interface timing (all exact, verified against XRoar in sim/vdg):
//  * hs_n, fs_n, in_padding: registered, and hold the value for tick u
//    *during* tick u (i.e. after XRoar's events at u), so a module sampling
//    them at the posedge of tick u sees what XRoar code running at the end of
//    the CPU cycle ending at u sees.  HS falls at pos 0 and rises at pos 64.
//  * gm/ag/css: straight from the PIA1 PB output register.  A new value
//    first present during tick u+1 is XRoar's mc6847_set_mode() at tick u
//    (the PIA write at the cycle end u).  Only changes matter: set_mode with
//    an unchanged mode is a no-op in XRoar.
//  * vdg_fetch: combinational (ce & state & mode inputs), high in the clk of
//    the tick at which XRoar's per-tick render_scanline() would fetch: tick
//    184+16k (32-byte modes), 200+32k (16-byte modes) on active lines, as the
//    nbytes arithmetic implies across mid-line mode switches.  When XRoar
//    fetches several bytes at once (16->32 switch mid-line) the RTL issues
//    them on consecutive ticks; anything outstanding at the next HS fall is
//    dropped (deviation, see docs/ISSUES.md).  The ¬INT/EXT attribute is
//    gm[0] in that same clk.
//  * vdata: RAM byte for the strobe, valid in the clk after vdg_fetch
//    (captured on that clk whether or not it has ce).
//  * pixel stream: XRoar hands a finished line to render_line() at each HS
//    fall (VDG or padding).  The line handed over at tick T is emitted here
//    one index per tick: pixel_data[i] appears on `pixel` from the posedge
//    of tick T+2+i (registered).  line_start marks i=0; frame_start marks
//    the first line handed over after an FS rise (XRoar vo_vsync); burst is
//    the render_line burst argument for the line; pix_valid goes high at
//    the first line after reset.  So the stream lags the beam by one line +
//    2 ticks, which is what makes border lines (memset at the *end* of the
//    line) and lazy rendering exact.
//
//  * soft_reset (D32Next addition): XRoar's machine soft reset calls
//    mc6847_reset() (on a real Dragon the reset button also resets the SAM,
//    which stops the VDG clock).  High in the ce clk of tick R = the end of
//    the CPU cycle after which XRoar resets (all events at R done), it does
//    what mc6847_reset() does at R: the line restarts at R (next HS fall at
//    R+912; a pending HS rise keeps its time; FS level and the PAL padding
//    line count are kept), scanline 0, row 0, set_mode(0), and the line being
//    built is cleared (memset) and restarted at the left border.  The PIA
//    reset at R already gives gm/ag/css = 0; set_mode(0) is forced anyway.
//    During PAL padding XRoar's VDG is paused: with one padding line left the
//    unpause re-phases the VDG as usual; with more, the queued VDG HS fall at
//    R+912 still runs (a VDG line, HS fall, scanline 1) and re-phases the
//    padding, as here.  Deviation: if that fall coincides with a padding HS
//    fall (reset at the tick of a padding fall), XRoar hands over two lines
//    in one tick, the RTL only the blank one.
//
// Not modelled (no observable effect on a Dragon): the A address counter
// and nLPR (the Dragon fetch handler ignores A), frameskip, inverted_text
// (UI option, constant 0), serialisation.
// ============================================================================

module vdg6847 #(
    parameter       T1         = 0,        // 1: MC6847T1 behaviour + font
    parameter [8:0] PAL_STOP0  = 9'd262,   // vdg_pal.c values for Dragons
    parameter [4:0] PAL_DELAY0 = 5'd25,
    parameter [8:0] PAL_STOP1  = 9'd254,
    parameter [4:0] PAL_DELAY1 = 5'd25
) (
    input  wire       clk,
    input  wire       ce,
    input  wire       reset,
    input  wire       soft_reset,      // D32Next: mc6847_reset() at this tick
    input  wire [2:0] gm,              // PIA1 PB6..4
    input  wire       ag,              // PIA1 PB7 (¬A/G)
    input  wire       css,             // PIA1 PB3
    output wire       vdg_fetch,
    input  wire [7:0] vdata,
    output reg        hs_n,
    output reg        fs_n,
    output reg  [3:0] pixel,           // enum vdg_colour
    output reg        pix_valid,
    output reg        line_start,
    output reg        frame_start,
    output reg        burst,
    output reg        pix_blank,       // pixel is HBLANK (i<134, i>=878) or padding
    output wire       in_padding,
    input  wire       pal,             // 1: PAL padding interposer present
    input  wire       pal_hs_inhibit,  // 1: no HS falls during padding (D64)
    // snapshot state chain (docs/investigations/snapshots.md): shift while
    // sn_sh; vb: the snap-safe raster window (the line being built and the
    // line being shown are not active lines, so lbuf and vram hold nothing a
    // resumed run needs)
    input  wire       sn_sh,
    input  wire       sn_i,
    output wire       sn_o,
    output wire       vb
);
reg [3:0] sn_q = 4'd0;   // snapshot chain: each segment's output bit

localparam [3:0] GREEN = 4'd0, WHITE = 4'd4, ORANGE = 4'd7,
                 BLACK = 4'd8, DGREEN = 4'd9, DORANGE = 4'd10, BORANGE = 4'd11;
localparam [3:0] BRIGHT = (T1 != 0) ? ORANGE : BORANGE;   // bright_orange
localparam [1:0] RM_SG = 2'd0, RM_CG = 2'd1, RM_RG = 2'd2;
localparam [1:0] L_ACTIVE = 2'd0, L_BORDER = 2'd1, L_BLANK = 2'd2;

// ---------------------------------------------------------------------------
// Real-time part: beam position, HS/FS, PAL padding, fetch strobes.
// Registers hold the state *for the current tick* (after its events).

reg [9:0] pos;          // ticks since scanline_start (VDG or padding line)
reg [8:0] scan;         // VDG scanline
reg [4:0] pad;          // vdg_pal pal_count (VDG paused while != 0)
reg [8:0] pal_line;     // vdg_pal pal_scanline
reg       vfall, pfall; // a VDG / padding HS fall happened at this tick
reg [5:0] nb;           // XRoar vram_nbytes
reg [5:0] issued;       // bytes strobed so far on this line
reg [5:0] hr;           // HS rises at pos hr+1 (63; less after a soft reset)
reg       vq_on;        // soft reset in padding: a VDG HS fall is queued
reg [9:0] vq;           //   in vq+1 ticks

wire       active  = scan >= 9'd38 && scan < 9'd230;
wire       is32_in = !ag || !(gm == 3'd0 || (gm[0] && gm != 3'd7));
wire [9:0] pm      = pos - 10'd168;
wire [5:0] t32     = pos < 10'd184 ? 6'd0 : pm[9:4] > 6'd42 ? 6'd42 : pm[9:4];
wire [5:0] t16     = pos < 10'd200 ? 6'd0 : pm[9:5] > 5'd22 ? 6'd22 : {1'b0, pm[9:5]};
wire [5:0] tgt     = !active ? 6'd0 : is32_in ? t32 : t16;
wire [5:0] nb_now  = tgt > nb ? tgt : nb;
wire       fetch_ok = issued < nb_now;
wire [8:0] scan_inc = scan == 9'd261 ? 9'd0 : scan + 9'd1;
wire [8:0] pal_inc  = pal_line + {8'd0, ~&pal_line};  // saturates (soft resets can delay FS rise)
wire       unused_ok = &{1'b0, pm[3:0]};
// VDG HS fall now: end of line, or the one queued by a soft reset in padding
wire       v_hs = ((pos == 10'd911 && pad == 5'd0) || (vq_on && vq == 10'd0)) && !soft_reset;

assign vdg_fetch  = ce && !reset && fetch_ok;
assign in_padding = pad != 5'd0;

always @(posedge clk) begin
    if (reset) begin
        pos <= 10'd0; scan <= 9'd0; pad <= 5'd0; pal_line <= 9'd0;
        vfall <= 1'b0; pfall <= 1'b0; nb <= 6'd0; issued <= 6'd0;
        hs_n <= 1'b1; fs_n <= 1'b1; hr <= 6'd63; vq_on <= 1'b0; vq <= 10'd0;
    end else if (ce) begin
        vfall <= 1'b0;
        pfall <= 1'b0;
        nb <= nb_now;
        issued <= issued + {5'd0, fetch_ok};
        pos <= pos + 10'd1;
        if (pos == {4'd0, hr}) hs_n <= 1'b1;
        if (vq_on) vq <= vq - 10'd1;
        if (pos == 10'd911 && pad != 5'd0) begin
            // vdg_pal_hs_fall(): blank line, maybe HS, unpause at 0
            pfall <= 1'b1;
            pad <= pad - 5'd1;
            if (!pal_hs_inhibit) hs_n <= 1'b0;
        end
        if (v_hs) begin
            // do_hs_fall()
            vfall <= 1'b1;
            vq_on <= 1'b0;
            hs_n <= 1'b0;
            nb <= 6'd0;
            issued <= 6'd0;
            scan <= scan_inc;
            if (scan_inc == 9'd230) fs_n <= 1'b0;
            if (scan_inc == 9'd0)   fs_n <= 1'b1;
            if (pal) begin          // vdg_pal_signal_hs/fs()
                pal_line <= scan_inc == 9'd0 ? 9'd0 : pal_inc;
                if (pal_inc == PAL_STOP0)      pad <= PAL_DELAY0;
                else if (pal_inc == PAL_STOP1) pad <= PAL_DELAY1;
            end
        end
        if (pos == 10'd911 || v_hs) begin
            pos <= 10'd0;
            hr <= 6'd63;
        end
        if (soft_reset) begin
            // D32Next: mc6847_reset() (see the header)
            scan <= 9'd0;
            nb <= 6'd0;
            issued <= 6'd0;
            vq_on <= pad > 5'd1;
            vq <= 10'd910;
            if (pad == 5'd0) begin
                pos <= 10'd1;
                hr <= pos < {4'd0, hr} ? hr - pos[5:0] : 6'd63;
            end
        end
    end
    if (sn_sh) {pos, scan, pad, pal_line, vfall, pfall, nb, issued, hr, vq_on, vq, hs_n, fs_n, sn_q[0]}
            <= {sn_i, pos, scan, pad, pal_line, vfall, pfall, nb, issued, hr, vq_on, vq, hs_n, fs_n};
end

// Fetched data, built as dragon.c vdg_fetch_handler: {¬INT/EXT, D7..D0}
// (¬A/S = D7 and INV = D6 are taken from the data bits).  Bytes 32..41 are
// fetched (for the SAM) but can never be rendered, so are not stored.
// A byte XRoar fetched in a burst but strobed here later keeps the ¬INT/EXT
// value of XRoar's fetch time: fat[k] follows gm[0] until byte k is counted
// in nb, then freezes.
reg       fv;           // vdata carries a fetched byte this clk
reg       fattr;
reg [5:0] fidx;
reg [8:0] vram [0:31];
reg [31:0] fat;
wire [31:0] fat_keep = nb[5] ? 32'hffffffff : ((32'd1 << nb[4:0]) - 32'd1);
integer   k;
integer   m;
// SNAP-SKIP: fv fattr fidx fat vram (fetch: no fetch in the snap-safe window; fat follows gm[0] while nb = 0)
// SNAP-SKIP: k m (loop variables)

always @(posedge clk) begin
    fv <= vdg_fetch;
    if (ce) fat <= (fat & fat_keep) | ({32{gm[0]}} & ~fat_keep);
    if (vdg_fetch) begin
        fidx <= issued;
        fattr <= (issued < nb && !issued[5]) ? fat[issued[4:0]] : gm[0];
    end
    if (reset) begin
        for (k = 0; k < 32; k = k + 1) vram[k] <= 9'd0;
    end else if (fv && !fidx[5]) begin
        vram[fidx[4:0]] <= {fattr, vdata};
    end
end

// ---------------------------------------------------------------------------
// Render part.  In the clk of tick u it performs, in XRoar order, what the
// golden model does at tick g = u-1: events (do_hs_fall / padding fall),
// render_scanline() up to g (at most one new 2/4/8-pixel chunk, the one
// starting at g-1), then mc6847_set_mode() if the mode changed at g.  Chunk
// pixels are written to the line buffer one per tick (index i at g = i+1).

reg [9:0] d_pos;
reg [8:0] d_scan;
reg       d_vfall, d_pfall, d_soft;

always @(posedge clk) begin
    if (reset) begin
        d_pos <= 10'd0; d_scan <= 9'd0; d_vfall <= 1'b0; d_pfall <= 1'b0; d_soft <= 1'b0;
    end else if (ce) begin
        d_pos <= pos; d_scan <= scan; d_vfall <= vfall; d_pfall <= pfall; d_soft <= soft_reset;
    end
    if (sn_sh) {d_pos, d_scan, d_vfall, d_pfall, d_soft, sn_q[1]} <= {sn_q[0], d_pos, d_scan, d_vfall, d_pfall, d_soft};
end

// VDG state (names follow struct MC6847_private)
reg       nA_G, CSS, CSSa, CSSb, nA_S, have_border_only, burst_r;
reg [2:0] GM;
reg [3:0] row, vram_bit;
reg [7:0] vram_g_data, vram_sg_data;
reg [3:0] s_fg_colour, s_bg_colour, fg_colour, bg_colour, cg_colours;
reg [3:0] border_colour, bcol;   // bcol: what pixel_data[134..877] was memset to
reg [1:0] render_mode;
reg [5:0] vram_index, vram_remaining;
reg [6:0] lborder_remaining, rborder_remaining;
reg [9:0] beam_pos;
// chunk being serialised into the line buffer
reg [3:0] h_rem, h_half, h_c0, h_c1;
reg [9:0] h_idx;

wire is32 = !nA_G || !(GM == 3'd0 || (GM[0] && GM != 3'd7));
wire inverse_text = (T1 != 0) && GM[1];
wire text_border  = (T1 != 0) && !GM[1] && GM[2];
wire ended_active = d_scan >= 9'd39 && d_scan <= 9'd230;  // line just ended
wire r_active     = d_scan >= 9'd38 && d_scan < 9'd230;

// Next byte and its font lookups (row and vram_index are stable within a tick)
wire [8:0] vd = (fv && fidx == vram_index) ? {fattr, vdata} : vram[vram_index[4:0]];
reg  [4:0] font [0:767];
wire [9:0] fa = {1'b0, vd[5:0], 3'b0} + {2'b0, vd[5:0], 2'b0} + {6'd0, row};
wire [7:0] fd = {2'b00, font[fa], 1'b0};
wire [7:0] fd1;
generate
    if (T1 != 0) begin : g_t1
        reg  [7:0]  font_t1 [0:1535];
        wire [6:0]  c1  = {vd[6] | !vd[8], vd[5:0]};
        wire [10:0] fa1 = {1'b0, c1, 3'b0} + {2'b0, c1, 2'b0} + {7'd0, row};
        assign fd1 = font_t1[fa1];
        initial begin
            // BEGIN FONT_T1 (font_6847t1[], generated by sim/vdg/mkfont.py)
            font_t1[0]=8'h00; font_t1[1]=8'h08; font_t1[2]=8'h14; font_t1[3]=8'h22; font_t1[4]=8'h00; font_t1[5]=8'h00; font_t1[6]=8'h00; font_t1[7]=8'h00; font_t1[8]=8'h00; font_t1[9]=8'h00; font_t1[10]=8'h00; font_t1[11]=8'h00;
            font_t1[12]=8'h00; font_t1[13]=8'h00; font_t1[14]=8'h00; font_t1[15]=8'h1c; font_t1[16]=8'h02; font_t1[17]=8'h1e; font_t1[18]=8'h22; font_t1[19]=8'h1e; font_t1[20]=8'h00; font_t1[21]=8'h00; font_t1[22]=8'h00; font_t1[23]=8'h00;
            font_t1[24]=8'h00; font_t1[25]=8'h20; font_t1[26]=8'h20; font_t1[27]=8'h2c; font_t1[28]=8'h32; font_t1[29]=8'h22; font_t1[30]=8'h32; font_t1[31]=8'h2c; font_t1[32]=8'h00; font_t1[33]=8'h00; font_t1[34]=8'h00; font_t1[35]=8'h00;
            font_t1[36]=8'h00; font_t1[37]=8'h00; font_t1[38]=8'h00; font_t1[39]=8'h1c; font_t1[40]=8'h22; font_t1[41]=8'h20; font_t1[42]=8'h22; font_t1[43]=8'h1c; font_t1[44]=8'h00; font_t1[45]=8'h00; font_t1[46]=8'h00; font_t1[47]=8'h00;
            font_t1[48]=8'h00; font_t1[49]=8'h02; font_t1[50]=8'h02; font_t1[51]=8'h1a; font_t1[52]=8'h26; font_t1[53]=8'h22; font_t1[54]=8'h26; font_t1[55]=8'h1a; font_t1[56]=8'h00; font_t1[57]=8'h00; font_t1[58]=8'h00; font_t1[59]=8'h00;
            font_t1[60]=8'h00; font_t1[61]=8'h00; font_t1[62]=8'h00; font_t1[63]=8'h1c; font_t1[64]=8'h22; font_t1[65]=8'h3e; font_t1[66]=8'h20; font_t1[67]=8'h1c; font_t1[68]=8'h00; font_t1[69]=8'h00; font_t1[70]=8'h00; font_t1[71]=8'h00;
            font_t1[72]=8'h00; font_t1[73]=8'h04; font_t1[74]=8'h0a; font_t1[75]=8'h08; font_t1[76]=8'h1c; font_t1[77]=8'h08; font_t1[78]=8'h08; font_t1[79]=8'h08; font_t1[80]=8'h00; font_t1[81]=8'h00; font_t1[82]=8'h00; font_t1[83]=8'h00;
            font_t1[84]=8'h00; font_t1[85]=8'h00; font_t1[86]=8'h00; font_t1[87]=8'h1a; font_t1[88]=8'h26; font_t1[89]=8'h26; font_t1[90]=8'h1a; font_t1[91]=8'h02; font_t1[92]=8'h22; font_t1[93]=8'h1c; font_t1[94]=8'h00; font_t1[95]=8'h00;
            font_t1[96]=8'h00; font_t1[97]=8'h20; font_t1[98]=8'h20; font_t1[99]=8'h2c; font_t1[100]=8'h32; font_t1[101]=8'h22; font_t1[102]=8'h22; font_t1[103]=8'h22; font_t1[104]=8'h00; font_t1[105]=8'h00; font_t1[106]=8'h00; font_t1[107]=8'h00;
            font_t1[108]=8'h00; font_t1[109]=8'h08; font_t1[110]=8'h00; font_t1[111]=8'h18; font_t1[112]=8'h08; font_t1[113]=8'h08; font_t1[114]=8'h08; font_t1[115]=8'h1c; font_t1[116]=8'h00; font_t1[117]=8'h00; font_t1[118]=8'h00; font_t1[119]=8'h00;
            font_t1[120]=8'h00; font_t1[121]=8'h00; font_t1[122]=8'h02; font_t1[123]=8'h00; font_t1[124]=8'h02; font_t1[125]=8'h02; font_t1[126]=8'h02; font_t1[127]=8'h02; font_t1[128]=8'h22; font_t1[129]=8'h1c; font_t1[130]=8'h00; font_t1[131]=8'h00;
            font_t1[132]=8'h00; font_t1[133]=8'h20; font_t1[134]=8'h20; font_t1[135]=8'h24; font_t1[136]=8'h28; font_t1[137]=8'h30; font_t1[138]=8'h28; font_t1[139]=8'h24; font_t1[140]=8'h00; font_t1[141]=8'h00; font_t1[142]=8'h00; font_t1[143]=8'h00;
            font_t1[144]=8'h00; font_t1[145]=8'h18; font_t1[146]=8'h08; font_t1[147]=8'h08; font_t1[148]=8'h08; font_t1[149]=8'h08; font_t1[150]=8'h08; font_t1[151]=8'h1c; font_t1[152]=8'h00; font_t1[153]=8'h00; font_t1[154]=8'h00; font_t1[155]=8'h00;
            font_t1[156]=8'h00; font_t1[157]=8'h00; font_t1[158]=8'h00; font_t1[159]=8'h34; font_t1[160]=8'h2a; font_t1[161]=8'h2a; font_t1[162]=8'h2a; font_t1[163]=8'h2a; font_t1[164]=8'h00; font_t1[165]=8'h00; font_t1[166]=8'h00; font_t1[167]=8'h00;
            font_t1[168]=8'h00; font_t1[169]=8'h00; font_t1[170]=8'h00; font_t1[171]=8'h2c; font_t1[172]=8'h32; font_t1[173]=8'h22; font_t1[174]=8'h22; font_t1[175]=8'h22; font_t1[176]=8'h00; font_t1[177]=8'h00; font_t1[178]=8'h00; font_t1[179]=8'h00;
            font_t1[180]=8'h00; font_t1[181]=8'h00; font_t1[182]=8'h00; font_t1[183]=8'h1c; font_t1[184]=8'h22; font_t1[185]=8'h22; font_t1[186]=8'h22; font_t1[187]=8'h1c; font_t1[188]=8'h00; font_t1[189]=8'h00; font_t1[190]=8'h00; font_t1[191]=8'h00;
            font_t1[192]=8'h00; font_t1[193]=8'h00; font_t1[194]=8'h00; font_t1[195]=8'h2c; font_t1[196]=8'h32; font_t1[197]=8'h22; font_t1[198]=8'h32; font_t1[199]=8'h2c; font_t1[200]=8'h20; font_t1[201]=8'h20; font_t1[202]=8'h00; font_t1[203]=8'h00;
            font_t1[204]=8'h00; font_t1[205]=8'h00; font_t1[206]=8'h00; font_t1[207]=8'h1a; font_t1[208]=8'h26; font_t1[209]=8'h22; font_t1[210]=8'h26; font_t1[211]=8'h1a; font_t1[212]=8'h02; font_t1[213]=8'h02; font_t1[214]=8'h00; font_t1[215]=8'h00;
            font_t1[216]=8'h00; font_t1[217]=8'h00; font_t1[218]=8'h00; font_t1[219]=8'h2c; font_t1[220]=8'h32; font_t1[221]=8'h20; font_t1[222]=8'h20; font_t1[223]=8'h20; font_t1[224]=8'h00; font_t1[225]=8'h00; font_t1[226]=8'h00; font_t1[227]=8'h00;
            font_t1[228]=8'h00; font_t1[229]=8'h00; font_t1[230]=8'h00; font_t1[231]=8'h1e; font_t1[232]=8'h20; font_t1[233]=8'h1c; font_t1[234]=8'h02; font_t1[235]=8'h3c; font_t1[236]=8'h00; font_t1[237]=8'h00; font_t1[238]=8'h00; font_t1[239]=8'h00;
            font_t1[240]=8'h00; font_t1[241]=8'h08; font_t1[242]=8'h08; font_t1[243]=8'h3e; font_t1[244]=8'h08; font_t1[245]=8'h08; font_t1[246]=8'h0a; font_t1[247]=8'h04; font_t1[248]=8'h00; font_t1[249]=8'h00; font_t1[250]=8'h00; font_t1[251]=8'h00;
            font_t1[252]=8'h00; font_t1[253]=8'h00; font_t1[254]=8'h00; font_t1[255]=8'h22; font_t1[256]=8'h22; font_t1[257]=8'h22; font_t1[258]=8'h26; font_t1[259]=8'h1a; font_t1[260]=8'h00; font_t1[261]=8'h00; font_t1[262]=8'h00; font_t1[263]=8'h00;
            font_t1[264]=8'h00; font_t1[265]=8'h00; font_t1[266]=8'h00; font_t1[267]=8'h22; font_t1[268]=8'h22; font_t1[269]=8'h22; font_t1[270]=8'h14; font_t1[271]=8'h08; font_t1[272]=8'h00; font_t1[273]=8'h00; font_t1[274]=8'h00; font_t1[275]=8'h00;
            font_t1[276]=8'h00; font_t1[277]=8'h00; font_t1[278]=8'h00; font_t1[279]=8'h22; font_t1[280]=8'h22; font_t1[281]=8'h2a; font_t1[282]=8'h2a; font_t1[283]=8'h14; font_t1[284]=8'h00; font_t1[285]=8'h00; font_t1[286]=8'h00; font_t1[287]=8'h00;
            font_t1[288]=8'h00; font_t1[289]=8'h00; font_t1[290]=8'h00; font_t1[291]=8'h22; font_t1[292]=8'h14; font_t1[293]=8'h08; font_t1[294]=8'h14; font_t1[295]=8'h22; font_t1[296]=8'h00; font_t1[297]=8'h00; font_t1[298]=8'h00; font_t1[299]=8'h00;
            font_t1[300]=8'h00; font_t1[301]=8'h00; font_t1[302]=8'h00; font_t1[303]=8'h22; font_t1[304]=8'h22; font_t1[305]=8'h22; font_t1[306]=8'h1e; font_t1[307]=8'h02; font_t1[308]=8'h22; font_t1[309]=8'h1c; font_t1[310]=8'h00; font_t1[311]=8'h00;
            font_t1[312]=8'h00; font_t1[313]=8'h00; font_t1[314]=8'h00; font_t1[315]=8'h3e; font_t1[316]=8'h04; font_t1[317]=8'h08; font_t1[318]=8'h10; font_t1[319]=8'h3e; font_t1[320]=8'h00; font_t1[321]=8'h00; font_t1[322]=8'h00; font_t1[323]=8'h00;
            font_t1[324]=8'h00; font_t1[325]=8'h04; font_t1[326]=8'h08; font_t1[327]=8'h08; font_t1[328]=8'h10; font_t1[329]=8'h08; font_t1[330]=8'h08; font_t1[331]=8'h04; font_t1[332]=8'h00; font_t1[333]=8'h00; font_t1[334]=8'h00; font_t1[335]=8'h00;
            font_t1[336]=8'h00; font_t1[337]=8'h08; font_t1[338]=8'h08; font_t1[339]=8'h08; font_t1[340]=8'h00; font_t1[341]=8'h08; font_t1[342]=8'h08; font_t1[343]=8'h08; font_t1[344]=8'h00; font_t1[345]=8'h00; font_t1[346]=8'h00; font_t1[347]=8'h00;
            font_t1[348]=8'h00; font_t1[349]=8'h10; font_t1[350]=8'h08; font_t1[351]=8'h08; font_t1[352]=8'h04; font_t1[353]=8'h08; font_t1[354]=8'h08; font_t1[355]=8'h10; font_t1[356]=8'h00; font_t1[357]=8'h00; font_t1[358]=8'h00; font_t1[359]=8'h00;
            font_t1[360]=8'h00; font_t1[361]=8'h10; font_t1[362]=8'h2a; font_t1[363]=8'h04; font_t1[364]=8'h00; font_t1[365]=8'h00; font_t1[366]=8'h00; font_t1[367]=8'h00; font_t1[368]=8'h00; font_t1[369]=8'h00; font_t1[370]=8'h00; font_t1[371]=8'h00;
            font_t1[372]=8'h00; font_t1[373]=8'h00; font_t1[374]=8'h00; font_t1[375]=8'h00; font_t1[376]=8'h00; font_t1[377]=8'h00; font_t1[378]=8'h00; font_t1[379]=8'h3e; font_t1[380]=8'h00; font_t1[381]=8'h00; font_t1[382]=8'h00; font_t1[383]=8'h00;
            font_t1[384]=8'hff; font_t1[385]=8'hff; font_t1[386]=8'hff; font_t1[387]=8'hff; font_t1[388]=8'hff; font_t1[389]=8'hff; font_t1[390]=8'hff; font_t1[391]=8'hff; font_t1[392]=8'hff; font_t1[393]=8'hff; font_t1[394]=8'hff; font_t1[395]=8'hff;
            font_t1[396]=8'hff; font_t1[397]=8'hf7; font_t1[398]=8'hf7; font_t1[399]=8'hf7; font_t1[400]=8'hf7; font_t1[401]=8'hf7; font_t1[402]=8'hff; font_t1[403]=8'hf7; font_t1[404]=8'hff; font_t1[405]=8'hff; font_t1[406]=8'hff; font_t1[407]=8'hff;
            font_t1[408]=8'hff; font_t1[409]=8'heb; font_t1[410]=8'heb; font_t1[411]=8'heb; font_t1[412]=8'hff; font_t1[413]=8'hff; font_t1[414]=8'hff; font_t1[415]=8'hff; font_t1[416]=8'hff; font_t1[417]=8'hff; font_t1[418]=8'hff; font_t1[419]=8'hff;
            font_t1[420]=8'hff; font_t1[421]=8'heb; font_t1[422]=8'heb; font_t1[423]=8'hc1; font_t1[424]=8'hff; font_t1[425]=8'hc1; font_t1[426]=8'heb; font_t1[427]=8'heb; font_t1[428]=8'hff; font_t1[429]=8'hff; font_t1[430]=8'hff; font_t1[431]=8'hff;
            font_t1[432]=8'hff; font_t1[433]=8'hf7; font_t1[434]=8'he1; font_t1[435]=8'hdf; font_t1[436]=8'he3; font_t1[437]=8'hfd; font_t1[438]=8'hc3; font_t1[439]=8'hf7; font_t1[440]=8'hff; font_t1[441]=8'hff; font_t1[442]=8'hff; font_t1[443]=8'hff;
            font_t1[444]=8'hff; font_t1[445]=8'hcf; font_t1[446]=8'hcd; font_t1[447]=8'hfb; font_t1[448]=8'hf7; font_t1[449]=8'hef; font_t1[450]=8'hd9; font_t1[451]=8'hf9; font_t1[452]=8'hff; font_t1[453]=8'hff; font_t1[454]=8'hff; font_t1[455]=8'hff;
            font_t1[456]=8'hff; font_t1[457]=8'hef; font_t1[458]=8'hd7; font_t1[459]=8'hd7; font_t1[460]=8'hef; font_t1[461]=8'hd5; font_t1[462]=8'hdb; font_t1[463]=8'he5; font_t1[464]=8'hff; font_t1[465]=8'hff; font_t1[466]=8'hff; font_t1[467]=8'hff;
            font_t1[468]=8'hff; font_t1[469]=8'he7; font_t1[470]=8'he7; font_t1[471]=8'hef; font_t1[472]=8'hdf; font_t1[473]=8'hff; font_t1[474]=8'hff; font_t1[475]=8'hff; font_t1[476]=8'hff; font_t1[477]=8'hff; font_t1[478]=8'hff; font_t1[479]=8'hff;
            font_t1[480]=8'hff; font_t1[481]=8'hfb; font_t1[482]=8'hf7; font_t1[483]=8'hef; font_t1[484]=8'hef; font_t1[485]=8'hef; font_t1[486]=8'hf7; font_t1[487]=8'hfb; font_t1[488]=8'hff; font_t1[489]=8'hff; font_t1[490]=8'hff; font_t1[491]=8'hff;
            font_t1[492]=8'hff; font_t1[493]=8'hef; font_t1[494]=8'hf7; font_t1[495]=8'hfb; font_t1[496]=8'hfb; font_t1[497]=8'hfb; font_t1[498]=8'hf7; font_t1[499]=8'hef; font_t1[500]=8'hff; font_t1[501]=8'hff; font_t1[502]=8'hff; font_t1[503]=8'hff;
            font_t1[504]=8'hff; font_t1[505]=8'hff; font_t1[506]=8'hf7; font_t1[507]=8'hd5; font_t1[508]=8'he3; font_t1[509]=8'he3; font_t1[510]=8'hd5; font_t1[511]=8'hf7; font_t1[512]=8'hff; font_t1[513]=8'hff; font_t1[514]=8'hff; font_t1[515]=8'hff;
            font_t1[516]=8'hff; font_t1[517]=8'hff; font_t1[518]=8'hf7; font_t1[519]=8'hf7; font_t1[520]=8'hc1; font_t1[521]=8'hf7; font_t1[522]=8'hf7; font_t1[523]=8'hff; font_t1[524]=8'hff; font_t1[525]=8'hff; font_t1[526]=8'hff; font_t1[527]=8'hff;
            font_t1[528]=8'hff; font_t1[529]=8'hff; font_t1[530]=8'hff; font_t1[531]=8'hff; font_t1[532]=8'hff; font_t1[533]=8'hff; font_t1[534]=8'he7; font_t1[535]=8'he7; font_t1[536]=8'hef; font_t1[537]=8'hdf; font_t1[538]=8'hff; font_t1[539]=8'hff;
            font_t1[540]=8'hff; font_t1[541]=8'hff; font_t1[542]=8'hff; font_t1[543]=8'hff; font_t1[544]=8'hc1; font_t1[545]=8'hff; font_t1[546]=8'hff; font_t1[547]=8'hff; font_t1[548]=8'hff; font_t1[549]=8'hff; font_t1[550]=8'hff; font_t1[551]=8'hff;
            font_t1[552]=8'hff; font_t1[553]=8'hff; font_t1[554]=8'hff; font_t1[555]=8'hff; font_t1[556]=8'hff; font_t1[557]=8'hff; font_t1[558]=8'he7; font_t1[559]=8'he7; font_t1[560]=8'hff; font_t1[561]=8'hff; font_t1[562]=8'hff; font_t1[563]=8'hff;
            font_t1[564]=8'hff; font_t1[565]=8'hff; font_t1[566]=8'hfd; font_t1[567]=8'hfb; font_t1[568]=8'hf7; font_t1[569]=8'hef; font_t1[570]=8'hdf; font_t1[571]=8'hff; font_t1[572]=8'hff; font_t1[573]=8'hff; font_t1[574]=8'hff; font_t1[575]=8'hff;
            font_t1[576]=8'hff; font_t1[577]=8'he3; font_t1[578]=8'hdd; font_t1[579]=8'hd9; font_t1[580]=8'hd5; font_t1[581]=8'hcd; font_t1[582]=8'hdd; font_t1[583]=8'he3; font_t1[584]=8'hff; font_t1[585]=8'hff; font_t1[586]=8'hff; font_t1[587]=8'hff;
            font_t1[588]=8'hff; font_t1[589]=8'hf7; font_t1[590]=8'he7; font_t1[591]=8'hf7; font_t1[592]=8'hf7; font_t1[593]=8'hf7; font_t1[594]=8'hf7; font_t1[595]=8'he3; font_t1[596]=8'hff; font_t1[597]=8'hff; font_t1[598]=8'hff; font_t1[599]=8'hff;
            font_t1[600]=8'hff; font_t1[601]=8'he3; font_t1[602]=8'hdd; font_t1[603]=8'hfd; font_t1[604]=8'he3; font_t1[605]=8'hdf; font_t1[606]=8'hdf; font_t1[607]=8'hc1; font_t1[608]=8'hff; font_t1[609]=8'hff; font_t1[610]=8'hff; font_t1[611]=8'hff;
            font_t1[612]=8'hff; font_t1[613]=8'he3; font_t1[614]=8'hdd; font_t1[615]=8'hfd; font_t1[616]=8'hf3; font_t1[617]=8'hfd; font_t1[618]=8'hdd; font_t1[619]=8'he3; font_t1[620]=8'hff; font_t1[621]=8'hff; font_t1[622]=8'hff; font_t1[623]=8'hff;
            font_t1[624]=8'hff; font_t1[625]=8'hfb; font_t1[626]=8'hf3; font_t1[627]=8'heb; font_t1[628]=8'hdb; font_t1[629]=8'hc1; font_t1[630]=8'hfb; font_t1[631]=8'hfb; font_t1[632]=8'hff; font_t1[633]=8'hff; font_t1[634]=8'hff; font_t1[635]=8'hff;
            font_t1[636]=8'hff; font_t1[637]=8'hc1; font_t1[638]=8'hdf; font_t1[639]=8'hc3; font_t1[640]=8'hfd; font_t1[641]=8'hfd; font_t1[642]=8'hdd; font_t1[643]=8'he3; font_t1[644]=8'hff; font_t1[645]=8'hff; font_t1[646]=8'hff; font_t1[647]=8'hff;
            font_t1[648]=8'hff; font_t1[649]=8'hf3; font_t1[650]=8'hef; font_t1[651]=8'hdf; font_t1[652]=8'hc3; font_t1[653]=8'hdd; font_t1[654]=8'hdd; font_t1[655]=8'he3; font_t1[656]=8'hff; font_t1[657]=8'hff; font_t1[658]=8'hff; font_t1[659]=8'hff;
            font_t1[660]=8'hff; font_t1[661]=8'hc1; font_t1[662]=8'hfd; font_t1[663]=8'hfb; font_t1[664]=8'hf7; font_t1[665]=8'hef; font_t1[666]=8'hdf; font_t1[667]=8'hdf; font_t1[668]=8'hff; font_t1[669]=8'hff; font_t1[670]=8'hff; font_t1[671]=8'hff;
            font_t1[672]=8'hff; font_t1[673]=8'he3; font_t1[674]=8'hdd; font_t1[675]=8'hdd; font_t1[676]=8'he3; font_t1[677]=8'hdd; font_t1[678]=8'hdd; font_t1[679]=8'he3; font_t1[680]=8'hff; font_t1[681]=8'hff; font_t1[682]=8'hff; font_t1[683]=8'hff;
            font_t1[684]=8'hff; font_t1[685]=8'he3; font_t1[686]=8'hdd; font_t1[687]=8'hdd; font_t1[688]=8'he1; font_t1[689]=8'hfd; font_t1[690]=8'hfb; font_t1[691]=8'he7; font_t1[692]=8'hff; font_t1[693]=8'hff; font_t1[694]=8'hff; font_t1[695]=8'hff;
            font_t1[696]=8'hff; font_t1[697]=8'hff; font_t1[698]=8'hff; font_t1[699]=8'he7; font_t1[700]=8'he7; font_t1[701]=8'hff; font_t1[702]=8'he7; font_t1[703]=8'he7; font_t1[704]=8'hff; font_t1[705]=8'hff; font_t1[706]=8'hff; font_t1[707]=8'hff;
            font_t1[708]=8'hff; font_t1[709]=8'hff; font_t1[710]=8'hff; font_t1[711]=8'he7; font_t1[712]=8'he7; font_t1[713]=8'hff; font_t1[714]=8'he7; font_t1[715]=8'he7; font_t1[716]=8'hef; font_t1[717]=8'hdf; font_t1[718]=8'hff; font_t1[719]=8'hff;
            font_t1[720]=8'hff; font_t1[721]=8'hfb; font_t1[722]=8'hf7; font_t1[723]=8'hef; font_t1[724]=8'hdf; font_t1[725]=8'hef; font_t1[726]=8'hf7; font_t1[727]=8'hfb; font_t1[728]=8'hff; font_t1[729]=8'hff; font_t1[730]=8'hff; font_t1[731]=8'hff;
            font_t1[732]=8'hff; font_t1[733]=8'hff; font_t1[734]=8'hff; font_t1[735]=8'hc1; font_t1[736]=8'hff; font_t1[737]=8'hc1; font_t1[738]=8'hff; font_t1[739]=8'hff; font_t1[740]=8'hff; font_t1[741]=8'hff; font_t1[742]=8'hff; font_t1[743]=8'hff;
            font_t1[744]=8'hff; font_t1[745]=8'hef; font_t1[746]=8'hf7; font_t1[747]=8'hfb; font_t1[748]=8'hfd; font_t1[749]=8'hfb; font_t1[750]=8'hf7; font_t1[751]=8'hef; font_t1[752]=8'hff; font_t1[753]=8'hff; font_t1[754]=8'hff; font_t1[755]=8'hff;
            font_t1[756]=8'hff; font_t1[757]=8'he3; font_t1[758]=8'hdd; font_t1[759]=8'hfd; font_t1[760]=8'hfb; font_t1[761]=8'hf7; font_t1[762]=8'hff; font_t1[763]=8'hf7; font_t1[764]=8'hff; font_t1[765]=8'hff; font_t1[766]=8'hff; font_t1[767]=8'hff;
            font_t1[768]=8'h00; font_t1[769]=8'h1c; font_t1[770]=8'h22; font_t1[771]=8'h02; font_t1[772]=8'h1a; font_t1[773]=8'h26; font_t1[774]=8'h22; font_t1[775]=8'h1c; font_t1[776]=8'h00; font_t1[777]=8'h00; font_t1[778]=8'h00; font_t1[779]=8'h00;
            font_t1[780]=8'h00; font_t1[781]=8'h08; font_t1[782]=8'h14; font_t1[783]=8'h22; font_t1[784]=8'h22; font_t1[785]=8'h3e; font_t1[786]=8'h22; font_t1[787]=8'h22; font_t1[788]=8'h00; font_t1[789]=8'h00; font_t1[790]=8'h00; font_t1[791]=8'h00;
            font_t1[792]=8'h00; font_t1[793]=8'h3c; font_t1[794]=8'h12; font_t1[795]=8'h12; font_t1[796]=8'h1c; font_t1[797]=8'h12; font_t1[798]=8'h12; font_t1[799]=8'h3c; font_t1[800]=8'h00; font_t1[801]=8'h00; font_t1[802]=8'h00; font_t1[803]=8'h00;
            font_t1[804]=8'h00; font_t1[805]=8'h1c; font_t1[806]=8'h22; font_t1[807]=8'h20; font_t1[808]=8'h20; font_t1[809]=8'h20; font_t1[810]=8'h22; font_t1[811]=8'h1c; font_t1[812]=8'h00; font_t1[813]=8'h00; font_t1[814]=8'h00; font_t1[815]=8'h00;
            font_t1[816]=8'h00; font_t1[817]=8'h3c; font_t1[818]=8'h12; font_t1[819]=8'h12; font_t1[820]=8'h12; font_t1[821]=8'h12; font_t1[822]=8'h12; font_t1[823]=8'h3c; font_t1[824]=8'h00; font_t1[825]=8'h00; font_t1[826]=8'h00; font_t1[827]=8'h00;
            font_t1[828]=8'h00; font_t1[829]=8'h3e; font_t1[830]=8'h20; font_t1[831]=8'h20; font_t1[832]=8'h38; font_t1[833]=8'h20; font_t1[834]=8'h20; font_t1[835]=8'h3e; font_t1[836]=8'h00; font_t1[837]=8'h00; font_t1[838]=8'h00; font_t1[839]=8'h00;
            font_t1[840]=8'h00; font_t1[841]=8'h3e; font_t1[842]=8'h20; font_t1[843]=8'h20; font_t1[844]=8'h38; font_t1[845]=8'h20; font_t1[846]=8'h20; font_t1[847]=8'h20; font_t1[848]=8'h00; font_t1[849]=8'h00; font_t1[850]=8'h00; font_t1[851]=8'h00;
            font_t1[852]=8'h00; font_t1[853]=8'h1e; font_t1[854]=8'h20; font_t1[855]=8'h20; font_t1[856]=8'h26; font_t1[857]=8'h22; font_t1[858]=8'h22; font_t1[859]=8'h1e; font_t1[860]=8'h00; font_t1[861]=8'h00; font_t1[862]=8'h00; font_t1[863]=8'h00;
            font_t1[864]=8'h00; font_t1[865]=8'h22; font_t1[866]=8'h22; font_t1[867]=8'h22; font_t1[868]=8'h3e; font_t1[869]=8'h22; font_t1[870]=8'h22; font_t1[871]=8'h22; font_t1[872]=8'h00; font_t1[873]=8'h00; font_t1[874]=8'h00; font_t1[875]=8'h00;
            font_t1[876]=8'h00; font_t1[877]=8'h1c; font_t1[878]=8'h08; font_t1[879]=8'h08; font_t1[880]=8'h08; font_t1[881]=8'h08; font_t1[882]=8'h08; font_t1[883]=8'h1c; font_t1[884]=8'h00; font_t1[885]=8'h00; font_t1[886]=8'h00; font_t1[887]=8'h00;
            font_t1[888]=8'h00; font_t1[889]=8'h02; font_t1[890]=8'h02; font_t1[891]=8'h02; font_t1[892]=8'h02; font_t1[893]=8'h22; font_t1[894]=8'h22; font_t1[895]=8'h1c; font_t1[896]=8'h00; font_t1[897]=8'h00; font_t1[898]=8'h00; font_t1[899]=8'h00;
            font_t1[900]=8'h00; font_t1[901]=8'h22; font_t1[902]=8'h24; font_t1[903]=8'h28; font_t1[904]=8'h30; font_t1[905]=8'h28; font_t1[906]=8'h24; font_t1[907]=8'h22; font_t1[908]=8'h00; font_t1[909]=8'h00; font_t1[910]=8'h00; font_t1[911]=8'h00;
            font_t1[912]=8'h00; font_t1[913]=8'h20; font_t1[914]=8'h20; font_t1[915]=8'h20; font_t1[916]=8'h20; font_t1[917]=8'h20; font_t1[918]=8'h20; font_t1[919]=8'h3e; font_t1[920]=8'h00; font_t1[921]=8'h00; font_t1[922]=8'h00; font_t1[923]=8'h00;
            font_t1[924]=8'h00; font_t1[925]=8'h22; font_t1[926]=8'h36; font_t1[927]=8'h2a; font_t1[928]=8'h2a; font_t1[929]=8'h22; font_t1[930]=8'h22; font_t1[931]=8'h22; font_t1[932]=8'h00; font_t1[933]=8'h00; font_t1[934]=8'h00; font_t1[935]=8'h00;
            font_t1[936]=8'h00; font_t1[937]=8'h22; font_t1[938]=8'h22; font_t1[939]=8'h32; font_t1[940]=8'h2a; font_t1[941]=8'h26; font_t1[942]=8'h22; font_t1[943]=8'h22; font_t1[944]=8'h00; font_t1[945]=8'h00; font_t1[946]=8'h00; font_t1[947]=8'h00;
            font_t1[948]=8'h00; font_t1[949]=8'h1c; font_t1[950]=8'h22; font_t1[951]=8'h22; font_t1[952]=8'h22; font_t1[953]=8'h22; font_t1[954]=8'h22; font_t1[955]=8'h1c; font_t1[956]=8'h00; font_t1[957]=8'h00; font_t1[958]=8'h00; font_t1[959]=8'h00;
            font_t1[960]=8'h00; font_t1[961]=8'h3c; font_t1[962]=8'h22; font_t1[963]=8'h22; font_t1[964]=8'h3c; font_t1[965]=8'h20; font_t1[966]=8'h20; font_t1[967]=8'h20; font_t1[968]=8'h00; font_t1[969]=8'h00; font_t1[970]=8'h00; font_t1[971]=8'h00;
            font_t1[972]=8'h00; font_t1[973]=8'h1c; font_t1[974]=8'h22; font_t1[975]=8'h22; font_t1[976]=8'h22; font_t1[977]=8'h2a; font_t1[978]=8'h24; font_t1[979]=8'h1a; font_t1[980]=8'h00; font_t1[981]=8'h00; font_t1[982]=8'h00; font_t1[983]=8'h00;
            font_t1[984]=8'h00; font_t1[985]=8'h3c; font_t1[986]=8'h22; font_t1[987]=8'h22; font_t1[988]=8'h3c; font_t1[989]=8'h28; font_t1[990]=8'h24; font_t1[991]=8'h22; font_t1[992]=8'h00; font_t1[993]=8'h00; font_t1[994]=8'h00; font_t1[995]=8'h00;
            font_t1[996]=8'h00; font_t1[997]=8'h1c; font_t1[998]=8'h22; font_t1[999]=8'h20; font_t1[1000]=8'h1c; font_t1[1001]=8'h02; font_t1[1002]=8'h22; font_t1[1003]=8'h1c; font_t1[1004]=8'h00; font_t1[1005]=8'h00; font_t1[1006]=8'h00; font_t1[1007]=8'h00;
            font_t1[1008]=8'h00; font_t1[1009]=8'h3e; font_t1[1010]=8'h08; font_t1[1011]=8'h08; font_t1[1012]=8'h08; font_t1[1013]=8'h08; font_t1[1014]=8'h08; font_t1[1015]=8'h08; font_t1[1016]=8'h00; font_t1[1017]=8'h00; font_t1[1018]=8'h00; font_t1[1019]=8'h00;
            font_t1[1020]=8'h00; font_t1[1021]=8'h22; font_t1[1022]=8'h22; font_t1[1023]=8'h22; font_t1[1024]=8'h22; font_t1[1025]=8'h22; font_t1[1026]=8'h22; font_t1[1027]=8'h1c; font_t1[1028]=8'h00; font_t1[1029]=8'h00; font_t1[1030]=8'h00; font_t1[1031]=8'h00;
            font_t1[1032]=8'h00; font_t1[1033]=8'h22; font_t1[1034]=8'h22; font_t1[1035]=8'h22; font_t1[1036]=8'h14; font_t1[1037]=8'h14; font_t1[1038]=8'h08; font_t1[1039]=8'h08; font_t1[1040]=8'h00; font_t1[1041]=8'h00; font_t1[1042]=8'h00; font_t1[1043]=8'h00;
            font_t1[1044]=8'h00; font_t1[1045]=8'h22; font_t1[1046]=8'h22; font_t1[1047]=8'h22; font_t1[1048]=8'h22; font_t1[1049]=8'h2a; font_t1[1050]=8'h36; font_t1[1051]=8'h22; font_t1[1052]=8'h00; font_t1[1053]=8'h00; font_t1[1054]=8'h00; font_t1[1055]=8'h00;
            font_t1[1056]=8'h00; font_t1[1057]=8'h22; font_t1[1058]=8'h22; font_t1[1059]=8'h14; font_t1[1060]=8'h08; font_t1[1061]=8'h14; font_t1[1062]=8'h22; font_t1[1063]=8'h22; font_t1[1064]=8'h00; font_t1[1065]=8'h00; font_t1[1066]=8'h00; font_t1[1067]=8'h00;
            font_t1[1068]=8'h00; font_t1[1069]=8'h22; font_t1[1070]=8'h22; font_t1[1071]=8'h14; font_t1[1072]=8'h08; font_t1[1073]=8'h08; font_t1[1074]=8'h08; font_t1[1075]=8'h08; font_t1[1076]=8'h00; font_t1[1077]=8'h00; font_t1[1078]=8'h00; font_t1[1079]=8'h00;
            font_t1[1080]=8'h00; font_t1[1081]=8'h3e; font_t1[1082]=8'h02; font_t1[1083]=8'h04; font_t1[1084]=8'h08; font_t1[1085]=8'h10; font_t1[1086]=8'h20; font_t1[1087]=8'h3e; font_t1[1088]=8'h00; font_t1[1089]=8'h00; font_t1[1090]=8'h00; font_t1[1091]=8'h00;
            font_t1[1092]=8'h00; font_t1[1093]=8'h1c; font_t1[1094]=8'h10; font_t1[1095]=8'h10; font_t1[1096]=8'h10; font_t1[1097]=8'h10; font_t1[1098]=8'h10; font_t1[1099]=8'h1c; font_t1[1100]=8'h00; font_t1[1101]=8'h00; font_t1[1102]=8'h00; font_t1[1103]=8'h00;
            font_t1[1104]=8'h00; font_t1[1105]=8'h00; font_t1[1106]=8'h20; font_t1[1107]=8'h10; font_t1[1108]=8'h08; font_t1[1109]=8'h04; font_t1[1110]=8'h02; font_t1[1111]=8'h00; font_t1[1112]=8'h00; font_t1[1113]=8'h00; font_t1[1114]=8'h00; font_t1[1115]=8'h00;
            font_t1[1116]=8'h00; font_t1[1117]=8'h1c; font_t1[1118]=8'h04; font_t1[1119]=8'h04; font_t1[1120]=8'h04; font_t1[1121]=8'h04; font_t1[1122]=8'h04; font_t1[1123]=8'h1c; font_t1[1124]=8'h00; font_t1[1125]=8'h00; font_t1[1126]=8'h00; font_t1[1127]=8'h00;
            font_t1[1128]=8'h00; font_t1[1129]=8'h08; font_t1[1130]=8'h1c; font_t1[1131]=8'h2a; font_t1[1132]=8'h08; font_t1[1133]=8'h08; font_t1[1134]=8'h08; font_t1[1135]=8'h08; font_t1[1136]=8'h00; font_t1[1137]=8'h00; font_t1[1138]=8'h00; font_t1[1139]=8'h00;
            font_t1[1140]=8'h00; font_t1[1141]=8'h00; font_t1[1142]=8'h08; font_t1[1143]=8'h10; font_t1[1144]=8'h3e; font_t1[1145]=8'h10; font_t1[1146]=8'h08; font_t1[1147]=8'h00; font_t1[1148]=8'h00; font_t1[1149]=8'h00; font_t1[1150]=8'h00; font_t1[1151]=8'h00;
            font_t1[1152]=8'h00; font_t1[1153]=8'h00; font_t1[1154]=8'h00; font_t1[1155]=8'h00; font_t1[1156]=8'h00; font_t1[1157]=8'h00; font_t1[1158]=8'h00; font_t1[1159]=8'h00; font_t1[1160]=8'h00; font_t1[1161]=8'h00; font_t1[1162]=8'h00; font_t1[1163]=8'h00;
            font_t1[1164]=8'h00; font_t1[1165]=8'h08; font_t1[1166]=8'h08; font_t1[1167]=8'h08; font_t1[1168]=8'h08; font_t1[1169]=8'h08; font_t1[1170]=8'h00; font_t1[1171]=8'h08; font_t1[1172]=8'h00; font_t1[1173]=8'h00; font_t1[1174]=8'h00; font_t1[1175]=8'h00;
            font_t1[1176]=8'h00; font_t1[1177]=8'h14; font_t1[1178]=8'h14; font_t1[1179]=8'h14; font_t1[1180]=8'h00; font_t1[1181]=8'h00; font_t1[1182]=8'h00; font_t1[1183]=8'h00; font_t1[1184]=8'h00; font_t1[1185]=8'h00; font_t1[1186]=8'h00; font_t1[1187]=8'h00;
            font_t1[1188]=8'h00; font_t1[1189]=8'h14; font_t1[1190]=8'h14; font_t1[1191]=8'h3e; font_t1[1192]=8'h00; font_t1[1193]=8'h3e; font_t1[1194]=8'h14; font_t1[1195]=8'h14; font_t1[1196]=8'h00; font_t1[1197]=8'h00; font_t1[1198]=8'h00; font_t1[1199]=8'h00;
            font_t1[1200]=8'h00; font_t1[1201]=8'h08; font_t1[1202]=8'h1e; font_t1[1203]=8'h20; font_t1[1204]=8'h1c; font_t1[1205]=8'h02; font_t1[1206]=8'h3c; font_t1[1207]=8'h08; font_t1[1208]=8'h00; font_t1[1209]=8'h00; font_t1[1210]=8'h00; font_t1[1211]=8'h00;
            font_t1[1212]=8'h00; font_t1[1213]=8'h30; font_t1[1214]=8'h32; font_t1[1215]=8'h04; font_t1[1216]=8'h08; font_t1[1217]=8'h10; font_t1[1218]=8'h26; font_t1[1219]=8'h06; font_t1[1220]=8'h00; font_t1[1221]=8'h00; font_t1[1222]=8'h00; font_t1[1223]=8'h00;
            font_t1[1224]=8'h00; font_t1[1225]=8'h10; font_t1[1226]=8'h28; font_t1[1227]=8'h28; font_t1[1228]=8'h10; font_t1[1229]=8'h2a; font_t1[1230]=8'h24; font_t1[1231]=8'h1a; font_t1[1232]=8'h00; font_t1[1233]=8'h00; font_t1[1234]=8'h00; font_t1[1235]=8'h00;
            font_t1[1236]=8'h00; font_t1[1237]=8'h18; font_t1[1238]=8'h18; font_t1[1239]=8'h10; font_t1[1240]=8'h20; font_t1[1241]=8'h00; font_t1[1242]=8'h00; font_t1[1243]=8'h00; font_t1[1244]=8'h00; font_t1[1245]=8'h00; font_t1[1246]=8'h00; font_t1[1247]=8'h00;
            font_t1[1248]=8'h00; font_t1[1249]=8'h04; font_t1[1250]=8'h08; font_t1[1251]=8'h10; font_t1[1252]=8'h10; font_t1[1253]=8'h10; font_t1[1254]=8'h08; font_t1[1255]=8'h04; font_t1[1256]=8'h00; font_t1[1257]=8'h00; font_t1[1258]=8'h00; font_t1[1259]=8'h00;
            font_t1[1260]=8'h00; font_t1[1261]=8'h10; font_t1[1262]=8'h08; font_t1[1263]=8'h04; font_t1[1264]=8'h04; font_t1[1265]=8'h04; font_t1[1266]=8'h08; font_t1[1267]=8'h10; font_t1[1268]=8'h00; font_t1[1269]=8'h00; font_t1[1270]=8'h00; font_t1[1271]=8'h00;
            font_t1[1272]=8'h00; font_t1[1273]=8'h00; font_t1[1274]=8'h08; font_t1[1275]=8'h2a; font_t1[1276]=8'h1c; font_t1[1277]=8'h1c; font_t1[1278]=8'h2a; font_t1[1279]=8'h08; font_t1[1280]=8'h00; font_t1[1281]=8'h00; font_t1[1282]=8'h00; font_t1[1283]=8'h00;
            font_t1[1284]=8'h00; font_t1[1285]=8'h00; font_t1[1286]=8'h08; font_t1[1287]=8'h08; font_t1[1288]=8'h3e; font_t1[1289]=8'h08; font_t1[1290]=8'h08; font_t1[1291]=8'h00; font_t1[1292]=8'h00; font_t1[1293]=8'h00; font_t1[1294]=8'h00; font_t1[1295]=8'h00;
            font_t1[1296]=8'h00; font_t1[1297]=8'h00; font_t1[1298]=8'h00; font_t1[1299]=8'h00; font_t1[1300]=8'h00; font_t1[1301]=8'h00; font_t1[1302]=8'h18; font_t1[1303]=8'h18; font_t1[1304]=8'h10; font_t1[1305]=8'h20; font_t1[1306]=8'h00; font_t1[1307]=8'h00;
            font_t1[1308]=8'h00; font_t1[1309]=8'h00; font_t1[1310]=8'h00; font_t1[1311]=8'h00; font_t1[1312]=8'h3e; font_t1[1313]=8'h00; font_t1[1314]=8'h00; font_t1[1315]=8'h00; font_t1[1316]=8'h00; font_t1[1317]=8'h00; font_t1[1318]=8'h00; font_t1[1319]=8'h00;
            font_t1[1320]=8'h00; font_t1[1321]=8'h00; font_t1[1322]=8'h00; font_t1[1323]=8'h00; font_t1[1324]=8'h00; font_t1[1325]=8'h00; font_t1[1326]=8'h18; font_t1[1327]=8'h18; font_t1[1328]=8'h00; font_t1[1329]=8'h00; font_t1[1330]=8'h00; font_t1[1331]=8'h00;
            font_t1[1332]=8'h00; font_t1[1333]=8'h00; font_t1[1334]=8'h02; font_t1[1335]=8'h04; font_t1[1336]=8'h08; font_t1[1337]=8'h10; font_t1[1338]=8'h20; font_t1[1339]=8'h00; font_t1[1340]=8'h00; font_t1[1341]=8'h00; font_t1[1342]=8'h00; font_t1[1343]=8'h00;
            font_t1[1344]=8'h00; font_t1[1345]=8'h1c; font_t1[1346]=8'h22; font_t1[1347]=8'h26; font_t1[1348]=8'h2a; font_t1[1349]=8'h32; font_t1[1350]=8'h22; font_t1[1351]=8'h1c; font_t1[1352]=8'h00; font_t1[1353]=8'h00; font_t1[1354]=8'h00; font_t1[1355]=8'h00;
            font_t1[1356]=8'h00; font_t1[1357]=8'h08; font_t1[1358]=8'h18; font_t1[1359]=8'h08; font_t1[1360]=8'h08; font_t1[1361]=8'h08; font_t1[1362]=8'h08; font_t1[1363]=8'h1c; font_t1[1364]=8'h00; font_t1[1365]=8'h00; font_t1[1366]=8'h00; font_t1[1367]=8'h00;
            font_t1[1368]=8'h00; font_t1[1369]=8'h1c; font_t1[1370]=8'h22; font_t1[1371]=8'h02; font_t1[1372]=8'h1c; font_t1[1373]=8'h20; font_t1[1374]=8'h20; font_t1[1375]=8'h3e; font_t1[1376]=8'h00; font_t1[1377]=8'h00; font_t1[1378]=8'h00; font_t1[1379]=8'h00;
            font_t1[1380]=8'h00; font_t1[1381]=8'h1c; font_t1[1382]=8'h22; font_t1[1383]=8'h02; font_t1[1384]=8'h0c; font_t1[1385]=8'h02; font_t1[1386]=8'h22; font_t1[1387]=8'h1c; font_t1[1388]=8'h00; font_t1[1389]=8'h00; font_t1[1390]=8'h00; font_t1[1391]=8'h00;
            font_t1[1392]=8'h00; font_t1[1393]=8'h04; font_t1[1394]=8'h0c; font_t1[1395]=8'h14; font_t1[1396]=8'h24; font_t1[1397]=8'h3e; font_t1[1398]=8'h04; font_t1[1399]=8'h04; font_t1[1400]=8'h00; font_t1[1401]=8'h00; font_t1[1402]=8'h00; font_t1[1403]=8'h00;
            font_t1[1404]=8'h00; font_t1[1405]=8'h3e; font_t1[1406]=8'h20; font_t1[1407]=8'h3c; font_t1[1408]=8'h02; font_t1[1409]=8'h02; font_t1[1410]=8'h22; font_t1[1411]=8'h1c; font_t1[1412]=8'h00; font_t1[1413]=8'h00; font_t1[1414]=8'h00; font_t1[1415]=8'h00;
            font_t1[1416]=8'h00; font_t1[1417]=8'h0c; font_t1[1418]=8'h10; font_t1[1419]=8'h20; font_t1[1420]=8'h3c; font_t1[1421]=8'h22; font_t1[1422]=8'h22; font_t1[1423]=8'h1c; font_t1[1424]=8'h00; font_t1[1425]=8'h00; font_t1[1426]=8'h00; font_t1[1427]=8'h00;
            font_t1[1428]=8'h00; font_t1[1429]=8'h3e; font_t1[1430]=8'h02; font_t1[1431]=8'h04; font_t1[1432]=8'h08; font_t1[1433]=8'h10; font_t1[1434]=8'h20; font_t1[1435]=8'h20; font_t1[1436]=8'h00; font_t1[1437]=8'h00; font_t1[1438]=8'h00; font_t1[1439]=8'h00;
            font_t1[1440]=8'h00; font_t1[1441]=8'h1c; font_t1[1442]=8'h22; font_t1[1443]=8'h22; font_t1[1444]=8'h1c; font_t1[1445]=8'h22; font_t1[1446]=8'h22; font_t1[1447]=8'h1c; font_t1[1448]=8'h00; font_t1[1449]=8'h00; font_t1[1450]=8'h00; font_t1[1451]=8'h00;
            font_t1[1452]=8'h00; font_t1[1453]=8'h1c; font_t1[1454]=8'h22; font_t1[1455]=8'h22; font_t1[1456]=8'h1e; font_t1[1457]=8'h02; font_t1[1458]=8'h04; font_t1[1459]=8'h18; font_t1[1460]=8'h00; font_t1[1461]=8'h00; font_t1[1462]=8'h00; font_t1[1463]=8'h00;
            font_t1[1464]=8'h00; font_t1[1465]=8'h00; font_t1[1466]=8'h00; font_t1[1467]=8'h18; font_t1[1468]=8'h18; font_t1[1469]=8'h00; font_t1[1470]=8'h18; font_t1[1471]=8'h18; font_t1[1472]=8'h00; font_t1[1473]=8'h00; font_t1[1474]=8'h00; font_t1[1475]=8'h00;
            font_t1[1476]=8'h00; font_t1[1477]=8'h00; font_t1[1478]=8'h00; font_t1[1479]=8'h18; font_t1[1480]=8'h18; font_t1[1481]=8'h00; font_t1[1482]=8'h18; font_t1[1483]=8'h18; font_t1[1484]=8'h10; font_t1[1485]=8'h20; font_t1[1486]=8'h00; font_t1[1487]=8'h00;
            font_t1[1488]=8'h00; font_t1[1489]=8'h04; font_t1[1490]=8'h08; font_t1[1491]=8'h10; font_t1[1492]=8'h20; font_t1[1493]=8'h10; font_t1[1494]=8'h08; font_t1[1495]=8'h04; font_t1[1496]=8'h00; font_t1[1497]=8'h00; font_t1[1498]=8'h00; font_t1[1499]=8'h00;
            font_t1[1500]=8'h00; font_t1[1501]=8'h00; font_t1[1502]=8'h00; font_t1[1503]=8'h3e; font_t1[1504]=8'h00; font_t1[1505]=8'h3e; font_t1[1506]=8'h00; font_t1[1507]=8'h00; font_t1[1508]=8'h00; font_t1[1509]=8'h00; font_t1[1510]=8'h00; font_t1[1511]=8'h00;
            font_t1[1512]=8'h00; font_t1[1513]=8'h10; font_t1[1514]=8'h08; font_t1[1515]=8'h04; font_t1[1516]=8'h02; font_t1[1517]=8'h04; font_t1[1518]=8'h08; font_t1[1519]=8'h10; font_t1[1520]=8'h00; font_t1[1521]=8'h00; font_t1[1522]=8'h00; font_t1[1523]=8'h00;
            font_t1[1524]=8'h00; font_t1[1525]=8'h1c; font_t1[1526]=8'h22; font_t1[1527]=8'h02; font_t1[1528]=8'h04; font_t1[1529]=8'h08; font_t1[1530]=8'h00; font_t1[1531]=8'h08; font_t1[1532]=8'h00; font_t1[1533]=8'h00; font_t1[1534]=8'h00; font_t1[1535]=8'h00;
            // END FONT_T1
        end
    end else begin : g_not_t1
        assign fd1 = 8'h00;
    end
endgenerate

// next-state
reg       n_nA_G, n_CSS, n_CSSa, n_CSSb, n_nA_S, n_hbo, n_burst;
reg [2:0] n_GM;
reg [3:0] n_row, n_vram_bit;
reg [7:0] n_g, n_sg;
reg [3:0] n_sfg, n_sbg, n_fg, n_bg, n_cg, n_border, n_bcol;
reg [1:0] n_rm;
reg [5:0] n_vidx, n_vrem;
reg [6:0] n_lb, n_rb;
reg [9:0] n_beam;
reg [3:0] n_h_rem, n_h_half, n_h_c0, n_h_c1;
reg [9:0] n_h_idx;
// line buffer write, line hand-over
reg       we;
reg [9:0] widx;
reg [3:0] wcol;
reg       handover;
reg [1:0] ho_kind;
reg       ho_burst;
// temporaries
reg [3:0] c0, c1, w;
reg       inv, nas, ext, mode_chg;
wire      m_ag  = ag & ~d_soft;
wire [2:0] m_gm = gm & {3{~d_soft}};
wire      m_css = css & ~d_soft;
reg [3:0] nbp;

always @* begin
    n_nA_G = nA_G; n_CSS = CSS; n_CSSa = CSSa; n_CSSb = CSSb; n_nA_S = nA_S;
    n_hbo = have_border_only; n_burst = burst_r; n_GM = GM; n_row = row;
    n_vram_bit = vram_bit; n_g = vram_g_data; n_sg = vram_sg_data;
    n_sfg = s_fg_colour; n_sbg = s_bg_colour; n_fg = fg_colour; n_bg = bg_colour;
    n_cg = cg_colours; n_border = border_colour; n_bcol = bcol; n_rm = render_mode;
    n_vidx = vram_index; n_vrem = vram_remaining;
    n_lb = lborder_remaining; n_rb = rborder_remaining; n_beam = beam_pos;
    n_h_rem = h_rem; n_h_half = h_half; n_h_c0 = h_c0; n_h_c1 = h_c1; n_h_idx = h_idx;
    we = 1'b0; widx = h_idx; wcol = h_c0;
    handover = 1'b0; ho_kind = L_BLANK; ho_burst = 1'b0;
    c0 = BLACK; c1 = BLACK; w = 4'd2; inv = 1'b0; nas = 1'b0; ext = 1'b0;
    nbp = beam_pos[3:0] + 4'd2;

    // 1. Next pixel of a chunk already rendered (pixel index g-1; at an HS
    //    fall that is index 911 of the line just ended).
    if (h_rem != 4'd0) begin
        we = 1'b1;
        widx = h_idx;
        wcol = h_rem <= h_half ? h_c1 : h_c0;
        n_h_rem = h_rem - 4'd1;
        n_h_idx = h_idx + 10'd1;
    end

    // 2. Events
    if (d_vfall) begin                                  // do_hs_fall()
        handover = 1'b1;
        ho_burst = burst_r;
        if (ended_active) begin
            n_hbo = 1'b0;
            n_row = row == 4'd11 ? 4'd0 : row + 4'd1;
            n_beam = 10'd134;
            ho_kind = L_ACTIVE;
        end else begin
            if (!have_border_only) begin
                n_bcol = border_colour;
                n_hbo = 1'b1;
            end
            ho_kind = L_BORDER;
        end
        n_vidx = 6'd0;
        n_vram_bit = 4'd0;
        n_lb = 7'd120;
        n_vrem = is32 ? 6'd32 : 6'd16;
        n_rb = 7'd112;
        n_burst = !(nA_G && CSSa && GM[0]);
        if (d_scan == 9'd38) n_row = 4'd0;
        n_h_rem = 4'd0;                                 // drop pixels >= 912
    end
    if (d_pfall) begin                                  // vdg_pal_hs_fall()
        handover = 1'b1;
        ho_kind = L_BLANK;
        ho_burst = 1'b0;
    end

    // 3. render_scanline() up to g: the chunk starting at g-1, if any
    if (r_active && beam_pos == d_pos - 10'd1 &&
        (lborder_remaining != 7'd0 || vram_remaining != 6'd0 ||
         rborder_remaining != 7'd0 || beam_pos < 10'd878)) begin
        if (lborder_remaining != 7'd0) begin
            c0 = border_colour; c1 = border_colour;
            if (nbp == 4'd0) n_CSSa = CSS;
            n_lb = lborder_remaining - 7'd2;
        end else if (vram_remaining != 6'd0) begin
            if (vram_bit == 4'd0) begin
                // byte boundary
                n_vidx = vram_index + 6'd1;
                n_g = vd[7:0];
                n_vram_bit = 4'd8;
                nas = vd[7];
                ext = vd[8];
                n_nA_S = nas;
                n_CSSb = CSSa;
                n_CSSa = CSS;
                n_cg = n_CSSb ? WHITE : GREEN;
                if (!nA_G && !nas) begin
                    if (T1 != 0) begin
                        inv = (ext || vd[6]) ^ inverse_text;
                        n_g = fd1;
                    end else begin
                        inv = vd[6];
                        if (!ext) n_g = fd;
                    end
                    if (inv) n_g = ~n_g;
                end
                if (!nA_G && nas) begin
                    n_sg = n_g;
                    if (T1 != 0 || !ext) begin
                        if (row < 4'd6) n_sg = n_sg >> 2;
                        n_sfg = {1'b0, n_g[6:4]};
                    end else begin
                        if (row < 4'd4)      n_sg = n_sg >> 4;
                        else if (row < 4'd8) n_sg = n_sg >> 2;
                        n_sfg = n_cg + {2'b00, n_g[7:6]};
                    end
                    n_sbg = BLACK;
                    n_sg = {{4{n_sg[1]}}, {4{n_sg[0]}}};
                end
                if (!nA_G) begin
                    n_rm = nas ? RM_SG : RM_RG;
                    n_fg = n_CSSb ? BRIGHT : GREEN;
                    n_bg = n_CSSb ? DORANGE : DGREEN;
                end else begin
                    n_rm = GM[0] ? RM_RG : RM_CG;
                    n_fg = n_CSSb ? WHITE : GREEN;
                    n_bg = n_CSSb ? BLACK : DGREEN;
                end
            end
            case (n_rm)
                RM_CG: begin
                    c0 = n_cg + {2'b00, n_g[7:6]};
                    c1 = c0;
                end
                RM_RG: begin
                    c0 = n_g[7] ? n_fg : n_bg;
                    c1 = n_g[6] ? n_fg : n_bg;
                end
                default: begin
                    c0 = n_sg[7] ? n_sfg : n_sbg;
                    c1 = n_sg[6] ? n_sfg : n_sbg;
                end
            endcase
            w = is32 ? 4'd4 : 4'd8;
            n_vram_bit = n_vram_bit - 4'd2;
            if (n_vram_bit == 4'd0) n_vrem = vram_remaining - 6'd1;
            n_g = {n_g[5:0], 2'b00};
            n_sg = {n_sg[5:0], 2'b00};
        end else if (rborder_remaining != 7'd0) begin
            if (beam_pos == 10'd766) n_CSSb = CSSa;
            n_border = nA_G ? cg_colours
                     : text_border ? (n_CSSb ? BRIGHT : GREEN) : BLACK;
            c0 = n_border; c1 = n_border;
            if (nbp == 4'd0) n_CSSa = CSS;
            n_rb = rborder_remaining - 7'd2;
        end
        // else: fill to VDG_RIGHT_BORDER_END with black (c0 = c1 = BLACK)
        n_beam = beam_pos + {6'd0, w};
        we = 1'b1;
        widx = beam_pos;
        wcol = c0;
        n_h_rem = w - 4'd1;
        n_h_half = {1'b0, w[3:1]};
        n_h_c0 = c0;
        n_h_c1 = c1;
        n_h_idx = beam_pos + 10'd1;
    end

    // 4. mc6847_set_mode() for a mode change at g (soft reset: set_mode(0))
    mode_chg = {m_ag, m_gm, m_css} != {nA_G, GM, CSS};
    if (mode_chg) begin
        n_GM = m_gm;
        n_CSS = m_css;
        if (!m_ag) begin
            if (nA_G) begin
                n_row = 4'd0;           // row preset
                n_rm = RM_RG;
                if (n_nA_S) begin
                    n_g = 8'h3f;
                    n_fg = GREEN;
                    n_bg = DGREEN;
                end else begin
                    n_fg = n_CSSb ? BRIGHT : GREEN;
                    n_bg = n_CSSb ? DORANGE : DGREEN;
                end
            end
            n_border = ((T1 != 0) && !m_gm[1] && m_gm[2]) ? (n_CSSb ? BRIGHT : GREEN) : BLACK;
        end else begin
            if (!nA_G) begin
                n_border = n_cg;
                n_fg = n_CSSb ? WHITE : GREEN;
                n_bg = n_CSSb ? BLACK : DGREEN;
            end
            n_rm = m_gm[0] ? RM_RG : RM_CG;
        end
        n_nA_G = m_ag;
    end

    // 5. D32Next: rest of mc6847_reset() at g (pixel_data memset: bcol, tail0)
    if (d_soft) begin
        n_beam = 10'd134; n_row = 4'd0; n_vidx = 6'd0; n_vram_bit = 4'd0;
        n_lb = 7'd120; n_vrem = 6'd32; n_rb = 7'd112; n_h_rem = 4'd0;
    end
end

always @(posedge clk) begin
    if (reset) begin
        // state after allocate + finish + mc6847_reset() (set_mode(0))
        nA_G <= 1'b0; CSS <= 1'b0; CSSa <= 1'b0; CSSb <= 1'b0; nA_S <= 1'b0;
        have_border_only <= 1'b0; burst_r <= 1'b0; GM <= 3'd0; row <= 4'd0;
        vram_bit <= 4'd0; vram_g_data <= 8'd0; vram_sg_data <= 8'd0;
        s_fg_colour <= GREEN; s_bg_colour <= GREEN; fg_colour <= GREEN;
        bg_colour <= GREEN; cg_colours <= GREEN; border_colour <= BLACK;
        bcol <= GREEN; render_mode <= RM_SG; vram_index <= 6'd0;
        vram_remaining <= 6'd32; lborder_remaining <= 7'd120;
        rborder_remaining <= 7'd112; beam_pos <= 10'd134;
        h_rem <= 4'd0; h_half <= 4'd0; h_c0 <= GREEN; h_c1 <= GREEN; h_idx <= 10'd0;
    end else if (ce) begin
        nA_G <= n_nA_G; CSS <= n_CSS; CSSa <= n_CSSa; CSSb <= n_CSSb; nA_S <= n_nA_S;
        have_border_only <= n_hbo; burst_r <= n_burst; GM <= n_GM; row <= n_row;
        vram_bit <= n_vram_bit; vram_g_data <= n_g; vram_sg_data <= n_sg;
        s_fg_colour <= n_sfg; s_bg_colour <= n_sbg; fg_colour <= n_fg;
        bg_colour <= n_bg; cg_colours <= n_cg; border_colour <= n_border;
        bcol <= d_soft ? GREEN : n_bcol; render_mode <= n_rm; vram_index <= n_vidx;
        vram_remaining <= n_vrem; lborder_remaining <= n_lb;
        rborder_remaining <= n_rb; beam_pos <= n_beam;
        h_rem <= n_h_rem; h_half <= n_h_half; h_c0 <= n_h_c0; h_c1 <= n_h_c1; h_idx <= n_h_idx;
    end
    if (sn_sh) {nA_G, CSS, CSSa, CSSb, nA_S, have_border_only, burst_r, GM, row, vram_bit, vram_g_data,
                vram_sg_data, s_fg_colour, s_bg_colour, fg_colour, bg_colour, cg_colours, border_colour,
                bcol, render_mode, vram_index, vram_remaining, lborder_remaining, rborder_remaining,
                beam_pos, h_rem, h_half, h_c0, h_c1, h_idx, sn_q[2]}
            <= {sn_q[1], nA_G, CSS, CSSa, CSSb, nA_S, have_border_only, burst_r, GM, row, vram_bit, vram_g_data,
                vram_sg_data, s_fg_colour, s_bg_colour, fg_colour, bg_colour, cg_colours, border_colour,
                bcol, render_mode, vram_index, vram_remaining, lborder_remaining, rborder_remaining,
                beam_pos, h_rem, h_half, h_c0, h_c1, h_idx};
end

// ---------------------------------------------------------------------------
// Line buffer and output.  pixel_data[0..133] is never written by XRoar
// (always VDG_GREEN after reset); [134..877] is the rendered line or the
// border memset; [878..911] is only written by rendering that overruns the
// right border and otherwise keeps stale data, hence the separate `tail`.
// Index i of a line is read at render tick T+i and the next line's index i
// is written at T+i+1, so one buffer suffices.

reg [3:0] lbuf [0:743];
reg [135:0] tail;        // 34 x 4 (flat, for the snapshot chain): index i at [4i +: 4]
reg [3:0] lb_rd;
// SNAP-SKIP: lbuf lb_rd (the active part of a line: not built or shown in the snap-safe window)
reg       o_on, o_new, o_burst, o_frame, fs_pend;
reg       tail0, o_tail0;   // tail is all GREEN (soft reset memset) / for the output line
reg [1:0] o_kind;
reg [3:0] o_bcol;
reg [9:0] o_i;
wire [9:0] o_i_n  = handover ? 10'd0 : o_i + 10'd1;
wire [9:0] lb_wa  = widx - 10'd134;
wire [9:0] lb_ra  = o_i_n - 10'd134;
wire [5:0] t_wa   = widx[5:0] - 6'd46;     // (widx - 878) mod 64
wire [5:0] t_ra   = o_i[5:0] - 6'd46;
wire       t_we   = we && widx >= 10'd878 && widx < 10'd912;

always @(posedge clk) begin
    if (ce) begin
        if (we && widx >= 10'd134 && widx < 10'd878) lbuf[lb_wa] <= wcol;
        if (o_i_n >= 10'd134 && o_i_n < 10'd878) lb_rd <= lbuf[lb_ra];
    end
end
assign vb = !active && !r_active && !ended_active && o_kind != L_ACTIVE;

always @(posedge clk) begin
    if (reset) begin
        tail <= {34{GREEN}};
        tail0 <= 1'b0; o_tail0 <= 1'b0;
        o_on <= 1'b0; o_new <= 1'b0; o_burst <= 1'b0; o_frame <= 1'b0;
        fs_pend <= 1'b0; o_kind <= L_BLANK; o_bcol <= GREEN; o_i <= 10'd0;
        pixel <= GREEN; pix_valid <= 1'b0; line_start <= 1'b0;
        frame_start <= 1'b0; burst <= 1'b0; pix_blank <= 1'b1;
    end else if (ce) begin
        if (t_we) begin
            if (tail0) tail <= {34{GREEN}};
            for (m = 0; m < 34; m = m + 1)   // (a loop: a variable part-select write can't share the chain's concatenation in yosys)
                if (t_wa == m[5:0]) tail[m*4 +: 4] <= wcol;
        end
        tail0 <= d_soft | (tail0 & ~t_we);
        // stage 1: index for render tick g
        o_i <= o_i_n;
        o_new <= handover;
        if (handover) begin
            o_on <= 1'b1;
            o_kind <= ho_kind;
            o_bcol <= n_bcol;
            o_tail0 <= tail0 & ~t_we;
            o_burst <= ho_burst;
            o_frame <= fs_pend;
            fs_pend <= d_vfall && d_scan == 9'd0;
        end
        // stage 2: output
        pix_valid <= o_on;
        line_start <= o_new;
        frame_start <= o_new && o_frame;
        burst <= o_burst;
        pix_blank <= o_kind == L_BLANK || o_i < 10'd134 || o_i >= 10'd878;
        pixel <= o_kind == L_BLANK ? BLACK
               : o_i < 10'd134 ? GREEN
               : o_i >= 10'd878 ? (o_tail0 ? GREEN : tail[{t_ra, 2'b00} +: 4])
               : o_kind == L_BORDER ? o_bcol : lb_rd;
    end
    if (sn_sh) {tail, tail0, o_tail0, o_on, o_new, o_burst, o_frame, fs_pend, o_kind, o_bcol, o_i,
                pixel, pix_valid, line_start, frame_start, burst, pix_blank, sn_q[3]}
            <= {sn_q[2], tail, tail0, o_tail0, o_on, o_new, o_burst, o_frame, fs_pend, o_kind, o_bcol, o_i,
                pixel, pix_valid, line_start, frame_start, burst, pix_blank};
end
assign sn_o = sn_q[3];

initial begin
    // BEGIN FONT (font_6847[] bits 5..1, generated by sim/vdg/mkfont.py)
        font[0]=5'h00; font[1]=5'h00; font[2]=5'h00; font[3]=5'h0e; font[4]=5'h11; font[5]=5'h01; font[6]=5'h0d; font[7]=5'h15; font[8]=5'h15; font[9]=5'h0e; font[10]=5'h00; font[11]=5'h00;
        font[12]=5'h00; font[13]=5'h00; font[14]=5'h00; font[15]=5'h04; font[16]=5'h0a; font[17]=5'h11; font[18]=5'h11; font[19]=5'h1f; font[20]=5'h11; font[21]=5'h11; font[22]=5'h00; font[23]=5'h00;
        font[24]=5'h00; font[25]=5'h00; font[26]=5'h00; font[27]=5'h1e; font[28]=5'h09; font[29]=5'h09; font[30]=5'h0e; font[31]=5'h09; font[32]=5'h09; font[33]=5'h1e; font[34]=5'h00; font[35]=5'h00;
        font[36]=5'h00; font[37]=5'h00; font[38]=5'h00; font[39]=5'h0e; font[40]=5'h11; font[41]=5'h10; font[42]=5'h10; font[43]=5'h10; font[44]=5'h11; font[45]=5'h0e; font[46]=5'h00; font[47]=5'h00;
        font[48]=5'h00; font[49]=5'h00; font[50]=5'h00; font[51]=5'h1e; font[52]=5'h09; font[53]=5'h09; font[54]=5'h09; font[55]=5'h09; font[56]=5'h09; font[57]=5'h1e; font[58]=5'h00; font[59]=5'h00;
        font[60]=5'h00; font[61]=5'h00; font[62]=5'h00; font[63]=5'h1f; font[64]=5'h10; font[65]=5'h10; font[66]=5'h1e; font[67]=5'h10; font[68]=5'h10; font[69]=5'h1f; font[70]=5'h00; font[71]=5'h00;
        font[72]=5'h00; font[73]=5'h00; font[74]=5'h00; font[75]=5'h1f; font[76]=5'h10; font[77]=5'h10; font[78]=5'h1e; font[79]=5'h10; font[80]=5'h10; font[81]=5'h10; font[82]=5'h00; font[83]=5'h00;
        font[84]=5'h00; font[85]=5'h00; font[86]=5'h00; font[87]=5'h0f; font[88]=5'h10; font[89]=5'h10; font[90]=5'h13; font[91]=5'h11; font[92]=5'h11; font[93]=5'h0f; font[94]=5'h00; font[95]=5'h00;
        font[96]=5'h00; font[97]=5'h00; font[98]=5'h00; font[99]=5'h11; font[100]=5'h11; font[101]=5'h11; font[102]=5'h1f; font[103]=5'h11; font[104]=5'h11; font[105]=5'h11; font[106]=5'h00; font[107]=5'h00;
        font[108]=5'h00; font[109]=5'h00; font[110]=5'h00; font[111]=5'h0e; font[112]=5'h04; font[113]=5'h04; font[114]=5'h04; font[115]=5'h04; font[116]=5'h04; font[117]=5'h0e; font[118]=5'h00; font[119]=5'h00;
        font[120]=5'h00; font[121]=5'h00; font[122]=5'h00; font[123]=5'h01; font[124]=5'h01; font[125]=5'h01; font[126]=5'h01; font[127]=5'h11; font[128]=5'h11; font[129]=5'h0e; font[130]=5'h00; font[131]=5'h00;
        font[132]=5'h00; font[133]=5'h00; font[134]=5'h00; font[135]=5'h11; font[136]=5'h12; font[137]=5'h14; font[138]=5'h18; font[139]=5'h14; font[140]=5'h12; font[141]=5'h11; font[142]=5'h00; font[143]=5'h00;
        font[144]=5'h00; font[145]=5'h00; font[146]=5'h00; font[147]=5'h10; font[148]=5'h10; font[149]=5'h10; font[150]=5'h10; font[151]=5'h10; font[152]=5'h10; font[153]=5'h1f; font[154]=5'h00; font[155]=5'h00;
        font[156]=5'h00; font[157]=5'h00; font[158]=5'h00; font[159]=5'h11; font[160]=5'h1b; font[161]=5'h15; font[162]=5'h15; font[163]=5'h11; font[164]=5'h11; font[165]=5'h11; font[166]=5'h00; font[167]=5'h00;
        font[168]=5'h00; font[169]=5'h00; font[170]=5'h00; font[171]=5'h11; font[172]=5'h19; font[173]=5'h15; font[174]=5'h13; font[175]=5'h11; font[176]=5'h11; font[177]=5'h11; font[178]=5'h00; font[179]=5'h00;
        font[180]=5'h00; font[181]=5'h00; font[182]=5'h00; font[183]=5'h1f; font[184]=5'h11; font[185]=5'h11; font[186]=5'h11; font[187]=5'h11; font[188]=5'h11; font[189]=5'h1f; font[190]=5'h00; font[191]=5'h00;
        font[192]=5'h00; font[193]=5'h00; font[194]=5'h00; font[195]=5'h1e; font[196]=5'h11; font[197]=5'h11; font[198]=5'h1e; font[199]=5'h10; font[200]=5'h10; font[201]=5'h10; font[202]=5'h00; font[203]=5'h00;
        font[204]=5'h00; font[205]=5'h00; font[206]=5'h00; font[207]=5'h0e; font[208]=5'h11; font[209]=5'h11; font[210]=5'h11; font[211]=5'h15; font[212]=5'h12; font[213]=5'h0d; font[214]=5'h00; font[215]=5'h00;
        font[216]=5'h00; font[217]=5'h00; font[218]=5'h00; font[219]=5'h1e; font[220]=5'h11; font[221]=5'h11; font[222]=5'h1e; font[223]=5'h14; font[224]=5'h12; font[225]=5'h11; font[226]=5'h00; font[227]=5'h00;
        font[228]=5'h00; font[229]=5'h00; font[230]=5'h00; font[231]=5'h0e; font[232]=5'h11; font[233]=5'h08; font[234]=5'h04; font[235]=5'h02; font[236]=5'h11; font[237]=5'h0e; font[238]=5'h00; font[239]=5'h00;
        font[240]=5'h00; font[241]=5'h00; font[242]=5'h00; font[243]=5'h1f; font[244]=5'h04; font[245]=5'h04; font[246]=5'h04; font[247]=5'h04; font[248]=5'h04; font[249]=5'h04; font[250]=5'h00; font[251]=5'h00;
        font[252]=5'h00; font[253]=5'h00; font[254]=5'h00; font[255]=5'h11; font[256]=5'h11; font[257]=5'h11; font[258]=5'h11; font[259]=5'h11; font[260]=5'h11; font[261]=5'h0e; font[262]=5'h00; font[263]=5'h00;
        font[264]=5'h00; font[265]=5'h00; font[266]=5'h00; font[267]=5'h11; font[268]=5'h11; font[269]=5'h11; font[270]=5'h0a; font[271]=5'h0a; font[272]=5'h04; font[273]=5'h04; font[274]=5'h00; font[275]=5'h00;
        font[276]=5'h00; font[277]=5'h00; font[278]=5'h00; font[279]=5'h11; font[280]=5'h11; font[281]=5'h11; font[282]=5'h15; font[283]=5'h15; font[284]=5'h1b; font[285]=5'h11; font[286]=5'h00; font[287]=5'h00;
        font[288]=5'h00; font[289]=5'h00; font[290]=5'h00; font[291]=5'h11; font[292]=5'h11; font[293]=5'h0a; font[294]=5'h04; font[295]=5'h0a; font[296]=5'h11; font[297]=5'h11; font[298]=5'h00; font[299]=5'h00;
        font[300]=5'h00; font[301]=5'h00; font[302]=5'h00; font[303]=5'h11; font[304]=5'h11; font[305]=5'h0a; font[306]=5'h04; font[307]=5'h04; font[308]=5'h04; font[309]=5'h04; font[310]=5'h00; font[311]=5'h00;
        font[312]=5'h00; font[313]=5'h00; font[314]=5'h00; font[315]=5'h1f; font[316]=5'h01; font[317]=5'h02; font[318]=5'h04; font[319]=5'h08; font[320]=5'h10; font[321]=5'h1f; font[322]=5'h00; font[323]=5'h00;
        font[324]=5'h00; font[325]=5'h00; font[326]=5'h00; font[327]=5'h1c; font[328]=5'h10; font[329]=5'h10; font[330]=5'h10; font[331]=5'h10; font[332]=5'h10; font[333]=5'h1c; font[334]=5'h00; font[335]=5'h00;
        font[336]=5'h00; font[337]=5'h00; font[338]=5'h00; font[339]=5'h10; font[340]=5'h10; font[341]=5'h08; font[342]=5'h04; font[343]=5'h02; font[344]=5'h01; font[345]=5'h01; font[346]=5'h00; font[347]=5'h00;
        font[348]=5'h00; font[349]=5'h00; font[350]=5'h00; font[351]=5'h07; font[352]=5'h01; font[353]=5'h01; font[354]=5'h01; font[355]=5'h01; font[356]=5'h01; font[357]=5'h07; font[358]=5'h00; font[359]=5'h00;
        font[360]=5'h00; font[361]=5'h00; font[362]=5'h00; font[363]=5'h04; font[364]=5'h0e; font[365]=5'h15; font[366]=5'h04; font[367]=5'h04; font[368]=5'h04; font[369]=5'h04; font[370]=5'h00; font[371]=5'h00;
        font[372]=5'h00; font[373]=5'h00; font[374]=5'h00; font[375]=5'h00; font[376]=5'h04; font[377]=5'h08; font[378]=5'h1f; font[379]=5'h08; font[380]=5'h04; font[381]=5'h00; font[382]=5'h00; font[383]=5'h00;
        font[384]=5'h00; font[385]=5'h00; font[386]=5'h00; font[387]=5'h00; font[388]=5'h00; font[389]=5'h00; font[390]=5'h00; font[391]=5'h00; font[392]=5'h00; font[393]=5'h00; font[394]=5'h00; font[395]=5'h00;
        font[396]=5'h00; font[397]=5'h00; font[398]=5'h00; font[399]=5'h04; font[400]=5'h04; font[401]=5'h04; font[402]=5'h04; font[403]=5'h04; font[404]=5'h00; font[405]=5'h04; font[406]=5'h00; font[407]=5'h00;
        font[408]=5'h00; font[409]=5'h00; font[410]=5'h00; font[411]=5'h0a; font[412]=5'h0a; font[413]=5'h0a; font[414]=5'h00; font[415]=5'h00; font[416]=5'h00; font[417]=5'h00; font[418]=5'h00; font[419]=5'h00;
        font[420]=5'h00; font[421]=5'h00; font[422]=5'h00; font[423]=5'h0a; font[424]=5'h0a; font[425]=5'h1b; font[426]=5'h00; font[427]=5'h1b; font[428]=5'h0a; font[429]=5'h0a; font[430]=5'h00; font[431]=5'h00;
        font[432]=5'h00; font[433]=5'h00; font[434]=5'h00; font[435]=5'h04; font[436]=5'h0f; font[437]=5'h10; font[438]=5'h0e; font[439]=5'h01; font[440]=5'h1e; font[441]=5'h04; font[442]=5'h00; font[443]=5'h00;
        font[444]=5'h00; font[445]=5'h00; font[446]=5'h00; font[447]=5'h19; font[448]=5'h19; font[449]=5'h02; font[450]=5'h04; font[451]=5'h08; font[452]=5'h13; font[453]=5'h13; font[454]=5'h00; font[455]=5'h00;
        font[456]=5'h00; font[457]=5'h00; font[458]=5'h00; font[459]=5'h08; font[460]=5'h14; font[461]=5'h14; font[462]=5'h08; font[463]=5'h15; font[464]=5'h12; font[465]=5'h0d; font[466]=5'h00; font[467]=5'h00;
        font[468]=5'h00; font[469]=5'h00; font[470]=5'h00; font[471]=5'h0c; font[472]=5'h0c; font[473]=5'h0c; font[474]=5'h00; font[475]=5'h00; font[476]=5'h00; font[477]=5'h00; font[478]=5'h00; font[479]=5'h00;
        font[480]=5'h00; font[481]=5'h00; font[482]=5'h00; font[483]=5'h04; font[484]=5'h08; font[485]=5'h10; font[486]=5'h10; font[487]=5'h10; font[488]=5'h08; font[489]=5'h04; font[490]=5'h00; font[491]=5'h00;
        font[492]=5'h00; font[493]=5'h00; font[494]=5'h00; font[495]=5'h04; font[496]=5'h02; font[497]=5'h01; font[498]=5'h01; font[499]=5'h01; font[500]=5'h02; font[501]=5'h04; font[502]=5'h00; font[503]=5'h00;
        font[504]=5'h00; font[505]=5'h00; font[506]=5'h00; font[507]=5'h00; font[508]=5'h04; font[509]=5'h0e; font[510]=5'h1f; font[511]=5'h0e; font[512]=5'h04; font[513]=5'h00; font[514]=5'h00; font[515]=5'h00;
        font[516]=5'h00; font[517]=5'h00; font[518]=5'h00; font[519]=5'h00; font[520]=5'h04; font[521]=5'h04; font[522]=5'h1f; font[523]=5'h04; font[524]=5'h04; font[525]=5'h00; font[526]=5'h00; font[527]=5'h00;
        font[528]=5'h00; font[529]=5'h00; font[530]=5'h00; font[531]=5'h00; font[532]=5'h00; font[533]=5'h00; font[534]=5'h18; font[535]=5'h18; font[536]=5'h08; font[537]=5'h10; font[538]=5'h00; font[539]=5'h00;
        font[540]=5'h00; font[541]=5'h00; font[542]=5'h00; font[543]=5'h00; font[544]=5'h00; font[545]=5'h00; font[546]=5'h1f; font[547]=5'h00; font[548]=5'h00; font[549]=5'h00; font[550]=5'h00; font[551]=5'h00;
        font[552]=5'h00; font[553]=5'h00; font[554]=5'h00; font[555]=5'h00; font[556]=5'h00; font[557]=5'h00; font[558]=5'h00; font[559]=5'h00; font[560]=5'h18; font[561]=5'h18; font[562]=5'h00; font[563]=5'h00;
        font[564]=5'h00; font[565]=5'h00; font[566]=5'h00; font[567]=5'h01; font[568]=5'h01; font[569]=5'h02; font[570]=5'h04; font[571]=5'h08; font[572]=5'h10; font[573]=5'h10; font[574]=5'h00; font[575]=5'h00;
        font[576]=5'h00; font[577]=5'h00; font[578]=5'h00; font[579]=5'h0c; font[580]=5'h12; font[581]=5'h12; font[582]=5'h12; font[583]=5'h12; font[584]=5'h12; font[585]=5'h0c; font[586]=5'h00; font[587]=5'h00;
        font[588]=5'h00; font[589]=5'h00; font[590]=5'h00; font[591]=5'h04; font[592]=5'h0c; font[593]=5'h04; font[594]=5'h04; font[595]=5'h04; font[596]=5'h04; font[597]=5'h0e; font[598]=5'h00; font[599]=5'h00;
        font[600]=5'h00; font[601]=5'h00; font[602]=5'h00; font[603]=5'h0e; font[604]=5'h11; font[605]=5'h01; font[606]=5'h0e; font[607]=5'h10; font[608]=5'h10; font[609]=5'h1f; font[610]=5'h00; font[611]=5'h00;
        font[612]=5'h00; font[613]=5'h00; font[614]=5'h00; font[615]=5'h0e; font[616]=5'h11; font[617]=5'h01; font[618]=5'h06; font[619]=5'h01; font[620]=5'h11; font[621]=5'h0e; font[622]=5'h00; font[623]=5'h00;
        font[624]=5'h00; font[625]=5'h00; font[626]=5'h00; font[627]=5'h02; font[628]=5'h06; font[629]=5'h0a; font[630]=5'h1f; font[631]=5'h02; font[632]=5'h02; font[633]=5'h02; font[634]=5'h00; font[635]=5'h00;
        font[636]=5'h00; font[637]=5'h00; font[638]=5'h00; font[639]=5'h1f; font[640]=5'h10; font[641]=5'h1e; font[642]=5'h01; font[643]=5'h01; font[644]=5'h11; font[645]=5'h0e; font[646]=5'h00; font[647]=5'h00;
        font[648]=5'h00; font[649]=5'h00; font[650]=5'h00; font[651]=5'h0e; font[652]=5'h10; font[653]=5'h10; font[654]=5'h1e; font[655]=5'h11; font[656]=5'h11; font[657]=5'h0e; font[658]=5'h00; font[659]=5'h00;
        font[660]=5'h00; font[661]=5'h00; font[662]=5'h00; font[663]=5'h1f; font[664]=5'h01; font[665]=5'h02; font[666]=5'h04; font[667]=5'h08; font[668]=5'h10; font[669]=5'h10; font[670]=5'h00; font[671]=5'h00;
        font[672]=5'h00; font[673]=5'h00; font[674]=5'h00; font[675]=5'h0e; font[676]=5'h11; font[677]=5'h11; font[678]=5'h0e; font[679]=5'h11; font[680]=5'h11; font[681]=5'h0e; font[682]=5'h00; font[683]=5'h00;
        font[684]=5'h00; font[685]=5'h00; font[686]=5'h00; font[687]=5'h0e; font[688]=5'h11; font[689]=5'h11; font[690]=5'h0f; font[691]=5'h01; font[692]=5'h01; font[693]=5'h0e; font[694]=5'h00; font[695]=5'h00;
        font[696]=5'h00; font[697]=5'h00; font[698]=5'h00; font[699]=5'h00; font[700]=5'h0c; font[701]=5'h0c; font[702]=5'h00; font[703]=5'h0c; font[704]=5'h0c; font[705]=5'h00; font[706]=5'h00; font[707]=5'h00;
        font[708]=5'h00; font[709]=5'h00; font[710]=5'h00; font[711]=5'h0c; font[712]=5'h0c; font[713]=5'h00; font[714]=5'h0c; font[715]=5'h0c; font[716]=5'h04; font[717]=5'h08; font[718]=5'h00; font[719]=5'h00;
        font[720]=5'h00; font[721]=5'h00; font[722]=5'h00; font[723]=5'h02; font[724]=5'h04; font[725]=5'h08; font[726]=5'h10; font[727]=5'h08; font[728]=5'h04; font[729]=5'h02; font[730]=5'h00; font[731]=5'h00;
        font[732]=5'h00; font[733]=5'h00; font[734]=5'h00; font[735]=5'h00; font[736]=5'h00; font[737]=5'h1f; font[738]=5'h00; font[739]=5'h1f; font[740]=5'h00; font[741]=5'h00; font[742]=5'h00; font[743]=5'h00;
        font[744]=5'h00; font[745]=5'h00; font[746]=5'h00; font[747]=5'h08; font[748]=5'h04; font[749]=5'h02; font[750]=5'h01; font[751]=5'h02; font[752]=5'h04; font[753]=5'h08; font[754]=5'h00; font[755]=5'h00;
        font[756]=5'h00; font[757]=5'h00; font[758]=5'h00; font[759]=5'h0c; font[760]=5'h12; font[761]=5'h02; font[762]=5'h04; font[763]=5'h04; font[764]=5'h00; font[765]=5'h04; font[766]=5'h00; font[767]=5'h00;
    // END FONT
end

endmodule
`default_nettype wire
