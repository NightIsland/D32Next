// helper.v - D32Next media helper SoC (GPLv3): PicoRV32 (RV32IC) + BRAM +
// peripherals for the media service (docs/MEDIA.md).  Runs at clk_sys; lives
// entirely in the board layer, never in the core's timing path.
//
// Memory map (PicoRV32 native bus, 32-bit words):
//   0x0000_0000  BRAM, MEM_KB KiB (a multiple of 4), code + data, reset
//                vector 0: MEM_KB / 4 banks of 1K words, bank b from
//                $readmemh FW_HEX_bb.hex (one 32-bit word per line)
//   0x1000_0000  registers (below)
//   0x2000_0000  OSD text buffer: 1024 cells x 16 bits at word addresses
//                (cell = addr[11:2], 40 x 24 used, row-major; OSD [0]: 80 x 24): [6:0] char,
//                [7] inverse, [11:8] fg, [15:12] bg (palette index; 15 =
//                transparent).  Byte writes honoured on [7:0] / [15:8].
//   0x3000_0000  dragon_core media register port (mr_*): 32-bit word i =
//                mr_addr i (0x000..0x3ff: CTRL, STAT, BASE/SIZE, DIRTY; map
//                and semantics in the dragon_core.v header).  Word accesses
//                only; the CPU waits for mr_ack (registers 2 clks, bitmap
//                <= 6); an address the core doesn't answer reads 0 after 15.
//   0x4000_0000  SRAM window, 4 MiB (byte address = addr[21:0]) through the
//                board arbiter (lowest priority).  A word read is two 16-bit
//                SRAM reads; writes follow mem_wstrb (byte / halfword / word).
//                The CPU waits for the arbiter (typically 3-20 clks a half).
// Registers (offset from 0x1000_0000):
//   0x00 CON     W: console byte (sim/board prints it)
//   0x04 TIMER   R: clk_sys counter (28.6376 MHz Dragon 32, 28.4375 MHz
//                Dragon 64; fw/hw.h TIMER_HZ assumes the latter, 0.7 % off)
//   0x08 SPI     W: send a byte (waits if busy); R: waits for the transfer to
//                end, returns the byte received
//   0x0C SPICTL  [0] CS0 asserted, [1] CS1 asserted, [15:8] divider:
//                SCLK half period = div + 1 clks (0: 14.2 MHz, 35: 395 kHz)
//   0x10 KBD     R: pop one key event: [31] valid, [9:8] type (0 PS/2 byte,
//                1 membrane key pressed, 2 released), [7:0] byte / key index
//                (ks3_board mem_eff index: 0..39 matrix, 40..55 extended).
//                Events are queued only while the menu is open (16 deep;
//                dropped when full).
//   0x14 MENU    [0] menu open: OSD shown, keys go to the helper, not the
//                Dragon, pause requested.  The hotkey (F11 / NMI+M) toggles
//                it; W sets it.  (M11) [1] monitor request: set by the
//                monitor hotkey (F9 / NMI+9, press edge), W 0 clears it;
//                [2] no pause: with [0], OSD and keys only (the CPU debug
//                unit holds the core); W sets it, cleared when [0] clears;
//                (snapshots, snap1) [3] quick-save request (F5 / NMI+5),
//                [4] quick-load request (F6 / NMI+6): set by the press
//                edge, menu open or not; W 1 clears (write-1-to-clear)
//   0x18 PAUSE   [0] extra pause request (pause = menu | this); R [1] the
//                core is paused (ks3_board: within a tick of the request; the
//                resume follows the release by <= 1 frame)
//   0x1C TEST    R: testbench request bits (sim/board sets them; 0 in hardware)
//   0x20 CART    W [0] = 1: change the cartridge, [1] = 1: a ROM cartridge,
//                16 KiB from CARTBASE in SRAM, 0: none (DragonDOS in builds
//                that have it); the board loader reads it (CRC) and
//                cold-resets the core, which then reads it in place (M5h;
//                STANDALONE: copies it).  R [0] board loader busy
//   0x24 CARTBASE  SRAM byte address of the cartridge image (16 KiB aligned:
//                bits 13..0 are ignored)
//   0x28 REBOOT  R [0] reboot to the Next requested (RESET long press, F1);
//                W [0] = 1: reboot now (the firmware flushes media first)
//   0x2C ROM     (M5d) R [0] the core waits for the helper after the power-on
//                load (hold), [1] board loader busy, [2] STANDALONE build
//                (ROMs in BRAM), [3] DragonDOS built in (DOS_LOAD), [4] no
//                DOS chosen, [5] (M6) the core is a Dragon 64.  W [0] = 1:
//                release the core; [1] = 1: load the ROMs again (BASIC from
//                the ROM page, with [3] = 1 a Dragon 64: IC17 from the ROM
//                page and IC18 from ROM2_PAGE; then the DOS page, unless
//                [2] = 1: no DOS, or the ROM cartridge) and cold-reset the
//                core (RAM cleared); also releases it
//   0x30 ROMCRC  R CRC-32 of the BASIC ROM as last loaded into the core
//                (D64: of the 32 KiB IC17 + IC18)
//   0x34 CARTCRC R CRC-32 of the 16 KiB cartridge port image as last loaded
//                (0 = nothing loaded)
//                (M7) ROM R [6] CoCo bitstream, [7] PAL CoCo
//   0x38 VIDEO   (M7) [1:0] artefact colours (CoCo builds): 0 off, 1 KBRW,
//                2 KRBW; power-on VID_ART
//   0x3C TURBO   (M10.2) [2:0] CPU turbo: 0 = 1x, 1..4 = 2/4/8/16x
//                (dragon_core turbo; power-on 0); [3] (M10.3) fast media
//                (dragon_core fast_media; at any turbo, 1x too)
//   0x40 MMU     (M9.2) [1:0] dragon_core mmu (i-MMU-nity): 0 none, 1 512K,
//                2 2 MB; taken by the core at its next cold reset (power-on 0)
//   0x44 OSD     (M11 phase 2b) [0] 80 columns: each cell word holds two
//                characters ([6:0] + [7] inverse = the left one, [14:8] +
//                [15] the right one; word = row * 40 + column / 2), all in
//                the colours [11:8] fg, [15:12] bg (15 = transparent); reads
//                0 in builds without it (OSD80 = 0: the frame buffer stores
//                one colour per 2 ticks).  [1] frozen frame: while the core
//                is stopped, a frame-buffer build shows the last machine
//                frame instead of the OSD stream (ks3_board).  [1:0] are
//                cleared when the menu closes.
//   0x48 XADC0   (hwfix) R [15:0] die temperature, [31:16] VCCINT: the XADC
//                status registers 0x00 / 0x01 (12-bit code in [15:4] each)
//   0x4C XADC1   R [15:0] VCCAUX (status 0x02), [31] the last pass read all
//                three non-zero (0 in sim unless tb --xadc models the DRP).
//                The registers are re-read in a loop (DRP at clk_sys, ks3_top
//                XADC in its default sequencer mode); UG480: T = code *
//                503.975 / 4096 - 273.15 C, V = code * 3 / 4096 V
//   0x50 BECKER  (P1/P2) [0] Becker port on the DOS cartridge (dragon_core
//                becker), joined to the Pi UART (ks3_board "Pi UART");
//                [3:1] UART rate 0..6 = 115200, 230400, 460800, 921600,
//                1000000, 1500000, 2000000 baud (7: 2000000).  Power-on
//                $6: off, 921600.  Any time.
// Unmapped addresses read 0 and ignore writes.
`default_nettype none

module helper #(
    parameter MEM_KB = 32,
    parameter FW_HEX = "",
    parameter [1:0] VID_ART = 2'd0,     // VIDEO register at power-on (M7)
    parameter OSD80 = 1                 // OSD [0] (80 columns) can be set
) (
    input  wire        clk,
    input  wire        reset,           // synchronous, active high
    // SD cards, SPI mode 0: shared SCLK / MOSI / MISO, one CS per slot
    output reg         sd_sclk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs0_n,
    output wire        sd_cs1_n,
    // SRAM client (hold s_req until s_ack; sram_ctl semantics)
    output reg         s_req,
    output reg         s_we,
    output reg         s_wide,
    output reg  [21:0] s_addr,
    output reg  [15:0] s_wdata,
    input  wire        s_ack,
    input  wire [15:0] s_rdata,
    // keyboard
    input  wire        ps2_stb,         // ps2_byte received (1 clk)
    input  wire [7:0]  ps2_byte,
    input  wire [55:0] mem_keys,        // membrane + extended keys, 1 = pressed
    input  wire        hotkey,          // F11 | NMI+M (level)
    input  wire        hotkey_mon,      // F9 | NMI+9 (level, M11)
    input  wire [1:0]  hotkey_snap,     // {F6 | NMI+6, F5 | NMI+5} (level, snapshots)
    // OSD video read port
    input  wire        osd_re,
    input  wire [9:0]  osd_ra,
    output reg  [15:0] osd_rq,
    output reg         menu,
    // machine control (ks3_board / dragon_core)
    output wire        pause,
    input  wire        paused,          // the core is paused (ks3_board c_pause)
    output reg         mr_req = 1'b0,   // dragon_core media register port
    output reg         mr_we = 1'b0,
    output reg  [9:0]  mr_addr = 10'd0,
    output reg  [31:0] mr_wdata = 32'd0,
    input  wire        mr_ack,
    input  wire [31:0] mr_rdata,
    output reg  [21:0] cart_base = 22'd0,
    output reg         cart_go = 1'b0,  // 1 clk: change the cartridge (CART)
    output reg         cart_rom = 1'b0, // with cart_go: ROM cartridge / none
    input  wire        loading,         // board loader busy
    input  wire [6:0]  rom_st,          // {PAL CoCo, CoCo, Dragon 64, no DOS, DOS built in, STANDALONE, hold}
    input  wire [31:0] rom_crc,         // CRC-32 of the ROMs as loaded
    input  wire [31:0] cart_crc,
    output reg         rom_go = 1'b0,   // 1 clk: reload the ROMs, cold reset (ROM)
    output reg         rom_nodos = 1'b0,// with rom_go: no DOS
    output reg         rom_d64 = 1'b0,  // with rom_go: Dragon 64 (M6)
    output reg         rom_rel = 1'b0,  // 1 clk: release the core
    input  wire        reboot_rq,       // reboot to the Next requested
    output reg         reboot = 1'b0,   // reboot now
    output wire        trap,            // CPU halted (illegal / misaligned)
    output reg  [1:0]  vid_art = VID_ART, // VIDEO register (M7)
    output reg  [3:0]  turbo = 4'd0,    // TURBO register (M10.2; [3] fast media, M10.3)
    output reg  [1:0]  mmu = 2'd0,      // MMU register (M9.2)
    output reg  [9:0]  osd_m = 10'd0,   // OSD register: {bg, fg, frozen, 80 columns}
    output reg  [3:0]  becker = 4'h6,   // BECKER register (P1/P2)
    output reg         xadc_en = 1'b0,  // XADC DRP read (DEN; ks3_top), address xadc_addr
    output wire [6:0]  xadc_addr,
    input  wire [15:0] xadc_do,
    input  wire        xadc_rdy
);

localparam WORDS = MEM_KB * 256;
localparam AW = $clog2(WORDS);

wire        mem_valid;
/* verilator lint_off UNUSEDSIGNAL */
wire        mem_instr;
wire [31:0] mem_addr;
/* verilator lint_on UNUSEDSIGNAL */
wire [31:0] mem_wdata;
wire [3:0]  mem_wstrb;
reg         mem_ready = 1'b0;
reg  [31:0] mem_rdata;

/* verilator lint_off PINCONNECTEMPTY */
picorv32 #(
    .ENABLE_COUNTERS(0), .ENABLE_COUNTERS64(0), .COMPRESSED_ISA(1),
    .PROGADDR_RESET(32'h0), .STACKADDR(MEM_KB * 1024)
) cpu (
    .clk(clk), .resetn(!reset), .trap(trap),
    .mem_valid(mem_valid), .mem_instr(mem_instr), .mem_ready(mem_ready),
    .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_wstrb(mem_wstrb), .mem_rdata(mem_rdata),
    .mem_la_read(), .mem_la_write(), .mem_la_addr(), .mem_la_wdata(), .mem_la_wstrb(),
    .pcpi_valid(), .pcpi_insn(), .pcpi_rs1(), .pcpi_rs2(), .pcpi_wr(1'b0), .pcpi_rd(32'd0),
    .pcpi_wait(1'b0), .pcpi_ready(1'b0), .irq(32'd0), .eoi(), .trace_valid(), .trace_data());
/* verilator lint_on PINCONNECTEMPTY */

wire       req  = mem_valid && !mem_ready;
wire [3:0] rgn  = mem_addr[31:28];
wire       wr   = |mem_wstrb;

// --- BRAM (byte-write enables) and OSD buffer -------------------------------
// MEM_KB / 4 explicit banks of 1K x 32, one RAMB36 each (Vivado packed the
// single 10240-word array into 16; pkg2).  Bank b is initialised from
// FW_HEX_bb.hex (two decimal digits; build.tcl / sim/board split the image).
// Same 1-clk read latency: the bank outputs and the bank number are
// registered, the mux follows them.
localparam NB = WORDS / 1024;
wire [AW-1:0] ra = mem_addr[AW+1:2];
reg  [AW-11:0] rbank = 0;
wire [31:0] bank_q [0:NB-1];
always @(posedge clk) if (req && rgn == 4'h0) rbank <= ra[AW-1:10];
genvar gb;
generate for (gb = 0; gb < NB; gb = gb + 1) begin : bank
    localparam [7:0] D1 = 8'd48 + gb / 10, D0 = 8'd48 + gb % 10;
    reg [31:0] m [0:1023];
    reg [31:0] q = 32'd0;
    initial if (FW_HEX != "") $readmemh({FW_HEX, "_", D1, D0, ".hex"}, m);
    always @(posedge clk)
        if (req && rgn == 4'h0 && ra[AW-1:10] == gb) begin
            if (mem_wstrb[0]) m[ra[9:0]][7:0]   <= mem_wdata[7:0];
            if (mem_wstrb[1]) m[ra[9:0]][15:8]  <= mem_wdata[15:8];
            if (mem_wstrb[2]) m[ra[9:0]][23:16] <= mem_wdata[23:16];
            if (mem_wstrb[3]) m[ra[9:0]][31:24] <= mem_wdata[31:24];
            q <= m[ra[9:0]];
        end
    assign bank_q[gb] = q;
end endgenerate
wire [31:0] ram_q = bank_q[rbank];

reg [15:0] osd [0:1023];
integer i;
initial for (i = 0; i < 1024; i = i + 1) osd[i] = 16'hf420;   // transparent spaces
reg [15:0] osd_q = 16'd0;
always @(posedge clk)
    if (req && rgn == 4'h2) begin
        if (mem_wstrb[0]) osd[mem_addr[11:2]][7:0]  <= mem_wdata[7:0];
        if (mem_wstrb[1]) osd[mem_addr[11:2]][15:8] <= mem_wdata[15:8];
        osd_q <= osd[mem_addr[11:2]];
    end
always @(posedge clk) if (osd_re) osd_rq <= osd[osd_ra];

// XADC0/1: DRP reads of status registers 0 (temperature), 1 (VCCINT), 2 (VCCAUX) in turn,
// one every 4096 clks (144 us), the first 4096 clks after reset (por: clk_sys locked;
// UG480 v1.9: the DRP is locked for up to 10 DCLKs after DCLK starts, p. 52, and
// needs 20 DCLKs to resynchronise after configuration, p. 72; a DEN then gets no
// DRDY).  A read without DRDY is re-issued 4096 clks later (xadcfix: the first
// hardware's DEN at the first clk never got one, so x_ok stayed 0).  Valid once
// a pass has read all three non-zero (the status registers are 0 until the first
// averaged conversions after the XADC reset, which is por: ks3_top).
reg  [1:0]  xa = 2'd0;
reg  [11:0] xt = 12'd0;
reg         x_busy = 1'b0, x_ok = 1'b0;
reg  [15:0] x_t = 16'd0, x_i = 16'd0, x_x = 16'd0;
assign xadc_addr = {5'd0, xa};
always @(posedge clk) begin
    xadc_en <= !reset && &xt;
    xt <= reset || (x_busy && xadc_rdy) ? 12'd0 : xt + 12'd1;
    if (&xt) x_busy <= 1'b1;
    if (x_busy && xadc_rdy) begin
        x_busy <= 1'b0;
        if (xa == 2'd0) x_t <= xadc_do;
        if (xa == 2'd1) x_i <= xadc_do;
        if (xa == 2'd2) begin x_x <= xadc_do; x_ok <= |x_t && |x_i && |xadc_do; end
        xa <= xa == 2'd2 ? 2'd0 : xa + 2'd1;
    end
end

// --- keyboard event FIFO ----------------------------------------------------
reg [9:0]  kq [0:15];
reg [3:0]  kw = 4'd0, kr = 4'd0;
reg [4:0]  kn = 5'd0;
reg [5:0]  ki = 6'd0;
reg [55:0] kprev = 56'd0;
reg        hk_q = 1'b0, hm_q = 1'b0;
reg        mon = 1'b0, nopause = 1'b0;   // MENU [1], [2] (M11)
reg  [1:0] snap_rq = 2'b00, hs_q = 2'b00;   // MENU [4:3] (snapshots)
wire       kchg = mem_keys[ki] != kprev[ki];
wire       kpush = menu && kn != 5'd16 && (ps2_stb || kchg);
wire [9:0] kev = ps2_stb ? {2'd0, ps2_byte} : {kprev[ki] ? 2'd2 : 2'd1, 2'd0, ki};
wire       kpop = req && rgn == 4'h1 && mem_addr[7:2] == 6'h04 && kn != 5'd0;

// --- registers, SPI, SRAM window --------------------------------------------
reg [31:0] timer = 32'd0;
/* verilator lint_off UNUSEDSIGNAL */
reg        con_stb = 1'b0;              // console byte written (sim/board prints it)
reg [7:0]  con_byte = 8'd0;
/* verilator lint_on UNUSEDSIGNAL */
`ifdef VERILATOR
reg [31:0] tb_test /*verilator public_flat_rw*/ = 32'd0;
`else
wire [31:0] tb_test = 32'd0;
`endif
reg [31:0] io_q = 32'd0;
reg [1:0]  rsel = 2'd0;                 // read data: 0 BRAM, 1 io_q, 2 OSD
reg [1:0]  spi_cs = 2'b00;
reg [7:0]  spi_div = 8'd35;
reg [7:0]  sp_cnt = 8'd0, sp_o = 8'hff, sp_i = 8'hff;
reg [2:0]  sp_n = 3'd0;
reg        sp_busy = 1'b0;
reg        fw_pause = 1'b0;
reg        s_run = 1'b0, s_h = 1'b0;    // SRAM transfer running, current half
reg [15:0] s_lo = 16'd0;
reg        m_run = 1'b0;                // media register access running
reg [3:0]  m_to = 4'd0;
assign sd_mosi  = sp_o[7];
assign sd_cs0_n = !spi_cs[0];
assign sd_cs1_n = !spi_cs[1];
assign pause    = (menu & ~nopause) | fw_pause;

// SRAM half h of the current word: wide unless a single byte is written
wire [1:0]  hs  = s_h ? mem_wstrb[3:2] : mem_wstrb[1:0];
wire [15:0] hw  = s_h ? mem_wdata[31:16] : mem_wdata[15:0];
wire        hb  = wr && hs != 2'b11;    // byte write
wire        h1  = !wr || mem_wstrb[3:2] != 2'b00;   // second half needed

always @* case (rsel)
    2'd0:    mem_rdata = ram_q;
    2'd1:    mem_rdata = io_q;
    default: mem_rdata = {16'd0, osd_q};
endcase

always @(posedge clk) begin
    mem_ready <= 1'b0;
    cart_go <= 1'b0;
    rom_go <= 1'b0;
    rom_rel <= 1'b0;
    con_stb <= 1'b0;
    timer <= timer + 32'd1;

    // SPI shifter (mode 0, MSB first; MISO sampled at the rising edge)
    if (sp_busy) begin
        if (sp_cnt != spi_div) sp_cnt <= sp_cnt + 8'd1;
        else begin
            sp_cnt <= 8'd0;
            sd_sclk <= !sd_sclk;
            if (!sd_sclk) sp_i <= {sp_i[6:0], sd_miso};
            else begin
                sp_o <= {sp_o[6:0], 1'b1};
                sp_n <= sp_n + 3'd1;
                if (sp_n == 3'd7) sp_busy <= 1'b0;
            end
        end
    end

    // key events: PS/2 bytes first, membrane changes found by a scan
    ki <= ki == 6'd55 ? 6'd0 : ki + 6'd1;
    if (!ps2_stb && (kchg && (kn != 5'd16 || !menu))) kprev[ki] <= mem_keys[ki];
    if (kpush) begin kq[kw] <= kev; kw <= kw + 4'd1; end
    if (kpop) kr <= kr + 4'd1;
    kn <= kn + {4'd0, kpush} - {4'd0, kpop};
    hk_q <= hotkey;
    if (hotkey && !hk_q) menu <= !menu;
    hm_q <= hotkey_mon;
    if (hotkey_mon && !hm_q) mon <= 1'b1;
    hs_q <= hotkey_snap;
    snap_rq <= snap_rq | (hotkey_snap & ~hs_q);
    if (!menu) begin nopause <= 1'b0; osd_m[1:0] <= 2'b00; end

    if (req) case (rgn)
    4'h0: begin rsel <= 2'd0; mem_ready <= 1'b1; end
    4'h2: begin rsel <= 2'd2; mem_ready <= 1'b1; end
    4'h1: begin
        rsel <= 2'd1; io_q <= 32'd0;
        mem_ready <= !(mem_addr[7:2] == 6'h02 && sp_busy);
        case (mem_addr[7:2])
        6'h00: if (wr) begin con_stb <= 1'b1; con_byte <= mem_wdata[7:0]; end
        6'h01: io_q <= timer;
        6'h02: if (!sp_busy) begin
                   io_q <= {24'd0, sp_i};
                   if (wr) begin sp_o <= mem_wdata[7:0]; sp_busy <= 1'b1; sp_n <= 3'd0; sp_cnt <= 8'd0; end
               end
        6'h03: begin
                   io_q <= {16'd0, spi_div, 6'd0, spi_cs};
                   if (wr) begin spi_cs <= mem_wdata[1:0]; spi_div <= mem_wdata[15:8]; end
               end
        6'h04: io_q <= {kn != 5'd0, 21'd0, kq[kr]};
        6'h05: begin
                   io_q <= {27'd0, snap_rq, nopause, mon, menu};
                   if (wr) begin
                       menu <= mem_wdata[0]; nopause <= mem_wdata[2]; if (!mem_wdata[1]) mon <= 1'b0;
                       snap_rq <= (snap_rq | (hotkey_snap & ~hs_q)) & ~mem_wdata[4:3];
                   end
               end
        6'h06: begin io_q <= {30'd0, paused, fw_pause}; if (wr) fw_pause <= mem_wdata[0]; end
        6'h07: io_q <= tb_test;
        6'h08: begin io_q <= {31'd0, loading}; if (wr && mem_wdata[0]) begin cart_go <= 1'b1; cart_rom <= mem_wdata[1]; end end
        6'h09: begin io_q <= {10'd0, cart_base}; if (wr) cart_base <= mem_wdata[21:0]; end
        6'h0a: begin io_q <= {31'd0, reboot_rq}; if (wr) reboot <= mem_wdata[0]; end
        6'h0b: begin
                   io_q <= {24'd0, rom_st[6:1], loading, rom_st[0]};
                   if (wr) begin rom_rel <= mem_wdata[0]; rom_go <= mem_wdata[1]; rom_nodos <= mem_wdata[2]; rom_d64 <= mem_wdata[3]; end
               end
        6'h0c: io_q <= rom_crc;
        6'h0d: io_q <= cart_crc;
        6'h0e: begin io_q <= {30'd0, vid_art}; if (wr) vid_art <= mem_wdata[1:0]; end
        6'h0f: begin io_q <= {28'd0, turbo}; if (wr) turbo <= mem_wdata[3:0]; end
        6'h10: begin io_q <= {30'd0, mmu}; if (wr) mmu <= mem_wdata[1:0]; end
        6'h11: begin
                   io_q <= {16'd0, osd_m[9:2], 6'd0, osd_m[1:0]};
                   if (wr) osd_m <= {mem_wdata[15:8], mem_wdata[1], mem_wdata[0] && OSD80 != 0};
               end
        6'h12: io_q <= {x_i, x_t};
        6'h13: io_q <= {x_ok, 15'd0, x_x};
        6'h14: begin io_q <= {28'd0, becker}; if (wr) becker <= mem_wdata[3:0]; end
        default: ;
        endcase
    end
    4'h3: begin                                         // dragon_core register port
        rsel <= 2'd1;
        mr_req <= 1'b0;
        if (!m_run) begin
            m_run <= 1'b1; mr_req <= 1'b1; mr_we <= wr; mr_addr <= mem_addr[11:2];
            mr_wdata <= mem_wdata; m_to <= 4'd0;
        end else begin
            m_to <= m_to + 4'd1;
            if (mr_ack || &m_to) begin
                m_run <= 1'b0; mem_ready <= 1'b1; io_q <= mr_ack ? mr_rdata : 32'd0;
            end
        end
    end
    4'h4: begin                                         // SRAM window
        rsel <= 2'd1;
        if (!s_run) begin
            s_run <= 1'b1; s_req <= 1'b1;
            s_h <= wr && mem_wstrb[1:0] == 2'b00;
        end
        if (s_ack) begin
            s_req <= 1'b0;
            if (!s_h) s_lo <= s_rdata;
            if (!s_h && h1) begin s_h <= 1'b1; s_req <= 1'b1; end
            else begin
                s_run <= 1'b0; mem_ready <= 1'b1;
                io_q <= s_h ? {s_rdata, s_lo} : {16'd0, s_rdata};
            end
        end
    end
    default: begin rsel <= 2'd1; io_q <= 32'd0; mem_ready <= 1'b1; end
    endcase

    if (reset) begin
        menu <= 1'b0; fw_pause <= 1'b0; osd_m <= 10'd0; spi_cs <= 2'b00; spi_div <= 8'd35; mon <= 1'b0; nopause <= 1'b0; snap_rq <= 2'b00;
        sp_busy <= 1'b0; sd_sclk <= 1'b0; sp_o <= 8'hff;
        s_run <= 1'b0; s_req <= 1'b0; kn <= 5'd0; kw <= 4'd0; kr <= 4'd0;
        m_run <= 1'b0; mr_req <= 1'b0; reboot <= 1'b0;
    end
end

// SRAM request fields for the current half (stable while s_req is up)
always @* begin
    s_we    = wr;
    s_wide  = !hb;
    s_addr  = {mem_addr[21:2], s_h, hb && hs[1]};
    s_wdata = hb && hs[1] ? {8'd0, hw[15:8]} : hw;
end

endmodule

`default_nettype wire
