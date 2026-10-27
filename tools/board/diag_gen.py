#!/usr/bin/env python3
"""diag_gen.py - D32Next diagnostics screen: layout and font (GPLv3).

Writes rtl/board/diag_rom.v (template + 8x8 font lookups for ks3_board's
diagnostics screen), rtl/board/helper/osd_font.v (the helper OSD's 128-glyph
ASCII font) and, with --c FILE, a C header with the same data for
sim/board/tb.cpp.  Edit the layout here, then rerun:
    python3 tools/board/diag_gen.py            # rtl/board/diag_rom.v
    python3 tools/board/diag_gen.py --c x.h    # testbench header

Screen: 45 columns x 36 rows of 8x8 cells (16 x 16 output pixels each).
Template cell codes (9 bits):
    0_0ccccccc  glyph, ASCII 0x20..0x5F (font index = ASCII & 0x3F)
    0_1000iiii  solid block of palette colour i (colour bars)
    1_0nnnnnnn  hex digit: nibble n of ks3_board's diag_hv
    1_1nnnnnnn  '0'/'1': bit n of ks3_board's diag_bv
The field order of diag_hv / diag_bv below must match ks3_board.v.

The font is the MC6847 internal character set (rows 2..9 of 12, bits 5..1),
taken from rtl/vdg6847.v (XRoar font-6847.h), so the screen looks like a
Dragon's own text.
"""
import re, sys, os

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..', '..'))
W, H = 45, 36

# diag_hv nibble fields (name, first nibble, nibbles) and diag_bv bit fields
HV = dict(rom_crc=(0, 8), cart_crc=(8, 8), ps2=(16, 12), in_fr=(28, 4), out_fr=(32, 4),
          relock=(36, 2), cfg_ok=(38, 1), cart=(39, 1), disk=(40, 1), dos=(41, 1),
          mmcm=(42, 1), vlock=(43, 1), cfg_sd=(44, 1), cfg_scan=(45, 1), cfg_hsnd=(46, 1), tape=(47, 1))
BV = dict(mem=(0, 40), ext=(40, 16), joy_l=(56, 12), joy_r=(68, 12), ear_pin=(80, 1),
          ear=(81, 1), cas_in=(82, 1), mic=(83, 1), motor=(84, 1), b_reset=(85, 1),
          b_nmi=(86, 1), b_drive=(87, 1))
VOLATILE = ['in_fr', 'out_fr', 'relock', 'vlock', 'ear_pin', 'ear', 'cas_in', 'mic']  # tb skips these cells

# Layout.  {name} = hex field (most significant nibble first),
# {name:b} = bit field (bit 0 first, i.e. left to right), {name:bR} = bits,
# highest first; {name.k:b5} = 5 bits from bit k; [BARS] = 12 bars x 3 cells.
ROWS = [
    " D32NEXT DIAGNOSTICS        NMI+D / F10: EXIT",
    "@VARIANT",
    "",
    "    [BARS]",
    "    [BARS]",
    "    [BARS]",
    "    0  1  2  3  4  5  6  7  8  9  10 11",
    "",
    " CLOCKS  MMCM LOCK {mmcm}  VIDEO LOCK {vlock}  LOSS {relock}",
    " FRAMES  IN {in_fr}  OUT {out_fr}",
    "",
    " LOADER  CONFIG {cfg_ok}  CART {cart}  DOS {dos}",
    "         DISK {disk}  TAPE {tape}  (ONE ONLY, MAX 192K)",
    " ROM CRC32 {rom_crc}   (D32 = E3879310)",
    " CART/DOS CRC32 {cart_crc}",
    " CONFIG  VGA 31K {cfg_sd}  SCANLINES {cfg_scan}  HDMI SND {cfg_hsnd}",
    "",
    " MEMBRANE (A8..A15, KEY NEAREST EDGE FIRST)",
    "  A8 {mem.0:b5}   A9 {mem.5:b5}   A10 {mem.10:b5}  A11 {mem.15:b5}",
    "  A12 {mem.20:b5}  A13 {mem.25:b5}  A14 {mem.30:b5}  A15 {mem.35:b5}",
    "  EXTENDED {ext:b}",
    "",
    " PS/2 BYTES {ps2}",
    "  (NEWEST LAST, E0 = EXTENDED, F0 = RELEASE)",
    "",
    "            MXZYSACBUDLR",
    " JOY LEFT   {joy_l:bR}",
    " JOY RIGHT  {joy_r:bR}",
    "",
    " TAPE    EAR PIN {ear_pin}  EAR {ear}  CAS IN {cas_in}",
    "         MIC {mic}  MOTOR {motor}",
    " BUTTONS RESET {b_reset}  NMI {b_nmi}  DRIVE {b_drive}",
    "",
    " AUDIO TEST TONE: LEFT 500 HZ, RIGHT 1000 HZ",
    "",
    " PHOTOGRAPH THIS SCREEN FOR THE TEST REPORT",
]
VARIANTS = {  # (VIDEO_FB, STANDALONE) -> row 1
    (0, 0): " BUILD 576P 624-LINE GENLOCK, FIRMWARE",
    (0, 1): " BUILD 576P 624-LINE GENLOCK, STANDALONE",
    (1, 0): " BUILD 576P50 625-LINE 27MHZ FB, FIRMWARE",
    (1, 1): " BUILD 576P50 625-LINE 27MHZ FB, STANDALONE",
}


def parse_row(s):
    out = []
    i = 0
    while i < len(s):
        if s.startswith('[BARS]', i):
            for c in range(12):
                out += [0x80 | c] * 3
            i += 6
        elif s[i] == '{':
            j = s.index('}', i)
            f = s[i + 1:j]
            i = j + 1
            name, _, fmt = f.partition(':')
            name, _, start = name.partition('.')
            if not fmt and name in HV:
                b, n = HV[name]
                out += [0x100 | (b + k) for k in reversed(range(n))]
            else:
                b, n = BV[name]
                if start: b += int(start)
                if fmt.startswith('b') and fmt[1:].isdigit(): n = int(fmt[1:])
                idx = [b + k for k in range(n)]
                if fmt == 'bR': idx.reverse()
                out += [0x180 | k for k in idx]
        else:
            c = ord(s[i])
            assert 0x20 <= c <= 0x5f, s
            out.append(c)
            i += 1
    assert len(out) <= W, (s, len(out))
    return out + [0x20] * (W - len(out))


def tmpl(fb, sa):
    return [parse_row(VARIANTS[(fb, sa)] if r == '@VARIANT' else r) for r in ROWS] + \
           [[0x20] * W] * (H - len(ROWS))


def font():
    src = open(os.path.join(ROOT, 'rtl', 'vdg6847.v')).read()
    body = src[src.index('// BEGIN FONT ('):src.index('// END FONT\n')]
    f = {int(a): int(b, 16) for a, b in re.findall(r"font\[(\d+)\]=5'h([0-9a-f]+);", body)}
    assert len(f) == 768
    return [[(f[c * 12 + r] << 1) for r in range(2, 10)] for c in range(64)]


def osd_font():
    """ASCII 0x20..0x7F from the MC6847T1 font (rtl/vdg6847.v, XRoar
    font-6847t1.h: upper and lower case), 8 of its 12 rows: rows 1..8, or 2..9
    for glyphs with a descender (row 9) and nothing in row 1.  0x00..0x1F and
    0x7F: 0x01 solid block, 0x02 folder-ish right arrow, others blank."""
    src = open(os.path.join(ROOT, 'rtl', 'vdg6847.v')).read()
    f = {int(a): int(b, 16) for a, b in re.findall(r"font_t1\[(\d+)\]=8'h([0-9a-f]+);", src)}
    assert len(f) == 1536
    out = [[0] * 8 for _ in range(128)]
    for a in range(0x20, 0x7f):
        t = {0x20: 96, 0x40: 64, 0x60: 0}[a & 0x60] + (a & 0x1f)
        g = [f[t * 12 + r] for r in range(12)]
        r0 = 2 if g[9] and not g[1] else 1
        out[a] = g[r0:r0 + 8]
    out[0x01] = [0xff] * 8
    out[0x02] = [0x00, 0x20, 0x30, 0x38, 0x3c, 0x38, 0x30, 0x20]
    return out


def osd_verilog():
    o = ["// osd_font.v - GENERATED by tools/board/diag_gen.py (edit that, then rerun).",
         "// D32Next (GPLv3).  Helper OSD font: 128 glyphs x 8 rows, bit 7 = left pixel,",
         "// synchronous read (one RAMB18).  ASCII from the MC6847T1 font (rtl/vdg6847.v,",
         "// XRoar font-6847t1.h).",
         "`default_nettype none", "",
         "module osd_font (", "    input  wire       clk,", "    input  wire [9:0] a,     // {char[6:0], row[2:0]}",
         "    output reg  [7:0] q", ");", "",
         "reg [7:0] rom [0:1023];", "integer i;", "initial begin", "    q = 8'h00;",
         "    for (i = 0; i < 1024; i = i + 1) rom[i] = 8'h00;"]
    for c, g in enumerate(osd_font()):
        for r, v in enumerate(g):
            if v: o.append("    rom[%d] = 8'h%02x;" % (c * 8 + r, v))
    o += ["end", "always @(posedge clk) q <= rom[a];", "", "endmodule", "", "`default_nettype wire", ""]
    return "\n".join(o)


def verilog():
    t = {k: tmpl(*k) for k in VARIANTS}
    fnt = font()
    o = ["// diag_rom.v - GENERATED by tools/board/diag_gen.py (edit that, then rerun).",
         "// D32Next (GPLv3).  ks3_board diagnostics screen: the template cell code",
         "// for (row, col), read synchronously (one RAMB18, 2048 x 9: address",
         "// row * 48 + col; row 1 is the build-variant line, stored at rows 36..39),",
         "// and the 8x8 font row for (ch, gy), combinational.  Font: MC6847 internal",
         "// characters (rtl/vdg6847.v, XRoar font-6847.h), rows 2..9.",
         "`default_nettype none", "",
         "module diag_rom #(", "    parameter VIDEO_FB = 0,", "    parameter STANDALONE = 0", ") (",
         "    input  wire       clk,", "    input  wire       en,",
         "    input  wire [5:0] row,", "    input  wire [5:0] col,", "    output reg  [8:0] code,",
         "    input  wire [5:0] ch,", "    input  wire [2:0] gy,", "    output reg  [7:0] bits", ");", "",
         "reg  [8:0]  tm [0:2047];",
         "wire [5:0]  r = row == 6'd1 ? 6'd36 + {4'd0, VIDEO_FB != 0, STANDALONE != 0} : row;",
         "wire [10:0] a = {r, 5'd0} + {1'b0, r, 4'd0} + {5'd0, col};",
         "always @(posedge clk) if (en) code <= tm[a];", "",
         "integer i;", "initial begin",
         "    code = 9'h020;",
         "    for (i = 0; i < 2048; i = i + 1) tm[i] = 9'h020;"]
    rows = [t[(0, 0)][i] for i in range(H)] + [t[(fb, sa)][1] for fb in (0, 1) for sa in (0, 1)]
    for i, row in enumerate(rows):
        for c, v in enumerate(row):
            if v != 0x20: o.append("    tm[%d] = 9'h%03x;" % (i * 48 + c, v))
    o += ["end", "", "always @* case ({ch, gy})"]
    for c in range(64):
        for r in range(8):
            if fnt[c][r]: o.append("    9'h%03x: bits = 8'h%02x;" % (c * 8 + r, fnt[c][r]))
    o += ["    default: bits = 8'h00;", "endcase", "", "endmodule", "", "`default_nettype wire", ""]
    return "\n".join(o)


def cheader():
    o = ["// generated by tools/board/diag_gen.py", "#pragma once", "#include <cstdint>",
         "static const int DIAG_W = %d, DIAG_H = %d;" % (W, H),
         "static const uint16_t DIAG_TMPL[2][2][%d][%d] = {" % (H, W)]
    for fb in (0, 1):
        o.append("{")
        for sa in (0, 1):
            o.append("{" + ",".join("{" + ",".join(str(c) for c in row) + "}" for row in tmpl(fb, sa)) + "},")
        o.append("},")
    o.append("};")
    o.append("static const uint8_t OSD_FONT[128][8] = {" +
             ",".join("{" + ",".join(str(b) for b in g) + "}" for g in osd_font()) + "};")
    o.append("static const uint8_t DIAG_FONT[64][8] = {" +
             ",".join("{" + ",".join(str(b) for b in g) + "}" for g in font()) + "};")
    vol = set()
    for n in VOLATILE:
        if n in HV: b, k = HV[n]; vol |= {0x100 | (b + i) for i in range(k)}
        else: b, k = BV[n]; vol |= {0x180 | (b + i) for i in range(k)}
    o.append("static bool diag_volatile(int c) { switch (c) { %s return true; default: return false; } }" %
             " ".join("case %d:" % c for c in sorted(vol)))
    for n, (b, k) in HV.items(): o.append("static const int HV_%s = %d, HV_%s_N = %d;" % (n, b, n, k))
    for n, (b, k) in BV.items(): o.append("static const int BV_%s = %d, BV_%s_N = %d;" % (n, b, n, k))
    return "\n".join(o) + "\n"


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--c':
        open(sys.argv[2], 'w').write(cheader())
    else:
        open(os.path.join(ROOT, 'rtl', 'board', 'diag_rom.v'), 'w').write(verilog())
        open(os.path.join(ROOT, 'rtl', 'board', 'helper', 'osd_font.v'), 'w').write(osd_verilog())
