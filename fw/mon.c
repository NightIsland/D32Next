// mon.c - D32Next CPU debug monitor (M11 phases 1-2; the d32mon.bin overlay,
// docs/investigations/debug-monitor.md sections 2-3).  40 x 24 or (phase 2b,
// `cols 80`) 80 x 24 OSD over the stopped machine; works only through dbg_ops (dbg.h), so the same code can
// run on a Pi client later.  Keys: PS/2 (US layout) and the membrane (SYMBOL
// SHIFT legends); F9 / NMI+9 (MENU [1]) = go, F11 = the media menu.
#include "mon.h"
#include "dbg.h"
#include "dis6809.h"
#include "hw.h"
#include "osd.h"
#include "blockdev.h"
#include "menu.h"
#include "build_id.h"
#include <string.h>

static const struct mon_api *A;
static const struct dbg_ops *D = &dbg_hw;
static void entry(const struct mon_api *api);
__attribute__((section(".header"), used)) const struct mon_hdr mon_hdr = { MON_MAGIC, BUILD_ID, (uint32_t)__ovl_end, entry, fp_patch, snap, test, newmedia };

enum { A_N = ATTR(C_WHITE, C_BLUE), A_H = ATTR(C_YELLOW, C_BLUE), A_C = ATTR(C_BLUE, C_WHITE),
       A_S = ATTR(C_BLACK, C_CYAN), A_E = ATTR(C_WHITE, C_RED) };
enum { R_STAT = 0, R_REGS = 1, R_DIS = 4, R_CMD = 22, R_MSG = 23 };
// 40 columns: regs rows 1-2, note 3, disassembly 4-14, memory 16-20; 80 columns: regs row 1,
// note 2, disassembly (left) and memory (right) side by side in rows 4-21
#define N_DIS (w80 ? 18 : 11)
#define N_MEM (w80 ? 18 : 5)
#define R_MEM (w80 ? 4 : 16)
#define SW    (w80 ? 80 : 40)                 // screen width
#define X0    (w80 ? 20 : 0)                  // full-screen pages: their 40 columns, centred

static struct dbg_regs rg;
static struct dbg_stat st;
static uint16_t dtop, mtop;               // disassembly / memory pane start
static char line[80], last[80], msg[80];   // msg: shown cut at the screen width
static int llen, rpt;                     // rpt: what Enter on an empty line repeats (0, 's', 'n', 'd', 'm')
static uint32_t mach;
static int amode;                         // the line assembler (a): lines go to aaddr
static uint16_t aaddr;

// ---- symbols (sym "f": NAME EQU $1234 lines, asm6809 -s / lwasm --symbol-dump) --------
#define N_SYM 512
#define SYM_MAGIC 0x53594d31u                   // "SYM1": sym[] holds nsym symbols
// snap2: in SRAM outside the overlay, the frame buffer's unused lines (buffer 0, lines
// 288-511: 0x0D2000-0x0DFFFF, media.c map), kept from one entry to the next like .noinit
#define sym ((struct { char n[16]; uint16_t v; } *)(0x40000000u + 0x0D2000u))
__attribute__((section(".noinit"))) static uint32_t sym_magic;
__attribute__((section(".noinit"))) static int nsym;   // kept from one entry to the next
__attribute__((section(".noinit"))) static int w80set; // cols 80 (kept too)
static int sym_find(const char *s, int n, uint32_t *v)   // any case; 1 = found
{
    for (int i = 0; i < nsym; i++) {
        int k = 0;
        while (k < n && k < 15 && (sym[i].n[k] | 32) == (s[k] | 32)) k++;
        if (k == n && !sym[i].n[k]) { *v = sym[i].v; return 1; }
    }
    return 0;
}
static const char *sym_at(uint16_t a)
{
    for (int i = 0; i < nsym; i++) if (sym[i].v == a) return sym[i].n;
    return 0;
}

// ---- text helpers ------------------------------------------------------------
static char *hx(char *p, uint32_t v, int n) { while (n--) *p++ = "0123456789ABCDEF"[(v >> (4 * n)) & 15]; *p = 0; return p; }
static char *st_(char *p, const char *s) { while (*s) *p++ = *s++; *p = 0; return p; }
static char *dc(char *p, uint64_t v)
{
    char b[21], *q = b + 20;
    *q = 0;
    do { *--q = '0' + v % 10; v /= 10; } while (v);
    return st_(p, q);
}
static void say(const char *s) { strncpy(msg, s, 79); msg[79] = 0; }
static int byte(uint16_t a) { return D->peek(a); }

// ---- keyboard: HW_KBD events -> ASCII (or K_* specials) -------------------------
static uint8_t ps2_sh, ps2_e0, ps2_f0, m_caps, m_sym;
static uint8_t held[64 + 7];              // keys down: PS/2 (E0 << 8 | code) & 511, then membrane 512 + index
static const uint8_t ps2_c[] = { 0x0e, 0x15, 0x16, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26,
    0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x41, 0x42,
    0x43, 0x44, 0x45, 0x46, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x52, 0x54, 0x55, 0x5b, 0x5d, 0 };
static const char ps2_a[] = "`q1zsaw2cxde43 vftr5nbhgy6mju78,kio09./l;p-'[=]\\";
static const char sh_num[] = ")!@#$%^&*(", sh_pun[] = "`~-_=+[{]};:'\",<.>/?\\|";
// membrane index (ks3_board mem_eff: row * 5 + column) -> char; with SYMBOL SHIFT (the Next legends)
static const char mem_ch[40] = { 0, 'z', 'x', 'c', 'v', 'a', 's', 'd', 'f', 'g', 'q', 'w', 'e', 'r', 't',
    '1', '2', '3', '4', '5', '0', '9', '8', '7', '6', 'p', 'o', 'i', 'u', 'y', 0, 'l', 'k', 'j', 'h', ' ', 0, 'm', 'n', 'b' };
static const char sym_ch[40] = { 0, ':', 0, '?', '/', '~', '|', '\\', '{', '}', 0, 0, 0, '<', '>',
    '!', '@', '#', '$', '%', '_', ')', '(', '\'', '&', '"', ';', 0, ']', '[', 0, '=', '+', '-', '^', 0, 0, '.', ',', '*' };
int any_held(void) { for (unsigned i = 0; i < sizeof held; i++) if (held[i]) return 1; return 0; }
static void hold(int i, int dn) { if (dn) held[i >> 3] |= 1 << (i & 7); else held[i >> 3] &= ~(1 << (i & 7)); }

int key(void)
{
    uint32_t ev = HW_KBD;
    if (!(ev & KEV_VALID)) return 0;
    int t = ev >> 8 & 3, c = ev & 0xff;
    if (t == KEV_MPRESS || t == KEV_MREL) {
        int dn = t == KEV_MPRESS;
        hold(512 + c, dn);
        if (c == 0) { m_caps = dn; return 0; }
        if (c == 36) { m_sym = dn; return 0; }
        if (!dn) return 0;
        switch (c) {
        case 30: return KY_RET;
        case 41: return KY_UP;
        case 55: return KY_DN;
        case 52: return KY_BS;
        case 54: return KY_LF;
        case 53: return KY_RT;
        case 46: case 47: return KY_ESC;            // BREAK, EDIT
        case 40: return KY_TAB;                     // EXTEND
        case 44: return KY_PGUP;                    // TRUE VIDEO
        case 45: return KY_PGDN;                    // INV VIDEO
        case 48: return ';';
        case 49: return '"';
        case 50: return ',';
        case 51: return '.';
        }
        if (c >= 40) return 0;
        if (m_caps && c == 20) return KY_BS;        // CAPS + 0 = DELETE
        if (m_caps && c == 15) return KY_ESC;       // CAPS + 1 = EDIT
        if (m_sym) return sym_ch[c];
        int k = mem_ch[c];
        return m_caps && k >= 'a' && k <= 'z' ? k - 32 : k;
    }
    if (t != KEV_PS2) return 0;
    if (c == 0xe0) { ps2_e0 = 1; return 0; }
    if (c == 0xf0) { ps2_f0 = 1; return 0; }
    int e0 = ps2_e0, up = ps2_f0;
    ps2_e0 = ps2_f0 = 0;
    if (c == 0x12 || c == 0x59) ps2_sh = !up;
    hold((e0 << 8 | c) & 511, !up);
    if (up || c == 0x12 || c == 0x59) return 0;
    if (e0) return c == 0x75 ? KY_UP : c == 0x72 ? KY_DN : c == 0x6b ? KY_LF : c == 0x74 ? KY_RT : c == 0x5a ? KY_RET :
                   c == 0x71 ? KY_BS : c == 0x4a ? '/' : c == 0x7d ? KY_PGUP : c == 0x7a ? KY_PGDN : 0;
    if (c == 0x5a) return KY_RET;
    if (c == 0x0d) return KY_TAB;
    if (c == 0x66) return KY_BS;
    if (c == 0x76) return KY_ESC;
    for (int i = 0; ps2_c[i]; i++)
        if (ps2_c[i] == c) {
            int k = ps2_a[i];
            if (!ps2_sh) return k;
            if (k >= 'a' && k <= 'z') return k - 32;
            if (k >= '0' && k <= '9') return sh_num[k - '0'];
            const char *q = strchr(sh_pun, k);
            return q ? q[1] : k;
        }
    return 0;
}

// ---- expressions: hex by default; $hex %bin #dec; x y u s pc dp, .a .b .d .cc;
// [e] = the word at e; + and - ---------------------------------------------------
static const char *ep;
static void sp(void) { while (*ep == ' ') ep++; }
static int reg_ref(const char *n, int l, uint16_t **w, uint8_t **b)
{
    static const char *const nm[] = { "x", "y", "u", "s", "pc", ".d", "dp", ".cc", ".a", ".b" };
    for (int i = 0; i < 10; i++)
        if ((int)strlen(nm[i]) == l && !strncmp(n, nm[i], l)) {
            *w = i < 5 ? (uint16_t *[]){ &rg.x, &rg.y, &rg.u, &rg.s, &rg.pc }[i] : i == 5 ? &rg.d : 0;
            *b = i == 6 ? &rg.dp : i == 7 ? &rg.cc : i >= 8 ? (uint8_t *)&rg.d + (i == 8) : 0;   // little-endian d: hi byte = A
            return 1;
        }
    return 0;
}
static int term(uint32_t *v)
{
    sp();
    int base = 16;
    if (*ep == '[') {
        ep++;
        uint32_t a;
        int ok = 0;
        uint32_t s1 = 0;
        if (term(&a)) { ok = 1; while (sp(), *ep == '+' || *ep == '-') { int m = *ep++ == '-'; if (!term(&s1)) return 0; a = m ? a - s1 : a + s1; } }
        sp();
        if (!ok || *ep++ != ']') return 0;
        int h = byte(a), l = byte(a + 1);
        *v = (h < 0 ? 0 : h) << 8 | (l < 0 ? 0 : l);
        return 1;
    }
    if (*ep == '$') ep++;
    else if (*ep == '%') { ep++; base = 2; }
    else if (*ep == '#') { ep++; base = 10; }
    else {
        int l = 0;
        while ((ep[l] >= 'a' && ep[l] <= 'z') || ep[l] == '.') l++;
        uint16_t *w; uint8_t *b;
        if (l && reg_ref(ep, l, &w, &b)) { *v = w ? *w : *b; ep += l; return 1; }
        for (l = 0; ((ep[l] | 32) >= 'a' && (ep[l] | 32) <= 'z') || (ep[l] >= '0' && ep[l] <= '9' && l) || ep[l] == '_' || ep[l] == '.'; l++) ;
        if (l && sym_find(ep, l, v)) { ep += l; return 1; }   // symbols before hex: $beef is the number
    }
    int n = 0;
    uint32_t r = 0;
    for (;; n++) {
        int c = *ep, d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : 99;
        if (d >= base) break;
        r = r * base + d;
        ep++;
    }
    *v = r;
    return n > 0;
}
static int expr(uint32_t *v)
{
    if (!term(v)) return 0;
    for (;;) {
        sp();
        if (*ep != '+' && *ep != '-') return 1;
        int m = *ep++ == '-';
        uint32_t t;
        if (!term(&t)) return 0;
        *v = m ? *v - t : *v + t;
    }
}
static int str(char *out, int max)            // "text" -> out (NUL-terminated)
{
    sp();
    if (*ep != '"') return 0;
    int n = 0;
    for (ep++; *ep && *ep != '"'; ep++) if (n < max - 1) out[n++] = *ep;
    if (*ep == '"') ep++;
    out[n] = 0;
    return 1;
}
// a byte list: values and "strings" -> b, returns the count
static int bytes(uint8_t *b, int max)
{
    int n = 0;
    for (;;) {
        sp();
        char s[40];
        uint32_t v;
        if (*ep == '"') { str(s, sizeof s); for (char *p = s; *p && n < max; p++) b[n++] = *p; }
        else if (*ep && expr(&v)) { if (n < max) b[n++] = v; }
        else return n;
    }
}

// ---- screen: 40 columns = one cell word a character (attribute each); 80 columns
// (helper OSD [0]) = two characters a word in the colours gat, inverse where the
// attribute's background is not gat's ----------------------------------------------
static int w80;                               // the OSD is in 80 columns
static uint8_t gat;
void text(int x, int y, int w, const char *s, uint8_t a)
{
    for (int i = 0; i < w; i++, x++) {
        int c = *s ? *s++ : ' ';
        if (w80) ((volatile uint8_t *)OSD_CELL)[(y * 40 + x / 2) * 4 + (x & 1)] = c | ((a >> 4) != (gat >> 4)) << 7;
        else OSD_CELL[y * 40 + x] = (uint32_t)a << 8 | c;
    }
}
void cls(uint8_t a)
{
    uint32_t v = w80 ? 0x2020u | ((a >> 4) != (gat >> 4)) * 0x8080u : (uint32_t)a << 8 | ' ';
    for (int i = 0; i < 40 * OSD_H; i++) OSD_CELL[i] = v;
}
// columns 40 / 80 (80 only if the build has them) in the colours at (80: all of them);
// a change of width blanks the buffer first (0x2020 is blank in both)
static void mode(int c80, uint8_t at)
{
    if (c80 != w80) for (int i = 0; i < 40 * OSD_H; i++) OSD_CELL[i] = 0x2020;
    HW_OSD = c80 | at << 8;
    w80 = HW_OSD & 1;
    gat = at;
}
static void row(int y, const char *s, uint8_t a) { text(0, y, SW, s, a); }
static void prow(int y, const char *s, uint8_t a) { text(X0, y, 40, s, a); }
static const char *const why_txt[] = { "", "BREAK", "BP", "STEP", "UNTIL", "FINISH", "WATCH", "TICK", "MID-INSTR" };
static void watch_msg(void)                   // after a WATCH stop: "watch 0 W 0400=41 by B3B0"
{
    char *p = hx(st_(msg, "watch "), st.whit >> 25 & 3, 1);
    p = hx(st_(p, st.whit >> 24 & 1 ? " R " : " W "), st.whit & 0xffff, 4);
    hx(st_(hx(st_(p, "="), st.whit >> 16 & 255, 2), " by "), st.wpc, 4);
}

static void draw_regs(void)
{
    char b[64], *p = b;                       // status row: up to 54 chars (cut at 40)
    p = st_(p, " D32MON  ");
    if (!st.stopped) p = st_(p, "running");
    else {
        p = st_(p, why_txt[st.why & 15]);
        if (st.why == WHY_BP || st.why == WHY_WP) p = hx(p, st.bp, 1);
        p = st_(st_(dc(st_(p, "  tick "), st.tick), "  cyc "), "");
        p = dc(p, st.cyc);
    }
    row(R_STAT, b, A_S);
    p = st_(hx(st_(b, "PC="), rg.pc, 4), " A=");
    p = st_(hx(p, rg.d >> 8, 2), " B=");
    p = st_(hx(p, rg.d & 255, 2), " DP=");
    p = st_(hx(p, rg.dp, 2), " CC=");
    for (int i = 7; i >= 0; i--) *p++ = rg.cc >> i & 1 ? "CVZNIHFE"[i] : '.';
    *p = 0;
    text(0, R_REGS, 40, b, A_N);
    p = st_(hx(st_(b, "X="), rg.x, 4), " Y=");
    p = st_(hx(p, rg.y, 4), " U=");
    p = st_(hx(p, rg.u, 4), " S=");
    p = st_(hx(p, rg.s, 4), " [S]=");
    for (int i = 0; i < 4; i++) { int v = byte(rg.s + i); p = v < 0 ? st_(p, "--") : hx(p, v, 2); }
    text(w80 ? 40 : 0, R_REGS + !w80, 40, b, A_N);
    row(w80 ? 2 : 3, st.stopped && !st.at_bnd ? " (mid-instruction: registers read-only)" : "", A_H);
}

static uint16_t bp_a[8];
static uint8_t bp_on;
static int is_bp(uint16_t a) { for (int i = 0; i < 8; i++) if (bp_on >> i & 1 && bp_a[i] == a) return 1; return 0; }

static int dis_at(uint16_t a, char *t)        // length; t = the text
{
    uint8_t b[8];
    for (int i = 0; i < 8; i++) { int v = byte(a + i); b[i] = v < 0 ? 0xff : v; }
    return dis6809(a, b, t) & 0xff;
}

static void draw_dis(void)
{
    uint16_t a = dtop;
    for (int y = 0; y < N_DIS; y++) {
        char t[DIS_MAX], b[64], *p = b;
        const char *l = sym_at(a);
        if (l && y < N_DIS - 1 && (y || a != rg.pc)) {   // a label row (not above PC at the top)
            st_(st_(st_(b, "      "), l), ":");
            text(0, R_DIS + y++, 40, b, A_H);
        }
        int n = dis_at(a, t);
        *p++ = a == rg.pc ? '>' : is_bp(a) ? '*' : ' ';
        p = hx(p, a, 4);
        *p++ = ' ';
        for (int i = 0; i < 4; i++) {
            int v = byte(a + i);
            if (i < n && (i < 3 || n == 4)) p = v < 0 ? st_(p, "--") : hx(p, v, 2);
            else if (i == 3 && n > 4) p = st_(p, "+ ");
            else p = st_(p, "  ");
        }
        *p++ = ' ';
        char *o = strchr(t, '$');                // an operand address with a symbol: the name
        uint32_t v = 0;
        int k = 0;
        while (o && k < 4 && ((o[1 + k] >= '0' && o[1 + k] <= '9') || (o[1 + k] >= 'a' && o[1 + k] <= 'f'))) v = v << 4 | (o[1 + k] <= '9' ? o[1 + k] - '0' : o[1 + k] - 'a' + 10), k++;
        if (o && k == 4 && (l = sym_at(v))) { *o = 0; st_(st_(st_(p, t), l), o + 5); }
        else st_(p, t);
        text(0, R_DIS + y, 40, b, a == rg.pc ? A_C : is_bp(a) ? A_H : A_N);
        a += n;
    }
}

static void draw_mem(void)
{
    for (int y = 0; y < N_MEM; y++) {
        uint16_t a = mtop + 8 * y;
        char b[48], *p = hx(b + w80, a, 4), c[9];
        if (w80) b[0] = ' ';                  // 80 columns: a space after the disassembly
        for (int i = 0; i < 8; i++) {
            int v = byte(a + i);
            *p++ = ' ';
            p = v < 0 ? st_(p, "--") : hx(p, v, 2);
            c[i] = v >= 32 && v < 127 ? v : '.';
        }
        c[8] = 0;
        st_(st_(p, " "), c);
        text(w80 ? 40 : 0, R_MEM + y, 40, b, A_N);
    }
}

static void draw_cmd(void)
{
    char b[88] = "> ", *p = b + 2;
    if (amode) p = st_(hx(b, aaddr, 4), "> ");   // the line assembler
    memcpy(p, line, llen);
    p[llen] = '_';
    p[llen + 1] = 0;
    row(R_CMD, b, A_H);
    row(R_MSG, msg, msg[0] == '?' ? A_E : A_N);
}

static void refresh(void)
{
    mode(w80set, A_N);
    D->status(&st);
    if (st.stopped) D->get(&rg);
    if (st.stopped) {                          // keep the listing unless PC left it
        uint16_t a = dtop;
        int in = 0;
        for (int y = 0; y < N_DIS - 3; y++) { char t[DIS_MAX]; if (a == rg.pc) in = 1; a += dis_at(a, t); }
        if (!in) dtop = rg.pc;
    }
    draw_regs();
    if (w80) row(3, "", A_N);
    draw_dis();
    if (!w80) row(15, "", A_N);
    draw_mem();
    row(R_CMD - 1, "", A_N);
    draw_cmd();
}

// ---- full-screen pages: io, scr, help (any key returns) --------------------------
static int wait_key(void) { int k; while (!(k = key())) A->media_poll(); return k; }

static void page_io(void)
{
    static const char *const pn[4] = { "PIA0 A", "PIA0 B", "PIA1 A", "PIA1 B" };
    cls(A_N);
    row(0, " I/O (no side effects)           any key", A_S);
    prow(1, "        DDR OR  CR  pins  data  flags", A_H);
    for (int i = 0; i < 4; i++) {
        uint32_t w = D->io(IO_PIA0A + i);
        unsigned ddr = w & 255, orr = w >> 8 & 255, cr = w >> 16 & 255, pin = w >> 24;
        char b[48], *p = st_(b, pn[i]);
        p = hx(st_(p, "  "), ddr, 2);
        p = hx(st_(p, "  "), orr, 2);
        p = hx(st_(p, "  "), cr, 2);
        p = hx(st_(p, "  "), pin, 2);
        p = hx(st_(p, "    "), i & 1 ? (orr & ddr) | (pin & ~ddr) : pin, 2);
        st_(p, cr & 0x80 ? "    C1" : "      ");
        if (cr & 0x40) st_(b + strlen(b), " C2");
        prow(2 + i, b, A_N);
    }
    uint32_t s = D->io(IO_SAM);
    char b[48], *p = st_(b, "SAM  V=");
    p = hx(p, s & 7, 1);
    p = hx(st_(p, " F="), (s >> 3 & 127) << 9, 4);
    p = hx(st_(p, " P="), s >> 10 & 1, 1);
    p = hx(st_(p, " R="), s >> 11 & 3, 1);
    p = hx(st_(p, " M="), s >> 13 & 3, 1);
    hx(st_(p, " TY="), s >> 15 & 1, 1);
    prow(7, b, A_N);
    unsigned vm = s >> 16 & 255;
    p = hx(st_(b, "VDG  mode "), vm, 2);
    p = st_(p, vm & 0x80 ? "  A/G=1 GM=" : "  A/G=0 GM=");
    p = hx(p, vm >> 4 & 7, 1);
    st_(p, vm & 8 ? " CSS=1" : " CSS=0");
    prow(8, b, A_N);
    uint32_t f = D->io(IO_FDC), fc = D->io(IO_FDCCR);
    p = hx(st_(b, "FDC  ST="), f & 255, 2);
    p = hx(st_(p, " TR="), f >> 8 & 255, 2);
    p = hx(st_(p, " SR="), f >> 16 & 255, 2);
    p = hx(st_(p, " DR="), f >> 24, 2);
    hx(st_(p, " CR="), fc & 255, 2);
    prow(9, mach & MACH_DOS ? b : "FDC  (no DOS cartridge)", A_N);
    p = st_(b, mach & MACH_COCO ? "CoCo" : mach & MACH_D64 ? "Dragon 64" : "Dragon 32");
    if (mach & MACH_D64) { p = hx(st_(p, "  ACIA cmd="), mach & 255, 2); p = hx(st_(p, " ctl="), mach >> 8 & 255, 2); p = st_(p, mach & MACH_ROM1 ? "  ROM1" : "  ROM0"); }
    st_(p, mach & MACH_CART ? (mach & MACH_DOS ? "  DOS" : "  cart") : "");
    prow(10, b, A_N);
    // decoded: interrupts (PIA0 -> IRQ, PIA1 -> FIRQ: CR [0] enable, [7] flag), sound, tape, VDG mode, SAM
    uint32_t pw[4];
    for (int i = 0; i < 4; i++) pw[i] = D->io(IO_PIA0A + i);
    p = st_(b, "IRQ  ");
    for (int i = 0; i < 4; i++) {
        unsigned cr = pw[i] >> 16 & 255;
        p = st_(st_(p, (const char *const[]){ "HS ", " FS ", "  FIRQ ", " CART " }[i]), cr & 1 ? (cr & 0x80 ? "ON!" : "on") : cr & 0x80 ? "off!" : "off");
    }
    prow(12, b, A_N);
    prow(13, "     (! = flag set; FIRQ, CART: PIA1)", A_N);
    unsigned mux = ((pw[1] >> 16 & 0x38) == 0x38) << 1 | ((pw[0] >> 16 & 0x38) == 0x38), dac = (pw[2] >> 8 & pw[2] & 255) >> 2;
    p = st_(st_(b, "Sound "), (const char *const[]){ "DAC", "tape", "cart", "none" }[mux]);
    p = st_(p, (pw[3] >> 16 & 0x38) == 0x38 ? " on " : " off");
    p = hx(st_(p, "  DAC="), dac, 2);
    st_(p, (pw[2] >> 16 & 0x38) == 0x38 ? "  motor on" : "  motor off");
    prow(14, b, A_N);
    static const char *const gm[8] = { "CG1", "RG1", "CG2", "RG2", "CG3", "RG3", "CG6", "RG6" };
    p = st_(b, "VDG  ");
    p = st_(p, vm & 0x80 ? gm[vm >> 4 & 7] : vm & 0x10 ? "SG6 (text)" : "SG4 (text)");
    p = st_(p, "  SAM ");
    p = st_(p, (const char *const[]){ "4K", "16K", "64K", "64K" }[s >> 13 & 3]);
    p = st_(p, (const char *const[]){ " slow", " A/D", " fast", " fast" }[s >> 11 & 3]);
    st_(p, s >> 15 & 1 ? " map 1" : "");
    prow(15, b, A_N);
    prow(17, xadc_text(b) ? b : "FPGA (no XADC readings)", A_N);   // hwfix
    wait_key();
}

static void page_scr(void)                     // the VDG text screen (SAM F base, 32 x 16)
{
    mode(w80, ATTR(C_GREEN, C_BLACK));
    cls(ATTR(C_GREEN, C_BLACK));
    uint16_t base = (D->io(IO_SAM) >> 3 & 127) << 9;
    for (int y = 0; y < 16; y++)
        for (int x = 0; x < 32; x++) {
            int v = byte(base + 32 * y + x);
            int c = v < 0 ? '?' : v & 0x80 ? '#' : (v & 0x3f) < 32 ? (v & 0x3f) + 64 : v & 0x3f;
            char s[2] = { (char)c, 0 };
            text(4 + X0 + x, 4 + y, 1, s, v >= 0 && !(v & 0xc0) ? ATTR(C_GREEN, w80 ? C_BLACK : 9) : ATTR(9, C_GREEN));
        }
    wait_key();
}

static void page_help(void)
{
    static const char *const h[] = {
        " Commands (hex; $ % # [w] x y pc .a .cc)",
        "r [reg=v..]   registers (cc=EFHINZVC)",
        "m a [=b ..\"t\"] memory dump / write",
        "f s e b..  mv s e d  fd s e b..",
        "cmp s e d     fill, move, find, compare",
        "d [a]         disassemble",
        "a a           assemble (asm6809 syntax:",
        "              dec, $hex; fcb fdb fcc)",
        "b [a] bc n|*  be n  bd n   breakpoints",
        "w s [e] [r|w|rw]  wc n|*   watchpoints",
        "s [n]  n  u a  fin  g [a]  step, next",
        "              until, finish, go",
        "fr [n]  tk t  frames / to tick t",
        "hist [n]      the last n instructions",
        "io  scr  v    I/O, text screen, hide",
        "save \"f\" s e [x] [raw|bin|s19|cas]",
        "load \"f\" [a]  (vol 1: unless \"0:/..\")",
        "sym [\"f\"]     symbols (NAME EQU $1234)",
        "e a           full-screen memory editor",
        "cols 40|80    OSD columns",
        "Enter repeats.  NMI+9 go, NMI+M media",
    };
    cls(A_N);
    for (int i = 0; i < 21; i++) prow(1 + i, h[i], i ? A_N : A_S);
    wait_key();
}

// the memory editor (e addr): 21 rows of 8 (80 columns: 16) bytes, hex and ASCII;
// cursor keys, PgUp/PgDn (membrane TRUE/INV VIDEO), Tab (EXTEND) = the other
// column; hex digits / characters write through dbg_ops (console "edit: AAAA=VV");
// Esc or Enter ends
static void page_edit(uint16_t cur)
{
    int bpr = w80 ? 16 : 8, asc = 0, nib = 0;
    uint16_t top = cur;
    cls(A_N);
    row(0, " Memory editor: Tab hex/ASCII, Esc ends", A_S);
    row(22, " cursor keys, PgUp PgDn (TRUE/INV VIDEO)", A_H);
    for (;;) {
        int o = (int16_t)(cur - top);          // scroll by whole rows to keep the cursor on the page
        if (o < 0) top -= bpr * ((bpr - 1 - o) / bpr);
        else if (o >= 21 * bpr) top += bpr * (o / bpr - 20);
        for (int y = 0; y < 21; y++) {
            uint16_t a = top + bpr * y;
            char b[80], *p = hx(b, a, 4), c[17];
            for (int i = 0; i < bpr; i++) {
                int v = byte(a + i);
                p = v < 0 ? st_(p, " --") : hx(st_(p, " "), v, 2);
                c[i] = v >= 32 && v < 127 ? v : '.';
            }
            c[bpr] = 0;
            st_(st_(p, " "), c);
            row(1 + y, b, A_N);
            if ((uint16_t)(cur - a) < bpr) {          // the cursor: a hex digit or the character, inverse
                int i = (uint16_t)(cur - a);
                char t[2] = { asc ? c[i] : b[6 + 3 * i + nib - 1], 0 };
                text(asc ? 5 + 3 * bpr + i : 5 + 3 * i + nib, 1 + y, 1, t, A_C);
            }
        }
        row(23, msg, msg[0] == '?' ? A_E : A_N);
        int k = wait_key(), v = byte(cur), d = k >= '0' && k <= '9' ? k - '0' : (k | 32) >= 'a' && (k | 32) <= 'f' ? (k | 32) - 'a' + 10 : -1;
        say("");
        if (k == KY_ESC || k == KY_RET) return;
        else if (k == KY_TAB) { asc = !asc; nib = 0; }
        else if (k == KY_LF || k == KY_BS) { if (nib) nib = 0; else cur--; }
        else if (k == KY_RT) { cur++; nib = 0; }
        else if (k == KY_UP || k == KY_DN) cur += k == KY_UP ? -bpr : bpr;
        else if (k == KY_PGUP || k == KY_PGDN) { cur += k == KY_PGUP ? -21 * bpr : 21 * bpr; top += k == KY_PGUP ? -21 * bpr : 21 * bpr; }
        else if ((asc && k >= 32 && k < 127) || (!asc && d >= 0)) {
            int w = asc ? k : nib ? (v & 0xf0) | d : (v & 0x0f) | d << 4;
            if (v < 0 || D->poke(cur, w)) { say("? not writable"); continue; }
            char lg[24];
            st_(hx(st_(hx(st_(lg, "edit: "), cur, 4), "="), w, 2), "\n");
            A->con_puts(lg);
            if (asc || nib) { cur++; nib = 0; } else nib = 1;
        }
    }
}

static uint32_t he[513];                       // trace ring entries (hist)
static void page_hist(int n)                   // the last n instructions, oldest first, 22 rows per page
{
    static const char *const vn[8] = { "", "SWI3", "SWI2", "FIRQ", "IRQ", "SWI", "NMI", "RESET" };
    int m = D->hist(he, n + 1), y = 22;        // instruction i took entry i + 1's cycles
    for (int i = 0; i < m; i++) {
        char t[DIS_MAX], b[64], *p = b;
        if (y >= 22) {
            if (i && wait_key() == KY_ESC) return;
            cls(A_N);
            row(0, " Trace: PC, cycles (Esc ends)", A_S);
            y = 1;
        }
        p = hx(st_(p, " "), HIST_PC(he[i]), 4);
        unsigned c = i + 1 < m ? HIST_CYC(he[i + 1]) : 0;
        p = i + 1 == m ? st_(p, "  now") : c == 8191 ? st_(p, "  >8K") : dc(st_(p, c < 10 ? "    " : c < 100 ? "   " : c < 1000 ? "  " : " "), c);
        dis_at(HIST_PC(he[i]), t);
        st_(st_(p, "  "), t);
        prow(y++, b, i + 1 == m ? A_C : A_N);
        if (i + 1 < m && HIST_VEC(he[i + 1]) && y < 22) { st_(st_(b, "        -- "), vn[HIST_VEC(he[i + 1])]); prow(y++, b, A_H); }
    }
    if (!m) { cls(A_N); row(0, " Trace: empty", A_S); }
    wait_key();
}

// ---- files: raw, DragonDOS BIN / CoCo DECB, S19, CAS -------------------------------
static int fh, fpos;
static uint8_t fbuf[256];
static int fbn;
static void fput(int c)
{
    fbuf[fbn++] = c;
    if (fbn == sizeof fbuf) { A->bd_write(fh, fpos, fbuf, fbn); fpos += fbn; fbn = 0; }
}
static void fhex(unsigned v, int n, unsigned *sum)
{
    char b[5];
    hx(b, v, n);
    for (int i = 0; i < n; i++) fput(b[i]);
    for (int i = 0; i < n; i += 2) *sum += v >> (4 * (n - 2 - i)) & 255;
}
static void cas_block(int type, const uint8_t *d, int n)
{
    unsigned sum = type + n;
    fput(0x55); fput(0x3c); fput(type); fput(n);
    for (int i = 0; i < n; i++) { fput(d[i]); sum += d[i]; }
    fput(sum & 255); fput(0x55);
}
static void leader(void) { for (int i = 0; i < 128; i++) fput(0x55); }

static int fmt_of(const char *f, const char *w)  // 0 raw, 1 bin, 2 s19, 3 cas
{
    static const char *const nm[] = { "raw", "bin", "s19", "cas" };
    for (int i = 0; i < 4; i++) if (w && !strcmp(w, nm[i])) return i;
    const char *e = strrchr(f, '.');
    if (!e) return 0;
    char x[4] = { 0 };
    for (int i = 0; i < 3 && e[1 + i]; i++) x[i] = e[1 + i] | 32;
    return !strcmp(x, "bin") ? 1 : !strcmp(x, "s19") || !strcmp(x, "s") || !strcmp(x, "mot") ? 2 : !strcmp(x, "cas") ? 3 : 0;
}
static void path_of(char *out, const char *f) { strcpy(out, f[0] && f[1] == ':' ? "" : "1:/"); strcat(out, f); }

static void cmd_save(void)
{
    char f[64], path[72], w[8] = "";
    uint32_t s, e, x;
    if (!str(f, sizeof f) || !expr(&s) || !expr(&e) || e < s) { say("? save \"file\" start end [exec] [fmt]"); return; }
    x = s;
    const char *q = ep;
    if (!expr(&x)) { ep = q; x = s; }
    sp();
    for (int i = 0; *ep && *ep != ' ' && i < 7; i++) w[i] = *ep++;
    int fm = fmt_of(f, w[0] ? w : 0), n = e - s + 1;
    path_of(path, f);
    if ((fh = A->bd_open(path, BD_WRITE | BD_CREATE)) < 0) { say("? can't create the file"); return; }
    fpos = fbn = 0;
    if (fm == 1 && A->coco) {                   // DECB: one segment, then the end/exec record
        fput(0); fput(n >> 8); fput(n); fput(s >> 8); fput(s);
        for (int i = 0; i < n; i++) fput(byte(s + i));
        fput(0xff); fput(0); fput(0); fput(x >> 8); fput(x);
    } else if (fm == 1) {                       // DragonDOS: $55 type load length exec $AA (XRoar bin_load)
        fput(0x55); fput(2); fput(s >> 8); fput(s); fput(n >> 8); fput(n); fput(x >> 8); fput(x); fput(0xaa);
        for (int i = 0; i < n; i++) fput(byte(s + i));
    } else if (fm == 2) {                       // S1 records of 16 bytes, S9 with the exec address
        for (int o = 0; o < n; o += 16) {
            int k = n - o < 16 ? n - o : 16;
            unsigned sum = 0;
            fput('S'); fput('1');
            fhex(k + 3, 2, &sum); fhex(s + o, 4, &sum);
            for (int i = 0; i < k; i++) fhex(byte(s + o + i), 2, &sum);
            fhex(~sum & 255, 2, &sum); fput('\r'); fput('\n');
        }
        unsigned sum = 0;
        fput('S'); fput('9'); fhex(3, 2, &sum); fhex(x, 4, &sum); fhex(~sum & 255, 2, &sum); fput('\r'); fput('\n');
    } else if (fm == 3) {                       // CLOADM: leader, namefile (type 2), leader, data blocks, EOF
        uint8_t nb[15], d[255];
        const char *b = strrchr(path, '/') + 1;
        for (int i = 0; i < 8; i++) nb[i] = *b && *b != '.' ? (*b >= 'a' && *b <= 'z' ? *b++ - 32 : *b++) : ' ';
        nb[8] = 2; nb[9] = 0; nb[10] = 0; nb[11] = x >> 8; nb[12] = x; nb[13] = s >> 8; nb[14] = s;
        leader(); cas_block(0, nb, 15); leader();
        for (int o = 0; o < n; o += 255) {
            int k = n - o < 255 ? n - o : 255;
            for (int i = 0; i < k; i++) d[i] = byte(s + o + i);
            cas_block(1, d, k);
        }
        cas_block(0xff, d, 0);
    } else
        for (int i = 0; i < n; i++) fput(byte(s + i));
    if (fbn) A->bd_write(fh, fpos, fbuf, fbn);
    A->bd_close(fh);
    char *p = dc(st_(msg, "saved "), n);
    st_(st_(p, " bytes, "), (const char *[]){ "raw", "BIN", "S19", "CAS" }[fm]);
}

static int ld_a, ld_n, ld_bad, ld_x;
static void ld_put(uint16_t a, uint8_t v) { if (D->poke(a, v)) ld_bad++; ld_n++; if (ld_a < 0) ld_a = a; }
static int fget(void)
{
    if (fbn == 0) { int k = A->bd_read(fh, fpos, fbuf, sizeof fbuf); if (k <= 0) return -1; fbn = k; fpos += k; ld_x = 0; }
    int c = fbuf[ld_x++];
    if (ld_x == fbn) fbn = 0;
    return c;
}
static int hexin(int n)
{
    int v = 0;
    for (int i = 0; i < n; i++) {
        int c = fget(), d = c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1;
        if (d < 0) return -1;
        v = v << 4 | d;
    }
    return v;
}

static void cmd_load(void)
{
    char f[64], path[72];
    uint32_t a = 0;
    if (!str(f, sizeof f)) { say("? load \"file\" [addr]"); return; }
    int have_a = expr(&a);
    path_of(path, f);
    if ((fh = A->bd_open(path, BD_READ)) < 0) { say("? can't open the file"); return; }
    fpos = fbn = 0;
    ld_a = -1; ld_n = ld_bad = 0;
    int fm = fmt_of(f, 0), c = fget(), exec = -1;
    if (fm == 1 && c == 0x55) {                 // DragonDOS BIN
        int h[8];
        for (int i = 0; i < 8; i++) h[i] = fget();
        unsigned ad = have_a ? a : (unsigned)(h[1] << 8 | h[2]), n = h[3] << 8 | h[4];
        exec = h[5] << 8 | h[6];
        for (unsigned i = 0; i < n && (c = fget()) >= 0; i++) ld_put(ad + i, c);
    } else if (fm == 1) {                       // CoCo DECB segments
        while (c == 0) {
            unsigned n = fget() << 8, ad;
            n |= fget(); ad = fget() << 8; ad |= fget();
            for (unsigned i = 0; i < n && (c = fget()) >= 0; i++) ld_put(ad + i, c);
            c = fget();
        }
        if (c == 0xff) { fget(); fget(); exec = fget() << 8; exec |= fget(); }
    } else if (fm == 2) {                       // S19
        for (; c >= 0; c = fget()) {
            if (c != 'S') continue;
            int t = fget(), n = hexin(2);
            if (n < 3) continue;
            if (t == '1') { int ad = hexin(4); for (int i = 0; i < n - 3; i++) ld_put(ad + i, hexin(2)); }
            else if (t == '9') exec = hexin(4);
        }
    } else if (fm == 3) {                       // CAS: namefile (load, exec), data blocks
        unsigned ad = 0;
        for (; c >= 0; c = fget()) {
            if (c != 0x3c) continue;
            int t = fget(), n = fget();
            uint8_t d[255];
            for (int i = 0; i < n; i++) d[i] = fget();
            fget();
            if (t == 0 && n >= 15) { ad = have_a ? a : (unsigned)(d[13] << 8 | d[14]); exec = d[11] << 8 | d[12]; }
            else if (t == 1) for (int i = 0; i < n; i++) ld_put(ad++, d[i]);
            else if (t == 0xff) break;
        }
    } else {
        if (!have_a) { A->bd_close(fh); say("? raw file: load \"file\" addr"); return; }
        for (unsigned i = 0; c >= 0; c = fget(), i++) ld_put(a + i, c);
    }
    A->bd_close(fh);
    char *p = dc(st_(msg, ld_bad ? "? loaded " : "loaded "), ld_n);
    if (ld_a >= 0) p = hx(st_(p, " at "), ld_a, 4);
    if (exec >= 0) p = hx(st_(p, " exec "), exec, 4);
    if (ld_bad) dc(st_(p, ", not writable "), ld_bad);
    mtop = ld_a < 0 ? mtop : ld_a;
}

// ---- running the machine ------------------------------------------------------
static int wait_stop(void)                    // 1 stopped; 0 the user broke in (F9 / Esc)
{
    draw_regs();
    for (;;) {
        A->media_poll();
        D->status(&st);
        if (st.stopped) return 1;
        int k = key();
        if (k == KY_ESC || (HW_MENU & 2)) {
            HW_MENU = (HW_MENU & ~2u);
            D->brk();
            while (D->status(&st), !st.stopped) A->media_poll();
            return 0;
        }
    }
}
static void stop_log(void)                    // console: "monitor: <reason> <pc>" (sim/board dbg.script waits on it)
{
    char b[40], *p = st_(b, "monitor: ");
    p = st_(p, why_txt[st.why & 15]);
    p = hx(st_(p, " "), rg.pc, 4);
    st_(p, "\n");
    A->con_puts(b);
}
static void resume(int how, uint32_t a1, uint32_t a2)
{
    D->go(how, a1, a2);
    wait_stop();
    say("");
    refresh();
    if (st.why == WHY_WP) { watch_msg(); draw_cmd(); }
    stop_log();
}

static int done;                              // g: leave the monitor
static uint16_t wp_lo[4], wp_hi[4];
static uint8_t wp_rw[4];

static void command(void)
{
    char cmd[8];
    int n = 0;
    line[llen] = 0;
    if (amode) {                              // the line assembler: an empty line ends it
        uint8_t o[ASM_MAX];
        const char *err;
        if (!llen) { amode = 0; say(""); draw_cmd(); return; }
        memcpy(last, line, sizeof last);
        n = asm6809(aaddr, line, o, sym_find, &err);
        if (n < 0) { st_(st_(msg, "? "), err); draw_cmd(); return; }   // the line stays, to fix it
        char *p = st_(hx(msg, aaddr, 4), ":");
        for (int i = 0; i < n; i++) {
            if (D->poke(aaddr + i, o[i])) { say("? not writable"); break; }
            if (i < 8) p = hx(st_(p, " "), o[i], 2);
            else if (i == 8) p = st_(p, " ..");
        }
        aaddr += n; llen = 0;
        { uint16_t a = dtop; char t[DIS_MAX]; for (int y = 0; y < N_DIS - 2; y++) a += dis_at(a, t); if ((uint16_t)(aaddr - dtop) > (uint16_t)(a - dtop)) dtop = aaddr; }
        draw_dis(); draw_cmd();
        return;
    }
    if (!llen && rpt) {                       // Enter: repeat
        if (rpt == 'm') { mtop += 8 * N_MEM; draw_mem(); }
        else if (rpt == 'd') { uint16_t a = dtop; char t[DIS_MAX]; for (int y = 0; y < N_DIS; y++) a += dis_at(a, t); dtop = a; draw_dis(); }
        else if (rpt == 's') resume(DBG_STEP, 1, 0);
        else if (rpt == 'n') { strcpy(line, "n"); llen = 1; command(); }
        return;
    }
    memcpy(last, line, sizeof last);
    ep = line;
    sp();
    while (*ep && *ep != ' ' && n < 7) cmd[n++] = *ep++;
    cmd[n] = 0;
    llen = 0;
    say("");
    uint32_t a, b, c;
    uint8_t bl[40];
    rpt = 0;
    if (!strcmp(cmd, "r")) {
        while (sp(), *ep) {
            const char *nm = ep;
            while (*ep && *ep != '=') ep++;
            int l = ep - nm;
            if (*ep++ != '=') { say("? r reg=value"); return; }
            sp();
            uint16_t *w; uint8_t *bb;
            if (l == 2 && !strncmp(nm, "cc", 2) && strspn(ep, "EFHINZVC.") >= 8) {
                unsigned v = 0;
                for (int i = 0; i < 8; i++) v |= (ep[i] != '.') << (7 - i);
                ep += 8; rg.cc = v; continue;
            }
            char tmp[4] = ".";
            if (l <= 2 && (nm[0] == 'a' || nm[0] == 'b' || nm[0] == 'd' || (l == 2 && nm[0] == 'c'))) { memcpy(tmp + 1, nm, l); tmp[1 + l] = 0; nm = tmp; l++; }
            if (!(reg_ref(nm, l, &w, &bb) || (l == 3 && !strncmp(nm, ".dp", 3) && reg_ref("dp", 2, &w, &bb))) || !expr(&a)) { say("? r reg=value"); return; }
            if (w) *w = a; else *bb = a;
        }
        if (D->set(&rg)) say("? not at an instruction boundary");
        refresh();
    } else if (!strcmp(cmd, "m")) {
        if (!expr(&a)) { rpt = 'm'; command(); return; }
        sp();
        if (*ep == '=') {
            ep++;
            n = bytes(bl, sizeof bl);
            for (int i = 0; i < n; i++) if (D->poke(a + i, bl[i])) { say("? not writable"); break; }
        }
        mtop = a; rpt = 'm';
        refresh();
    } else if (!strcmp(cmd, "f") || !strcmp(cmd, "fd")) {
        if (!expr(&a) || !expr(&b) || b < a || !(n = bytes(bl, sizeof bl))) { say("? f/fd start end bytes"); return; }
        for (uint32_t i = a; i <= b; i++) {
            if (cmd[1]) {
                int k = 0;
                while (k < n && byte(i + k) == bl[k]) k++;
                if (k == n) { mtop = i; hx(st_(msg, "found at "), i, 4); break; }
                if (i == b) say("not found");
            } else D->poke(i, bl[(i - a) % n]);
        }
        refresh();
    } else if (!strcmp(cmd, "mv") || !strcmp(cmd, "cmp")) {
        if (!expr(&a) || !expr(&b) || !expr(&c) || b < a) { say("? mv/cmp start end dest"); return; }
        n = b - a + 1;
        if (cmd[1] == 'v') {
            if (c > a) for (int i = n - 1; i >= 0; i--) D->poke(c + i, byte(a + i));
            else for (int i = 0; i < n; i++) D->poke(c + i, byte(a + i));
        } else {
            int i = 0;
            while (i < n && byte(a + i) == byte(c + i)) i++;
            if (i == n) say("same");
            else { mtop = a + i; hx(st_(msg, "differ at "), a + i, 4); }
        }
        refresh();
    } else if (!strcmp(cmd, "d")) {
        dtop = expr(&a) ? a : rg.pc; rpt = 'd';
        draw_dis();
    } else if (!strcmp(cmd, "a")) {
        if (!expr(&a)) { say("? a addr"); return; }
        amode = 1; aaddr = dtop = a;
        say("assembling: an empty line ends");
        draw_dis();
    } else if (!strcmp(cmd, "w")) {
        if (expr(&a)) {
            const char *q = ep;
            if (!expr(&b)) { ep = q; b = a; }
            sp();
            int rw = *ep == 'r' ? (ep[1] == 'w' ? 3 : 1) : *ep == 'w' ? 2 : *ep ? -1 : 3;
            int i = 0;
            while (i < 4 && wp_rw[i]) i++;
            if (rw < 0 || b < a) { say("? w start [end] [r|w|rw]"); return; }
            if (i == 4) { say("? 4 watchpoints set"); return; }
            wp_lo[i] = a; wp_hi[i] = b; wp_rw[i] = rw; D->wp(i, rw, a, b);
        }
        char *p = st_(msg, "wp");
        for (int i = 0; i < 4; i++)
            if (wp_rw[i]) {
                p = hx(st_(hx(st_(hx(st_(p, " "), i, 1), ":"), wp_lo[i], 4), "-"), wp_hi[i], 4);
                p = st_(p, wp_rw[i] == 1 ? " r" : wp_rw[i] == 2 ? " w" : " rw");
            }
    } else if (!strcmp(cmd, "wc")) {
        sp();
        int all = *ep == '*';
        if (!all && (!expr(&a) || a > 3)) { say("? wc n|*"); return; }
        for (int i = 0; i < 4; i++) if (all || (int)a == i) { wp_rw[i] = 0; D->wp(i, 0, 0, 0); }
    } else if (!strcmp(cmd, "hist")) {
        if (!expr(&a) || a > 512) a = 20;
        page_hist(a); refresh();
    } else if (!strcmp(cmd, "sym")) {
        char f[64], path[72], lb[80];
        if (str(f, sizeof f)) {
            path_of(path, f);
            if ((fh = A->bd_open(path, BD_READ)) < 0) { say("? can't open the file"); return; }
            fpos = fbn = 0; nsym = 0;
            for (int c = 0; c >= 0; ) {            // NAME EQU $1234 | NAME = 1234 (decimal)
                int k = 0;
                while ((c = fget()) >= 0 && c != '\n') if (k < 79) lb[k++] = c;
                lb[k] = 0;
                ep = lb; sp();
                const char *nm = ep;
                while (*ep > ' ' && *ep != '=') ep++;
                int l = ep - nm;
                sp();
                if (!l || nsym == N_SYM) continue;
                if ((ep[0] | 32) == 'e' && (ep[1] | 32) == 'q' && (ep[2] | 32) == 'u') ep += 3;
                else if (*ep == '=') ep++;
                else continue;
                sp();
                uint32_t v = 0;
                int base = *ep == '$' ? 16 : 10, d = 0;
                if (base == 16) ep++;
                for (;; d++, ep++) {
                    int x = *ep >= '0' && *ep <= '9' ? *ep - '0' : (*ep | 32) >= 'a' && (*ep | 32) <= 'f' ? (*ep | 32) - 'a' + 10 : 99;
                    if (x >= base) break;
                    v = v * base + x;
                }
                if (!d) continue;
                if (l > 15) l = 15;
                memcpy(sym[nsym].n, nm, l); sym[nsym].n[l] = 0; sym[nsym++].v = v;
            }
            A->bd_close(fh);
        }
        dc(st_(msg, "symbols: "), nsym);
        refresh();
    } else if (!strcmp(cmd, "b")) {
        if (expr(&a)) {
            int i = 0;
            while (i < 8 && bp_on >> i & 1) i++;
            if (i == 8) { say("? 8 breakpoints set"); return; }
            bp_a[i] = a; bp_on |= 1 << i; D->bp(i, 1, a);
        }
        char *p = st_(msg, "bp");
        for (int i = 0; i < 8; i++) if (bp_a[i] || bp_on >> i & 1) { *p++ = ' '; *p++ = '0' + i; *p++ = bp_on >> i & 1 ? ':' : '-'; p = hx(p, bp_a[i], 4); }
        draw_dis();
    } else if (!strcmp(cmd, "bc") || !strcmp(cmd, "bd") || !strcmp(cmd, "be")) {
        sp();
        int all = *ep == '*';
        if (!all && (!expr(&a) || a > 7)) { say("? bc/bd/be n|*"); return; }
        for (int i = 0; i < 8; i++)
            if (all || (int)a == i) {
                if (cmd[1] == 'e') bp_on |= 1 << i; else bp_on &= ~(1 << i);
                if (cmd[1] == 'c') bp_a[i] = 0;
                D->bp(i, bp_on >> i & 1, bp_a[i]);
            }
        draw_dis();
    } else if (!strcmp(cmd, "s")) {
        if (!expr(&a)) a = 1;
        rpt = 's';
        resume(DBG_STEP, a, 0);
    } else if (!strcmp(cmd, "n")) {
        char t[DIS_MAX];
        uint8_t bb[8];
        for (int i = 0; i < 8; i++) { int v = byte(rg.pc + i); bb[i] = v < 0 ? 0xff : v; }
        int l = dis6809(rg.pc, bb, t);
        rpt = 'n';
        if (l & DIS_CALL) resume(DBG_OVER, (rg.pc + (l & 0xff)) & 0xffff, rg.s);
        else resume(DBG_STEP, 1, 0);
        (void)t;
    } else if (!strcmp(cmd, "u")) {
        if (!expr(&a)) { say("? u addr"); return; }
        resume(DBG_UNTIL, a, 0);
    } else if (!strcmp(cmd, "fin")) {
        resume(DBG_FINISH, rg.s, 0);
    } else if (!strcmp(cmd, "fr") || !strcmp(cmd, "tk")) {
        if (!expr(&a)) a = 1;
        uint64_t t = cmd[0] == 't' ? a : st.tick + (uint64_t)a * (A->ntsc ? 238944 : 284544);
        resume(DBG_TICK, t, t >> 32);
    } else if (!strcmp(cmd, "g")) {
        if (expr(&a)) { rg.pc = a; if (D->set(&rg)) { say("? not at an instruction boundary"); return; } }
        done = 1;
    } else if (!strcmp(cmd, "io")) { page_io(); refresh(); }
    else if (!strcmp(cmd, "scr")) { page_scr(); refresh(); }
    else if (!strcmp(cmd, "v")) {             // hide the OSD; FB builds: the frozen frame (OSD [1])
        mode(0, A_N); cls(ATTR(C_WHITE, C_CLEAR)); HW_OSD = 2;
        wait_key(); refresh();
    } else if (!strcmp(cmd, "cols")) {
        sp();
        if (strcmp(ep, "40") && strcmp(ep, "80")) { say("? cols 40|80"); return; }
        mode(ep[0] == '8', A_N);
        w80set = w80;
        if (ep[0] == '8' && !w80) say("? 80 columns: not in this build");
        refresh();
    } else if (!strcmp(cmd, "e")) {
        if (!expr(&a)) { say("? e addr"); return; }
        page_edit(a); refresh();
    }
    else if (!strcmp(cmd, "save")) { cmd_save(); refresh(); }
    else if (!strcmp(cmd, "load")) { cmd_load(); refresh(); }
    else if (!strcmp(cmd, "?")) { page_help(); refresh(); }
    else if (cmd[0]) say("? unknown command (? for help)");
    draw_cmd();
}

static void media_menu(void)                   // F11 inside the monitor: the media menu until F11 / Esc
{
    mode(0, A_N);                              // the menu: 40 columns
    HW_MENU = 1 | 4;
    A->menu_show();
    for (;;) {
        A->media_poll();
        if (!(HW_MENU & 1)) break;
        uint32_t ev = HW_KBD;
        if (!(ev & KEV_VALID)) continue;
        int k = A->key_ev(ev);
        if (k == K_ESC) break;
        if (k) A->menu_key(k);
    }
    HW_MENU = 1 | 4;
}

// ---- M10.4 fast FP multiply: the patcher (mon.h; docs/investigations/patched-rom.md) --
// fastfp.pat (tools/fastfp/mkpat.py: only our bytes, words, little-endian):
// "D32P", version 1, nsect, 0, 0; per section {rom_crc, safe_pc | cpu_addr <<
// 16, len, len bytes 0-padded to 4}; the CRC-32 of all before.  The section
// whose rom_crc is crc (the resident's BASIC CRC: Dragon the BASIC / IC17
// file, CoCo Colour BASIC) is written over a copy of page 12 at page 19
// (ks3_board FP_PAGE).  The resident has set FASTFP = 0 before (the core does
// not run page 19 now) and sets it to the result.  wr = 0 (snap2, a snapshot's
// check): only whether the file has a section for crc; nothing is written.
uint32_t fp_patch(const struct mon_api *api, uint32_t crc, const char *dir, int wr)
{
    static uint32_t b[512];                   // (in SRAM, the overlay's .bss)
    char path[48];
    uint32_t n = 0, c = ~0u, v = 0, *q = b + 2;
    int h = api->bd_open(strcat(strcpy(path, dir), "fastfp.pat"), BD_READ);
    if (h >= 0) {
        n = api->bd_size(h);
        if (n > sizeof b || api->bd_read(h, 0, b, n) != (int)n) n = 0;
        api->bd_close(h);
    }
    for (uint32_t i = 0; i + 4 < n; i++) { c ^= ((uint8_t *)b)[i]; for (int k = 0; k < 8; k++) c = c >> 1 ^ (0xedb88320u & -(c & 1)); }
    if (n < 12 || n % 4 || b[0] != 0x50323344u || (b[1] & 0xffff00ffu) != 1 || ~c != b[n / 4 - 1]) return 0;
    for (uint32_t s = b[1] >> 8 & 255; s--; q += 3 + (q[2] + 3) / 4) {
        uint32_t a = (q[1] >> 16) - 0x8000;
        if (q + 3 + (q[2] + 3) / 4 > b + n / 4 - 1) return 0;
        if (*q != crc || a + q[2] > 16384) continue;
        for (uint32_t i = 0; i < 4096u * wr; i++) ((volatile uint32_t *)SRAM)[0x04c000 / 4 + i] = ((volatile uint32_t *)SRAM)[0x030000 / 4 + i];
        for (uint32_t i = 0; i < q[2] * wr; i++) SRAM[0x04c000 + a + i] = ((uint8_t *)(q + 3))[i];
        v = 1u << 16 | (q[1] & 0xffff);
    }
    return v;
}

static void entry(const struct mon_api *api)
{
    if (!(MR(0x80) & 1)) MR(0x80) = 1;        // F9: stop at once (BRK), whatever the overlay's size
    for (char *p = __bss_start; p < __bss_end; p++) *p = 0;   // (bss persists in SRAM otherwise; snap.c too)
    if (sym_magic != SYM_MAGIC) { sym_magic = SYM_MAGIC; nsym = 0; w80set = 0; }
    A = api;
    HW_MENU = 1 | 4;                           // OSD and keys, no pause: the debug unit holds the core
    while (HW_KBD & KEV_VALID) ;
    mach = D->io(IO_MACH);
    dbg_map.rom0 = MR(0x021) >> 17 & 1 ? 0x04c000 : 0x030000;  // ROM_PAGE (M10.4: FP_PAGE while the core runs it)
    dbg_map.rom1 = 0x03c000;                                     // ROM2_PAGE (ks3_board)
    dbg_map.cart = mach & MACH_DOS ? 0x034000 : HW_CARTBASE;     // DOS_PAGE (8 KiB) or the ROM cartridge
    dbg_map.cart8k = (mach & MACH_DOS) != 0;
    for (int i = 0; i < 8; i++) { uint32_t w = MR(0x90 + i); bp_a[i] = w; bp_on |= (w >> 16 & 1) << i; }
    for (int i = 0; i < 4; i++) { uint32_t w = MR(0x98 + 2 * i); wp_lo[i] = w; wp_hi[i] = w >> 16; wp_rw[i] = MR(0x99 + 2 * i) & 3; }
    if (!D->present()) { A->con_puts("monitor: no debug unit\n"); HW_MENU = 0; return; }
    D->status(&st);
    uint32_t t0 = HW_TIMER;
    if (!st.stopped) D->brk();
    while (D->status(&st), !st.stopped) {
        A->media_poll();
        if (HW_TIMER - t0 > TIMER_HZ / 2) { A->con_puts("monitor: the machine does not stop\n"); HW_MENU = 0; return; }
    }
    D->get(&rg);
    mtop = rg.s;
    dtop = rg.pc;
    if (st.why == WHY_WP) watch_msg();
    refresh();
    A->con_puts("monitor: stopped\n");
    stop_log();
    while (!done) {
        A->media_poll();
        if (HW_MENU & 2) { HW_MENU = 1 | 4; done = 1; break; }   // F9 / NMI+9: go
        if (!(HW_MENU & 1)) { media_menu(); refresh(); continue; }
        int k = key();
        if (!k) continue;
        if (k == KY_RET) {                    // console "mon: <command>" once it is done (sim/board dbg.script)
            command();
            draw_cmd();
            A->con_puts("mon: ");
            A->con_puts(last);
            A->con_puts("\n");
        }
        else if (k == KY_ESC) { if (!llen) amode = 0; llen = 0; draw_cmd(); }
        else if (k == KY_BS) { if (llen) llen--; draw_cmd(); }
        else if (k == KY_UP) { strcpy(line, last); llen = strlen(line); draw_cmd(); }
        else if (k >= 32 && k < 127 && llen < SW - 4) { line[llen++] = k; draw_cmd(); }
    }
    // go: keys released first (the Dragon must not see the Enter), then back to it
    t0 = HW_TIMER;
    while (any_held() || HW_TIMER - t0 < TIMER_HZ / 20) { if (key() || any_held()) t0 = HW_TIMER; A->media_poll(); }
    D->go(DBG_GO, 0, 0);
    mode(0, A_N);
    cls(ATTR(C_WHITE, C_CLEAR));
    HW_MENU = 0;
    A->con_puts("monitor: go\n");
}
