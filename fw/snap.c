// snap.c - machine snapshots (snap2, reworked by snap3; docs/investigations/
// snapshots.md): part of the d32mon.bin overlay (mon.h).  The resident calls
// snap() for F5 / NMI+5 (quick save), F6 / NMI+6 (quick load, after Enter), the
// media menu's "Snapshots" row (the page below) and, when the menu opens, the
// tape counter (op 0).  Files, all on the boot card in ROM_DIR
// (0:/machines/<dragon|coco>/): snaps/<NAME>.D32S (named saves), snaps/UNDO.D32S
// (written before every load but its own) and snaps/quick/SNAP<nnnn>.D32S
// (quick saves).  The core makes snaps/ and snaps/quick/ when a save needs
// them (save(): bd_mkdir for each folder of the path).
//
// Quick save (F5): the next number after the highest SNAPnnnn in snaps/quick
// (SNAP0001 when none; 9999 reached: "Snapshot folder full"), no questions.
// Quick load (F6): the highest one, after Enter ("No quick saves" when none).
// The page (the menu's Snapshots row): "Save snapshot" (a name of A-Z 0-9, up
// to 8 characters, pre-filled with the stem of the first mounted of Cart,
// Drive 1, Tape; an existing NAME asks Replace) and "Load snapshot", a list:
// Undo last load, "Quick saves (n)" (a second list, newest first: every one,
// from a bitmap of the numbers), then the named snapshots, alphabetical
// (NFL entries at most, else "More snapshots not shown").
//
// Save: run to a snap-safe boundary (SNAP; the recorder is disarmed meanwhile
// and armed again, appending: XRoar's tape_close_writing / open), then the
// file: magic, HEAD {1, SNAP_ID, TICK}, CONF (the settings file, d32next.cfg,
// as media_save writes it now: machine, ROMs, options, the media paths), MEDA
// (u32: size and CRC-32 of the SRAM image of drives 1-4, tape, cart; 0 0 for
// the recorder and empty slots; the BASIC CRC FASTFP is for, FASTFP, ROMCRC),
// CORE (the chain as named fields, tools/snap/snapfile.h), RAM_ (64 KiB, RADDR
// order), MMUR (the MMU RAM when on); then go.
// Load: the file is checked first and nothing changes until it passes: the
// family, the media (a path that is mounted with the same image, or a file of
// the same size and CRC; else a missing/changed prompt: Enter continues (a
// changed one is mounted anyway, a missing one leaves the slot empty), Esc
// cancels; the tape: 1 continue without tape, 2 keep the current tape at its
// position, 3 keep it rewound), the fast FP rule (fp_on = 1 needs page 19
// for the snapshot's BASIC: refused when fastfp.pat has no section for it).
// Then: SNAP stop, snaps/UNDO.D32S, a cold reset (the old program can't touch the
// new media), CONF (media_init 0; an MMU change ejects the drives it covers
// and reloads with a cold reset), the media, page 19 + FASTFP (the patcher) if
// the BASIC ROM changed, SNAP stop, the chain (the machine's own, the file's
// fields over it), RAM, MMU RAM, go.  The board relocks the video once (phase
// 2 limit, snapshots.md 2.2).  The recorder appends at the end of its file.
#include "mon.h"
#include "hw.h"
#include "osd.h"
#include "media.h"
#include "snap_fw.h"
#include <string.h>
#include <strings.h>

enum { A_BG = ATTR(C_WHITE, C_BLUE), A_DIR = ATTR(C_YELLOW, C_BLUE), A_CUR = ATTR(C_BLACK, C_CYAN),
       A_BAR = ATTR(C_BLACK, C_YELLOW), A_INFO = ATTR(C_CYAN, C_BLUE), A_CLR = ATTR(C_WHITE, C_CLEAR) };
static const struct mon_api *A;
static uint32_t cs[SNAP_WORDS], ct[SNAP_WORDS];   // the chain stream; the machine's tape fields (load)
// work areas in SRAM: the frame buffer's unused lines (buffer 1, lines 288-511:
// 0x0F2000-0x0FFFFF, 56 KiB; media.c map): file data, a snapshot's CONF, the
// quick saves' bitmap, the "Load snapshot" list
#define SNAP_RAM 0x0F2000u
#define BN       2048u
#define b        ((uint8_t *)(SRAM + SNAP_RAM))
#define cf       ((char *)(SRAM + SNAP_RAM + BN))
#define qb       ((uint8_t *)(SRAM + SNAP_RAM + 2 * BN))   // bit n: SNAPnnnn exists (n 1-9999: 1250 B)
#define qbit(n)  (qb[(n) >> 3] >> ((n) & 7) & 1)
static char dir[24], fn[64];                  // ROM_DIR; a file's path
static char rp[128], rn[32];                  // the recording, while the recorder is disarmed
static uint32_t fo;                           // write offset
static int ferr;
static const char *const skey[M_SLOTS] = { "drive1", "drive2", "drive3", "drive4", "tape", "cart", "record" };
static const char *const slab[M_SLOTS] = { "Drive 1", "Drive 2", "Drive 3", "Drive 4", "Tape", "Cart", "Record" };
static const uint32_t sbase[6] = { 0x120000, 0x1d8000, 0x290000, 0x348000, 0x058000, 0x0bc000 };   // media.c's slots

static void shift(uint32_t c) { MR(0xc4) = c; while (MR(0xc4) & 1) ; }
static void rd_chain(uint32_t *s) { for (unsigned w = 0; w < SNAP_WORDS; w++) { shift(3); s[w] = MR(0xc5); } }
// the tape is being read (the motor is on): two rows, the second after the NUL
static const char tape_busy[] = "The tape is being read.\0Try again when it stops.";
static const char *busy(void) { return MR_STAT & 0x40000 ? tape_busy : "Busy: disk or tape active, try again"; }
static void say(const char *s, int y) { text(0, y, 40, s, A_BAR); A->con_puts("snap: "); A->con_puts(s); A->con_puts("\n"); }
static int ask(const char *l1, const char *l2)   // a prompt on rows 10-12: the key (KY_RET, KY_ESC, ASCII)
{
    text(0, 10, 40, l1, A_BAR);
    text(0, 11, 40, l2, A_BAR);
    text(0, 12, 40, "", A_BAR);
    A->con_puts("osd ready\n");
    for (int k;;) { A->media_poll(); if ((k = key())) return k; }
}
static char *path(const char *name) { return strcat(strcpy(fn, dir), name); }

// run to the next snap-safe boundary within t timer ticks (rec: the recorder
// disarmed meanwhile); 0, or -1: SNAP cancelled (disk or tape busy)
static int halt(uint32_t t, int rec)
{
    uint32_t t0 = HW_TIMER;
    strcpy(rp, rec ? mslot[M_REC].path : ""); strcpy(rn, mslot[M_REC].name);
    if (*rp) A->media_eject(M_REC, 0);
    MR(0xc4) = 4;
    while (!(MR(0xc4) & 8) && HW_TIMER - t0 < t) A->media_poll();
    if (!(MR(0xc4) & 8)) MR(0x80) = 0x100;    // cancel (DCTL [8]); it may have stopped meanwhile
    int r = MR(0xc4) & 8 ? 0 : -1;
    if (*rp) A->media_mount(M_REC, rp, rn, 0);
    return r;
}

static void put(int h, const volatile void *d, uint32_t n) { if (A->bd_write(h, fo, (const void *)d, n) != (int)n) ferr = 1; fo += n; }
static void chunk(int h, const char *id, const void *d, uint32_t n)   // header, then n bytes of d + pad (d 0: the header only)
{
    static const uint32_t z = 0;
    uint32_t hd[2] = { 0, n };
    memcpy(hd, id, 4);
    put(h, hd, 8);
    if (d) { put(h, d, n); put(h, &z, -n & 3); }
}

// save the machine stopped by SNAP to file p; 0 = written (the chain is in cs)
static int save(char *p)
{
    uint32_t m[17], mmu = HW_MMU & 3, mb = mmu == 1 ? 0x380000 : 0x200000, n = 0, hd[3] = { 1, SNAP_ID, MR(0xa5) };
    rd_chain(cs);
    A->media_save();
    int h = A->bd_open(strcat(strcpy((char *)b, dir), "d32next.cfg"), BD_READ), k = h < 0 ? -1 : A->bd_read(h, 0, cf, BN);
    if (h >= 0) A->bd_close(h);
    for (int s = 0; s < 7; s++) {
        m[2 * s] = s < 6 && mslot[s].path[0] ? mslot[s].size : 0;
        m[2 * s + 1] = m[2 * s] ? ~A->crc32(~0u, SRAM + sbase[s], m[2 * s]) : 0;
    }
    m[14] = *A->fp_crc; m[15] = MR(0x021); m[16] = HW_ROMCRC;
    for (char *s = p + strlen(dir); (s = strchr(s, '/')); s++) { *s = 0; A->bd_mkdir(p); *s = '/'; }   // snaps/, snaps/quick/
    if ((h = A->bd_open(p, BD_WRITE | BD_CREATE)) < 0) return -1;
    fo = ferr = 0;
    put(h, "D32SNAP", 8);
    chunk(h, "HEAD", hd, 12);
    chunk(h, "CONF", cf, k < 0 ? 0 : k);
    chunk(h, "MEDA", m, sizeof m);
    for (uint32_t f = 0, q = 0; f < SNAP_NFIELD; f++) {   // CORE: {id, width, value LE} a field
        uint32_t e = snap_fw[f], w = e >> 16 & 255;
        q += e >> 24 & 15;
        b[n++] = e; b[n++] = e >> 8; b[n++] = w;
        for (uint32_t i = 0; i < w; i++, q++) {
            if (!(i & 7)) b[n++] = 0;
            b[n - 1] |= (cs[q >> 5] >> (q & 31) & 1) << (i & 7);
        }
    }
    chunk(h, "CORE", b, n);
    chunk(h, "RAM_", 0, 65536);
    MR(0xa8) = 0;
    for (uint32_t o = 0; o < 65536; o += BN) {
        for (uint32_t i = 0; i < BN; i++) b[i] = MR(0xa9);
        put(h, b, BN);
    }
    if (mmu) { chunk(h, "MMUR", 0, 0x400000 - mb); put(h, SRAM + mb, 0x400000 - mb); }
    if (A->bd_close(h)) ferr = 1;
    return ferr;
}

// load file p (undo: it is snaps/UNDO.D32S, not written first); 0 = the machine
// runs the snapshot, 1 = cancelled, else the reason as text
static const char *load(const char *p, int undo)
{
    static const char id[6][5] = { "HEAD", "CONF", "MEDA", "CORE", "RAM_", "MMUR" };
    uint32_t at[6] = { 0 }, ln[6] = { 0 }, hd[3], m[17] = { 0 }, n, fpon = 0, sz;
    const char *r = 0;
    char *want[M_SLOTS] = { 0 }, *name[M_SLOTS] = { 0 }, *l, *e;
    int act[M_SLOTS], tk = 0, h = A->bd_open(p, BD_READ);   // act: 0 keep, 1 eject, 2 mount; tk: the tape choice
    if (h < 0) return "Cannot open the file";
    sz = A->bd_size(h);
    if (A->bd_read(h, 0, b, 8) != 8 || memcmp(b, "D32SNAP", 8)) r = "Not a snapshot file";
    for (uint32_t o = 8; !r && o + 8 <= sz && A->bd_read(h, o, hd, 8) == 8; o += 8 + ((hd[1] + 3) & ~3u))
        for (int i = 0; i < 6; i++) if (!memcmp(hd, id[i], 4)) { at[i] = o + 8; ln[i] = hd[1]; }
    if (!r && (!at[0] || !at[1] || !at[3] || ln[1] >= BN || ln[3] > BN || ln[4] != 65536)) r = "Snapshot file incomplete";
    if (!r) {
        A->bd_read(h, at[0], hd, 12);
        A->bd_read(h, at[1], cf, ln[1]);
        cf[ln[1]] = 0;
        for (uint32_t i = 0; i <= ln[1]; i++) SRAM[SLOT_CFGT + i] = cf[i];   // for media_init (the menu's entries: free here)
        if (at[2]) A->bd_read(h, at[2], m, ln[2] < sizeof m ? ln[2] : sizeof m);
        A->bd_read(h, at[3], b, ln[3]);
        for (uint32_t i = 0; i + 3 <= ln[3]; i += 3 + (b[i + 2] + 7) / 8)   // fp_on
            if ((b[i] | b[i + 1] << 8) == SI_fp_on) fpon = b[i + 3] & 1;
        if (!strstr(cf, A->coco ? "machine=coco" : "machine=d")) r = A->coco ? "Not a CoCo snapshot" : "Needs the CoCo core";
        else if (fpon && !(m[14] == *A->fp_crc && (MR(0x021) >> 16 & 1)) && !fp_patch(A, m[14], dir, 0))
            r = "Fast FP: no patch for its ROM";
    }
    for (l = cf; !r && *l; l = e) {              // the media lines: key=path|name
        e = l + strcspn(l, "\n");
        if (*e) *e++ = 0;
        char *v = strchr(l, '='), *bar = v ? strchr(v, '|') : 0;
        for (int s = 0; bar && s < M_SLOTS; s++)
            if (v - l == (int)strlen(skey[s]) && !strncmp(l, skey[s], v - l)) { *bar = 0; want[s] = v + 1; name[s] = bar + 1; }
    }
    for (int s = 0; !r && s < M_SLOTS; s++) {    // check each medium: nothing changes yet
        int st = 0;                             // 0 ok, 1 missing, 2 changed
        act[s] = !want[s] ? !!mslot[s].path[0] : strcmp(mslot[s].path, want[s]) ? 2 : 0;
        if (act[s] == 2) {
            int f = A->bd_open(want[s], BD_READ);
            uint32_t c = ~0u, k = f < 0 ? 0 : A->bd_size(f);
            for (uint32_t o = 0; f >= 0 && s < M_REC && k == m[2 * s] && o < k; o += BN) {
                uint32_t q = k - o < BN ? k - o : BN;
                A->bd_read(f, o, b, q);
                c = A->crc32(c, b, q);
            }
            if (f >= 0) A->bd_close(f);
            st = f < 0 ? 1 : s < M_REC && (k != m[2 * s] || ~c != m[2 * s + 1]) ? 2 : 0;
        } else if (want[s] && s < M_REC && (mslot[s].size != m[2 * s] ||
                   ~A->crc32(~0u, SRAM + sbase[s], mslot[s].size) != m[2 * s + 1])) st = 2;
        if (!st) continue;
        char t[80];
        strcat(strcat(strcat(strcat(strcpy(t, slab[s]), ": "), name[s]), " "), st == 1 ? "missing" : "changed");
        t[40] = 0;
        int k = ask(t, s == M_TAPE ? "1 no tape  2 keep current  3 rewound" : "Enter continue  Esc cancel");
        if (s == M_TAPE && k >= '1' && k <= '3') { tk = k - '0'; act[s] = tk == 1 && mslot[s].path[0]; }
        else if (s == M_TAPE || k != KY_RET) r = (const char *)1;   // cancelled
        else if (st == 1) act[s] = !!mslot[s].path[0];   // missing: the slot empty (changed: mounted anyway)
    }
    if (r) { A->bd_close(h); return r; }
    say("Loading...", 11);
    // the machine now: snaps/UNDO.D32S and its tape position, then a cold reset
    if (!halt(2 * TIMER_HZ, 1)) {
        if (undo) rd_chain(cs);
        else if (save(path("snaps/UNDO.D32S"))) say("Undo NOT saved", 12);
        for (unsigned w = 0; w < SNAP_WORDS; w++) ct[w] = cs[w];
    } else if (tk == 2) tk = 3;                 // (busy: the position is not known)
    HW_ROM = 2 | (HW_ROM >> 2 & 12);           // pages -> core, cold reset (the DOS and D64 choice as now)
    while (HW_ROM & ROM_BUSY) ;
    uint32_t mmu = HW_MMU & 3, mb;
    A->media_init(0);                          // the settings; ROMs reloaded if they differ
    if ((HW_MMU & 3) != mmu) {                 // an MMU change: the drives in its SRAM off, a cold reset
        mmu = HW_MMU & 3;
        for (int d = mmu == 2 ? 1 : mmu ? 3 : 4; d < 4; d++) { A->media_eject(d, 0); act[d] = 0; }
        A->media_roms(1);
    }
    mmu = HW_MMU & 3;
    mb = mmu == 1 ? 0x380000 : 0x200000;
    for (int s = 0; s < M_SLOTS; s++) {
        if (act[s] == 1) A->media_eject(s, 0);
        if (act[s] == 2 && A->media_mount(s, want[s], name[s], 0)) say(*A->media_msg, 12);
    }
    A->media_save();
    HW_MENU = 7;                               // (media_roms opens the menu, paused, when a ROM is missing)
    if (*A->fp_new) { *A->fp_new = 0; *A->fastfp = (MR(0x021) = fp_patch(A, *A->fp_crc, dir, 1)) != 0; }   // as main.c
    if (halt(2 * TIMER_HZ, 1)) { A->bd_close(h); return "Busy after the reset: not loaded"; }
    rd_chain(cs);                               // the machine's chain, the file's fields over it
    A->bd_read(h, at[3], b, ln[3]);
    n = 0;
    for (uint32_t i = 0, f = 0, q = 0; i + 3 <= ln[3]; i += 3 + (b[i + 2] + 7) / 8)
        for (uint32_t k = 0; k < SNAP_NFIELD; k++, f++) {   // fields in the file's order: from the last match on
            if (f == SNAP_NFIELD) f = q = 0;
            uint32_t e = snap_fw[f], w = e >> 16 & 255;
            q += e >> 24 & 15;
            if ((e & 0xffff) == (uint32_t)(b[i] | b[i + 1] << 8) && w == b[i + 2]) {
                for (uint32_t j = 0; j < w; j++, q++)
                    if ((b[i + 3 + j / 8] >> (j & 7) & 1) != (cs[q >> 5] >> (q & 31) & 1)) cs[q >> 5] ^= 1u << (q & 31);
                n++; f++;
                break;
            }
            q += w;
        }
    for (uint32_t f = 0, q = 0; tk == 2 && f < SNAP_NFIELD; f++) {   // the current tape at its position
        uint32_t e = snap_fw[f], w = e >> 16 & 255;
        q += e >> 24 & 15;
        for (uint32_t j = 0; j < w; j++, q++)
            if (e >> 28 && (ct[q >> 5] ^ cs[q >> 5]) >> (q & 31) & 1) cs[q >> 5] ^= 1u << (q & 31);
    }
    for (unsigned w = 0; w < SNAP_WORDS; w++) { MR(0xc5) = cs[w]; shift(1); }
    rd_chain(ct);
    MR(0xa8) = 0;
    for (uint32_t o = 0; o < 65536; o += BN) {
        A->bd_read(h, at[4] + o, b, BN);
        for (uint32_t i = 0; i < BN; i++) MR(0xa9) = b[i];
    }
    if (mmu && at[5] && ln[5] == 0x400000 - mb) A->bd_read(h, at[5], (void *)(SRAM + mb), ln[5]);
    A->bd_close(h);
    r = memcmp(cs, ct, sizeof cs) ? "Chain write failed" : n != SNAP_NFIELD || hd[1] != SNAP_ID ? "Loaded (older core: may differ)" :
        m[16] != HW_ROMCRC ? "Loaded (the BASIC ROM differs)" : 0;
    MR(0x80) = 2;                              // go
    if (tk == 3) A->media_rewind();
    return r;
}

struct fle { char s[13], n[26]; };              // "Load snapshot": a named .D32S (8.3 name, long name)
#define NFL 1000                                 // the region would take 1312 (39 B an entry)
#define fl ((struct fle *)(SRAM + SNAP_RAM + 3 * BN))
_Static_assert(NFL * sizeof(struct fle) <= 0x100000u - SNAP_RAM - 3 * BN, "the Load list overflows the snapshot work area");
static int nfl, more, qn, qmax;                 // fl entries, some not kept; quick saves: count, highest number
static int add(void *ctx, const char *name, const char *sfn, uint32_t size, int isdir)   // snaps/: sorted insert
{
    struct fle e;
    int l = strlen(name), i = nfl;
    (void)ctx; (void)size;
    if (isdir || l <= 5 || strcasecmp(name + l - 5, ".d32s") || !strcasecmp(name, "undo.d32s")) return 0;
    strcpy(e.s, sfn); strncpy(e.n, name, 25); e.n[25] = 0;
    while (i && strcasecmp(e.n, fl[i - 1].n) < 0) i--;
    if (nfl == NFL) { more = 1; if (i == NFL) return 0; nfl--; }   // full: the last one drops out
    memmove(fl + i + 1, fl + i, (nfl - i) * sizeof *fl);
    fl[i] = e; nfl++;
    return 0;
}
static int qadd(void *ctx, const char *name, const char *sfn, uint32_t size, int isdir)   // snaps/quick/: SNAPnnnn.D32S
{
    int n = 0, i = 4;
    (void)ctx; (void)sfn; (void)size;
    if (!isdir && strlen(name) == 13 && !strncasecmp(name, "SNAP", 4) && !strcasecmp(name + 8, ".D32S"))
        for (; i < 8 && name[i] >= '0' && name[i] <= '9'; i++) n = n * 10 + name[i] - '0';
    if (i == 8 && n && !qbit(n)) { qb[n >> 3] |= 1 << (n & 7); qn++; if (n > qmax) qmax = n; }
    return 0;
}
static void qscan(void) { memset(qb, 0, BN); qn = qmax = 0; A->bd_list(path("snaps/quick/"), qadd, 0); }
static char *qpath(char *o, int n)             // o = the path of quick save n (1-9999); its name part "SNAPnnnn.D32S"
{
    char *q = strcat(strcpy(o, dir), "snaps/quick/SNAP0000.D32S") + strlen(dir) + 12;
    for (int i = 7; i > 3; i--, n /= 10) q[i] = '0' + n % 10;
    return q;
}

void snap(const struct mon_api *api, int op)
{
    uint32_t m0 = HW_MENU;
    if (op & 0x18) HW_MENU = m0 | 0x18;        // the request done (W 1 clears [4:3])
    if (MR(0x80) & 1) return;                  // stopped (the monitor, a breakpoint): not now
    for (char *p = __bss_start; p < __bss_end; p++) *p = 0;
    A = api;
    strcpy(dir, A->coco ? "0:/machines/coco/" : "0:/machines/dragon/");
    HW_OSD = 0;                                // 40 columns
    if (!op) {                                 // the tape counter: the tape's position (stopped at a snap point)
        uint32_t s = mslot[M_TAPE].size, q = 0;
        SRAM[SLOT_TCTR] = 0;
        if (!mslot[M_TAPE].path[0] || !s) return;
        HW_MENU = 7;                           // (menu, no pause: to the snap point)
        if (!halt(TIMER_HZ / 16, 0)) {
            rd_chain(cs);
            for (int i = 21; i >= 0; i--) q = q << 1 | (cs[(SO_tape_pos + i) >> 5] >> ((SO_tape_pos + i) & 31) & 1);
            MR(0x80) = 2;
            q = q >= s ? 100 : q * 100 / s;
            char *t = (char *)(SRAM + SLOT_TCTR);   // "37%"
            t[0] = q > 99 ? '1' : ' '; t[1] = q > 9 ? '0' + q / 10 % 10 : ' '; t[2] = '0' + q % 10; t[3] = '%'; t[4] = 0;
        }
        HW_MENU = 3;
        return;
    }
    const char *r = "";
    int done = 0, sel = 0, top = 0, nf = 0, md = 0;   // md: 0 the page, 1 the "Load snapshot" list, 2 its quick saves; nf: the name form
    char nm[9] = "", t[48], u[24];
    HW_MENU = 7;
    if (op & 0x18) {                           // F5 / F6: quick save / load (snaps/quick)
        cls(A_CLR);
        qscan();
        if (op & 8) {
            if (qmax >= 9999) r = "Snapshot folder full";
            else {
                char *q = qpath(t, qmax + 1);
                say(strncat(strcpy(u, "Saving "), q, 8), 11);
                if (halt(2 * TIMER_HZ, 1)) r = busy();
                else { r = save(t) ? "Save failed" : strncat(strcpy(u, "Saved "), q, 8); MR(0x80) = 2; }
            }
        } else if (!qn) r = "No quick saves";
        else {
            char *q = qpath(t, qmax);
            strcat(strncat(strcpy(u, "Load "), q, 8), "?");
            if (ask(u, "ENTER load  DELETE cancel") != KY_RET) r = 0;
            else if (!(r = load(t, 0))) { r = strncat(strcpy(u, "Loaded "), q, 8); done = 1; }
        }
        if (r > (const char *)1) { say(r, 11); if (r == tape_busy) say(r + sizeof "The tape is being read.", 12); for (uint32_t t0 = HW_TIMER; HW_TIMER - t0 < TIMER_HZ; ) A->media_poll(); }
        if (!(m0 & 1)) done = 1;
    }
    while (!(op & 0x18)) {                     // the page (from the media menu, which is open)
        int rows = md == 1 ? 2 + nfl : md == 2 ? qn : 2, qsel = 0;
        HW_MENU = 3;
        cls(A_BG);
        text(0, 0, 40, " D32Next snapshots      NMI+M/F11 close ", A_BAR);
        text(1, 1, 38, strcat(strcpy(t, dir), md == 2 ? "snaps/quick/" : "snaps/"), A_BG);
        for (int i = 0, n = qmax + 1; i < top + 19 && i < rows; i++) {   // the rows (n: the quick save of row i)
            const char *x = md ? "Undo last load" : "Save snapshot";
            if (md == 2) { for (n--; !qbit(n); n--) ; x = qpath(t, n); }
            else if (md == 1 && i > 1) x = fl[i - 2].n;
            else if (md == 1 && i == 1) {
                int d = 1;
                for (int v = qn; v > 9; v /= 10) d++;
                strcpy(t, "Quick saves (");
                t[13 + d] = ')'; t[14 + d] = 0;
                for (int v = qn, j = d; j; j--, v /= 10) t[12 + j] = '0' + v % 10;
                x = t;
            } else if (!md && i) x = "Load snapshot";
            if (i < top) continue;
            if (i == sel) qsel = n;
            text(1, 3 + i - top, md ? 38 : 14, x, i == sel ? A_CUR : A_BG);
            if (!md && !i && nf) text(15, 3, 24, strcat(strcpy(u, nm), "_"), A_CUR);
        }
        text(1, 22, 38, r > (const char *)1 ? r : md == 1 && more ? "More snapshots not shown" : "", A_INFO);
        text(1, 23, 38, r == tape_busy ? r + sizeof "The tape is being read." : nf ? "A-Z 0-9  Enter save  Bksp/DELETE back" : "Enter ok  Bksp/DELETE back  Esc/BREAK", A_INFO);
        A->con_puts("osd ready\n");
        int k = 0;
        while (!k && (HW_MENU & 1)) { A->media_poll(); k = key(); }
        if (!(HW_MENU & 1)) return;            // F11: the menu closed
        r = "";
        if (k == KY_ESC) { done = 1; break; }
        int c = 0;
        if (nf) {                               // "Save snapshot": snaps/<name>.D32S
            int l = strlen(nm);
            if (k >= 'a' && k <= 'z') k -= 32;
            if (((k >= 'A' && k <= 'Z') || (k >= '0' && k <= '9')) && l < 8) nm[l] = k, nm[l + 1] = 0;
            else if (k == KY_BS) { if (l) nm[l - 1] = 0; else nf = 0; }
            else if (k == KY_RET && !l) r = "Type a name";
            else if (k == KY_RET) {
                strcpy(t, path(strcat(strcat(strcpy(u, "snaps/"), nm), ".D32S")));
                int e = A->bd_open(t, BD_READ);
                if (e >= 0) A->bd_close(e);
                if (e < 0 || ask(strcat(strcat(strcpy(u, "Replace "), nm), "?"), "ENTER replace  DELETE back") == KY_RET) nf = 0, c = 's';
            }
            if (c != 's') continue;
        }
        if (c == 's') {
            HW_MENU = 7;
            if (halt(2 * TIMER_HZ, 1)) r = busy();
            else { r = save(t) ? "Save failed" : strcat(strcpy(u, "Saved "), nm); MR(0x80) = 2; }
        }
        else if (k == KY_UP && sel) sel--;
        else if (k == KY_DN && sel + 1 < rows) sel++;
        else if (k == KY_PGUP) sel = sel > 19 ? sel - 19 : 0;
        else if (k == KY_PGDN) sel = sel + 19 < rows ? sel + 19 : rows - 1;
        else if (k == KY_BS) { if (!md) break; md--; sel = 1; top = 0; }
        else if (k == KY_RET && !md && !sel) {   // the name form, pre-filled: the first mounted of Cart, Drive 1, Tape
            static const uint8_t pm[3] = { M_CART, M_DRV1, M_TAPE };
            int i = 0, l = 0;
            while (i < 3 && !mslot[pm[i]].path[0]) i++;
            nf = 1; nm[0] = 0;
            if (i < 3) {
                const char *x = mslot[pm[i]].name, *e = strrchr(x, '.');   // the stem, A-Z 0-9 of it
                for (e = e ? e : x + strlen(x); x < e && l < 8; x++) {
                    int ch = *x >= 'a' && *x <= 'z' ? *x - 32 : *x;
                    if ((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')) nm[l++] = ch;
                }
                nm[l] = 0;
            }
        } else if (k == KY_RET && !md) {         // Load snapshot: the list
            md = 1; sel = top = nfl = more = 0;
            A->bd_list(path("snaps/"), add, 0);
            qscan();
        } else if (k == KY_RET && md == 1 && !sel) {
            int e = A->bd_open(strcpy(t, path("snaps/UNDO.D32S")), BD_READ);
            if (e < 0) r = "Nothing to undo";
            else { A->bd_close(e); HW_MENU = 7; if (!(r = load(t, 1))) { r = "Undo: loaded"; done = 1; } }
        } else if (k == KY_RET && md == 1 && sel == 1) {
            if (!qn) r = "No quick saves";
            else { md = 2; sel = top = 0; }
        } else if (k == KY_RET) {                // a snapshot: named (md 1) or quick (md 2)
            if (md == 2) qpath(t, qsel);
            else strcpy(t, path(strcat(strcpy(u, "snaps/"), fl[sel - 2].s)));
            HW_MENU = 7;
            if (!(r = load(t, 0))) { r = "Loaded"; done = 1; }
        }
        if (r > (const char *)1 && *r) { A->con_puts("snap: "); A->con_puts(r); A->con_puts("\n"); }
        if (sel < top) top = sel;
        if (sel >= top + 19) top = sel - 18;
        if (done) break;
    }
    // keys released first (the Dragon must not see them), then back to it or to the menu
    for (uint32_t t0 = HW_TIMER; any_held() || HW_TIMER - t0 < TIMER_HZ / 20; ) { if (key() || any_held()) t0 = HW_TIMER; A->media_poll(); }
    cls(A_CLR);
    if (done) HW_MENU = 2;
    else { HW_MENU = 3; A->menu_show(); }
}

// testbench requests (HW_TEST; moved from main.c by snap2): [0] a FatFs write
// test on D: (100 lines of 32 bytes in uneven chunks, read back), [1] the SRAM
// window at 2 MiB (drive 2's slot: before any mount): byte, halfword, word
#define WT_PATH "1:/A long-named directory with spaces/Written by D32Next.txt"
#define WT_SIZE  3200
static char wt_byte(uint32_t i)
{
    static const char l[] = "D32Next FatFs write test, #000\r\n";
    uint32_t n = i / 32, c = i % 32;
    return c == 27 ? '0' + n / 100 : c == 28 ? '0' + n / 10 % 10 : c == 29 ? '0' + n % 10 : l[c];
}
void test(const struct mon_api *api, uint32_t bits)
{
    char buf[700], d[12];
    const char *r = "ok";
    int h, bad = 0;
    if (bits & 1) {
        if ((h = api->bd_open(WT_PATH, BD_CREATE | BD_WRITE)) < 0) r = "create failed";
        else {
            for (uint32_t o = 0; o < WT_SIZE; o += sizeof buf) {
                uint32_t n = WT_SIZE - o < sizeof buf ? WT_SIZE - o : sizeof buf;
                for (uint32_t i = 0; i < n; i++) buf[i] = wt_byte(o + i);
                if (api->bd_write(h, o, buf, n) != (int)n) r = "write failed";
            }
            if (api->bd_close(h)) r = "close failed";
            if ((h = api->bd_open(WT_PATH, BD_READ)) < 0) r = "reopen failed";
            else {
                if (api->bd_size(h) != WT_SIZE) r = "size differs";
                for (uint32_t o = 0; o < WT_SIZE; o += sizeof buf) {
                    uint32_t n = WT_SIZE - o < sizeof buf ? WT_SIZE - o : sizeof buf;
                    if (api->bd_read(h, o, buf, n) != (int)n) r = "read failed";
                    for (uint32_t i = 0; i < n; i++) if (buf[i] != wt_byte(o + i)) r = "read back differs";
                }
                api->bd_close(h);
            }
        }
        api->con_puts("wrtest: ");
        api->con_puts(r);
        api->con_puts(" 3200\n");
    }
    if (bits & 2) {
        volatile uint8_t *b8 = SRAM + 0x200000;
        volatile uint16_t *h16 = (volatile uint16_t *)(SRAM + 0x200100);
        volatile uint32_t *w = (volatile uint32_t *)(SRAM + 0x200200);
        for (int i = 0; i < 256; i++) b8[i] = (uint8_t)(i * 7 + 3);
        for (int i = 0; i < 128; i++) h16[i] = (uint16_t)(i * 0x1357 + 0x2468);
        for (int i = 0; i < 64; i++) w[i] = 0x01020304u * i ^ 0xa5c3e1f0u;
        for (int i = 0; i < 256; i++) bad += b8[i] != (uint8_t)(i * 7 + 3);
        for (int i = 0; i < 128; i++) bad += h16[i] != (uint16_t)(i * 0x1357 + 0x2468);
        for (int i = 0; i < 64; i++) bad += w[i] != (0x01020304u * i ^ 0xa5c3e1f0u);
        for (int i = 0; i < 256; i++) bad += ((volatile uint8_t *)w)[i] != (uint8_t)((0x01020304u * (i / 4) ^ 0xa5c3e1f0u) >> (8 * (i & 3)));
        char *p = d + 11;
        *p = 0;
        api->con_puts(bad ? "sramtest: FAIL " : "sramtest: ok ");
        do { *--p = '0' + bad % 10; bad /= 10; } while (bad);
        api->con_puts(p);
        api->con_puts("\n");
    }
}
