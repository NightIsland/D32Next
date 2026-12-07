// media.c - media manager (docs/MEDIA.md M5c): mount/eject disk images on
// drives 1-4, a tape and a cartridge; disk write-back; settings file; tape
// recording (M5f).
//
// SRAM region map (byte addresses; 16 KiB pages, docs/BOARD.md):
//   pages    0-2   tape recorder ring (dragon_core)    0x000000-0x00BFFF
//   page     3     recorder work: CUE list, pulses     0x00C000-0x00FFFF
//   pages   4-11   the .CAS being recorded, <= 128 KiB 0x010000-0x02FFFF
//   pages  12-13   machine ROMs, loaded here (M5d)
//   page   14      Next firmware config page (256 B at 0, read by the board at
//                  power-on); from 0x800 the helper's buffers (M5h, media.h):
//                  media slots 0x038100 (tapefast), transfer buffer 0x038800,
//                  menu entries 0x039000-0x03BFFF
//   page   15      d32next.cfg as the Next firmware loaded it (core.cfg
//                  resource=, romsimp; main.c copies it), then the Dragon
//                  64 IC18 ROM (M6; page 12: IC17)
//   pages  16-21   Next firmware pages while it loads; M10.4: page 19 (free
//                  after that) = the patched copy of page 12 (ks3_board FP_PAGE)
//   pages  22-46   tape image + its CUE table, <= 400 KiB  0x058000-0x0BBFFF
//   page   47      cartridge image, 16 KiB             0x0BC000-0x0BFFFF
//   pages  48-71   frame buffer (VIDEO_FB builds)      0x0C0000-0x11FFFF; its
//                  third buffer uses only 0x100000-0x111FFF (288 lines), so
//   pages  68-71   from 0x112000: the debug monitor overlay (M11, mon.h; 56 KiB
//                  from 0x112000 since snap2, was 48 KiB from 0x114000).  snap2:
//                  buffers 0 and 1 leave lines 288-511 unused too: 0x0D2000
//                  the monitor's symbol table (9 KiB, mon.c), 0x0F2000 the
//                  snapshot work areas (snap.c: 0x0F2000-0x0FFFFF, 56 KiB: file
//                  buffers, the quick saves' bitmap, the Load list; snap3)
//   pages  72-255  drives 1-4, 46 pages (736 KiB) each 0x120000 + d * 0xB8000
//   M9.2: MMU RAM 2 MB = pages 128-255 (drive 1 only), 512K = pages 224-255
//   (drives 1-3); M_DRIVES
// A drive slot holds a 720 KiB image plus up to 16 KiB of header (VDK).  The
// slot beyond the file is kept 0: a format may grow the image there (M5e,
// dragon_core GEOM), and XRoar saves unwritten new tracks as 0.  A grown
// image is written back whole, as XRoar's vdisk_save_vdk/_jvc writes it
// (header with the new geometry, cylinders rounded up to 40/80/...).
//
// Recording (slot M_REC): the file is loaded whole into its region and
// opened for writing as XRoar does (fw/caswr.c: CUE data -> append, else
// the file is zeroed at the first sample); the core's recorder is armed
// (CTRL [5]) and its ring drained every poll into caswr.c, which edits the
// image.  Write-back of the changed part (the whole file after a zeroing,
// created anew so it shrinks) 2 s after the last record with the motor off,
// before an eject (which closes the recording first: XRoar's
// tape_close_writing) and before a reboot to the Next.  Read-only files are
// refused.
#include "media.h"
#include "blockdev.h"
#include "board_cfg.h"
#include "hw.h"
#include "con.h"
#include "caswr.h"
#include "mon.h"
#include <string.h>

char *basename_(const char *n) { const char *s = strrchr(n, '/'); return (char *)(s ? s + 1 : *n ? n : "-"); }   // "" (not chosen): "-"
static char path[ROMN + 24];                  // ROM_DIR d32next.cfg (the settings file; KS3: on the home card)
                                              // in media_save/media_init, a ROM file's path in media_roms
                                              // (which calls media_save before it uses it)

#define SLOT_DRV(d)  (0x120000u + (uint32_t)(d) * 0xB8000u)
// M11: the monitor overlay sits between the frame buffer's used lines and drive 1
_Static_assert(MON_BASE >= 0x112000u /* ks3_board ff_push: fy < VIS_L */ && MON_BASE + MON_MAX <= SLOT_DRV(0), "monitor overlay overlaps the SRAM map");
#define DRV_MAX      0xB8000u
#define SLOT_TAPE    0x058000u
#define TAPE_MAX     0x064000u
#define SLOT_CART    0x0BC000u
#define SLOT_RING    0x000000u
#define RING_SIZE    0x00C000u
#define SLOT_RWORK   0x00C000u             // 512 CUE entries (12 KiB), then 2 x 400 pulse ints
#define RCUE_MAX     512
#define SLOT_RIMG    0x010000u
#define REC_MAX      0x020000u
#define WB_IDLE      (2 * TIMER_HZ)        // write-back after 2 s without new writes
#define POLL         (TIMER_HZ / 20)

_Static_assert(M_SLOTS * sizeof mslot[0] <= SLOT_TCTR - SLOT_MSLOT, "media slots exceed their SRAM area");
const char *media_msg = "", *cfg_err = "";
static uint32_t ctrl;                      // CTRL shadow
static uint8_t tape_unseen;                // tape ejected, the core hasn't run since
static uint8_t tape_pend;                  // insert the tape once it has
static uint32_t wb_sig, wb_t, poll_t;
#define buf ((uint32_t *)(SRAM + SLOT_HBUF))   // transfer buffer (HBUF_SIZE)
static uint32_t nz_end[4] = { DRV_MAX, DRV_MAX, DRV_MAX, DRV_MAX };   // slot bytes >= this are 0
static const char *slot_key[M_SLOTS] = { "drive1", "drive2", "drive3", "drive4", "tape", "cart", "record" };
static uint32_t rec_rp, rec_flen, rec_t;   // ring read offset, file length on the card, last record
static uint8_t rec_full;

#define SRAMW ((volatile uint32_t *)SRAM)
static char *cpy(char *d, const char *s) { while ((*d = *s++)) d++; return d; }
static void set_ctrl(uint32_t v) { ctrl = v; MR_CTRL = v; }
static int paused(void) { return (HW_PAUSE >> 1) & 1; }
// Stop the Dragon (pause: its time stands still) unless the board holds it;
// returns the PAUSE request to restore.  M5h: the core reads its ROMs and
// cartridge from SRAM in place, so a page it runs from is only rewritten
// while it is stopped (then reset by the reload).
static uint32_t core_stop(void)
{
    uint32_t p = HW_PAUSE & 1;
    if (!(HW_ROM & ROM_HOLD)) { HW_PAUSE = 1; while (!paused()) ; }
    return p;
}

// ---- settings file ----------------------------------------------------------

// keys after machine=: file names (0-4), then one digit 0..max (5-8)
static const char *key[11] = { "rom", "dos", "ext", "d64rom1", "d64rom2", "artefact", "turbo", "fastdisk", "mmu", "becker", "fasttape" };
static char *const set[11] = { rom_name, dos_name, ext_name, d64_name[0], d64_name[1],
                               (char *)&art_mode, (char *)&turbo, (char *)&fastdisk, (char *)&mmu, (char *)&becker, (char *)&fasttape };

void media_save(void)
{
    char *t = (char *)buf, *p = t;           // (the transfer buffer is free here)
    p = cpy(cpy(cpy(p, "machine="), coco ? "coco" : machine64 ? "d64" : "d32"), "\n");
    for (int k = 0; k < 11; k++) {
        if (coco ? k == 3 || k == 4 : k == 2 || k == 5) continue;   // CoCo: no d64rom1/2; Dragon: no ext, artefact
        p = cpy(cpy(p, key[k]), "=");
        if (k > 4) *p++ = '0' + *set[k]; else p = cpy(p, set[k]);
        *p++ = '\n';
    }
    for (int s = 0; s < M_SLOTS; s++) {
        p = cpy(p, slot_key[s]);
        *p++ = '=';
        if (mslot[s].path[0]) { p = cpy(p, mslot[s].path); *p++ = '|'; p = cpy(p, mslot[s].name); }
        *p++ = '\n';
    }
    // bootcard: a failure stays on the menu's status line until a save works
    int h = bd_open(strcat(strcpy(path, ROM_DIR), "d32next.cfg"), BD_WRITE | BD_CREATE), bad = h < 0 || bd_write(h, 0, t, p - t) != p - t;
    if (h >= 0 && bd_close(h)) bad = 1;
    cfg_err = bad ? "Settings NOT saved (C: d32next.cfg)" : "";
    con_puts(bad ? "cfg: cannot write settings\n" : "cfg: saved\n");
}

char scratch[176];                            // media_init's settings line (<= 167 bytes; boot only), then
                                              // menu.c enter()'s path (they never overlap)
void media_init(int pass)                      // 0: machine=, rom=, dos= (the ROMs), 1: the media
{
    for (const char *s = (const char *)(SRAM + SLOT_CFGT); *s; ) {   // the settings text (main.c)
        int n = 0;
        while (*s && *s != '\n' && n < (int)sizeof scratch - 1) scratch[n++] = *s++;
        if (*s == '\n') s++;
        scratch[n] = 0;
        char *v = strchr(scratch, '='), *bar;
        if (!v) continue;
        *v++ = 0;
        if (!pass && !strcmp(scratch, "machine")) machine64 = !coco && !strncmp(v, "d64", 3);
        for (int k = 0; k < 11 && !pass; k++)
            if (!strcmp(scratch, key[k])) {
                char *d = set[k];
                int i = 0;
                if (k > 4) { if (*v >= '0' && *v <= "241211"[k - 5]) *d = *v - '0'; continue; }   // a digit 0..max
                for (; i < ROMN - 1 && v[i] > ' '; i++) d[i] = v[i];
                d[i] = 0;
            }
        if (!pass || !(bar = strchr(v, '|'))) continue;
        *bar++ = 0;
        for (int s = 0; s < M_SLOTS; s++)
            if (!strcmp(scratch, slot_key[s])) {
                int r = media_mount(s, v, bar, 0);
                con_puts("cfg: remount ");
                con_puts(scratch);
                con_puts(r ? " failed\n" : " ok\n");
            }
    }
    if (!pass) {
        if (HW_ROM & ROM_SA) mmu = 0;          // (no MMU in the standalone build)
        else HW_MMU = mmu;
        if (coco) HW_VIDEO = art_mode;
        HW_TURBO = turbo | fastdisk << 3;
        HW_BECKER = becker | BK_RATE;
        media_roms(0);
    }
}

// ---- write-back --------------------------------------------------------------

static int grown(int d) { return MR_GEOM(d) >> 11 & 1; }

// dirty bitmap words of drive d's image: blocks [base >> 8, (base + size - 1) >> 8]
static void drv_blocks(int d, uint32_t *b0, uint32_t *b1)
{
    *b0 = SLOT_DRV(d) >> 8;
    *b1 = (SLOT_DRV(d) + (grown(d) ? DRV_MAX : mslot[d].size) - 1) >> 8;
}

static int writable(int d) { return mslot[d].path[0] && !mslot[d].ro; }

static void flush(int d, const char *why)  // why: shown on the console
{
    if (!writable(d)) return;
    uint32_t b0, b1, base = SLOT_DRV(d), end = base + mslot[d].size;
    int h = -1, n = 0, bad = 0, g = grown(d);
    drv_blocks(d, &b0, &b1);
    if (g) {                                    // clear the dirty bits, then the whole file
        for (uint32_t w = b0 >> 5, v; w <= b1 >> 5; w++) if ((v = MR_DIRTY(w))) { MR_DIRTY(w) = v; n = 1; }
        if (!n) return;
        // the whole file, as XRoar's vdisk_save_vdk / vdisk_save_jvc
        const volatile uint8_t *im = SRAM + base;
        uint32_t geo = MR_GEOM(d), nc = geo & 0xff, nh = geo >> 8 & 3, split = geo >> 10 & 1, hs, k = 0, o = 0;
        uint8_t *b = (uint8_t *)buf;
        if ((h = bd_open(mslot[d].path, BD_WRITE)) < 0) bad = 1;
        else if (im[0] == 'd' && im[1] == 'k') {
            static const uint8_t t[12] = { 'd', 'k', 0, 0, 0x10, 0x10, 'X', 0 };
            hs = im[2] | im[3] << 8;
            for (k = 0; k < hs && k < HBUF_SIZE; k++) b[k] = k < 12 ? t[k] : im[k];
            b[2] = hs; b[3] = hs >> 8; b[8] = nc; b[9] = nh; b[11] = im[11] & 0xf8;
        } else {
            hs = mslot[d].hsize;
            if (nh != 1) { b[0] = 18; b[1] = nh; k = 2; }
        }
        uint32_t std = nc <= 35 ? 35 : nc <= 36 ? 36 : nc <= 40 ? 40 : nc <= 43 ? 43 : nc <= 80 ? 80 : nc <= 83 ? 83 : nc;
        for (uint32_t c = 0; c < std && !bad; c++)
            for (uint32_t s = 0; s < nh && !bad; s++) {
                uint32_t a = hs + (split && s ? 368640 + c * 4608 : (c * (split ? 1 : nh) + s) * 4608);
                for (uint32_t i = 0; i < 4608 && !bad; i++) {
                    b[k++] = c < nc ? im[a + i] : 0;
                    if (k == HBUF_SIZE) { bad = bd_write(h, o, b, k) != (int)k; o += k; k = 0; }
                }
            }
        if (!bad && k) { bad = bd_write(h, o, b, k) != (int)k; o += k; }
        if (!bad) mslot[d].size = n = o;
    } else for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) {
        uint32_t bits = MR_DIRTY(w);
        if (!bits) continue;
        MR_DIRTY(w) = bits;                     // clear first: a later write marks it again
        for (int i = 0; i < 32; ) {
            if (!(bits >> i & 1)) { i++; continue; }
            int j = i;
            while (j < 32 && (bits >> j & 1) && j - i < (int)HBUF_SIZE / 256) j++;
            uint32_t a = (w * 32 + i) << 8, z = (w * 32 + j) << 8;
            if (a < base) a = base;
            if (z > end) z = end;
            if (a < z) {
                if (h < 0 && (h = bd_open(mslot[d].path, BD_WRITE)) < 0) { bad = 1; break; }
                uint32_t a4 = a & ~3u;
                for (uint32_t k = 0; k < (z - a4 + 3) / 4; k++) buf[k] = SRAMW[a4 / 4 + k];
                if (bd_write(h, a - base, (uint8_t *)buf + (a - a4), z - a) != (int)(z - a)) bad = 1;
                n += (z - a + 255) >> 8;
            }
            i = j;
        }
        if (bad) break;
    }
    if (h >= 0 && bd_close(h)) bad = 1;
    if (n || bad) {                             // grown: "FAILED" / "grown image, <n> bytes"
        con_puts("writeback: drive ");
        con_dec(d + 1);
        con_puts(bad ? (g ? " FAILED" : " FAILED ") : g ? " grown image, " : " ");
        if (!bad || !g) { con_dec(n); con_puts(g ? " bytes" : " blocks"); }
        con_puts(" (");
        con_puts(why);
        con_puts(")\n");
        if (bad) media_msg = "Write-back failed";
    }
}

static void flush_all(const char *why)
{
    for (int d = 0; d < 4; d++) flush(d, why);
    wb_sig = 0;
}

// a signature of the dirty bits of every writable drive (0 = none)
static uint32_t dirty_sig(void)
{
    uint32_t sig = 0;
    for (int d = 0; d < 4; d++) {
        if (!writable(d)) continue;
        uint32_t b0, b1;
        drv_blocks(d, &b0, &b1);
        for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) {
            uint32_t v = MR_DIRTY(w);
            if (v) sig = (sig * 31 + w) ^ v;
        }
    }
    return sig;
}

// ---- tape recording ------------------------------------------------------------

static void rec_drain(void)
{
    uint32_t wp = MR(0x01c);
    if (wp == rec_rp) return;
    for (; rec_rp != wp; rec_rp = rec_rp + 4 == RING_SIZE ? 0 : rec_rp + 4) cw_rec(SRAMW[(SLOT_RING + rec_rp) / 4]);
    MR(0x01d) = rec_rp;
    rec_t = HW_TIMER;
    if ((cw_err || (MR_STAT & 0x20000)) && !rec_full) {
        rec_full = 1;
        con_puts("record: data lost (file full or overrun)\n");
        media_msg = "Recording: data lost";
    }
}

// tape_close_writing: disarm with the core paused, let it write its last
// records, drain them
static void rec_stop(void)
{
    if (!(ctrl & 0x20)) return;
    uint32_t p = core_stop();
    set_ctrl(ctrl & ~0x20u);
    while (MR_STAT & 0x90000) ;                 // busy or still armed
    rec_drain();
    HW_PAUSE = p;
}

static void rec_flush(const char *why)
{
    if (!mslot[M_REC].path[0] || (cw_lo >= cw_len && cw_len == rec_flen)) return;
    int trunc = cw_len < rec_flen, bad = 0;
    uint32_t lo = trunc ? 0 : cw_lo;
    int h = bd_open(mslot[M_REC].path, BD_WRITE | (trunc ? BD_CREATE : 0));
    if (h < 0) bad = 1;
    for (uint32_t o = lo; o < cw_len && !bad; o += HBUF_SIZE) {
        uint32_t k = cw_len - o < HBUF_SIZE ? cw_len - o : HBUF_SIZE;
        for (uint32_t i = 0; i < k; i++) ((uint8_t *)buf)[i] = SRAM[SLOT_RIMG + o + i];
        bad = bd_write(h, o, buf, k) != (int)k;
    }
    if (h >= 0 && bd_close(h)) bad = 1;
    if (!bad) { cw_lo = cw_len; rec_flen = cw_len; }
    con_puts("writeback: record ");
    con_puts(bad ? "FAILED " : "");
    con_dec(cw_len);
    con_puts(" bytes (");
    con_puts(why);
    con_puts(")\n");
    if (bad) media_msg = "Write-back failed";
}

void media_poll(void)
{
    uint32_t now = HW_TIMER;
    if (!paused() && tape_unseen) tape_unseen = 0;
    if (tape_pend && !tape_unseen) { tape_pend = 0; set_ctrl(ctrl | 0x10); con_puts("tape: inserted\n"); }
    static uint8_t rb;
    if ((HW_REBOOT & 1) && !rb) {               // flush, then let the board reboot
        rb = 1;
        con_puts("reboot: flushing\n");
        flush_all("reboot");
        rec_stop();
        rec_flush("reboot");
        HW_REBOOT = 1;
    }
    if (now - poll_t < POLL) return;
    poll_t = now;
    uint32_t sig = dirty_sig();
    if (sig != wb_sig) { wb_sig = sig; wb_t = now; }
    else if (sig && now - wb_t > WB_IDLE) flush_all("idle");
    if (ctrl & 0x20) {
        rec_drain();
        if (MR_STAT & 0x40000) rec_t = now;    // motor on
        else if (now - rec_t > WB_IDLE) rec_flush("idle");
    }
}

// ---- mount / eject -------------------------------------------------------------

void media_eject(int s, int save)
{
    if (!mslot[s].path[0]) return;
    if (s < 4) {
        flush(s, "eject");
        if (grown(s)) nz_end[s] = DRV_MAX;      // (a format may have written anywhere in the slot)
        set_ctrl(ctrl & ~(0x101u << s));
        while (MR_STAT & (0x101u << s)) ;
    } else if (s == M_TAPE) {
        if (ctrl & 0x10) tape_unseen = 1;
        tape_pend = 0;
        set_ctrl(ctrl & ~0x10u);
    } else if (s == M_REC) {
        rec_stop();
        rec_flush("eject");
    } else {
        HW_CART = 1;                            // no cartridge (DragonDOS where built in), reset
        while (HW_CART & 1) ;
    }
    con_puts("eject ");
    con_puts(slot_key[s]);
    con_putc('\n');
    mslot[s].path[0] = mslot[s].name[0] = 0;
    media_msg = "Ejected";
    if (save) media_save();
}

void media_rewind(void)
{
    if (!mslot[M_TAPE].path[0]) return;
    if (ctrl & 0x10) tape_unseen = 1;
    set_ctrl(ctrl & ~0x10u);
    tape_pend = 1;                              // present again once the core has seen it go
    media_msg = "Tape rewound";
}

int media_mount(int s, const char *path, const char *name, int save)
{
    static uint8_t hd[12];
    int h, ro = 0;
    if ((h = bd_open(path, BD_READ | BD_WRITE)) < 0) { ro = 1; h = bd_open(path, BD_READ); }
    if (h < 0) { media_msg = "Cannot open file"; return -1; }
    uint32_t n = bd_size(h);
    const char *err = 0;
    if (s < 4) {
        if (n >= 12 && bd_read(h, 0, hd, 12) == 12 && hd[0] == 'd' && hd[1] == 'k') {
            if (hd[10] & 1) ro = 1;             // VDK write protect flag
        } else if (n % 128 > 4 || (n - n % 128) % 256) err = "Unknown disk image size";   // JVC: header = size % 128
        if (n > DRV_MAX) err = "Disk image too large";
        if (s >= M_DRIVES) err = "Drive off: SRAM used by the MMU";
    } else if (s == M_TAPE) {
        if (n > TAPE_MAX) err = "Tape image too large";
    } else if (s == M_REC) {
        if (ro) err = "Read-only file";
        if (n > REC_MAX) err = "Tape file too large";
    } else if (n > 16384) err = "Cartridge: 16 KiB at most";   // no header (XRoar's size % 256 guess fits no known dump)
    if ((s == M_TAPE || s == M_REC) && !strcmp(path, mslot[s == M_TAPE ? M_REC : M_TAPE].path))
        err = "File in the other tape slot";
    if (!n && !err && s != M_REC) err = "Empty file";
    if (err) { bd_close(h); media_msg = err; return -1; }

    if (s != M_CART) media_eject(s, 0);         // (a cartridge is simply replaced)
    uint32_t base = s < 4 ? SLOT_DRV(s) : s == M_TAPE ? SLOT_TAPE : s == M_REC ? SLOT_RIMG : SLOT_CART;
    uint32_t pz = s == M_CART && mslot[M_CART].path[0] ? core_stop() : 2;   // the core runs the old one from there
    if (bd_read(h, 0, (uint8_t *)(SRAM + base), n) != (int)n) err = "Read error";   // straight into SRAM
    else if (s == M_CART) {                     // as XRoar: the image padded with $FF to a power of two p and
        uint32_t p = 1;                         // repeated over the 16 KiB (a 4K ROM chip ignores A12-A13)
        while (p < n) p <<= 1;
        for (uint32_t a = n; a < 16384; a++) SRAM[base + a] = a < p ? 0xFF : SRAM[base + a - p];
    }
    bd_close(h);
    if (err) { if (pz < 2) HW_PAUSE = pz; media_msg = err; return -1; }
    if (s < 4) {                                // the rest of the slot 0 (room to grow)
        for (uint32_t a = base + n; a < base + nz_end[s]; a++) {
            if (!(a & 3) && a + 4 <= base + nz_end[s]) { SRAMW[a / 4] = 0; a += 3; }
            else SRAM[a] = 0;
        }
        nz_end[s] = n;
    }

    if (s < 4) {
        uint32_t b0 = base >> 8, b1 = (base + n - 1) >> 8;
        for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) MR_DIRTY(w) = ~0u;   // nothing to write back yet
        MR_BASE(s) = base;
        MR_SIZE(s) = n;
        set_ctrl(ctrl | 1u << s | (uint32_t)ro << (8 + s));
        uint32_t t0 = HW_TIMER;                  // header decode: STAT inserted or bad
        while (!(MR_STAT & 0x101u << s) && HW_TIMER - t0 < TIMER_HZ / 10) ;
        if (MR_STAT & 0x100u << s) {
            set_ctrl(ctrl & ~(0x101u << s));
            media_msg = "Not a loadable disk image";
            return -1;
        }
        media_msg = MR_STAT & 1u << s ? "Disk inserted" : "Disk set (no DragonDOS)";
    } else if (s == M_TAPE) {                  // a CUE trailer: its table after the image (M5g, cas_player.v)
        uint32_t t = (n + 3) & ~3u;
        int c = cw_table((uint8_t *)(SRAM + base), n, (uint8_t *)(SRAM + base + t), TAPE_MAX - t);
        if (c < 0) { media_msg = "Tape: CUE data too large"; return -1; }
        MR(0x01e) = c ? t : 0;
        MR_BASE(4) = base;
        MR_SIZE(4) = n;
        mslot[s].size = n;
        tape_fast();                            // its leader
        if (tape_unseen) tape_pend = 1; else set_ctrl(ctrl | 0x10);
        media_msg = "Tape inserted";
    } else if (s == M_REC) {                   // tape_open_writing, then arm the recorder
        cw_img = (uint8_t *)(SRAM + SLOT_RIMG); cw_cap = REC_MAX; cw_len = n;
        cw_cues = (struct cw_cue *)(SRAM + SLOT_RWORK); cw_maxcue = RCUE_MAX;
        cw_pbuf = (int32_t *)(SRAM + SLOT_RWORK + RCUE_MAX * sizeof(struct cw_cue)); cw_pcopy = cw_pbuf + 400;
        cw_open(0);
        rec_flen = n; rec_full = 0; rec_rp = 0; rec_t = HW_TIMER;
        MR(0x01a) = SLOT_RING;
        MR(0x01b) = RING_SIZE;
        MR(0x01d) = 0;
        set_ctrl(ctrl | 0x20);
        media_msg = "Recording armed";
    } else {
        HW_CARTBASE = base;
        HW_CART = 3;                            // ROM cartridge, reset
        while (HW_CART & 1) ;
        if (pz < 2) HW_PAUSE = pz;
        media_msg = "Cartridge loaded, reset";
    }
    strncpy(mslot[s].path, path, sizeof mslot[s].path - 1);
    strncpy(mslot[s].name, name, sizeof mslot[s].name - 1);
    mslot[s].size = n;
    mslot[s].hsize = n % 128;
    mslot[s].ro = ro;
    con_puts("mount ");
    con_puts(slot_key[s]);
    con_putc(' ');
    con_puts(path);
    con_puts(ro ? " ro\n" : "\n");
    if (save) media_save();
    return 0;
}

// ---- machine ROMs (M5d) -----------------------------------------------------------
//
// romsimp (21 Nov): core.cfg has no ROM resource= lines and there are no
// default names: the ROMs are what d32next.cfg names (blank until chosen on
// the ROM page, or by the installer).  The ROM pages may still hold a known
// ROM (SRAM kept over a core reboot; the testbench's firmware ROMs).  The
// core runs the ROMs in place from the pages (M5h; the board reads them at
// power-on for the CRCs) and is held until main() has looked at the BASIC
// ROM's CRC.  media_init then loads the chosen files into the pages; when
// they differ from what the core runs, the core is paused before the first
// changed word is written and then cold-reset (a hard reset with the RAM
// cleared, as XRoar's after a ROM change).  Nothing chosen and a known ROM
// in the page: the core starts with it at once.  A file that is not
// chosen, missing or the wrong size: a known loaded ROM is kept, else BASIC
// -> rom_err (the menu opens on the ROM page, menu.c), DOS -> none.
// Unknown CRCs are used, with a warning.
// M6: machine=d64 (settings, menu row "Machine") makes the Dragon a Dragon
// 64: d64rom1= (IC17, 32K-mode BASIC) to page 12 and d64rom2= (IC18, 64K-mode
// BASIC) to page 15, the board loads both (HW_ROM [3]).  If either is not
// there, the Dragon stays (or becomes) a Dragon 32 with rom= and the menu
// says why.
// romsel: the menu's ROM page sets rom=, d64rom1=/d64rom2=, ext=, dos= to any
// file of the right size: its name in ROM_DIR, "/SFN/SFN" elsewhere on C:,
// "1:/SFN/SFN" on D: (the only way a ROM comes from D:).

#define PG_ROM  0x030000u                      // page 12 (ks3_board ROM_PAGE)
#define PG_DOS  0x034000u                      // page 13 (DOS_PAGE), 8 KiB
#define PG_ROM2 0x03C000u                      // page 15 (ROM2_PAGE): Dragon 64 IC18
char rom_name[ROMN], dos_name[ROMN], ext_name[ROMN], d64_name[2][ROMN];   // blank: not chosen (romsimp)
char rom_msg[48], rom_dir[24];
uint8_t rom_err, machine64, coco, art_mode, turbo, mmu, fastdisk, other, becker, fasttape, fastfp;

int rom_known(uint32_t crc, int kind)
{
    static const uint32_t k[] = {              // XRoar 1.12.1: crclist d32, d64_1, d64_2 (xroar.c); its DragonDOS cartridge ROMs (rom.c)
        0xe3879310, 0xff7bf41e, 0x9c7eed69, 0,                                                  // D32 BASIC
        0x84f68bf9, 0x60a4634c, 0xee33ae92, 0,                                                  // D64 IC17
        0x17893a42, 0x1660ae35, 0,                                                              // D64 IC18
        0xb44536f6, 0xd4041f0a /* DragonDOS 1.2a */, 0x67bd6e27, 0x0d1b492c, 0x14f4c54a, 0x16d25658,
        0x6bb0b4bb, 0xd4d954a0, 0x7c6dfca8, 0x8023c1c8, 0x460b703a, 0x8c1d6c45, 0,             // 8 KiB DOS
        // M7, XRoar crclist cocoext, coco; rom.c RS-DOS; extbas11 + bas13 (the 16 KiB ROM page)
        0xa82a6254, 0xe031d076, 0x6111a086, 0,                                                  // 4 Extended BASIC
        0xd8f4d15e, 0x54368805, 0x6270955a, 0x00b50aaa, 0,                                      // 5 Colour BASIC
        0x0b9c5415, 0xb4f9968e, 0,                                                              // 6 RS-DOS
        0xa262a224, 0 };                                                                        // 7 CoCo ROM page
    const uint32_t *p = k;
    for (; kind; p++) if (!*p) kind--;
    for (; *p; p++) if (*p == crc) return 1;
    return 0;
}

static const uint32_t nt[16] = { 0x00000000, 0x1db71064, 0x3b6e20c8, 0x26d930ac, 0x76dc4190, 0x6b6b51f4,
    0x4db26158, 0x5005713c, 0xedb88320, 0xf00f9344, 0xd6d6a3e8, 0xcb61b38c, 0x9b64c2b0, 0x86d3d2d4,
    0xa00ae278, 0xbdbdf21c };                 // CRC-32 (zlib), a nibble at a time
uint32_t crc32(uint32_t c, const volatile uint8_t *p, uint32_t n)   // (also the snapshots': mon.h)
{
    while (n--) { c ^= *p++; c = c >> 4 ^ nt[c & 15]; c = c >> 4 ^ nt[c & 15]; }
    return c;
}

// tapefast (1 Dec): fast tape loading, XRoar 1.12.1's tape "fast" ROM
// intercepts (rtl/cas_fast.v; docs/investigations/tape-fast.md).  As XRoar,
// only with a BASIC ROM whose CRC-32 has a symbol table in its rom.c
// ("dragon": D32 BASIC, D64 IC17 incl. the 200-E's; "bas10".."bas13": Colour
// BASIC; the core has those addresses); in 64K mode the D64's IC18 64K
// BASIC 17893a42 (XRoar "d64_2" with tools/xroar-ref/upstream/0001; bit 2,
// the core checks each routine's first byte in RAM).  Short leader: fewer $55/$AA bytes
// at the start than 114 (Dragon) / 130 (CoCo) (tape_cas.c leader_count; a
// CUE table that starts with a silence counts 0).  Media register 0x020.
// Called after the ROMs are loaded, a tape is mounted, the setting changes.
void tape_fast(void)
{
    static const uint32_t k[] = { 0xe3879310, 0xff7bf41e, 0x9c7eed69, 0x84f68bf9, 0x60a4634c, 0xee33ae92, 0x95af0a0a,
                                  0x00b50aaa, 0x6270955a, 0x54368805, 0xd8f4d15e, 0xd918156e, 0xd11b1c96 };
    const volatile uint8_t *r = SRAM + PG_ROM + coco * 8192, *t = SRAM + SLOT_TAPE, *e = t + MR(0x01e);
    uint32_t c = ~0u, c2 = ~0u, ok = 0, n = mslot[M_TAPE].size, p = 0;
    if (fasttape) {                            // (~35 ms over SRAM: only when on)
        c = crc32(c, r, 16384u >> coco);
        if (machine64) c2 = crc32(c2, SRAM + PG_ROM2, 16384);
    }
    for (int i = coco * 7; i < 7 + coco * 6; i++) ok |= ~c == k[i];
    ok |= (~c2 == 0x17893a42u) << 2;
    if (e != t) {                              // the first entry after the bit timings (cas_player.v)
        while (*e == 3) e += 7;
        p = *e == 2 ? (uint32_t)(e[1] | e[2] << 8 | e[3] << 16) : n;
    }
    uint32_t p0 = p;
    while (p < n && (t[p] == 0x55 || t[p] == 0xaa)) p++;
    MR(0x020) = (fasttape ? ok : 0) | (p - p0 < (coco ? 130u : 114u)) << 1;
}

// M10.4 fast FP multiply (docs/investigations/patched-rom.md): when the BASIC
// ROM's CRC fpc (Dragon: the BASIC / IC17 file; CoCo: Colour BASIC) changes,
// FASTFP (media register 0x021) is cleared before the cold reset, so the core
// runs page 12; main.c then has the monitor overlay's patcher (mon.h, mon.c:
// fastfp.pat in ROM_DIR, a section per known CRC, only our bytes) make page 19
// and sets FASTFP = {1, safe_pc}: the core runs the copy while turbo is above
// 1x (dragon_core "Fast FP multiply").  No overlay, no file, a bad one or no
// section: no patch, quietly.
uint32_t fp_crc = 1;                           // the BASIC CRC FASTFP is for (1: none yet)
uint8_t fp_new;                                // main.c: make page 19 for fp_crc
int media_roms(int force)                      // force: the menu changed the choice (saved here)
{
    uint32_t st = HW_ROM, lcrc[2] = { HW_ROMCRC, HW_CARTCRC }, c = ~0u, cc = 0, pz = 2, fpc = 0;
    if (st & ROM_SA) return 0;                 // standalone: the ROMs are in the bitstream
    if (force) {
        media_save();
        for (int d = 0; d < 4; d++) nz_end[d] = DRV_MAX;   // (an MMU change: its RAM may have used drive slots)
    }
    int fw = (st & ROM_D64) || rom_known(lcrc[0], coco ? 7 : 0), dos = (st & ROM_DOS) && strcmp(dos_name, "none"), reload = force;
    int d64 = machine64 && !coco, two = d64 || coco;   // CoCo (M7): ext + bas in the ROM page, as the D64's two ROMs
    if (fw && !d64 && !*rom_name && (!coco || !*ext_name) && (!(st & ROM_DOS) || !*dos_name))
        HW_ROM = 1;                            // nothing chosen, a known ROM in the page: start the core with it now
    rom_msg[0] = 0;
    rom_err = 0;
    for (int k = 0; d64 && k < 2; k++) {       // both Dragon 64 ROMs there? else a Dragon 32
        cpy(strchr(d64_name[k], '/') ? path : cpy(path, ROM_DIR), d64_name[k]);   // a name in ROM_DIR, or a path
        int h = *d64_name[k] ? bd_open(path, BD_READ) : -1, bad = h < 0 || bd_size(h) != 16384;
        if (h >= 0) bd_close(h);
        if (bad) { cpy(cpy(cpy(rom_msg, *d64_name[k] ? basename_(path) : "D64 ROM"), h < 0 ? *d64_name[k] ? ": missing" : ": not chosen" : ": wrong size"), ", D32"); d64 = 0; two = 0; }
    }
    for (int k = 0; k < 3; k++) {              // BASIC (D64: IC17; CoCo: Extended BASIC), D64 IC18 (CoCo: Colour BASIC), DOS
        if ((k == 1 && !two) || (k == 2 && !dos)) continue;
        const char *nm = k == 2 ? dos_name : coco ? (k ? rom_name : ext_name) : k ? d64_name[1] : d64 ? d64_name[0] : rom_name, *why = 0;
        uint32_t n = k == 2 || coco ? 8192 : 16384, base = k == 2 ? PG_DOS : !k ? PG_ROM : coco ? PG_ROM + 8192 : PG_ROM2, fc = 0;
        cc = c;                                // D64 IC18 / CoCo BASIC: cc goes on over both (the board's ROMCRC)
        c = ~0u;
        cpy(strchr(nm, '/') ? path : cpy(path, ROM_DIR), nm);   // a name in ROM_DIR, or a path ("/.." C:, "1:/.." D:)
        int h = *nm ? bd_open(path, BD_READ) : -1;
        if (h < 0) why = *nm ? "missing" : "not chosen";
        else if (bd_size(h) != n) why = "wrong size";
        for (int ps = 0; ps <= (k == 2) && !why; ps++)  // a DOS twice: its CRC as loaded (mirrored)
            for (uint32_t o = 0; o < n; o += HBUF_SIZE) {
                if (bd_read(h, o, buf, HBUF_SIZE) != HBUF_SIZE) { why = "read error"; break; }
                for (uint32_t i = 0; i < HBUF_SIZE / 4; i++)   // (a running core reads the pages: stop it first)
                    if (SRAMW[(base + o) / 4 + i] != buf[i]) { if (pz > 1) pz = core_stop(); SRAMW[(base + o) / 4 + i] = buf[i]; }
                c = crc32(c, (uint8_t *)buf, HBUF_SIZE);
                if (k == 1) cc = crc32(cc, (uint8_t *)buf, HBUF_SIZE);
                if (!ps) fc = ~c;
            }
        if (h >= 0) bd_close(h);
        con_puts("rom: ");
        con_puts(path);
        con_putc(' ');
        if (why) con_puts(why); else con_hex(fc, 8);
        con_putc('\n');
        char *p = rom_msg[0] ? 0 : rom_msg;    // the first issue is shown
        if (why) {
            if (p) cpy(cpy(cpy(cpy(p, *nm ? basename_(nm) : k == 2 ? "DOS" : "BASIC"), ": "), why), fw ? ", loaded one kept" : k == 2 ? ", no DOS" : "");
            if (!fw) { if (k == 2) dos = 0; else rom_err = 1; }
            else if (why[0] == 'r') reload = -1;       // a page is half written: no reload now
            if (k == 0) { d64 = 0; if (!coco) two = 0; }
            continue;
        }
        if (p && !rom_known(fc, coco ? 4 + k : k == 2 ? 3 : k ? 2 : d64)) {
            p = cpy(cpy(p, basename_(nm)), ": unknown CRC ");
            for (int i = 7; i >= 0; i--) *p++ = "0123456789ABCDEF"[fc >> 4 * i & 15];
            *p = 0;
        }
        if ((k == 2 && (~c != lcrc[1] || (st & ROM_NODOS))) || (k == two && ~(k ? cc : c) != lcrc[0])) reload |= 1;
        if (k == coco) fpc = fc;
    }
    if (rom_err) {                             // no BASIC ROM: say so on the OSD (the core runs whatever it has)
        HW_ROM = 1;
        if (pz < 2) HW_PAUSE = pz;
        HW_MENU = 1;
        return -1;
    }
    if ((st & ROM_DOS) && !dos && !(st & ROM_NODOS)) reload |= 1;
    if (fpc != fp_crc) {                       // M10.4 (above): no patched page until main.c makes it
        MR(0x021) = 0;
        fastfp = 0;
        fp_crc = fpc;
        fp_new = 1;
    }
    if (reload > 0) {
        HW_ROM = 2 | !dos << 2 | d64 << 3;     // pages -> core, cold reset (RAM cleared); releases the core
        while (HW_ROM & ROM_BUSY) ;
        con_puts("rom: loaded, reset\n");
    } else HW_ROM = 1;                         // release (if still held)
    if (pz < 2) HW_PAUSE = pz;
    tape_fast();
    return 0;
}

// ---- new blank disk / tape ------------------------------------------------------

int media_new(int d, const char *name, int tracks, int sides)
{
    static char path[16];
    char *p = path;
    *p++ = '0' + other; *p++ = ':'; *p++ = '/';
    p = cpy(p, name);
    cpy(p, d == M_REC ? ".CAS" : coco ? ".DSK" : ".VDK");
    int h = bd_open(path, BD_READ);
    if (h >= 0) { bd_close(h); media_msg = "File exists"; return -1; }
    if ((h = bd_open(path, BD_WRITE | BD_CREATE)) < 0) { media_msg = "Cannot create file"; return -1; }
    uint8_t *b = (uint8_t *)buf;                // XRoar's VDK header, data all 0
    static const uint8_t hd[12] = { 'd', 'k', 12, 0, 0x10, 0x10, 'X', 0 };
    memset(buf, 0, HBUF_SIZE);
    memcpy(b, hd, 12);
    b[8] = tracks; b[9] = sides;
    // M7 CoCo: a JVC .DSK, headerless single-sided, else the 2-byte header (18 sectors, 2 sides)
    uint32_t hl = !coco ? 12 : sides == 2 ? 2 : 0, n = hl + (uint32_t)tracks * sides * 4608, bad = 0;
    if (coco) { memset(b, 0, 12); b[0] = hl ? 18 : 0; b[1] = hl ? 2 : 0; }
    for (uint32_t o = 0; o < n && !bad && d != M_REC; o += HBUF_SIZE) {   // (a tape: empty)
        uint32_t k = n - o < HBUF_SIZE ? n - o : HBUF_SIZE;
        bad = bd_write(h, o, b, k) != (int)k;
        if (!o) memset(b, 0, 12);
    }
    if (bd_close(h) || bad) { media_msg = d == M_REC ? "Cannot create file" : "Write error"; return -1; }
    con_puts(d == M_REC ? "new tape " : "new disk ");
    con_puts(path);
    con_putc('\n');
    return media_mount(d, path, path + 3, 1);
}
