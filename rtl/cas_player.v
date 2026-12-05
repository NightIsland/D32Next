// cas_player.v - .CAS tape player (D32Next, GPLv3), port of XRoar 1.12.1
// tape.c (waggle_bit, update_motor, tape_set_motor, tape_reset) and
// tape_cas.c (cas_pulse_in, with and without CUE data) (c) Ciaran Anscomb.
//
// Plain image (cue = 0): one raw section (tape_cas.c with no CUE trailer): every byte,
// LSB first; every bit is two pulses, level 0 then level 1, each half of the
// bit's cycle: bit 0 cycle 203 samples, bit 1 109 samples (IDIV_ROUND(813*16,
// 64), IDIV_ROUND(435*16,64)), 64 ticks per sample, so pulses of 6496 ticks
// (bit 0) and 3488 ticks (bit 1).  No gaps, no silence.  End of tape: the
// pulse after the last byte's last pulse is XRoar's -1: level 0.5 (= 1 here)
// and the player stops (motor still on).  XRoar's ASCII/K7 conversions are
// not supported.
//
// CUE data (D32Next M5g): XRoar plays a .CAS with a CUE trailer (written by
// its writer, or by ours: fw/caswr.c) as its CUE list: silences, data
// sections (file offsets) and their bit timing; the trailer is not played.
// The helper parses the trailer at mount (fw/caswr.c cw_table, the same
// read_cue_data) into a table in the image's SRAM area, at byte offset `cue`
// (!= 0) from the image base; entries, little-endian 24-bit fields:
//   0x00                end of tape
//   0x01 N              silence of N samples (N > 0)
//   0x02 S E            data section: bytes S .. E-1 of the image (E > S)
//   0x03 C0 C1          bit timing for the sections that follow: cycle
//                       widths C0 (bit 0), C1 (bit 1) in samples (< 2^18)
// (initial timing 203 / 109, XRoar's defaults for reading; the helper drops
// what XRoar's reader skips: empty entries; a section past the file's end is
// cut there and ends the tape, where XRoar's read hits EOF).  cas_pulse_in:
// a bit is two pulses of C*32 ticks each ((cw * 64) >> 1); a silence is
// played as pulses of level 1, min(remaining, 2237) samples each (CAS_RATE /
// 100), 64 ticks per sample; entries end exactly (XRoar's sample offset
// advances by bit_av_pw per pulse and a section is size * 16 * bit_av_pw
// samples long).  The engine (c_*) walks the table and the sections in any
// clk, one unit ahead: the next byte (with its section's timing in c_w0/1),
// or a whole silence (c_a samples), or the end; the player takes it at the
// next byte start and keeps its own copy (pw0/1, s_rem).  The next unit
// needs at most 15 reads (timing + section entries + a byte), and a unit
// lasts >= 16 * 96 ticks (byte, C >= 3) or >= 223 * 64 (silence >= 1 ms).
// The `cue` offset is taken at each rewind (cold reset, tape change).
//
// Motor (XRoar tip->motor): set to CA2 at every PIA1 CRA write (cra_wr, with
// the CA2 value the write gives, ca2_new); cleared by a warm or cold reset
// (tape_reset; the PIA reset does not call control_postwrite).  CA2 changes
// by the PIA strobe modes are not followed (BASIC never uses them on CA2).
// XRoar update_motor: when the motor is on and no pulse is running (motor
// just switched on, or at end of tape), the next pulse is read at once, at
// the write tick T: its level shows from tick T+1 (the next PIA read is at
// least 8 ticks later) and it ends at T+w.  A pulse ending at tick X sets the
// level for tick X itself (XRoar runs events <= X before the access at X), so
// the level register is loaded in the clk of X-1.  Motor off (or reset) stops
// the running pulse: its remainder is lost, and the tape position is the
// pulse after it, as XRoar reads one pulse ahead.  The level holds.
//
// Tape position: kept across warm resets (XRoar never rewinds); a cold reset
// rewinds to byte 0.  D32Next M5b: a change of `present` (insert or eject,
// XRoar tape_open_reading / tape_close_reading) also rewinds to byte 0 and
// drops the prefetched byte; the running pulse ends as it would, and the
// pulse after it comes from the new tape (eject: level 0.5, stop).  The
// board should change tapes with the motor off or the core paused (the
// prefetch of the new first byte needs < 64 clks).
//
// End of the image: `size` bytes if size != 0 (up to 4 MiB).  With size = 0
// (unknown, the Next firmware loads only the file), the end is found from the
// content: the first byte between blocks ($55 leader ... $3C sync, type,
// length, data, checksum) that is not $55, $AA or $3C; and at most 192 KiB.
//
// Media port: rd_req is a one-clk request for the byte at rd_addr (=pos, the
// next byte to play), answered by rd_ack with rd_data (latency >= 1 and < 64
// clks, any clk).  One byte is prefetched; the next byte is needed one pulse
// (>= 3488 ticks) after the previous one is taken, and the first one by the
// first motor-on (tick 1024 of a Dragon 32 cold boot).  rbyte/rvalid/rbusy/
// rdrop load in clks without ce (rtl/board/ks3_timing.xdc ce_excl); all other
// state is ce-only.
//
// Fast loading (D32Next tapefast; XRoar tape.c update_read_time /
// advance_read_time, (c) Ciaran Anscomb): while `hold` is high the tape does
// not move (rtl/cas_fast.v traps a ROM routine: XRoar's machine time stands
// still).  The hold starts at the tick after the trap's boundary, so XRoar's
// in_pulse_width (from the hook's tick) is cnt + 1 there.  ff_go (a ce clk,
// with hold) starts a fast-forward by ff_n ticks: while ff_left >= cnt + 1
// the pulse ends and the next one is taken at once (cnt = its width - 1;
// one per ce clk, waiting for the byte prefetch at a byte start), then cnt -=
// the rest: XRoar's `while (skip >= in_pulse_width)`.  The tick after the
// boundary that ends the trap runs again (= XRoar's hook tick); a forward
// that leaves cnt = 0 (the pulse ends at the next tick) takes the next pulse
// in that tick, its level showing a tick late, when the CPU's next access is
// still >= 15 ticks away (cnt = 0 never happens in plain play).  At the end of the
// tape the forward stops and the level holds (XRoar does not update the
// audio there).  ff_busy until done.  With hold = 0 nothing differs.
`default_nettype none

module cas_player (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,         // cold reset: motor off, rewind
    input  wire        warm,          // warm reset at this ce clk: motor off
    input  wire        present,       // a CAS image is loaded
    input  wire [21:0] size,          // image size in bytes, 0 = unknown
    input  wire [21:0] cue,           // CUE table offset in the image, 0 = none (M5g)
    input  wire        cra_wr,        // PIA1 CRA written at this ce clk
    input  wire        ca2_new,       // PIA_VALUE_CA2 after that write
    input  wire        hold,          // tapefast: the tape stands still
    input  wire        ff_go,         // tapefast: fast-forward by ff_n ticks (with hold)
    input  wire [23:0] ff_n,
    output wire        ff_busy,
    output wire        active_o,      // a pulse is running (motor on: else end of tape)
    output wire [22:0] cnt_o,         // its remaining ticks - 1 while held
    output reg         level /*verilator public_flat_rd*/ = 1'b1,  // tape level >= 0.5
    output reg         motor = 1'b0,
    output wire        rd_req,
    output wire [21:0] rd_addr,       // byte offset in the image
    input  wire [7:0]  rd_data,
    input  wire        rd_ack,
    // snapshot state chain (docs/investigations/snapshots.md): shift while
    // sn_sh (the machine is stopped: ce = 0, no request in flight).  The tape
    // position is pos (next byte), nb/np (bit, pulse), the CUE engine c_*
    // and the prefetched unit (rbyte, rvalid)
    input  wire        sn_sh,
    input  wire        sn_i,
    output wire        sn_o
);
reg [1:0] sn_q = 2'd0;

reg  [21:0] pos = 22'd0;              // next byte to play
reg         pres_q = 1'b0;            // present at the last tick
reg  [7:0]  cur = 8'd0;               // byte being played
reg  [2:0]  nb = 3'd0;                // next bit within cur
reg         np = 1'b0;                // next pulse within the bit
reg  [22:0] cnt /*verilator public_flat_rd*/ = 23'd0;              // ticks to the end of the running pulse
reg         active /*verilator public_flat_rd*/ = 1'b0;            // a pulse is running (waggle queued)
reg  [1:0]  ph = 2'd0;                // content parse: 0 between blocks, 1 type, 2 length, 3 data
reg  [7:0]  bcnt = 8'd0;              // data bytes left before the checksum
reg  [17:0] pw0 = 18'd203, pw1 = 18'd109;   // cycle widths of cur's section
reg  [23:0] s_rem = 24'd0;            // samples left of the silence being played
reg  [7:0]  rbyte = 8'd0;             // prefetched byte at pos
reg         rvalid = 1'b0, rbusy = 1'b0, rdrop = 1'b0;
// CUE engine (any clk): table pointer, entry byte, kind, fields, section
reg         c_on = 1'b0;              // CUE table in use (cue != 0 at the rewind)
reg  [21:0] c_tp = 22'd0, c_pos = 22'd0;
reg  [2:0]  c_k = 3'd0;
reg  [1:0]  c_kind = 2'd0;
reg  [23:0] c_a = 24'd0, c_end = 24'd0;     // field A (silence: the unit's samples), field B / section end
reg  [17:0] c_w0 = 18'd203, c_w1 = 18'd109;
reg         c_sil = 1'b0, c_eot = 1'b0;     // the unit ahead is a silence / the end
reg  [23:0] ff_left = 24'd0;          // tapefast: ticks still to skip

wire start = nb == 3'd0 && !np;            // the next pulse starts a byte
wire chg   = present != pres_q;       // insert / eject at this tick
wire pmax  = size == 22'd0 && pos[17] & pos[16];   // 192 KiB
wire eot   = !present || (c_on ? c_eot : pmax || (size != 22'd0 ? pos == size :
             ph == 2'd0 && rbyte != 8'h55 && rbyte != 8'haa && rbyte != 8'h3c));
wire        srun = s_rem != 24'd0;          // a silence continues
wire        sil  = start && (srun || c_sil);
wire [23:0] ssrc = srun ? s_rem : c_a;
wire [11:0] chunk = ssrc < 24'd2237 ? ssrc[11:0] : 12'd2237;
wire [17:0] cw = start ? (rbyte[0] ? c_w1 : c_w0) : (cur[nb] ? pw1 : pw0);
wire [22:0] w = sil ? {5'd0, chunk, 6'd0} : {cw, 5'd0};

// read the next pulse now: motor switched on (or rewritten on) with no pulse
// running, or the running pulse ends at the next tick
wire run_on = cra_wr ? ca2_new : motor;
wire mtake  = cra_wr && ca2_new && !active;
// tapefast: the pulse ends within the skip and the next one can be read
wire [23:0] ffw = ff_go ? ff_n : ff_left;
wire fft    = hold && active && {1'b0, cnt} < ffw &&
              (!start || srun || rvalid || (!c_on && pmax));
wire take   = !warm && run_on && (hold ? fft : mtake || (active && cnt <= 23'd1));   // (cnt 0: after a fast-forward)
wire eof    = take && start && !srun && eot;
wire consume = take && start && !srun && !eot;

always @(posedge clk) begin
    if (reset) begin
        level <= 1'b1; motor <= 1'b0; pos <= 22'd0; cur <= 8'd0; nb <= 3'd0; np <= 1'b0;
        cnt <= 23'd0; active <= 1'b0; ph <= 2'd0; bcnt <= 8'd0; pres_q <= present; s_rem <= 24'd0; ff_left <= 24'd0;
    end else if (ce) begin
        pres_q <= present;
        motor <= run_on & !warm;
        if (warm || !run_on) active <= 1'b0;
        else if (active && !hold) cnt <= cnt - 23'd1;
        if (!hold || !active || ffw == 24'd0) ff_left <= 24'd0;         // (end of tape: done)
        else if (ffw > {1'b0, cnt}) ff_left <= fft ? ffw - {1'b0, cnt} - 24'd1 : ffw;   // the pulse ends (taken below)
        else begin cnt <= cnt - ffw[22:0]; ff_left <= 24'd0; end        // the rest of the skip
        if (eof) begin
            if (!hold) level <= 1'b1;
            active <= 1'b0;
        end else if (take) begin
            level <= np | sil; active <= 1'b1;
            cnt <= mtake || hold || cnt == 23'd0 ? w - 23'd1 : w;
            if (sil) s_rem <= ssrc - {12'd0, chunk};
            else begin
                np <= !np;
                if (np) nb <= nb + 3'd1;
            end
        end
        if (chg) begin
            pos <= 22'd0; nb <= 3'd0; np <= 1'b0; ph <= 2'd0; s_rem <= 24'd0;
        end else if (consume) begin
            cur <= rbyte; pos <= pos + 22'd1; pw0 <= c_w0; pw1 <= c_w1;
            case (ph)
            2'd0: if (rbyte == 8'h3c) ph <= 2'd1;
            2'd1: ph <= 2'd2;
            2'd2: begin bcnt <= rbyte; ph <= 2'd3; end
            2'd3: if (bcnt == 8'd0) ph <= 2'd0; else bcnt <= bcnt - 8'd1;
            endcase
        end
    end
    if (sn_sh) {level, motor, pos, pres_q, cur, nb, np, cnt, active, ph, bcnt, pw0, pw1, s_rem, ff_left, sn_q[0]}
            <= {sn_i, level, motor, pos, pres_q, cur, nb, np, cnt, active, ph, bcnt, pw0, pw1, s_rem, ff_left};
end

assign ff_busy  = ff_left != 24'd0;
assign active_o = active;
assign cnt_o    = cnt;

// Prefetch (loads in any clk: ce_excl).  An answer to a request made before a
// cold reset or a tape change is dropped.  Plain: the byte at pos.  CUE: the
// next table byte (an entry being read, or the section is done) or the next
// section byte.
wire c_tbl = c_k != 3'd0 || c_pos == c_end[21:0];
assign rd_req  = ce && present && !chg && !reset && !rbusy &&
                 (c_on ? c_k != 3'd0 || (!rvalid && !c_eot) : !rvalid && !pmax);
assign rd_addr = !c_on ? pos : c_tbl ? c_tp : c_pos;
wire [23:0] c_na = {rd_data, c_a[23:8]}, c_nb = {rd_data, c_end[23:8]};
always @(posedge clk) begin
    if (rd_req) rbusy <= 1'b1;
    if (rd_ack) begin
        rbusy <= 1'b0; rdrop <= 1'b0;
        if (!rdrop) begin
            if (!c_on || !c_tbl) begin
                rbyte <= rd_data; rvalid <= 1'b1; c_sil <= 1'b0; c_pos <= c_pos + 22'd1;
            end else begin
                c_tp <= c_tp + 22'd1; c_k <= c_k + 3'd1;
                case (c_k)
                3'd0: begin
                    c_kind <= rd_data[1:0];
                    if (rd_data[1:0] == 2'd0) begin c_eot <= 1'b1; rvalid <= 1'b1; c_k <= 3'd0; end
                end
                3'd1, 3'd2: c_a <= c_na;
                3'd3: begin
                    c_a <= c_na;
                    if (c_kind == 2'd1) begin c_sil <= 1'b1; rvalid <= 1'b1; c_k <= 3'd0; end
                end
                3'd4, 3'd5: c_end <= c_nb;
                default: begin
                    c_k <= 3'd0;
                    if (c_kind == 2'd2) begin c_pos <= c_a[21:0]; c_end <= c_nb; end
                    else begin c_w0 <= c_a[17:0]; c_w1 <= c_nb[17:0]; c_end <= {2'd0, c_pos}; end
                end
                endcase
            end
        end
    end
    if (reset || (ce && chg)) begin
        rvalid <= 1'b0; rdrop <= rbusy & !rd_ack;
        c_on <= cue != 22'd0; c_tp <= cue; c_pos <= 22'd0; c_end <= 24'd0; c_k <= 3'd0;
        c_w0 <= 18'd203; c_w1 <= 18'd109; c_sil <= 1'b0; c_eot <= 1'b0;
    end else if (ce && consume) rvalid <= 1'b0;
    // SNAP-SKIP: rbusy rdrop (request handshake: none in flight when the chain shifts)
    if (sn_sh) {rbyte, rvalid, c_on, c_tp, c_pos, c_k, c_kind, c_a, c_end, c_w0, c_w1, c_sil, c_eot, sn_q[1]}
            <= {sn_q[0], rbyte, rvalid, c_on, c_tp, c_pos, c_k, c_kind, c_a, c_end, c_w0, c_w1, c_sil, c_eot};
end
assign sn_o = sn_q[1];

endmodule

`default_nettype wire
