// ks3_board.v - KS3 (ZX Spectrum Next issue 5) board logic around dragon_core
// (D32Next, GPLv3).  Everything between the FPGA primitives / official VHDL
// blocks in ks3_top.v and the machine; pure Verilog so sim/board can run it.
//
// Clock domains (see docs/BOARD.md for the numbers):
//   clk_sys 2 x crystal: 28.6376 MHz (Dragon 32) or 28.4375 MHz (Dragon 64),
//     switched with the machine (clk_d64 below); ce = every other clk = one
//     crystal tick.
//     Core, SRAM loader and media port, keyboard, joysticks, audio, buttons.
//   clk_pix: 720x576p timing, HDMI and VGA pixel streams.
//     VIDEO_FB = 0 (default): exactly 18/19 x clk_sys (27.1303 / 26.9408
//       MHz), 864 x 624 genlocked (below).
//     VIDEO_FB = 1 (HDMI fallback): 27.000 MHz from its own MMCM, standard
//       864 x 625 576p50, free-running against the core; frames go through a
//       triple buffer in SRAM (below).
//   The two meet only in dual-clock BRAMs, toggles (2-FF synchronised), an
//   audio sample handshake and quasi-static settings.
//
// Video (genlock): a Dragon frame is 312 lines x 912 ticks.  Output line =
// 864 px; two output lines take 1728 px = 1824 clk_sys = 912 ticks exactly,
// so one input line maps to one pair of output lines and an output frame is
// 2 x 312 = 624 lines (576p has 625: we drop one back-porch line; the frame
// period equals the Dragon's (D32 50.32 Hz, D64 49.97 Hz) exactly: no drift,
// nothing to drop or repeat).  The output counters free-run and are preset
// once from the input frame start ("lock"); each later frame start is checked
// against the expected position and the lock is re-acquired if it is off by
// more than 4 px.  Output pixel = one crystal tick = half a dot, so dots are
// exactly 2 px.  Visible window: input ticks H_START..H_START+719 of input
// lines V_START..V_START+287 (centred on the 256x192 active area).
// VGA: the same 31 kHz stream, or (scandoubler off) 15.6 kHz RGB with
// composite sync on hsync_o, read from a second line buffer.
//
// Video (VIDEO_FB = 1): the visible window is stored in SRAM at one 4-bit
// colour per dot (the VDG renders in dot pairs), 4 dots per 16-bit word,
// 90 words per line, three 288-line buffers (pages 48..71).  The writer
// fills buffer W; at each input frame start W becomes the newest complete
// frame L and writing moves to the buffer that is neither L nor the one
// being shown, R.  The output takes R = L when it starts a frame, so it
// always shows a whole frame, never tears: at 50.000 Hz it drops one about
// every 3.1 s from a Dragon 32 (50.32 Hz) and repeats one every ~34 s from a
// Dragon 64 (49.97 Hz).  Lines are fetched two output line pairs ahead
// into a 4-line read buffer.  VGA carries the same 31 kHz stream (no 15 kHz).
//
// SRAM: the Next firmware loads the ROMs and the config block to 16 KiB pages
// before starting the core (core.cfg resource=/config=, docs/BOARD.md): ROM
// 12, DragonDOS ROM 13, config 14.  The loader reads the config block, then
// copies the ROM page and, with DOS_LOAD, the DragonDOS page into dragon_core
// while holding it in reset.  Media (disks, tape, cartridge) are loaded into
// SRAM by the helper SoC (fw/media.c region map); the SRAM serves the core's
// media port (med_*) in every state, the helper's window and, with VIDEO_FB,
// the frame buffer.  A cartridge change (helper CART) reruns the cartridge
// step of the loader.  STANDALONE = 1 takes the ROMs from BRAM
// initialised at build time (ROM_HEX, DOS_HEX) instead of SRAM.
//
// CoCo (COCO = 1, M7; docs/BOARD.md "CoCo"): dragon_core as a Tandy CoCo
// 1/2 (64K, Colour BASIC + Extended Colour BASIC in the ROM page, RS-DOS in
// the DOS page); no Dragon 64.  NTSC (COCO_PAL = 0): the VDG frame is 262
// lines x 912 ticks (59.92 Hz); output 720x480p genlocked: one input line =
// two 858-px output lines (clk_pix = clk_sys x 143/152 exactly), 524 output
// lines (CEA 480p has 525: one back-porch line dropped), 240 visible input
// lines from V_START; VIDEO_FB: standard 858 x 525 at 27.000 MHz; 15 kHz VGA:
// 1716-px lines, 262 lines.  PAL CoCo: 312 lines, the Dragon's 576p scheme.
// Artefact colours (CoCo builds): XRoar's simple cross-colour renderer on
// the write side (below), mode from the helper (VIDEO register).
// Diagnostics: holding NMI while the core starts (first ~2 s), or NMI+D / F10
// at any time, replaces the picture with a board-generated status screen
// (diag_rom.v) and plays a test tone; the Dragon keeps running without
// keyboard input.
`default_nettype none

module ks3_board #(
    parameter        COCO       = 0,        // M7: 1 = Tandy CoCo 1/2 bitstream (dragon_core COCO), see "CoCo"
    parameter        DEAD1      = 0,        // M10.2b: dragon_core DEAD1 (turbo dead cycles in 1 clk; ks3_timing.xdc)
    parameter        COCO_PAL   = 0,        // COCO: 1 = PAL CoCo (576p50 as the Dragon), 0 = NTSC (480p60)
    parameter        VDG_T1     = 0,        // COCO: MC6847T1 (CoCo 2B)
    parameter [6:0]  ROM_PAGE   = 7'd12,    // resource=d32.rom,12
    parameter [6:0]  CFG_PAGE   = 7'd14,    // config=14,0
    parameter [13:0] CFG_OFFSET = 14'd0,
    parameter        CART_AUTORUN = 1,      // CART line toggled as XRoar's autorun ROM cart
    parameter [6:0]  DOS_PAGE   = 7'd13,    // resource=ddos10.rom,13 (8 KiB)
    parameter [6:0]  ROM2_PAGE  = 7'd15,    // Dragon 64 IC18 (64K BASIC), loaded by the helper (M6)
    parameter [6:0]  FP_PAGE    = 7'd19,    // M10.4: the helper's patched copy of ROM_PAGE (fast FP multiply, turbo only)
    parameter        DOS_LOAD   = 0,        // 1: no cartridge selected -> DragonDOS ROM into the cartridge port
    parameter        STANDALONE = 0,        // 1: ROMs from BRAM (ROM_HEX, DOS_HEX), not SRAM
    parameter        ROM_HEX    = "",       // $readmemh image of the 16 KiB BASIC ROM
    parameter        DOS_HEX    = "",       // $readmemh image of the 8 KiB DragonDOS ROM (optional)
    parameter        VIDEO_FB   = 0,        // 1: 625-line 27 MHz output via the SRAM frame buffer
    parameter [8:0]  V_START    = COCO != 0 ? 9'd14 : 9'd15,  // first displayed input line (from frame_start)
    parameter [9:0]  H_START    = 10'd150,  // first displayed input tick (from line_start), even
    parameter        PS2_US     = 0,        // 0: UK PC keyboard legends, 1: US
    parameter [18:0] DB_PERIOD  = 19'd262143, // debounce sample period (clk_sys clks, 9.2 ms)
    parameter [6:0]  LONG_PRESS = 7'd108,   // reset button long press (DB periods, ~1 s)
    parameter [25:0] DIAG_WIN   = 26'd56875000, // NMI held this long after power-on: diagnostics (2 s)
    parameter        FW_HEX     = "",       // helper firmware: bank files FW_HEX_bb.hex (helper.v; build.tcl)
    parameter        HELPER_KB  = 40,       // helper BRAM (code + data + stack; fw/Makefile MEM_KB)
    parameter        RAM_INIT   = ""        // sim only: passed to dragon_core
) (
    input  wire        clk_sys,
    input  wire        clk_pix,
    input  wire        locked,          // clocks running (async)

    // SRAM (sram_ctl pins)
    output wire [20:0] ram_a,
    output wire        ram_cs_n, ram_oe_n, ram_we_n, ram_lb_n, ram_ub_n,
    output wire [15:0] ram_dq_o,
    output wire        ram_dq_oe,
    input  wire [15:0] ram_dq_i,

    // Next membrane (clk_sys): mem_keys[r*5+c] = Spectrum half-row r (A8+r),
    // bit c pressed; mem_ext = membrane.vhd o_extended_keys (1 = pressed)
    input  wire [39:0] mem_keys,
    input  wire [15:0] mem_ext,
    // PS/2 keyboard (raw pins, receive only)
    input  wire        ps2_clk,
    input  wire        ps2_dat,
    // joysticks: md6_joystick_connector_x2 o_joy_left/right (clk_sys),
    // active high MODE X Z Y START A C B U D L R
    input  wire [11:0] joy_l,
    input  wire [11:0] joy_r,
    // buttons (raw, active low)
    input  wire        btn_reset_n,
    input  wire        btn_mf_n,
    input  wire        btn_drive_n,     // diagnostics display only
    // tape (raw pins)
    input  wire        ear,
    output reg         mic,
    // SD card slots (SPI; CS0/CS1 -> volume/label table in fw/board_cfg.h)
    output wire        sd_sclk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs0_n,
    output wire        sd_cs1_n,

    // audio (clk_sys): 12-bit unsigned, 4095 = XRoar's 4.70 V full scale
    output wire [11:0] audio_l, audio_r,
    output wire        reboot,          // request: reboot into the Next core (slot 1)

    // clk_pix: 31 kHz stream for HDMI (and VGA when scan-doubled)
    output reg  [7:0]  hd_r, hd_g, hd_b,
    output reg         hd_hs_n, hd_vs_n, hd_de,
    output reg  [15:0] hd_audio_l, hd_audio_r, // HDMI PCM (unsigned, as the Next core)
    output reg         hd_audio_en,
    // clk_pix: VGA stream (31 kHz copy of the above, or 15 kHz + csync)
    output reg  [7:0]  vga_r, vga_g, vga_b,
    output reg         vga_hs_n, vga_vs_n,
    output wire        vid_locked,      // genlock acquired / frame buffer valid (clk_pix)
    // machine clock (pkg2; ks3_top BUFGMUX_CTRL select, clk_sys): 0 = Dragon 32
    // chain (2 x 14.31818 MHz), 1 = Dragon 64 chain (2 x 14.218 MHz)
    output reg         clk_d64 = 1'b0,
    output reg         vid_hold = 1'b0, // hold the TMDS serialisers in reset (around a switch)
    // XADC DRP (hwfix; ks3_top's XADC, clk_sys; tb --xadc models it) and its
    // RESET (xadcfix: = por, so it restarts on the locked clk_sys)
    output wire        xadc_rst,
    output wire        xadc_en,
    output wire [6:0]  xadc_addr,
    input  wire [15:0] xadc_do,
    input  wire        xadc_rdy,
    // Pi UART (P2, "Pi UART" below): Pi GPIO 14 TXD0 -> pi_rxd, pi_txd -> GPIO 15
    // RXD0, pi_rts_n -> GPIO 16 CTS0, GPIO 17 RTS0 -> pi_cts_n; drive pi_txd and
    // pi_rts_n only while pi_on (else the pins stay the Pi's)
    input  wire        pi_rxd,
    input  wire        pi_cts_n,
    output reg         pi_txd = 1'b1,
    output wire        pi_rts_n,
    output wire        pi_on
);

// ===========================================================================
// clk_sys: ce, power-on reset
// ===========================================================================

reg ce = 1'b0;
always @(posedge clk_sys) ce <= ~ce;

reg [1:0] lock_s = 2'b00;
reg [7:0] por_cnt = 8'd0;
always @(posedge clk_sys) begin
    lock_s <= {lock_s[0], locked};
    if (!lock_s[1]) por_cnt <= 8'd0;
    else if (!(&por_cnt)) por_cnt <= por_cnt + 8'd1;
end
wire por = !(&por_cnt);
assign xadc_rst = por;


// ===========================================================================
// SRAM loader: config block, then ROM, then (DOS_LOAD) the DragonDOS ROM,
// mirrored to 16 KiB.  Later the helper changes the cartridge (cart_go):
// a ROM cartridge (16 KiB from SRAM at cart_base) or none (DragonDOS again
// where built in); the core is cold-reset (the loader holds it in reset).
// M5d: the helper may load the ROM pages itself (ROMs from the SD card) and
// rerun the ROM step (rom_go): BASIC from the ROM page, then the DragonDOS
// page (unless rom_nodos: no DOS) or the ROM cartridge; cold reset.  After
// the power-on load the core waits (hold) until the helper has checked the
// loaded ROM (rom_rel, or rom_go), it traps, or 2^27 clks (4.7 s) pass.
// STANDALONE: the ROMs come from BRAM (one byte every other clk), not SRAM,
// and nothing waits for the helper.
// M6: rom_go with rom_d64 makes the machine a Dragon 64 (dragon_core d64)
// until the next rom_go or power-on: the ROM step then copies 32 KiB, the
// ROM page (IC17) and ROM2_PAGE (IC18); ROMCRC covers both.  Not in
// STANDALONE builds (dragon_core D64 = 0, no room for the ROM images).
// ===========================================================================

localparam LD_CFG = 2'd0, LD_ROM = 2'd1, LD_CART = 2'd2, LD_DONE = 2'd3;
localparam DOS_GO = DOS_LOAD != 0 && (STANDALONE == 0 || DOS_HEX != "");
reg  [1:0]  ld = LD_CFG;
reg  [14:0] lc = 15'd0;                       // byte counter (bit 14: D64 IC18 half)
reg         cfg_ok = 1'b1, cfg_sd = 1'b1, cfg_hsnd = 1'b1;
reg         cart_on = 1'b0, dos_on = 1'b0;    // ROM cartridge / DragonDOS in the cartridge port
/* verilator lint_off UNUSEDSIGNAL */
reg  [21:0] cart_src = 22'd0;                 // SRAM byte address of the ROM cartridge (16 KiB aligned)
/* verilator lint_on UNUSEDSIGNAL */
wire        h_cart_go, h_cart_rom;            // helper: change the cartridge
wire [21:0] h_cart_base;
wire        h_rom_go, h_rom_nodos, h_rom_rel; // helper: reload the ROMs / release the core (M5d)
wire        h_rom_d64;                        // with h_rom_go: the machine is a Dragon 64 (M6)
reg         m64 = 1'b0;                       // dragon_core d64
wire        h_trap;                           // helper CPU halted (sim/board watches it too)
reg         hold = 1'b0, no_dos = 1'b0;       // core waits for the helper; DOS not wanted
reg  [26:0] hold_t = 27'd0;
wire        dos_go = DOS_GO && !no_dos;
reg  [1:0]  cfg_scan = 2'd0;
wire        ld_ack;
wire [7:0]  ld_data;

wire [21:0] ld_addr = ld == LD_CFG ? {1'b0, CFG_PAGE, CFG_OFFSET + lc[13:0]} :
                      ld == LD_ROM ? {1'b0, lc[14] ? ROM2_PAGE : ROM_PAGE, lc[13:0]} :
                      cart_on      ? {cart_src[21:14], lc[13:0]} : {1'b0, DOS_PAGE, 1'b0, lc[12:0]};
wire        ld_bram = STANDALONE != 0 && (ld == LD_ROM || (ld == LD_CART && !cart_on));

// "/MACHINES/" at +32: the firmware writes it, so it marks a valid block
reg [7:0] cfg_magic;
always @* case (lc[3:0])
    4'd0, 4'd9: cfg_magic = "/"; 4'd1: cfg_magic = "M"; 4'd2: cfg_magic = "A";
    4'd3: cfg_magic = "C"; 4'd4: cfg_magic = "H"; 4'd5: cfg_magic = "I";
    4'd6: cfg_magic = "N"; 4'd7: cfg_magic = "E"; default: cfg_magic = "S";
endcase

// CRC-32 (zlib) of the bytes loaded into the core, for the diagnostics screen
function [31:0] crc8;
    input [31:0] c;
    input [7:0]  d;
    integer k;
    begin
        crc8 = c ^ {24'd0, d};
        for (k = 0; k < 8; k = k + 1) crc8 = crc8[0] ? (crc8 >> 1) ^ 32'hedb88320 : crc8 >> 1;
    end
endfunction

reg rom_we = 1'b0, cart_we = 1'b0;
reg [14:0] rom_addr = 15'd0;            // ROM and cartridge load address
reg [7:0]  rom_din = 8'd0;
reg [31:0] rom_crc = 32'hffffffff, cart_crc = 32'hffffffff;

always @(posedge clk_sys) begin
    rom_we <= 1'b0;
    cart_we <= 1'b0;
    if (rom_we)  rom_crc  <= crc8(rom_crc, rom_din);
    if (cart_we) cart_crc <= crc8(cart_crc, rom_din);
    if (por) begin
        ld <= LD_CFG; lc <= 15'd0; cfg_ok <= 1'b1; dos_on <= 1'b0; cart_on <= 1'b0; no_dos <= 1'b0; m64 <= 1'b0;
        rom_crc <= 32'hffffffff; cart_crc <= 32'hffffffff;
    end else if (h_rom_go && ld == LD_DONE) begin
        ld <= LD_ROM; lc <= 15'd0; dos_on <= 1'b0; no_dos <= h_rom_nodos; m64 <= h_rom_d64 && STANDALONE == 0 && COCO == 0;
        rom_crc <= 32'hffffffff; cart_crc <= 32'hffffffff;
    end else if (h_cart_go && ld == LD_DONE) begin
        ld <= h_cart_rom || dos_go ? LD_CART : LD_DONE; lc <= 15'd0;
        cart_on <= h_cart_rom; dos_on <= !h_cart_rom && dos_go; cart_src <= h_cart_base;
        cart_crc <= 32'hffffffff;
    end else if (ld_ack) begin
        lc <= lc + 15'd1;
        case (ld)
        LD_CFG: begin
            case (lc[5:0])
            6'd1: cfg_sd   <= ld_data[0];
            6'd4: cfg_scan <= ld_data[1:0];
            6'd6: cfg_hsnd <= ld_data[0];
            default: ;
            endcase
            if (lc[5:0] >= 6'd32 && lc[5:0] < 6'd42 && ld_data != cfg_magic) cfg_ok <= 1'b0;
            if (lc[5:0] == 6'd41) begin
                ld <= LD_ROM; lc <= 15'd0;
                if (!cfg_ok || ld_data != "/") begin   // no firmware block: defaults
                    cfg_sd <= 1'b1; cfg_scan <= 2'd0; cfg_hsnd <= 1'b1;
                end
            end
        end
        LD_ROM: begin
            rom_we <= 1'b1; rom_addr <= lc; rom_din <= ld_data;
            if (&lc[13:0] && (lc[14] || !m64)) begin
                ld <= cart_on || dos_go ? LD_CART : LD_DONE; lc <= 15'd0;
                dos_on <= !cart_on && dos_go;
            end
        end
        default: begin                                     // LD_CART: cartridge or DOS
            cart_we <= 1'b1; rom_addr <= lc; rom_din <= ld_data;
            if (&lc[13:0]) ld <= LD_DONE;
        end
        endcase
    end
end
wire loading = ld != LD_DONE;

always @(posedge clk_sys)
    if (por) begin hold <= STANDALONE == 0; hold_t <= 27'd0; end
    else if (hold) begin
        hold_t <= hold_t + 27'd1;
        if (h_rom_rel || h_rom_go || h_trap || &hold_t) hold <= 1'b0;
    end

// STANDALONE ROM images (BRAM, initialised at build time)
reg       bt = 1'b0;
reg [7:0] sa_qr = 8'd0, sa_qd = 8'd0;
always @(posedge clk_sys) bt <= ld_bram && !por && !bt;
generate if (STANDALONE != 0) begin : g_sa
    reg [7:0] sa_rom [0:16383];
    initial $readmemh(ROM_HEX, sa_rom);
    always @(posedge clk_sys) sa_qr <= sa_rom[lc[13:0]];
    if (DOS_HEX != "") begin : g_dos
        reg [7:0] sa_dos [0:8191];
        initial $readmemh(DOS_HEX, sa_dos);
        always @(posedge clk_sys) sa_qd <= sa_dos[lc[12:0]];
    end
end endgenerate

// ===========================================================================
// SRAM arbiter: the core's ROM port (xm_*, M5h: BASIC and cartridge ROM
// reads; M9.2: also the MMU's external RAM reads and writes, at SRAM pages
// 128-255 (2 MB) or 224-255 (512K); at most one per CPU cycle) first, then its media port (disk / tape
// image, byte access; in every state, also while loading: the core reads
// disk headers at any time), then the loader while loading, else the frame
// buffer writer when its FIFO is half full or the reader is idle, then the
// frame buffer reader, then the helper.  sram_ctl takes one request at a
// time; a read occupies it for 4 clks (grant clk to ack clk), a write for 6.
// ROM port latency: xm_req is first seen in clk C+2 (C = the cycle_start
// clk); at worst a write was granted in C+1 (ack in C+6), the ROM read is
// granted in C+7 and acked in C+10, so the data is in the core from C+11;
// the shortest CPU cycle (8 ticks) ends at e_fall = C+14.  This holds
// whatever the other traffic (one access in flight at most), and also for
// a ROM-port write (ack in C+12), which the MMU (M9) would add.  Load at
// the fast SAM rate: <= one read per 16 clks (25 %) during ROM cycles.  A
// media request waits at most one other access plus one ROM read (< 20
// clks); the frame buffer needs < 50 %.
// ===========================================================================

// media port (dragon_core med_*: drives and tape; SRAM byte address)
wire        dsk_req, dsk_we;
wire [21:0] dsk_addr;
wire [7:0]  dsk_wdata;
reg         dsk_ack = 1'b0;
reg  [7:0]  dsk_rdata = 8'd0;
reg         dk_pend = 1'b0, dk_we = 1'b0;
reg  [21:0] dk_addr = 22'd0;
reg  [7:0]  dk_wdata = 8'd0;

// frame buffer state (VIDEO_FB; logic below the line buffers)
localparam [20:0] FB_BASE = 21'h060000;        // word address = byte 0x0C0000 = page 48
reg  [33:0] ff_mem [0:31];                       // FIFO {buffer, line, word, data}
reg  [4:0]  ff_wp = 5'd0, ff_rp = 5'd0;
reg  [5:0]  ff_n = 6'd0;
reg         fr_on = 1'b0;                        // reader fetching a line
reg  [1:0]  fr_b = 2'd0;
reg  [8:0]  fr_j = 9'd0;
reg  [6:0]  fr_x = 7'd0;
wire [33:0] ff_q = ff_mem[ff_rp];

reg        busy = 1'b0;
reg  [2:0] gnt = 3'd0;                           // 0 loader, 1 media, 2 fb write, 3 fb read, 4 helper, 5 ROM port
wire       xm_req, xm_we;
wire [21:0] xm_addr;
wire [7:0] xm_wdata;
wire       h_req, h_we, h_wide;
wire [21:0] h_addr;
wire [15:0] h_wdata;
wire       s_ack;
wire [15:0] s_rdata;
wire       s_done = busy && s_ack;
always @(posedge clk_sys)
    if (por) busy <= 1'b0;
    else if (busy) begin
        if (s_ack) busy <= 1'b0;
    end else begin
        busy <= 1'b1;
        if (xm_req) gnt <= 3'd5;
        else if (dk_pend) gnt <= 3'd1;
        else if (loading) begin gnt <= 3'd0; busy <= !ld_bram; end
        else if (ff_n >= 6'd16 || (ff_n != 6'd0 && !fr_on)) gnt <= 3'd2;
        else if (fr_on) gnt <= 3'd3;
        else if (h_req) gnt <= 3'd4;
        else busy <= 1'b0;
    end

assign ld_ack  = ld_bram ? bt : s_done && gnt == 3'd0;
assign ld_data = !ld_bram ? s_rdata[7:0] : ld == LD_ROM ? sa_qr : sa_qd;

reg [21:0] s_addr;
always @* case (gnt)
    3'd0:    s_addr = ld_addr;
    3'd1:    s_addr = dk_addr;
    3'd2:    s_addr = {FB_BASE + {3'd0, ff_q[33:32], ff_q[31:16]}, 1'b0};
    3'd3:    s_addr = {FB_BASE + {3'd0, fr_b, fr_j, fr_x}, 1'b0};
    3'd5:    s_addr = xm_addr;
    default: s_addr = h_addr;
endcase

sram_ctl sram (
    .clk(clk_sys), .reset(por), .req(busy),
    .we(gnt == 3'd2 || (gnt == 3'd1 && dk_we) || (gnt == 3'd4 && h_we) || (gnt == 3'd5 && xm_we)),
    .wide(gnt == 3'd2 || gnt == 3'd3 || (gnt == 3'd4 && h_wide)), .addr(s_addr),
    .wdata(gnt == 3'd2 ? ff_q[15:0] : gnt == 3'd4 ? h_wdata : {8'd0, gnt == 3'd5 ? xm_wdata : dk_wdata}),
    .ack(s_ack), .rdata(s_rdata),
    .ram_a(ram_a), .ram_cs_n(ram_cs_n), .ram_oe_n(ram_oe_n), .ram_we_n(ram_we_n),
    .ram_lb_n(ram_lb_n), .ram_ub_n(ram_ub_n), .dq_o(ram_dq_o), .dq_oe(ram_dq_oe), .dq_i(ram_dq_i));

// media port: one request at a time (dsk_req is a 1-clk strobe)
always @(posedge clk_sys) begin
    dsk_ack <= 1'b0;
    if (dsk_req && !dk_pend) begin
        dk_pend <= 1'b1; dk_we <= dsk_we; dk_addr <= dsk_addr; dk_wdata <= dsk_wdata;
    end
    if (s_done && gnt == 3'd1) begin
        dk_pend <= 1'b0; dsk_ack <= 1'b1; dsk_rdata <= s_rdata[7:0];
    end
    if (por) dk_pend <= 1'b0;
end

// Test access to the media port (sim/board drives these through Verilator;
// constant 0 in synthesis).
`ifdef VERILATOR
reg        tb_dsk_req   /*verilator public_flat_rw*/ = 1'b0;
reg        tb_dsk_we    /*verilator public_flat_rw*/ = 1'b0;
reg [21:0] tb_dsk_addr  /*verilator public_flat_rw*/ = 22'd0;
reg [7:0]  tb_dsk_wdata /*verilator public_flat_rw*/ = 8'd0;
`else
wire       tb_dsk_req = 1'b0, tb_dsk_we = 1'b0;
wire [21:0] tb_dsk_addr = 22'd0;
wire [7:0] tb_dsk_wdata = 8'd0;
`endif
wire        c_dsk_req, c_dsk_we;
wire [21:0] c_dsk_addr;
wire [7:0]  c_dsk_wdata;
assign dsk_req   = tb_dsk_req | c_dsk_req;
assign dsk_we    = tb_dsk_req ? tb_dsk_we    : c_dsk_we;
assign dsk_addr  = tb_dsk_req ? tb_dsk_addr  : c_dsk_addr;
assign dsk_wdata = tb_dsk_req ? tb_dsk_wdata : c_dsk_wdata;

// ===========================================================================
// Buttons: debounce (2 equal samples DB_PERIOD apart); reset button short
// press = Dragon reset, long press = reboot to the Next; multiface (NMI)
// button held turns membrane 1..9 into F1..F9 (as the Next's emu_fnkeys).
// ===========================================================================

reg [18:0] db_cnt = 19'd0;
wire       db_tick = db_cnt == DB_PERIOD;
reg  [1:0] brst_s = 2'b11, bmf_s = 2'b11;
reg  [1:0] brst_h = 2'b11, bmf_h = 2'b11;
reg        brst = 1'b0, bmf = 1'b0;           // debounced, 1 = pressed
reg  [6:0] brst_t = 7'd0;
reg        btn_reset_rq = 1'b0, btn_reboot = 1'b0;
always @(posedge clk_sys) begin
    db_cnt <= db_tick ? 19'd0 : db_cnt + 19'd1;
    brst_s <= {brst_s[0], btn_reset_n};
    bmf_s  <= {bmf_s[0], btn_mf_n};
    btn_reset_rq <= 1'b0;
    if (db_tick) begin
        brst_h <= {brst_h[0], brst_s[1]};
        bmf_h  <= {bmf_h[0], bmf_s[1]};
        if (brst_h == 2'b00) brst <= 1'b1;
        if (brst_h == 2'b11) brst <= 1'b0;
        if (bmf_h == 2'b00) bmf <= 1'b1;
        if (bmf_h == 2'b11) bmf <= 1'b0;
        if (brst) begin
            if (brst_t != LONG_PRESS) brst_t <= brst_t + 7'd1;
            else btn_reboot <= 1'b1;
        end else begin
            if (brst_t != 7'd0 && brst_t != LONG_PRESS) btn_reset_rq <= 1'b1;
            brst_t <= 7'd0;
        end
    end
end

// ===========================================================================
// PS/2 receiver (device-to-host only; no LED/typematic commands are sent)
// ===========================================================================

reg  [2:0]  pc_s = 3'b111, pd_s = 3'b111;
reg  [3:0]  pc_flt = 4'hf;
reg         pc_q = 1'b1;
reg  [3:0]  p_n = 4'd0;
reg  [9:0]  p_sh = 10'd0;
reg  [11:0] p_to = 12'd0;
reg         p_e0 = 1'b0, p_f0 = 1'b0;
reg  [47:0] p_hist = 48'd0;                   // last 6 bytes, newest in [7:0] (diagnostics)
reg  [255:0] p_down = 256'd0;                 // {E0, code[6:0]}; F7 (0x83) -> 0x02
reg         p_stb = 1'b0;                     // byte received (p_hist[7:0]), to the helper
always @(posedge clk_sys) begin
    p_stb <= 1'b0;
    pc_s <= {pc_s[1:0], ps2_clk};
    pd_s <= {pd_s[1:0], ps2_dat};
    pc_flt <= {pc_flt[2:0], pc_s[2]};
    p_to <= (&p_to) ? p_to : p_to + 12'd1;
    if (&p_to) p_n <= 4'd0;                   // > 144 us idle: resync
    if (pc_flt == 4'h0 && pc_q) begin         // filtered falling edge
        pc_q <= 1'b0;
        p_to <= 12'd0;
        p_sh <= {pd_s[2], p_sh[9:1]};
        p_n  <= p_n == 4'd10 ? 4'd0 : p_n + 4'd1;
        // 11th edge = stop bit: p_sh = {parity, d7..d0, start}
        if (p_n == 4'd10 && !p_sh[0] && pd_s[2] && ^p_sh[9:1]) begin
            p_hist <= {p_hist[39:0], p_sh[8:1]};
            p_stb <= 1'b1;
            if (p_sh[8:1] == 8'he0 || p_sh[8:1] == 8'he1) p_e0 <= 1'b1;
            else if (p_sh[8:1] == 8'hf0) p_f0 <= 1'b1;
            else begin
                if (p_sh[8:1] == 8'h83) p_down[{p_e0, 7'h02}] <= !p_f0;
                else if (!p_sh[8] && p_sh[8:1] != 8'h00) p_down[{p_e0, p_sh[7:1]}] <= !p_f0;
                p_e0 <= 1'b0; p_f0 <= 1'b0;
            end
        end
    end else if (pc_flt == 4'hf)
        pc_q <= 1'b1;
    if (por) begin p_down <= 256'd0; p_e0 <= 1'b0; p_f0 <= 1'b0; end
end

// ===========================================================================
// Keyboard mapping to the Dragon matrix (keys[] index = XRoar DSCAN code).
// Each source key gives {valid, mode, dscan}: mode 0 = SHIFT as pressed,
// 1 = force SHIFT on, 2 = force SHIFT off (XRoar's translated chords).
// A sequential scan over the 256 PS/2 codes and the 56 membrane keys builds
// the next matrix; SHIFT = forced value if any pressed key forces it, else
// the physical shift (PS/2 shift or CAPS SHIFT).  A pass takes 313 clks.
// ===========================================================================

localparam [5:0] K_0 = 6'h00, K_COLON = 6'h0a, K_SEMI = 6'h0b, K_COMMA = 6'h0c,
                 K_MINUS = 6'h0d, K_STOP = 6'h0e, K_SLASH = 6'h0f, K_AT = 6'h10,
                 K_A = 6'h11, K_UP = 6'h2b, K_DOWN = 6'h2c, K_LEFT = 6'h2d,
                 K_RIGHT = 6'h2e, K_SPACE = 6'h2f, K_ENTER = 6'h30, K_CLEAR = 6'h31,
                 K_BREAK = 6'h32, K_SHIFT = 6'h37;
localparam [1:0] PASS = 2'd0, SON = 2'd1, SOFF = 2'd2;

// letter index from a PS/2 set-2 code (0 = not a letter), A=1..Z=26
function [4:0] ps2_letter;
    input [6:0] c;
    case (c)
    7'h1c: ps2_letter = 5'd1;  7'h32: ps2_letter = 5'd2;  7'h21: ps2_letter = 5'd3;
    7'h23: ps2_letter = 5'd4;  7'h24: ps2_letter = 5'd5;  7'h2b: ps2_letter = 5'd6;
    7'h34: ps2_letter = 5'd7;  7'h33: ps2_letter = 5'd8;  7'h43: ps2_letter = 5'd9;
    7'h3b: ps2_letter = 5'd10; 7'h42: ps2_letter = 5'd11; 7'h4b: ps2_letter = 5'd12;
    7'h3a: ps2_letter = 5'd13; 7'h31: ps2_letter = 5'd14; 7'h44: ps2_letter = 5'd15;
    7'h4d: ps2_letter = 5'd16; 7'h15: ps2_letter = 5'd17; 7'h2d: ps2_letter = 5'd18;
    7'h1b: ps2_letter = 5'd19; 7'h2c: ps2_letter = 5'd20; 7'h3c: ps2_letter = 5'd21;
    7'h2a: ps2_letter = 5'd22; 7'h1d: ps2_letter = 5'd23; 7'h22: ps2_letter = 5'd24;
    7'h35: ps2_letter = 5'd25; 7'h1a: ps2_letter = 5'd26;
    default: ps2_letter = 5'd0;
    endcase
endfunction

// {valid, mode[1:0], dscan[5:0]} for PS/2 index {E0, code}, given PC shift
function [8:0] ps2_map;
    input [7:0] i;
    input       sh;
    reg   [4:0] l;
    begin
        l = ps2_letter(i[6:0]);
        ps2_map = 9'd0;
        if (!i[7] && l != 5'd0) ps2_map = {1'b1, PASS, K_A + {1'b0, l} - 6'd1};
        else case (i)
        // digits: plain = digit; shifted = PC legend
        8'h45: ps2_map = sh ? {1'b1, SON, 6'h09}  : {1'b1, SOFF, 6'h00};  // 0 )
        8'h16: ps2_map = sh ? {1'b1, SON, 6'h01}  : {1'b1, SOFF, 6'h01};  // 1 !
        8'h1e: ps2_map = sh ? (PS2_US ? {1'b1, SOFF, K_AT} : {1'b1, SON, 6'h02})
                            : {1'b1, SOFF, 6'h02};                         // 2 " (US @)
        8'h26: ps2_map = sh ? {1'b1, SON, 6'h03}  : {1'b1, SOFF, 6'h03};  // 3 £/# -> #
        8'h25: ps2_map = sh ? {1'b1, SON, 6'h04}  : {1'b1, SOFF, 6'h04};  // 4 $
        8'h2e: ps2_map = sh ? {1'b1, SON, 6'h05}  : {1'b1, SOFF, 6'h05};  // 5 %
        8'h36: ps2_map = sh ? {1'b1, SOFF, K_UP}  : {1'b1, SOFF, 6'h06};  // 6 ^ (up arrow)
        8'h3d: ps2_map = sh ? {1'b1, SON, 6'h06}  : {1'b1, SOFF, 6'h07};  // 7 &
        8'h3e: ps2_map = sh ? {1'b1, SON, K_COLON}: {1'b1, SOFF, 6'h08};  // 8 *
        8'h46: ps2_map = sh ? {1'b1, SON, 6'h08}  : {1'b1, SOFF, 6'h09};  // 9 (
        8'h4e: ps2_map = sh ? 9'd0                : {1'b1, SOFF, K_MINUS};// - (_ none)
        8'h55: ps2_map = sh ? {1'b1, SON, K_SEMI} : {1'b1, SON, K_MINUS}; // = +
        8'h54: ps2_map = {1'b1, SON, K_DOWN};                              // [ {
        8'h5b: ps2_map = {1'b1, SON, K_RIGHT};                             // ] }
        8'h4c: ps2_map = sh ? {1'b1, SOFF, K_COLON} : {1'b1, SOFF, K_SEMI};// ; :
        8'h52: ps2_map = sh ? (PS2_US ? {1'b1, SON, 6'h02} : {1'b1, SOFF, K_AT})
                            : {1'b1, SON, 6'h07};                          // ' @ (US ")
        8'h5d: ps2_map = PS2_US ? (sh ? 9'd0 : {1'b1, SON, K_CLEAR})       // US \ |
                                : (sh ? {1'b1, SON, K_AT} : {1'b1, SON, 6'h03}); // UK # ~
        8'h61: ps2_map = sh ? 9'd0 : {1'b1, SON, K_CLEAR};                 // UK \ |
        8'h41: ps2_map = {1'b1, sh ? SON : SOFF, K_COMMA};                 // , <
        8'h49: ps2_map = {1'b1, sh ? SON : SOFF, K_STOP};                  // . >
        8'h4a: ps2_map = {1'b1, sh ? SON : SOFF, K_SLASH};                 // / ?
        8'h29: ps2_map = {1'b1, PASS, K_SPACE};
        8'h5a, 8'hda: ps2_map = {1'b1, PASS, K_ENTER};                     // Enter, KP Enter
        8'h66: ps2_map = {1'b1, PASS, K_LEFT};                             // Backspace
        8'h76: ps2_map = {1'b1, PASS, K_BREAK};                            // Esc
        8'hec: ps2_map = {1'b1, PASS, K_CLEAR};                            // Home
        8'h58: ps2_map = {1'b1, SON, K_0};                                 // Caps Lock = SHIFT+0
        8'hf5: ps2_map = {1'b1, PASS, K_UP};
        8'hf2: ps2_map = {1'b1, PASS, K_DOWN};
        8'heb: ps2_map = {1'b1, PASS, K_LEFT};
        8'hf4: ps2_map = {1'b1, PASS, K_RIGHT};
        // keypad (NumLock on)
        8'h70: ps2_map = {1'b1, SOFF, 6'h00}; 8'h69: ps2_map = {1'b1, SOFF, 6'h01};
        8'h72: ps2_map = {1'b1, SOFF, 6'h02}; 8'h7a: ps2_map = {1'b1, SOFF, 6'h03};
        8'h6b: ps2_map = {1'b1, SOFF, 6'h04}; 8'h73: ps2_map = {1'b1, SOFF, 6'h05};
        8'h74: ps2_map = {1'b1, SOFF, 6'h06}; 8'h6c: ps2_map = {1'b1, SOFF, 6'h07};
        8'h75: ps2_map = {1'b1, SOFF, 6'h08}; 8'h7d: ps2_map = {1'b1, SOFF, 6'h09};
        8'h71: ps2_map = {1'b1, SOFF, K_STOP};
        8'h79: ps2_map = {1'b1, SON, K_SEMI};                              // KP +
        8'h7b: ps2_map = {1'b1, SOFF, K_MINUS};                            // KP -
        8'h7c: ps2_map = {1'b1, SON, K_COLON};                             // KP *
        8'hca: ps2_map = {1'b1, SOFF, K_SLASH};                            // KP /
        default: ps2_map = 9'd0;
        endcase
    end
endfunction

// membrane: index 0..39 = r*5+c, 40..55 = extended key bit (i-40)
function [8:0] mem_map;
    input [5:0] i;
    input       sym;
    reg   [5:0] d;
    begin
        // plain key: Spectrum half-rows A8..A15
        case (i)
        6'd1:  d = 6'h2a; 6'd2:  d = 6'h28; 6'd3:  d = 6'h13; 6'd4:  d = 6'h26;  // Z X C V
        6'd5:  d = 6'h11; 6'd6:  d = 6'h23; 6'd7:  d = 6'h14; 6'd8:  d = 6'h16;  // A S D F
        6'd9:  d = 6'h17;                                                     // G
        6'd10: d = 6'h21; 6'd11: d = 6'h27; 6'd12: d = 6'h15; 6'd13: d = 6'h22;  // Q W E R
        6'd14: d = 6'h24;                                                     // T
        6'd15: d = 6'h01; 6'd16: d = 6'h02; 6'd17: d = 6'h03; 6'd18: d = 6'h04;  // 1 2 3 4
        6'd19: d = 6'h05;                                                     // 5
        6'd20: d = 6'h00; 6'd21: d = 6'h09; 6'd22: d = 6'h08; 6'd23: d = 6'h07;  // 0 9 8 7
        6'd24: d = 6'h06;                                                     // 6
        6'd25: d = 6'h20; 6'd26: d = 6'h1f; 6'd27: d = 6'h19; 6'd28: d = 6'h25;  // P O I U
        6'd29: d = 6'h29;                                                     // Y
        6'd30: d = K_ENTER; 6'd31: d = 6'h1c; 6'd32: d = 6'h1b; 6'd33: d = 6'h1a; // ENT L K J
        6'd34: d = 6'h18;                                                     // H
        6'd35: d = K_SPACE; 6'd37: d = 6'h1d; 6'd38: d = 6'h1e; 6'd39: d = 6'h12; // SPC M N B
        default: d = 6'h3f;                   // CAPS (0), SYM (36), extended
        endcase
        mem_map = (d == 6'h3f) ? 9'd0 : {1'b1, PASS, d};
        if (sym && i < 6'd40) case (i)       // SYMBOL SHIFT legends the Dragon has
            6'd1:  mem_map = {1'b1, SOFF, K_COLON};   // Z :
            6'd2:  mem_map = {1'b1, SON, 6'h03};      // X £ -> #
            6'd3:  mem_map = {1'b1, SON, K_SLASH};    // C ?
            6'd4:  mem_map = {1'b1, SOFF, K_SLASH};   // V /
            6'd5:  mem_map = {1'b1, SON, K_AT};       // A ~
            6'd7:  mem_map = {1'b1, SON, K_CLEAR};    // D backslash
            6'd8:  mem_map = {1'b1, SON, K_DOWN};     // F { -> [
            6'd9:  mem_map = {1'b1, SON, K_RIGHT};    // G } -> ]
            6'd13: mem_map = {1'b1, SON, K_COMMA};    // R <
            6'd14: mem_map = {1'b1, SON, K_STOP};     // T >
            6'd15: mem_map = {1'b1, SON, 6'h01};      // 1 !
            6'd16: mem_map = {1'b1, SOFF, K_AT};      // 2 @
            6'd17: mem_map = {1'b1, SON, 6'h03};      // 3 #
            6'd18: mem_map = {1'b1, SON, 6'h04};      // 4 $
            6'd19: mem_map = {1'b1, SON, 6'h05};      // 5 %
            6'd24: mem_map = {1'b1, SON, 6'h06};      // 6 &
            6'd23: mem_map = {1'b1, SON, 6'h07};      // 7 '
            6'd22: mem_map = {1'b1, SON, 6'h08};      // 8 (
            6'd21: mem_map = {1'b1, SON, 6'h09};      // 9 )
            6'd25: mem_map = {1'b1, SON, 6'h02};      // P "
            6'd26: mem_map = {1'b1, SOFF, K_SEMI};    // O ;
            6'd27: mem_map = {1'b1, SOFF, K_AT};      // I (AT) @
            6'd31: mem_map = {1'b1, SON, K_MINUS};    // L =
            6'd32: mem_map = {1'b1, SON, K_SEMI};     // K +
            6'd33: mem_map = {1'b1, SOFF, K_MINUS};   // J -
            6'd34: mem_map = {1'b1, SOFF, K_UP};      // H ^
            6'd37: mem_map = {1'b1, SOFF, K_STOP};    // M .
            6'd38: mem_map = {1'b1, SOFF, K_COMMA};   // N ,
            6'd39: mem_map = {1'b1, SON, K_COLON};    // B *
            6'd30, 6'd35: ;                           // ENTER, SPACE unchanged
            default: mem_map = 9'd0;
        endcase
        case (i)                             // extended keys (membrane.vhd order)
        6'd41: mem_map = {1'b1, PASS, K_UP};          // UP
        6'd42: mem_map = {1'b1, SON, K_0};            // CAPS LOCK = SHIFT+0
        6'd46: mem_map = {1'b1, PASS, K_BREAK};       // BREAK
        6'd47: mem_map = {1'b1, PASS, K_CLEAR};       // EDIT = CLEAR
        6'd48: mem_map = {1'b1, SOFF, K_SEMI};        // ;
        6'd49: mem_map = {1'b1, SON, 6'h02};          // "
        6'd50: mem_map = {1'b1, SOFF, K_COMMA};       // ,
        6'd51: mem_map = {1'b1, SOFF, K_STOP};        // .
        6'd52: mem_map = {1'b1, PASS, K_LEFT};        // DELETE
        6'd53: mem_map = {1'b1, PASS, K_RIGHT};       // RIGHT
        6'd54: mem_map = {1'b1, PASS, K_LEFT};        // LEFT
        6'd55: mem_map = {1'b1, PASS, K_DOWN};        // DOWN
        6'd40, 6'd43, 6'd44, 6'd45: mem_map = 9'd0;   // EXTEND, GRAPH, TRUE/INV VIDEO
        default: ;
        endcase
    end
endfunction

wire        pc_shift = p_down[8'h12] | p_down[8'h59];
// membrane and joysticks, registered once more (ks3_top's scanners give
// clk_sys registers already): no input-to-logic paths, and the simulator
// evaluates the key and joystick logic on clk edges only
reg  [39:0] mem_k = 40'd0;
reg  [15:0] mem_x = 16'd0;
reg  [11:0] joy_lq = 12'd0, joy_rq = 12'd0;
always @(posedge clk_sys) begin mem_k <= mem_keys; mem_x <= mem_ext; joy_lq <= joy_l; joy_rq <= joy_r; end
wire        mem_sym  = mem_k[36];
// NMI button held: the digit rows (A11, A12 = indices 15..24) are function keys,
// and M (37) is the menu hotkey
wire [55:0] mem_eff  = {mem_x, mem_k} & ~({46'd0, {10{bmf}}} << 15) & ~{18'd0, bmf, 37'd0};

reg  [8:0]  ks = 9'd0;
reg  [55:0] k_acc = 56'd0, keys = 56'd0;
reg         k_on = 1'b0, k_off = 1'b0;
wire [8:0]  k_ent = ks[8] ? mem_map(ks[5:0], mem_sym) : ps2_map(ks[7:0], pc_shift);
wire        k_prs = ks[8] ? (ks[7:0] < 8'd56 && mem_eff[ks[5:0]]) : p_down[ks[7:0]];
always @(posedge clk_sys) begin
    if (ks == 9'd312) begin                   // 0..255 PS/2, 256..311 membrane, 312 publish
        ks <= 9'd0;
        keys <= k_acc;
        keys[K_SHIFT] <= k_on | (!k_off & (pc_shift | mem_k[0]));
        k_acc <= 56'd0; k_on <= 1'b0; k_off <= 1'b0;
    end else ks <= ks + 9'd1;
    if (ks != 9'd312 && k_prs && k_ent[8]) begin
        k_acc[k_ent[5:0]] <= 1'b1;
        if (k_ent[7:6] == SON)  k_on  <= 1'b1;
        if (k_ent[7:6] == SOFF) k_off <= 1'b1;
    end
end

// Function keys (press edge): F1 reboot to Next, F2 VGA scandoubler,
// F4/F12 Dragon reset, F7 scanline weight.  Membrane: NMI button + digit.
wire [3:0] fk = {p_down[8'h02] | (bmf & mem_k[23]),                  // F7 / NMI+7
                 p_down[8'h0c] | p_down[8'h07] | (bmf & mem_k[18]),  // F4, F12 / NMI+4
                 p_down[8'h06] | (bmf & mem_k[16]),                  // F2 / NMI+2
                 p_down[8'h05] | (bmf & mem_k[15])};                 // F1 / NMI+1
/* verilator lint_off UNUSEDSIGNAL */
reg  [3:0] fk_q = 4'd0;                    // [2] unused: reset is level
/* verilator lint_on UNUSEDSIGNAL */
reg        key_reboot = 1'b0, vga_sd_t = 1'b0;
reg  [1:0] scan_t = 2'd0;
always @(posedge clk_sys) begin
    fk_q <= fk;
    if (fk[0] & ~fk_q[0] & !loading) key_reboot <= 1'b1;
    if (fk[1] & ~fk_q[1]) vga_sd_t <= ~vga_sd_t;
    if (fk[3] & ~fk_q[3]) scan_t <= scan_t + 2'd1;
end
// The helper flushes disk writes to the SD card first (REBOOT register); if
// it doesn't answer, the reboot happens anyway after 2^28 clks (9.4 s).
wire        h_reboot;
reg  [28:0] rb_wait = 29'd0;
always @(posedge clk_sys) if ((key_reboot | btn_reboot) && !rb_wait[28]) rb_wait <= rb_wait + 29'd1;
assign reboot = h_reboot | rb_wait[28];
wire vga_15k = VIDEO_FB == 0 && !(cfg_sd ^ vga_sd_t);   // no 15 kHz with the frame buffer
wire [1:0] scan_w = cfg_scan + scan_t;

// ===========================================================================
// Core reset and the machine
// ===========================================================================

// Cold reset: power-on, loading and the helper's hold; >= 33791 clks from
// the request (D64: 66559, the core clears its RAM meanwhile: RAM_CLEAR,
// XRoar's hard reset) and 1023 after the loader.  The Dragon reset (RESET button short
// press, F4/F12, NMI+4) is the core's warm reset (XRoar soft reset: RAM kept,
// BASIC warm-starts); held keys keep the CPU in its reset sequence.
reg  [16:0] rst_cnt = 17'd0;
always @(posedge clk_sys)
    if (por || h_cart_go || h_rom_go) rst_cnt <= COCO != 0 || (h_rom_go ? h_rom_d64 : m64 && !por) ? 17'd66559 : 17'd33791;
    else if (loading) rst_cnt <= rst_cnt > 17'd1023 ? rst_cnt - 17'd1 : 17'd1023;
    else if (rst_cnt != 17'd0) rst_cnt <= rst_cnt - 17'd1;
// Machine clock (pkg2): ks3_top takes clk_sys and, genlocked, the video
// clocks from one of two MMCM chains through BUFGMUX_CTRLs (docs/BOARD.md
// "Clocking").  Both chains always run, so a switch is glitch-free and the
// board, helper included, keeps running through it.  The select follows m64,
// i.e. it changes inside the cold reset that changes the machine (power-on:
// Dragon 32 clocks; a Dragon 64 in d32next.cfg switches before the single
// cold start).  vid_hold covers 64 clks before to 448 after the switch: the
// serialisers' CLK and CLKDIV muxes switch at different instants.
reg  [8:0]  ck_t = 9'd0;
wire        ck_sw = ck_t != 9'd0 || clk_d64 != m64;
always @(posedge clk_sys) begin
    if (ck_sw) ck_t <= ck_t + 9'd1;
    if (ck_t == 9'd63) clk_d64 <= m64;
    vid_hold <= VIDEO_FB == 0 && ck_sw;
end
wire core_reset = rst_cnt != 17'd0 || hold || ck_sw;   // released synchronously
wire warm_reset = btn_reset_rq | fk[2];

// Joysticks: Next left connector -> Dragon right joystick (port 0, fire PA0),
// right connector -> Dragon left joystick (port 1, fire PA1).  Axes at the
// extremes (XRoar 0 / 65535) or centre (32767 = XRoar with no joystick).
function [15:0] axis;
    input lo, hi;
    axis = lo ? 16'd0 : hi ? 16'd65535 : 16'd32767;
endfunction
wire [63:0] joy_axis = {axis(joy_rq[3], joy_rq[2]), axis(joy_rq[1], joy_rq[0]),
                        axis(joy_lq[3], joy_lq[2]), axis(joy_lq[1], joy_lq[0])};
wire [1:0]  joy_fire = {|joy_rq[6:4], |joy_lq[6:4]};    // A, C or B

// Tape in: the official issue 5 top's EAR conditioning (zxnext_top_issue5.vhd,
// debounce.vhd and symmetric_relaxation.vhd by Alvin Albrecht, GPLv3):
// reject pulses < 1.14 us (2 samples at 1.75 MHz), then relax a level held
// for 1.15 ms (64 x 18 us) to 0.  cas_in = level >= 0.5: a relaxed (idle)
// input gives 1, which is XRoar's "no tape" level.
reg  [1:0] ear_s = 2'b11;
reg        ear_q = 1'b1, ear_db = 1'b1, ear_d = 1'b1, ear_x = 1'b0;
reg  [1:0] ear_c = 2'd0;
reg  [6:0] ear_r = 7'd0;
reg  [8:0] ear_div = 9'd0;
always @(posedge clk_sys) begin
    ear_div <= ear_div + 9'd1;
    ear_q <= ear;
    ear_s <= {ear_s[0], ear_q};
    if (ear_s[0] ^ ear_s[1]) ear_c <= 2'd0;
    else if (ear_div[3:0] == 4'd15 && !ear_c[1]) ear_c <= ear_c + 2'd1;   // 1.78 MHz
    if (ear_c[1]) ear_db <= ear_s[1];
    ear_d <= ear_db;
    if (ear_db != ear_d) ear_r <= 7'd0;
    else if (&ear_div && !ear_r[6]) ear_r <= ear_r + 7'd1;                // 18 us
    ear_x <= ear_r[6] ? 1'b0 : ear_db;
end
wire cas_in = !ear_x;

wire [3:0]  pixel;
wire        pix_valid, line_start, frame_start, pix_blank;
wire [5:0]  dac;
wire        sbs_enabled, sbs_level, mux_enabled, cas_motor;
wire [1:0]  mux_source;
reg         diag = 1'b0;
wire        menu;                             // helper menu open (OSD shown, keys to the helper)
wire        h_pause;                          // helper pause request (menu | PAUSE register)
wire [1:0]  h_vid_art;                        // helper VIDEO [1:0] (M7): artefacts 0 off, 1 KBRW, 2 KRBW
wire [3:0]  h_turbo;                          // helper TURBO (M10.2): dragon_core turbo, [3] fast_media (M10.3)
wire [1:0]  h_mmu;                            // helper MMU (M9.2), taken by the core at its cold reset
wire [3:0]  h_becker;                         // helper BECKER (P1/P2): [0] on, [3:1] UART rate
wire [7:0]  bk_tx_data;
wire        bk_tx_valid, bk_rx_ready;
reg  [7:0]  bk_rx_data = 8'd0;
reg         bk_rx_valid = 1'b0;

// Pi UART (P2): the core's Becker byte queues to the Pi's PL011 on GPIO
// 14/15, 8N1, at HW BECKER [3:1] (115200 .. 2000000 baud), with flow control
// both ways: pi_rts_n is high (stop) while the core's receive queue has
// < 16 bytes free (the PL011 finishes the byte it is sending, and the queue
// takes it), and a low pi_cts_n (the Pi's RTS; the Pi pulls GPIO 17 down
// when it doesn't drive it) lets a byte start.  Bit timing: a 24-bit
// fractional accumulator per direction, u_inc = rate / clk_sys * 2^24 (the
// clock of the running chain, clk_d64; error <= 1 clk_sys, 35 ns, plus the
// table's rounding, < 1 ppm); the receiver samples each bit at its middle
// (counted from the falling start edge), drops a byte with a bad start or
// stop bit.  Idle (Becker off): pins released, both sides idle.
localparam [31:0] F_A = COCO == 0 ? 32'd28637566 : COCO_PAL != 0 ? 32'd28472222 : 32'd28636364;   // clk_sys: D32 / CoCo
localparam [31:0] F_B = 32'd28437500;                                                             // Dragon 64
function [23:0] uinc(input [31:0] r, input [31:0] f);   // constant arguments only (folded)
    /* verilator lint_off UNUSEDSIGNAL */
    reg [55:0] q;
    /* verilator lint_on UNUSEDSIGNAL */
    begin q = ({24'd0, r} << 24) / {24'd0, f}; uinc = q[23:0]; end
endfunction
reg  [23:0] u_inc;
always @* case ({clk_d64, h_becker[3:1]})
    4'h0: u_inc = uinc(115200, F_A);  4'h8: u_inc = uinc(115200, F_B);
    4'h1: u_inc = uinc(230400, F_A);  4'h9: u_inc = uinc(230400, F_B);
    4'h2: u_inc = uinc(460800, F_A);  4'ha: u_inc = uinc(460800, F_B);
    4'h3: u_inc = uinc(921600, F_A);  4'hb: u_inc = uinc(921600, F_B);
    4'h4: u_inc = uinc(1000000, F_A); 4'hc: u_inc = uinc(1000000, F_B);
    4'h5: u_inc = uinc(1500000, F_A); 4'hd: u_inc = uinc(1500000, F_B);
    4'h6, 4'h7: u_inc = uinc(2000000, F_A);
    default: u_inc = uinc(2000000, F_B);
endcase
assign pi_on = h_becker[0];
assign pi_rts_n = !(pi_on && bk_rx_ready);
reg  [1:0]  u_rx = 2'b11, u_cts = 2'b11;      // synchronisers
reg  [24:0] u_ta = 25'd0, u_ra = 25'd0;       // bit phase accumulators (+ carry)
reg  [3:0]  u_tn = 4'd0, u_rn = 4'd0;         // bits left to send / to receive
reg  [8:0]  u_ts = 9'h1ff;                    // send shift register {stop, data}
always @(posedge clk_sys) begin
    u_rx <= {u_rx[0], pi_rxd}; u_cts <= {u_cts[0], pi_cts_n};
    bk_rx_valid <= 1'b0;
    if (!pi_on) begin
        u_tn <= 4'd0; u_rn <= 4'd0; pi_txd <= 1'b1;
    end else begin
        if (u_tn == 4'd0) begin
            if (bk_tx_valid && !u_cts[1]) begin   // taken by the core in this clk (bk_tx_ready)
                pi_txd <= 1'b0; u_ts <= {1'b1, bk_tx_data}; u_tn <= 4'd10; u_ta <= 25'd0;
            end
        end else begin
            u_ta <= {1'b0, u_ta[23:0]} + {1'b0, u_inc};
            if (u_ta[24]) begin
                pi_txd <= u_ts[0]; u_ts <= {1'b1, u_ts[8:1]}; u_tn <= u_tn - 4'd1;
            end
        end
        if (u_rn == 4'd0) begin
            if (!u_rx[1]) begin u_rn <= 4'd10; u_ra <= 25'h0800000; end   // start edge: half a bit to its middle
        end else begin
            u_ra <= {1'b0, u_ra[23:0]} + {1'b0, u_inc};
            if (u_ra[24]) begin
                u_rn <= u_rn == 4'd10 && u_rx[1] ? 4'd0 : u_rn - 4'd1;   // a glitch, not a start bit
                if (u_rn != 4'd10 && u_rn != 4'd1) bk_rx_data <= {u_rx[1], bk_rx_data[7:1]};
                bk_rx_valid <= u_rn == 4'd1 && u_rx[1];                      // stop bit: the byte
            end
        end
    end
end
wire        h_mr_req, h_mr_we, h_mr_ack;      // helper -> dragon_core media register port
wire [9:0]  h_mr_addr;
wire [31:0] h_mr_wdata, h_mr_rdata;
reg         c_pause = 1'b0;                   // dragon_core pause (below: video write side)
wire        dbg_stop;                         // dragon_core debug unit stop (M11)
wire        c_warm;                           // dragon_core applies a warm reset (its video re-phases)
reg  [1:0]  rs = 2'b00;                       // [0] since c_warm: the core's video is off the output's frame grid
wire        c_stop = c_pause | dbg_stop | rs[0];   // the write side runs its own stream (core stopped or re-phased)

/* verilator lint_off PINCONNECTEMPTY */
// ROMs: STANDALONE in the core's BRAM (the loader copies them); else read
// from SRAM through the ROM port (M5h): BASIC from ROM_PAGE (D64 ROM 1:
// ROM2_PAGE), the cartridge from its page (cart_src, 16 KiB aligned) or
// DragonDOS from DOS_PAGE (8 KiB, mirrored).  The loader still reads them
// at each load for the CRCs (and the same core start time).
dragon_core #(.RAM_INIT(RAM_INIT), .RAM_CLEAR(1), .D64(STANDALONE == 0 && COCO == 0), .XROM(STANDALONE == 0),
              .COCO(COCO), .COCO_PAL(COCO_PAL), .VDG_T1(VDG_T1), .DEAD1(DEAD1)) core (
    .clk(clk_sys), .ce(ce), .reset(core_reset), .reset_warm(warm_reset),
    .rom_we(rom_we), .rom_addr(rom_addr), .rom_din(rom_din),
    .cart_we(cart_we), .cart_addr(rom_addr[13:0]), .cart_din(rom_din),
    .xm_rom0({1'b0, ROM_PAGE}), .xm_rom1({1'b0, ROM2_PAGE}), .xm_romp({1'b0, FP_PAGE}),
    .xm_cart(cart_on ? cart_src[21:14] : {1'b0, DOS_PAGE}), .xm_cart8k(!cart_on),
    .xm_req(xm_req), .xm_addr(xm_addr), .xm_we(xm_we), .xm_wdata(xm_wdata), .xm_rdata(s_rdata[7:0]), .xm_ack(s_done && gnt == 3'd5),
    .cart_present(cart_on | dos_on), .cart_autorun(CART_AUTORUN != 0 && !dos_on),
    // media: SRAM port through the arbiter, register port from the helper
    .cart_dos(dos_on), .d64(m64), .pause(c_pause), .turbo(h_turbo[2:0]), .fast_media(h_turbo[3]), .mmu(h_mmu),
    .becker(h_becker[0]), .bk_tx_data(bk_tx_data), .bk_tx_valid(bk_tx_valid), .bk_tx_ready(pi_on && u_tn == 4'd0 && !u_cts[1]),
    .bk_rx_data(bk_rx_data), .bk_rx_valid(bk_rx_valid), .bk_rx_ready(bk_rx_ready),
    .med_req(c_dsk_req), .med_we(c_dsk_we), .med_addr(c_dsk_addr), .med_wdata(c_dsk_wdata),
    .med_rdata(dsk_rdata), .med_ack(dsk_ack),
    .mr_req(h_mr_req), .mr_we(h_mr_we), .mr_addr(h_mr_addr), .mr_wdata(h_mr_wdata),
    .mr_rdata(h_mr_rdata), .mr_ack(h_mr_ack),
    .keys(diag || menu ? 56'd0 : keys), .joy_axis(joy_axis), .joy_fire(joy_fire), .cas_in(cas_in),
    .pixel(pixel), .pix_valid(pix_valid), .line_start(line_start),
    .frame_start(frame_start), .burst(), .pix_blank(pix_blank), .in_padding(),
    .hs_n(), .fs_n(),
    .dac(dac), .sbs_enabled(sbs_enabled), .sbs_level(sbs_level),
    .mux_enabled(mux_enabled), .mux_source(mux_source), .cas_motor(cas_motor),
    .cyc_end(), .cyc_addr(), .cyc_rnw(), .cyc_data(), .irq(), .firq(),
    .sam_cr(), .vmode(), .dbg_stop(dbg_stop), .warm(c_warm));
/* verilator lint_on PINCONNECTEMPTY */
// drive / tape flags for the diagnostics screen (the helper's CTRL writes)
reg [4:0] mr_ctrl = 5'd0;
always @(posedge clk_sys) if (h_mr_req && h_mr_we && h_mr_addr == 10'd0) mr_ctrl <= h_mr_wdata[4:0];

// Tape out: XRoar's tape output is the DAC (PIA1 PA7..2); the MIC pin is
// one bit, so it is the DAC's top bit (level >= mid-scale).
always @(posedge clk_sys) mic <= dac[5];

// ===========================================================================
// Audio: XRoar sound.c mixer (measured Dragon levels, 4095 = 4.70 V):
//   mux on : source * gain[src][sbs] + offset[src][sbs]
//   mux off: SBS on: single-bit offset; SBS off: bus holds its level
// sbs index: 0 = SBS disabled, 1 = enabled low, 2 = enabled high.
// The tape source is XRoar's idle 0.5 level.  Cartridge/AY: 0.
// Diagnostics: square-wave test tone, 500 Hz left, 1000 Hz right.
// ===========================================================================

wire [1:0]  sx = !sbs_enabled ? 2'd0 : sbs_level ? 2'd2 : 2'd1;
reg  [11:0] dac_k, dac_o, mix;
reg  [11:0] audio = 12'd0;
/* verilator lint_off UNUSEDSIGNAL */
wire [17:0] dac_p = {12'd0, dac} * {6'd0, dac_k};
/* verilator lint_on UNUSEDSIGNAL */
always @* begin
    case (sx)                       // round(g * 871.28 * 64/63), round(o * 871.28)
    2'd0:    begin dac_k = 12'd3983; dac_o = 12'd174;  end   // 4.50, 0.20
    2'd1:    begin dac_k = 12'd2514; dac_o = 12'd157;  end   // 2.84, 0.18
    default: begin dac_k = 12'd3009; dac_o = 12'd1133; end   // 3.40, 1.30
    endcase
    mix = audio;
    if (mux_enabled) case (mux_source)
        2'd0:    mix = dac_o + dac_p[17:6];
        2'd1:    mix = sx == 2'd0 ? 12'd2004 : sx == 2'd1 ? 12'd1568 : 12'd2265;
        default: mix = sx == 2'd0 ? 12'd0 : sx == 2'd1 ? 12'd157 : 12'd1133;
    endcase
    else if (sbs_enabled) mix = sbs_level ? 12'd3398 : 12'd0;
end
always @(posedge clk_sys) audio <= core_reset ? 12'd0 : mix;

reg [15:0] tn_l = 16'd0, tn_r = 16'd0;
reg        sq_l = 1'b0, sq_r = 1'b0;
always @(posedge clk_sys) begin
    tn_l <= tn_l == 16'd28437 ? 16'd0 : tn_l + 16'd1;
    tn_r <= tn_r == 16'd14218 ? 16'd0 : tn_r + 16'd1;
    if (tn_l == 16'd0) sq_l <= ~sq_l;
    if (tn_r == 16'd0) sq_r <= ~sq_r;
end
assign audio_l = diag ? (sq_l ? 12'd2800 : 12'd1300) : audio;
assign audio_r = diag ? (sq_r ? 12'd2800 : 12'd1300) : audio;

// audio to clk_pix: snapshot every 512 clks with a toggle (55.5 kHz)
reg  [8:0]  a_div = 9'd0;
reg  [11:0] a_xl = 12'd0, a_xr = 12'd0;
reg         a_tog = 1'b0;
always @(posedge clk_sys) begin
    a_div <= a_div + 9'd1;
    if (a_div == 9'd0) begin a_xl <= audio_l; a_xr <= audio_r; a_tog <= ~a_tog; end
end

// ===========================================================================
// Diagnostics screen.  diag_rom.v (generated by tools/board/diag_gen.py)
// gives the template: 45 x 36 cells of 8 x 8 font pixels, one font pixel =
// 2 ticks x 1 input line (16 x 16 output px per cell) over the visible
// window; cells show text, colour bars, or a live hex digit / bit of
// diag_hv / diag_bv (field order as in diag_gen.py).  Per tick: the template
// (BRAM) is read for the position two ticks ahead, decoded into d_* for the
// next tick, and the font row gives the pixel of this tick.
// ===========================================================================

reg  [25:0] dg_win = 26'd0;
reg  [3:0]  dg_q = 4'd0;

reg  [15:0] in_fr = 16'd0, out_fr = 16'd0;
reg  [2:0]  of_s = 3'b000, vl_s = 3'b000;
reg  [7:0]  relocks_p = 8'd0, relocks = 8'd0;
reg         of_tog = 1'b0, lockd = 1'b0, fb_valid = 1'b0;
reg         vl_p = 1'b0;
always @(posedge clk_sys) begin
    if (por) dg_win <= 26'd0;
    else if (dg_win != DIAG_WIN) dg_win <= dg_win + 26'd1;
    if (!por && dg_win != DIAG_WIN && bmf) diag <= 1'b1;   // NMI held at start
    dg_q <= {p_down[8'h09], bmf & mem_k[7], dg_q[3:2]};
    if ((dg_q[3] & ~dg_q[1]) | (dg_q[2] & ~dg_q[0])) diag <= ~diag;   // F10, NMI+D
    of_s <= {of_s[1:0], of_tog};
    if (of_s[2] ^ of_s[1]) out_fr <= out_fr + 16'd1;
    vl_s <= {vl_s[1:0], lockd};
    relocks <= relocks_p;                     // display only (may be caught mid-change)
end

wire [511:0] diag_hv = {320'd0, 3'b000, mr_ctrl[4], 3'b000, cfg_hsnd, 2'b00, cfg_scan,
                        3'b000, cfg_sd, 3'b000, vl_s[2], 3'b000, lock_s[1], 3'b000, dos_on,
                        mr_ctrl[3:0], 3'b000, cart_on, 3'b000, cfg_ok, relocks, out_fr, in_fr,
                        p_hist, ~cart_crc, ~rom_crc};
wire [127:0] diag_bv = {40'd0, ~btn_drive_n, bmf, brst, cas_motor, mic, cas_in, ear_x, ear_s[1],
                        joy_rq, joy_lq, mem_x, mem_k};

// Pause (helper menu, dragon_core `pause`): the core's ticks stop, so its
// pixel stream stops (its outputs hold).  The write side then runs on by
// itself at the Dragon's cadence (912 ticks x 312 lines) showing the border
// colour of the last frame with the OSD on top (the menu is opaque and covers
// the active area), so the picture holds steady and the output keeps its
// lock.  The core resumes only when this stream is back at the position where
// it paused (a whole number of frames later, <= 20 ms after the request
// ends): the stream it then continues is seamless.  c_pause changes only at
// ce clks (the warm reset hold below: in the clk before one), so the core
// sees whole ticks.  The pause starts only once the
// write side is aligned with the core's frame (a core frame start since the
// last cold reset); a cold reset (re-phases the Dragon's video) ends it.
// M11: a debug stop (dragon_core dbg_stop) is timed by the core: it holds
// itself in a ce clk at an instruction boundary (dbg_stop is high in that clk
// already, so c_stop takes over the stream there, with no gap), c_pause is
// set in that clk with pz = the core's last written position, and it is
// released by the same rule once the stop has ended (GO), so the stream is
// seamless again.  No fs_seen wait: a breakpoint at the first instruction
// (tick 64) works; the replacement stream is continuous before the first
// frame start too (sim/board dbg.script "boot bp").
// Warm reset (ROADMAP 7): the Dragon reset (red button, F4/F12, NMI+4)
// re-phases the core's video as XRoar's soft reset does (dragon_core "Warm
// reset": the VDG line restarts at R, scanline 0), so its next frames would
// leave the output's frame grid and the genlock would be lost (a malformed
// frame, a blank on HDMI monitors).  From R (c_warm) the write side runs its
// own stream (rs[0], as during a pause) while the core runs on.  The core's
// frames are regular again from its second frame start of the new phase: the
// first follows the first scanline wrap after R, which (PAL) still lacks the
// padding lines its frame start sits on (the VDG's padding counter runs on
// over the reset), so that frame has 287 lines; NTSC is regular one frame
// earlier.  Frame starts count (rs[1] = one seen) from 2047 core ticks after
// R (rs_t): earlier ones are the old phase's, in the 4 ticks of the stream's
// pipeline or one left pending on the first new line.  The second ends rs,
// and unless the write side is just at the end of its frame the core is held
// there (c_pause, pz = the frame's last tick) until it is.  So the core's
// frame starts where the output expects it and every later frame follows: no
// relock, the Dragon exact, only the wall-clock moment it resumes moves (by
// < 1 frame; the picture shows the border for 2-3 frames).  That
// frame start is visible in the clk before the ce clk that takes it, so
// c_pause is set there and the tick is not run (the shape of a debug stop).
// VIDEO_FB builds do not genlock: their frame buffer takes the re-phased
// frames as they come (no rs).
// Video standard (M7): NTSC CoCo 262 input lines a frame, 240 shown; else 312 / 288.
localparam       NTSC  = COCO != 0 && COCO_PAL == 0;
localparam [8:0] FL    = NTSC ? 9'd262 : 9'd312;     // input lines per frame
localparam [8:0] VIS_L = NTSC ? 9'd240 : 9'd288;     // visible input lines (window from V_START)
// write side position (also used by the line buffers and the frame buffer)
reg  [9:0] wx = 10'd0;
reg  [8:0] wl = 9'd0;
reg  [9:0] pz_x = 10'd0;
reg  [8:0] pz_l = 9'd0;
reg  [3:0] bord = 4'd8;
reg        fs_seen = 1'b0;                    // a core frame start since the last cold reset
reg [10:0] rs_t = 11'd0;                      // core ticks since c_warm (saturates)
wire       v_ls = wx >= 10'd911;
wire       e_ls = c_stop ? v_ls : line_start;
wire       e_fs = c_stop ? v_ls && wl >= FL - 9'd1 : frame_start;
wire [9:0] wx_n = e_ls ? 10'd0 : wx + 10'd1;
wire [8:0] wl_n = !e_ls ? wl : e_fs ? 9'd0 : wl + 9'd1;
wire       wr   = ce && (c_stop || pix_valid);

always @(posedge clk_sys) begin
    if (wr && !c_stop && wx_n == H_START && wl_n == V_START + 9'd8 && !pix_blank) bord <= pixel;
    if (wr && !c_stop && line_start && frame_start) fs_seen <= 1'b1;
    if (ce && !c_pause && !dbg_stop) begin    // the core ticks
        if (rs_t != 11'h7ff) rs_t <= rs_t + 11'd1;
        if (rs[0] && rs_t == 11'h7ff && line_start && frame_start) rs[1] <= 1'b1;
    end
    if (VIDEO_FB == 0 && c_warm) begin rs <= 2'b01; rs_t <= 11'd0; end
    if (!ce && rs == 2'b11 && !c_pause && line_start && frame_start) begin
        rs <= 2'b00;
        if (!v_ls || wl < FL - 9'd1) begin c_pause <= 1'b1; pz_x <= 10'd911; pz_l <= FL - 9'd1; end
    end
    if (ce) begin
        if (!c_pause && dbg_stop) begin
            c_pause <= 1'b1;
            pz_x <= wx; pz_l <= wl;
        end else if (!c_pause && h_pause && fs_seen) begin
            c_pause <= 1'b1;
            pz_x <= wr ? wx_n : wx; pz_l <= wr ? wl_n : wl;
        end
        if (c_pause && !h_pause && !dbg_stop && wx_n == pz_x && (wl_n == pz_l || pz_l > FL - 9'd1)) c_pause <= 1'b0;
    end
    if (core_reset) begin c_pause <= 1'b0; fs_seen <= 1'b0; rs <= 2'b00; end
end

wire [9:0] dx = wx_n + 10'd1 - H_START;       // next tick's position in the window
/* verilator lint_off UNUSEDSIGNAL */
wire [9:0] dx2 = wx_n + 10'd2 - H_START;      // the one after: template read
/* verilator lint_on UNUSEDSIGNAL */
wire [8:0] dy = wl_n - V_START;
wire [8:0] d_code;
wire [7:0] d_bits;
reg  [5:0] d_ch = 6'd0;
reg  [3:0] d_fg = 4'd0;
reg  [2:0] d_gy = 3'd0, d_gx = 3'd0;
reg        d_on = 1'b0, d_solid = 1'b0;
wire [3:0] d_nib = diag_hv[{d_code[6:0], 2'b00} +: 4];
wire       d_bit = diag_bv[d_code[6:0]];
diag_rom #(.VIDEO_FB(VIDEO_FB), .STANDALONE(STANDALONE)) drom (
    .clk(clk_sys), .en(wr), .row(dy[8:3]), .col(dx2[9:4]), .code(d_code),
    .ch(d_ch), .gy(d_gy), .bits(d_bits));
always @(posedge clk_sys)
    if (wr) begin
        d_on <= dx < 10'd720 && dy < VIS_L;
        d_gy <= dy[2:0]; d_gx <= dx[3:1];
        d_solid <= !d_code[8] && d_code[7];
        d_ch <= d_code[5:0];
        d_fg <= dy[8:3] == 6'd0 ? 4'd1 : 4'd4;         // header YELLOW, text WHITE
        if (!d_code[8] && d_code[7]) d_fg <= d_code[3:0];
        if (d_code[8] && !d_code[7]) begin              // hex digit, GREEN
            d_ch <= d_nib < 4'd10 ? 6'h30 + {2'b00, d_nib} : {2'b00, d_nib} - 6'd9;
            d_fg <= 4'd0;
        end
        if (d_code[8] && d_code[7]) begin               // bit: 1 YELLOW, 0 GREEN
            d_ch <= d_bit ? 6'h31 : 6'h30;
            d_fg <= d_bit ? 4'd1 : 4'd0;
        end
    end
wire [3:0] d_pix = !d_on ? 4'd8 : d_solid || d_bits[3'd7 - d_gx] ? d_fg : 4'd8;

// ===========================================================================
// Helper SoC (rtl/board/helper/helper.v): SD cards, SRAM window (arbiter
// client 4), OSD menu, key events.  OSD overlay: 40 x 24 cells of the 8x8
// OSD font, one font pixel = 2 ticks x 1 input line (16 x 16 output px),
// centred in the window (ticks 40..679, lines 48..239), composited before
// the line buffers like the diagnostics screen (so HDMI, VGA 31/15 kHz and
// the frame buffer all show it).  Same pipeline: the cell is read at the
// position two ticks ahead, its font row in the following clk, and both are
// latched with the next tick.  Background 15 = transparent (Dragon picture).
// 80 columns (M11 phase 2b, helper OSD [0]; not in VIDEO_FB builds, whose
// frame buffer keeps one colour per 2 ticks): one font pixel per tick, the
// same 40 words a row hold two characters each (o_hs = the right one), in
// the register's colours; only the inverse bit is per character.
// ===========================================================================

wire [9:0]  ox   = dx - 10'd40;
/* verilator lint_off UNUSEDSIGNAL */
wire [9:0]  ox2  = dx2 - 10'd40;              // cell read: the column [9:4], 80 columns: [3]
/* verilator lint_on UNUSEDSIGNAL */
wire [8:0]  oy   = dy - (VIS_L - 9'd192) / 9'd2;   // OSD centred: 48 (NTSC 24) lines down
wire [9:0]  o_ra = {oy[7:3], 5'd0} + {2'd0, oy[7:3], 3'd0} + {4'd0, ox2[9:4]};   // row * 40 + col
wire [15:0] o_rq;
wire [7:0]  o_fq;
wire [9:0]  osd_m;                            // helper OSD register {bg, fg, frozen, 80 columns}
reg  [2:0]  o_gy = 3'd0, o_gx = 3'd0;
reg  [7:0]  o_bits = 8'd0;
reg  [8:0]  o_at = 9'd0;                      // {bg, fg, inverse}
reg         o_on = 1'b0, o_hs = 1'b0;
osd_font ofont (.clk(clk_sys), .a({osd_m[0] && o_hs ? o_rq[14:8] : o_rq[6:0], o_gy}), .q(o_fq));
always @(posedge clk_sys)
    if (wr) begin
        o_gy <= oy[2:0];
        o_hs <= ox2[3];
        o_gx <= osd_m[0] ? ox[2:0] : ox[3:1];
        o_on <= menu && ox < 10'd640 && oy < 9'd192;
        o_bits <= o_fq;
        o_at <= osd_m[0] ? {osd_m[9:2], o_hs ? o_rq[15] : o_rq[7]} : o_rq[15:7];
    end
wire       o_bit = o_bits[3'd7 - o_gx] ^ o_at[0];
wire [3:0] o_pix = o_bit ? o_at[4:1] : o_at[8:5];
wire       o_vis = o_on && o_pix != 4'd15;

wire       h_ack = s_done && gnt == 3'd4;
helper #(.MEM_KB(HELPER_KB), .FW_HEX(FW_HEX), .VID_ART(COCO != 0 && COCO_PAL == 0 ? 2'd1 : 2'd0),
         .OSD80(VIDEO_FB == 0)) hlp (
    .clk(clk_sys), .reset(por),
    .sd_sclk(sd_sclk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs0_n(sd_cs0_n), .sd_cs1_n(sd_cs1_n),
    .s_req(h_req), .s_we(h_we), .s_wide(h_wide), .s_addr(h_addr), .s_wdata(h_wdata),
    .s_ack(h_ack), .s_rdata(s_rdata),
    .ps2_stb(p_stb), .ps2_byte(p_hist[7:0]), .mem_keys({mem_x, mem_k}),
    .hotkey(p_down[8'h78] | (bmf & mem_k[37])), .hotkey_mon(p_down[8'h01] | (bmf & mem_k[21])),   // F11 / NMI+M, F9 / NMI+9
    .hotkey_snap({p_down[8'h0b] | (bmf & mem_k[24]), p_down[8'h03] | (bmf & mem_k[19])}),           // F6 / NMI+6, F5 / NMI+5 (snapshots)
    .osd_re(wr), .osd_ra(o_ra), .osd_rq(o_rq), .menu(menu),
    .pause(h_pause), .paused(c_pause),
    .mr_req(h_mr_req), .mr_we(h_mr_we), .mr_addr(h_mr_addr), .mr_wdata(h_mr_wdata),
    .mr_ack(h_mr_ack), .mr_rdata(h_mr_rdata),
    .cart_base(h_cart_base), .cart_go(h_cart_go), .cart_rom(h_cart_rom), .loading(loading),
    .rom_st({COCO_PAL != 0, COCO != 0, m64, no_dos, DOS_GO != 0, STANDALONE != 0, hold}), .rom_crc(~rom_crc), .cart_crc(~cart_crc),
    .vid_art(h_vid_art), .turbo(h_turbo), .mmu(h_mmu), .becker(h_becker), .osd_m(osd_m),
    .rom_go(h_rom_go), .rom_nodos(h_rom_nodos), .rom_rel(h_rom_rel), .rom_d64(h_rom_d64),
    .reboot_rq(key_reboot | btn_reboot), .reboot(h_reboot), .trap(h_trap),
    .xadc_en(xadc_en), .xadc_addr(xadc_addr), .xadc_do(xadc_do), .xadc_rdy(xadc_rdy));

// ===========================================================================
// Line buffers (clk_sys write): 4 lines x 1024 ticks x 4 bits, ring slot =
// input line[1:0].  Blanking is stored as BLACK.
// ===========================================================================

reg        fs_tog = 1'b0;
/* verilator lint_off UNUSEDSIGNAL */
wire       wnat = !diag && !o_vis && !c_stop && !pix_blank;    // the Dragon's own picture
/* verilator lint_on UNUSEDSIGNAL */
wire [3:0] wpix = diag ? d_pix : o_vis ? o_pix : c_stop ? bord : pix_blank ? 4'd8 : pixel;

// Artefact colours (COCO builds, M7): XRoar 1.12.1's simple cross-colour
// renderer (vo_render_tmpl.c render_cmp_2bit, vo_render.c cmp_lut_2bit),
// which XRoar applies to whole lines in groups of 4 ticks aligned on the
// active area (tick 254: wx[1:0] = 2 at a group's first tick): if its ticks
// 0 and 2 are both BLACK or WHITE (XRoar's is_black_or_white of the palette:
// only those two, tools/board/xroar_palette.c), all 4 ticks become the LUT
// colour of {tick 0 white, tick 2 white}: 00 index 14 (0,0,0), 01 index 12,
// 10 index 13, 11 WHITE; any other group passes through.  The phase (KBRW,
// XRoar's NTSC default, or KRBW) swaps 12 and 13 at the palette.  Only the
// Dragon's picture takes part (the OSD, diagnostics and pause border don't).
// To see tick 2 the stream (colour and address) is delayed by 2 ticks; with
// the mode off the colours pass through, so the frames are unchanged.
// Dragon builds (COCO = 0): none of this, no delay.
wire [3:0] apix;                              // colour, line and tick written (delayed when COCO)
wire [8:0] al;
wire [9:0] ax;
wire       astop;                             // c_stop of the tick written (delayed when COCO)
generate if (COCO != 0) begin : g_art
    reg  [3:0] a1 = 4'd8, a2 = 4'd8, ag = 4'd8;
    reg  [1:0] an = 2'b00;                    // naturals of the 2 delayed ticks
    reg        agv = 1'b0;                    // group decided (ticks 1..3)
    reg  [8:0] l1 = 9'd0, l2 = 9'd0;
    reg  [9:0] x1 = 10'd0, x2 = 10'd0;
    reg        s1 = 1'b0, s2 = 1'b0;
    wire       g0 = x2[1:0] == 2'd2;          // delayed tick = a group's first
    wire       bw = wnat && an[1] && (wpix == 4'd8 || wpix == 4'd4) && (a2 == 4'd8 || a2 == 4'd4);
    wire [3:0] gi = {a2 == 4'd4, wpix == 4'd4} == 2'b00 ? 4'd14 : {a2 == 4'd4, wpix == 4'd4} == 2'b01 ? 4'd12 :
                    {a2 == 4'd4, wpix == 4'd4} == 2'b10 ? 4'd13 : 4'd4;
    always @(posedge clk_sys)
        if (wr) begin
            a1 <= wpix; a2 <= a1; an <= {an[0], wnat};
            l1 <= wl_n; l2 <= l1; x1 <= wx_n; x2 <= x1; s1 <= c_stop; s2 <= s1;
            if (g0) begin agv <= bw && h_vid_art != 2'd0; ag <= gi; end
        end
    assign apix = h_vid_art == 2'd0 ? a2 : g0 ? (bw ? gi : a2) : agv ? ag : a2;
    assign al = l2;
    assign ax = x2;
    assign astop = s2;
end else begin : g_noart
    assign apix = wpix;
    assign al = wl_n;
    assign ax = wx_n;
    assign astop = c_stop;
end endgenerate

reg  [3:0] lbuf  [0:4095];
reg  [3:0] lbuf2 [0:4095];
always @(posedge clk_sys)
    if (wr) begin
        wx <= wx_n; wl <= wl_n;
        if (e_ls && e_fs) begin fs_tog <= ~fs_tog; in_fr <= in_fr + 16'd1; end
        lbuf [{al[1:0], ax}] <= apix;
        lbuf2[{al[1:0], ax}] <= apix;
    end

// ===========================================================================
// Frame buffer (VIDEO_FB), clk_sys side: writer (dots of the visible window
// into buffer W through the FIFO), buffer rotation, line reader into rbuf.
// Frozen frame (M11 phase 2b): while the core is stopped (c_stop: debug stop
// or menu pause) nothing rotates.  L keeps the last machine frame, W the
// part of the interrupted one written so far, and the replacement stream
// (border colour + OSD) goes to the third buffer P (own dot accumulator),
// which the output shows (read while written: an OSD change may tear for one
// frame); with helper OSD [1] it shows L instead.  On resume the core
// continues W where it stopped, so the next frame shown is the machine's
// next one, whole.
// ===========================================================================

wire [9:0]  fx = ax - H_START;
wire [8:0]  fy = al - V_START;
reg  [11:0] f_acc = 12'd0, f_acc2 = 12'd0;
reg  [1:0]  fb_w = 2'd0, fb_l = 2'd1, fb_r = 2'd2;
wire [1:0]  fb_p = 2'd3 - fb_l - fb_w;        // the third buffer (frozen frame)
reg         fb_run = 1'b0;
reg  [2:0]  rq_s = 3'b000;
reg         fr_pend = 1'b0;
reg  [8:0]  fr_jn = 9'd0;
reg  [8:0]  j_req = 9'd0;                     // clk_pix: line wanted next (stable 64 us)
reg         rq_tog = 1'b0;
wire        ff_push = VIDEO_FB != 0 && wr && fb_run && fx < 10'd720 && fy < VIS_L && fx[2:0] == 3'd6;
wire        ff_pop  = s_done && gnt == 3'd2;
reg  [15:0] rbuf [0:511];                     // 4 lines x 128 words
always @(posedge clk_sys) begin
    if (ff_push) begin
        ff_mem[ff_wp] <= {astop ? fb_p : fb_w, fy, fx[9:3], apix, astop ? f_acc2 : f_acc};
        ff_wp <= ff_wp + 5'd1;
    end
    if (s_done && gnt == 3'd3) rbuf[{fr_j[1:0], fr_x}] <= s_rdata;
end
always @(posedge clk_sys) begin : fb_ctl
    reg [1:0] r_n;
    if (wr && !fx[0] && !astop) f_acc <= {apix, f_acc[11:4]};
    if (wr && !fx[0] && astop) f_acc2 <= {apix, f_acc2[11:4]};
    if (ff_pop) ff_rp <= ff_rp + 5'd1;
    ff_n <= ff_n + {5'd0, ff_push} - {5'd0, ff_pop};
    // line requests from clk_pix
    rq_s <= {rq_s[1:0], rq_tog};
    if (rq_s[2] ^ rq_s[1]) begin fr_pend <= 1'b1; fr_jn <= j_req; end
    if (s_done && gnt == 3'd3) begin
        fr_x <= fr_x + 7'd1;
        if (fr_x == 7'd89) fr_on <= 1'b0;
    end
    r_n = fb_r;
    if (!fr_on && fr_pend && VIDEO_FB != 0) begin
        fr_on <= 1'b1; fr_pend <= 1'b0; fr_j <= fr_jn; fr_x <= 7'd0;
        if (fr_jn == 9'd0) r_n = c_stop && !osd_m[1] ? fb_p : fb_l;   // new output frame: newest complete one
        fr_b <= r_n;
    end
    fb_r <= r_n;
    if (wr && e_ls && e_fs && !c_stop) begin    // input frame done: W -> L
        if (fb_run) begin
            fb_l <= fb_w; fb_w <= 2'd3 - r_n - fb_w; fb_valid <= 1'b1;
        end
        fb_run <= 1'b1;
    end
    if (por) begin fb_run <= 1'b0; fb_valid <= 1'b0; fr_on <= 1'b0; fr_pend <= 1'b0; ff_n <= 6'd0; ff_rp <= 5'd0; ff_wp <= 5'd0; end
end

// ===========================================================================
// clk_pix: 864 x 624 (genlock) or 864 x 625 (VIDEO_FB) timing, read pipelines
// 31 kHz: hsync hc 12..75, active hc 144..863; vsync vc 5..9, active VACT..
// 15 kHz: h15 = hc + 864*vc[0] (0..1727), line15 = vc/2; hsync h15 32..159,
//         active h15 288..1727 (2 px per tick); vsync line15 2..4, active 24..311
// NTSC CoCo (M7): 858 x 524 (genlock) or 858 x 525 (VIDEO_FB), CEA 480p:
// hsync hc 16..77, active hc 138..857; vsync vc 9..14, active VACT.. (480
// lines); 15 kHz: 1716-px lines, active h15 276..1715, line15 22..261.
// ===========================================================================

localparam [9:0] VACT  = NTSC ? (VIDEO_FB != 0 ? 10'd45 : 10'd44) : VIDEO_FB != 0 ? 10'd49 : 10'd48;
localparam [9:0] VLAST = NTSC ? (VIDEO_FB != 0 ? 10'd524 : 10'd523) : VIDEO_FB != 0 ? 10'd624 : 10'd623;
localparam [9:0] LOCK_VC = VACT - {V_START, 1'b0} - 10'd2;   // 2*(V_START+1) lines before vc VACT (genlock)
localparam [9:0] HLAST = NTSC ? 10'd857 : 10'd863;             // pixels per line - 1
localparam [9:0] HACT  = NTSC ? 10'd138 : 10'd144;             // first active pixel
localparam [9:0] HS0 = NTSC ? 10'd16 : 10'd12, HS1 = NTSC ? 10'd78 : 10'd76;   // hsync [HS0, HS1)
localparam [9:0] VS0 = NTSC ? 10'd9 : 10'd5,   VS1 = NTSC ? 10'd15 : 10'd10;   // vsync [VS0, VS1)

reg  [9:0] hc = 10'd0, vc = 10'd0;
reg  [2:0] fs_s = 3'b000, fv_s = 3'b000;
wire       fs_ev = fs_s[2] ^ fs_s[1];
wire       in_tol = (vc == LOCK_VC && hc <= 10'd4) || (vc == LOCK_VC - 10'd1 && hc >= HLAST - 10'd4);
always @(posedge clk_pix) begin
    fs_s <= {fs_s[1:0], fs_tog};
    fv_s <= {fv_s[1:0], fb_valid};
    if (hc == HLAST) begin
        hc <= 10'd0;
        vc <= vc == VLAST ? 10'd0 : vc + 10'd1;
    end else hc <= hc + 10'd1;
    if (hc == 10'd0 && vc == 10'd0) of_tog <= ~of_tog;
    vl_p <= lockd;
    if (vl_p && !lockd) relocks_p <= relocks_p + 8'd1;
    if (VIDEO_FB != 0) begin
        lockd <= fv_s[2];
        // request input line j two output line pairs before it is shown
        if (hc == 10'd0 && vc[0] && vc >= VACT - 10'd4 && vc <= VLAST - 10'd5) begin
            j_req <= vc[9:1] - (VACT[9:1] - 9'd2); rq_tog <= ~rq_tog;
        end
    end else if (fs_ev) begin
        lockd <= in_tol;
        if (!in_tol) begin hc <= 10'd1; vc <= LOCK_VC; end
    end
end
assign vid_locked = lockd;

// quasi-static settings / audio into clk_pix
reg [1:0] scan_p0 = 2'd0, scan_p = 2'd0;
reg       v15_p0 = 1'b0, v15_p = 1'b0, hsnd_p0 = 1'b0;
reg       art_p0 = 1'b0, art_sw = 1'b0;      // artefact phase KRBW (COCO)
reg [2:0] a_s = 3'b000;
always @(posedge clk_pix) begin
    scan_p0 <= scan_w;  scan_p <= scan_p0;
    art_p0 <= COCO != 0 && h_vid_art == 2'd2; art_sw <= art_p0;
    v15_p0  <= vga_15k; v15_p  <= v15_p0;
    hsnd_p0 <= cfg_hsnd; hd_audio_en <= hsnd_p0;
    a_s <= {a_s[1:0], a_tog};
    if (a_s[2] ^ a_s[1]) begin hd_audio_l <= {1'b0, a_xl, 3'b000}; hd_audio_r <= {1'b0, a_xr, 3'b000}; end
end

// XRoar 1.12.1 default palette ("ideal", vo_render cmp palette with the
// default brightness 52, contrast 52, saturation 50, PAL colourspace;
// computed by tools/board/xroar_palette.c).  Index = enum vdg_colour.
// CoCo (M7): the same with the CoCo's 100 deg chroma lead/lag (dragon.c,
// MC1372), NTSC colourspace (xroar_palette 100 ntsc) or, PAL CoCo, PAL
// (100 pal); 12..14: the artefact LUT colours (cmp_lut_2bit, above).
function [23:0] pal;
    input [3:0] c;
    if (NTSC) case (c)
    4'd0:  pal = {8'd46,  8'd188, 8'd36 };   // GREEN
    4'd1:  pal = {8'd255, 8'd255, 8'd151};   // YELLOW
    4'd2:  pal = {8'd44,  8'd37,  8'd129};   // BLUE
    4'd3:  pal = {8'd131, 8'd26,  8'd55 };   // RED
    4'd4:  pal = {8'd255, 8'd255, 8'd255};   // WHITE (buff)
    4'd5:  pal = {8'd46,  8'd173, 8'd115};   // CYAN
    4'd6:  pal = {8'd255, 8'd90,  8'd255};   // MAGENTA
    4'd7:  pal = {8'd255, 8'd112, 8'd59 };   // ORANGE
    4'd8:  pal = {8'd13,  8'd13,  8'd13 };   // BLACK
    4'd9:  pal = {8'd0,   8'd31,  8'd0  };   // DARK GREEN
    4'd10: pal = {8'd68,  8'd7,   8'd0  };   // DARK ORANGE
    4'd11: pal = {8'd255, 8'd255, 8'd173};   // BRIGHT ORANGE
    4'd12: pal = {8'd0,   8'd128, 8'd255};   // artefact 01 (KBRW: blue)
    4'd13: pal = {8'd255, 8'd128, 8'd0  };   // artefact 10 (KBRW: orange-red)
    default: pal = 24'd0;                    // 14: artefact 00
    endcase else if (COCO != 0) case (c)
    4'd0:  pal = {8'd29,  8'd174, 8'd21 };   // GREEN
    4'd1:  pal = {8'd255, 8'd255, 8'd131};   // YELLOW
    4'd2:  pal = {8'd27,  8'd22,  8'd107};   // BLUE
    4'd3:  pal = {8'd109, 8'd14,  8'd36 };   // RED
    4'd4:  pal = {8'd255, 8'd255, 8'd255};   // WHITE (buff)
    4'd5:  pal = {8'd29,  8'd156, 8'd93 };   // CYAN
    4'd6:  pal = {8'd255, 8'd68,  8'd255};   // MAGENTA
    4'd7:  pal = {8'd255, 8'd89,  8'd39 };   // ORANGE
    4'd8:  pal = {8'd5,   8'd5,   8'd5  };   // BLACK
    4'd9:  pal = {8'd0,   8'd17,  8'd0  };   // DARK GREEN
    4'd10: pal = {8'd47,  8'd2,   8'd0  };   // DARK ORANGE
    4'd11: pal = {8'd255, 8'd255, 8'd155};   // BRIGHT ORANGE
    4'd12: pal = {8'd0,   8'd128, 8'd255};
    4'd13: pal = {8'd255, 8'd128, 8'd0  };
    default: pal = 24'd0;
    endcase else case (c)
    4'd0:  pal = {8'd29,  8'd170, 8'd29 };   // GREEN
    4'd1:  pal = {8'd255, 8'd255, 8'd131};   // YELLOW
    4'd2:  pal = {8'd27,  8'd22,  8'd107};   // BLUE
    4'd3:  pal = {8'd107, 8'd15,  8'd27 };   // RED
    4'd4:  pal = {8'd255, 8'd255, 8'd255};   // WHITE (buff)
    4'd5:  pal = {8'd29,  8'd152, 8'd113};   // CYAN
    4'd6:  pal = {8'd255, 8'd70,  8'd255};   // MAGENTA
    4'd7:  pal = {8'd255, 8'd92,  8'd29 };   // ORANGE
    4'd8:  pal = {8'd5,   8'd5,   8'd5  };   // BLACK
    4'd9:  pal = {8'd0,   8'd16,  8'd0  };   // DARK GREEN
    4'd10: pal = {8'd46,  8'd3,   8'd0  };   // DARK ORANGE
    4'd11: pal = {8'd255, 8'd255, 8'd131};   // BRIGHT ORANGE
    default: pal = 24'd0;
    endcase
endfunction

// scanline weight: 0 off, 1 = 75%, 2 = 50%, 3 = 25% on odd output lines
function [7:0] dim;
    input [7:0] v;
    input [1:0] w;
    case (w)
    2'd0:    dim = v;
    2'd1:    dim = {1'b0, v[7:1]} + {2'b0, v[7:2]};
    2'd2:    dim = {1'b0, v[7:1]};
    default: dim = {2'b0, v[7:2]};
    endcase
endfunction

// stage A: addresses and syncs from the counters
wire [9:0]  vo      = vc - VACT;
wire [9:0]  xo      = hc - HACT;
/* verilator lint_off UNUSEDSIGNAL */
wire [8:0]  line_in = V_START + vo[9:1];      // only [1:0] (ring slot) is used
/* verilator lint_on UNUSEDSIGNAL */
wire [10:0] h15     = vc[0] ? {1'b0, hc} + {1'b0, HLAST} + 11'd1 : {1'b0, hc};
wire [9:0]  x15     = h15[10:1] - HACT;
reg  [11:0] ra = 12'd0, ra15 = 12'd0;
reg  [8:0]  rfa = 9'd0;
reg  [1:0]  nib_a = 2'd0, nib_b = 2'd0;
reg  [2:0]  c31 = 3'd0, c15 = 3'd0;     // {de, hs, vs} active high (stage A..C)
reg  [2:0]  c31b = 3'd0, c15b = 3'd0;
reg         odd = 1'b0, oddb = 1'b0;
reg  [3:0]  q31 = 4'd0, q15 = 4'd0;
reg  [15:0] fw = 16'd0;
always @(posedge clk_pix) begin
    // A
    ra   <= {line_in[1:0], H_START + xo};
    ra15 <= {line_in[1:0], H_START + x15};
    rfa  <= {vo[2:1], xo[9:3]};
    nib_a <= xo[2:1];
    c31  <= {hc >= HACT && vc >= VACT, hc >= HS0 && hc < HS1, vc >= VS0 && vc < VS1};
    c15  <= {h15 >= {HACT, 1'b0} && vc >= (NTSC ? VACT : 10'd48), h15 >= 11'd32 && h15 < 11'd160,
             vc[9:1] >= 9'd2 && vc[9:1] < 9'd5};
    odd  <= vo[0];
    // B
    q31 <= lbuf[ra];
    q15 <= lbuf2[ra15];
    fw  <= rbuf[rfa];
    nib_b <= nib_a;
    c31b <= c31; c15b <= c15; oddb <= odd;
    // C
    {hd_r, hd_g, hd_b} <= rgb31;
    hd_de <= c31b[2]; hd_hs_n <= ~c31b[1]; hd_vs_n <= ~c31b[0];
end
wire [3:0]  q31x  = VIDEO_FB != 0 ? fw[{nib_b, 2'b00} +: 4] : q31;
wire [23:0] p31   = pal(q31x ^ {3'd0, art_sw && q31x[3:1] == 3'b110});   // KRBW: 12 <-> 13
wire [23:0] p15   = pal(q15 ^ {3'd0, art_sw && q15[3:1] == 3'b110});
wire [1:0]  w31   = oddb ? scan_p : 2'd0;
wire [23:0] rgb31 = c31b[2] && lockd ? {dim(p31[23:16], w31), dim(p31[15:8], w31), dim(p31[7:0], w31)} : 24'd0;

// VGA: copy of the 31 kHz stream, or 15 kHz with composite sync
always @(posedge clk_pix) begin
    if (v15_p) begin
        {vga_r, vga_g, vga_b} <= c15b[2] && lockd ? p15 : 24'd0;
        vga_hs_n <= ~(c15b[1] ^ c15b[0]);
        vga_vs_n <= 1'b1;
    end else begin
        {vga_r, vga_g, vga_b} <= rgb31;
        vga_hs_n <= ~c31b[1];
        vga_vs_n <= ~c31b[0];
    end
end

endmodule

`default_nettype wire
