// cas_player.v - .CAS tape player (D32Next, GPLv3), port of XRoar 1.12.1
// tape.c (waggle_bit, update_motor, tape_set_motor, tape_reset) and
// tape_cas.c (cas_pulse_in for a CAS file without CUE data)
// (c) Ciaran Anscomb.
//
// The image is one raw section (tape_cas.c with no CUE trailer): every byte,
// LSB first; every bit is two pulses, level 0 then level 1, each half of the
// bit's cycle: bit 0 cycle 203 samples, bit 1 109 samples (IDIV_ROUND(813*16,
// 64), IDIV_ROUND(435*16,64)), 64 ticks per sample, so pulses of 6496 ticks
// (bit 0) and 3488 ticks (bit 1).  No gaps, no silence.  End of tape: the
// pulse after the last byte's last pulse is XRoar's -1: level 0.5 (= 1 here)
// and the player stops (motor still on).  CUE data and XRoar's ASCII/K7
// conversions are not supported.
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
`default_nettype none

module cas_player (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,         // cold reset: motor off, rewind
    input  wire        warm,          // warm reset at this ce clk: motor off
    input  wire        present,       // a CAS image is loaded
    input  wire [21:0] size,          // image size in bytes, 0 = unknown
    input  wire        cra_wr,        // PIA1 CRA written at this ce clk
    input  wire        ca2_new,       // PIA_VALUE_CA2 after that write
    output reg         level /*verilator public_flat_rd*/ = 1'b1,  // tape level >= 0.5
    output reg         motor = 1'b0,
    output wire        rd_req,
    output wire [21:0] rd_addr,       // byte offset in the image
    input  wire [7:0]  rd_data,
    input  wire        rd_ack
);

reg  [21:0] pos = 22'd0;              // next byte to play
reg         pres_q = 1'b0;            // present at the last tick
reg  [7:0]  cur = 8'd0;               // byte being played
reg  [2:0]  nb = 3'd0;                // next bit within cur
reg         np = 1'b0;                // next pulse within the bit
reg  [12:0] cnt = 13'd0;              // ticks to the end of the running pulse
reg         active = 1'b0;            // a pulse is running (waggle queued)
reg  [1:0]  ph = 2'd0;                // content parse: 0 between blocks, 1 type, 2 length, 3 data
reg  [7:0]  bcnt = 8'd0;              // data bytes left before the checksum
reg  [7:0]  rbyte = 8'd0;             // prefetched byte at pos
reg         rvalid = 1'b0, rbusy = 1'b0, rdrop = 1'b0;

wire start = nb == 3'd0 && !np;            // the next pulse starts a byte
wire chg   = present != pres_q;       // insert / eject at this tick
wire pmax  = size == 22'd0 && pos[17] & pos[16];   // 192 KiB
wire eot   = !present || pmax || (size != 22'd0 ? pos == size :
             ph == 2'd0 && rbyte != 8'h55 && rbyte != 8'haa && rbyte != 8'h3c);
wire [7:0] byte_ = start ? rbyte : cur;
wire [12:0] w = byte_[nb] ? 13'd3488 : 13'd6496;

// read the next pulse now: motor switched on (or rewritten on) with no pulse
// running, or the running pulse ends at the next tick
wire run_on = cra_wr ? ca2_new : motor;
wire mtake  = cra_wr && ca2_new && !active;
wire take   = !warm && run_on && (mtake || (active && cnt == 13'd1));
wire eof    = take && start && eot;
wire consume = take && start && !eot;

always @(posedge clk)
    if (reset) begin
        level <= 1'b1; motor <= 1'b0; pos <= 22'd0; cur <= 8'd0; nb <= 3'd0; np <= 1'b0;
        cnt <= 13'd0; active <= 1'b0; ph <= 2'd0; bcnt <= 8'd0; pres_q <= present;
    end else if (ce) begin
        pres_q <= present;
        motor <= run_on & !warm;
        if (warm || !run_on) active <= 1'b0;
        else if (active) cnt <= cnt - 13'd1;
        if (eof) begin
            level <= 1'b1; active <= 1'b0;
        end else if (take) begin
            level <= np; active <= 1'b1;
            cnt <= mtake ? w - 13'd1 : w;
            np <= !np;
            if (np) nb <= nb + 3'd1;
        end
        if (chg) begin
            pos <= 22'd0; nb <= 3'd0; np <= 1'b0; ph <= 2'd0;
        end else if (consume) begin
            cur <= rbyte; pos <= pos + 22'd1;
            case (ph)
            2'd0: if (rbyte == 8'h3c) ph <= 2'd1;
            2'd1: ph <= 2'd2;
            2'd2: begin bcnt <= rbyte; ph <= 2'd3; end
            2'd3: if (bcnt == 8'd0) ph <= 2'd0; else bcnt <= bcnt - 8'd1;
            endcase
        end
    end

// Prefetch (loads in any clk: ce_excl).  An answer to a request made before a
// cold reset or a tape change is dropped.
assign rd_req  = ce && present && !chg && !reset && !rvalid && !rbusy && !pmax;
assign rd_addr = pos;
always @(posedge clk) begin
    if (rd_req) rbusy <= 1'b1;
    if (rd_ack) begin
        rbusy <= 1'b0; rdrop <= 1'b0;
        if (!rdrop) begin rbyte <= rd_data; rvalid <= 1'b1; end
    end
    if (reset || (ce && chg)) begin
        rvalid <= 1'b0; rdrop <= rbusy & !rd_ack;
    end else if (ce && consume) rvalid <= 1'b0;
end

endmodule

`default_nettype wire
