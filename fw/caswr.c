// caswr.c - .CAS tape writer (D32Next M5f, GPLv3): the writing side of XRoar
// 1.12.1 tape_cas.c (c) Ciaran Anscomb (CAS writing with CUE data, as
// proposed by Roberto CFG), ported function by function onto a file image in
// memory.  XRoar's FILE position, fputc/fwrite, ftruncate and fseeko become
// `pos`, wbyte(), cw_len = 0 and pos = x.
//
// Split with the hardware: dragon_core's recorder does tape.c's
// tape_update_output / update_motor / flush_output and the front of
// cas_sample_out (output sense, pulse_ticks, the silence loop), tick-exact,
// and hands over pulse_out / commit_data+add_silence / cas_motor_off calls
// as records (caswr.h).  Everything after that is here: pulse buffering and
// the bit-width analysis (int_split), bits to bytes, silence -> dummy leader
// bytes, the CUE list and its trailer, rewind-on-open and append.
//
// XRoar's floating point, in integers: int_mean (float sum) see there; the
// three double expressions are forms checked against XRoar's for every
// argument:
//   (int)((float)ms * SAMPLES_PER_MS)      ms * 223 + ms * 721 / 1000
//   (int)IDIV_ROUND(n, SAMPLES_PER_MS)     floor((2000 n + 223721) / 447442)
//   (int)IDIV_ROUND(ticks, TICKS_PER_MS)   floor((100 t + 715909) / 1431818)
// (the last two split into a quotient and a 32-bit remainder part).
#include "caswr.h"

#define TPS         14318180            // TICKS_PER_SECOND
#define CAS_RATE    (TPS / 64)          // 223721 samples per second
#define PULSE_BUFFER_SIZE 400
#define IDIV_ROUND(n, d) (((n) + ((d) / 2)) / (d))
enum { cue_silence, cue_leader, cue_raw_section, cue_block };

uint8_t *cw_img;
uint32_t cw_cap, cw_len, cw_lo;
int cw_err;
struct cw_cue *cw_cues;
int cw_maxcue;
int32_t *cw_pbuf, *cw_pcopy;

static uint32_t pos;                    // FILE position
static int eof;                         // feof()
static int32_t size;                    // cas->size: file size minus CUE data
static int rewnd;
static int ncue;
static int bit0_cw, bit1_cw, bit_av_pw; // cue builder
static int npb, silence_ticks, last_pulse_ticks, obyte, nbits;
static uint32_t data_start;
static uint8_t *ptab;                   // cw_table: playback table being built, else 0
static uint32_t pn, pcap;
static int pend, pw0, pw1;

// ---- file image -------------------------------------------------------------

static void wbyte(int v)                // fputc
{
    if (pos >= cw_cap) { cw_err = 1; pos++; return; }
    if (pos > cw_len) {                 // (a seek beyond the end: the gap reads 0)
        for (uint32_t i = cw_len; i < pos; i++) cw_img[i] = 0;
        if (cw_len < cw_lo) cw_lo = cw_len;
    }
    cw_img[pos] = v;
    if (pos < cw_lo) cw_lo = pos;
    if (++pos > cw_len) cw_len = pos;
}
static void w16(int v) { wbyte(v >> 8); wbyte(v); }
static int r8(void)
{
    if (pos >= cw_len) { eof = 1; return -1; }
    return cw_img[pos++];
}
static int r16(void)                    // fs_read_uint16
{
    int a = r8(), b = r8();
    return a < 0 || b < 0 ? -1 : a << 8 | b;
}
static int32_t r31(void)                // fs_read_uint31
{
    int a = r8(), b = r8(), c = r8(), d = r8();
    if (a < 0 || b < 0 || c < 0 || d < 0 || (a & 0x80)) return -1;
    return (int32_t)a << 24 | b << 16 | c << 8 | d;
}
static uint32_t rv32(int *nread)        // fs_read_vuint32
{
    int byte0 = r8();
    if (byte0 < 0) { *nread = -1; return 0; }
    uint32_t v = byte0, mask = 0x7f;
    int nbytes;
    for (nbytes = 1; nbytes < 5; nbytes++) {
        if ((byte0 & 0x80) == 0) break;
        byte0 <<= 1;
        int byte = r8();
        if (byte < 0) { *nread = -1; return 0; }
        mask = (mask << 7) | 0x7f;
        v = (v << 8) | byte;
    }
    *nread = nbytes;
    return v & mask;
}

// ---- CUE list ---------------------------------------------------------------

static void pbyte(uint32_t v, int n) { for (; n > 0; n--, v >>= 8, pn++) if (pn < pcap) ptab[pn] = v; }

static void cue_append(int type, int32_t nsamples, int32_t offset, int32_t sz)
{
    if (ptab) {                         // playback table (cw_table): XRoar skips entries of 0 samples
        if (nsamples == 0 || pend) return;
        if (type == cue_silence) { pbyte(1, 1); pbyte(nsamples, 3); return; }
        if ((uint32_t)offset + sz > cw_len) {   // XRoar's read hits EOF there: the end of the tape
            sz = (uint32_t)offset < cw_len ? cw_len - offset : 0;
            pend = 1;
        }
        if (sz == 0) return;
        if (bit0_cw != pw0 || bit1_cw != pw1) { pw0 = bit0_cw; pw1 = bit1_cw; pbyte(3, 1); pbyte(pw0, 3); pbyte(pw1, 3); }
        pbyte(2, 1); pbyte(offset, 3); pbyte(offset + sz, 3);
        return;
    }
    if (ncue >= cw_maxcue) { cw_err = 1; return; }
    struct cw_cue *e = &cw_cues[ncue++];
    e->type = type; e->nsamples = nsamples; e->offset = offset; e->size = sz;
    e->bit0_cw = bit0_cw; e->bit1_cw = bit1_cw;
}
static void cue_set_timing(int c0, int c1) { bit0_cw = c0; bit1_cw = c1; bit_av_pw = (c0 + c1) >> 2; }
static void cue_add_silence(int ms)     { cue_append(cue_silence, ms * 223 + ms * 721 / 1000, 0, 0); }
static void cue_add_raw_section(int sz, int32_t offset)
{
    if (sz == 0) return;
    cue_append(cue_raw_section, sz * 16 * bit_av_pw, offset, sz);
}

static int read_cue_data(void)
{
    int32_t filesize = size;
    if (filesize < 12) return 0;
    int32_t cue_start, cue_end = filesize - 8;
    pos = filesize - 4; eof = 0;
    if (r16() != 0x4355 || r16() != 0x455d) return 0;
    pos = cue_end; eof = 0;
    cue_start = r31();
    if (cue_start < 0 || cue_end < cue_start) return 0;
    pos = cue_start; eof = 0;
    if (r16() != 0x5b43 || r16() != 0x5545) return 0;
    size = cue_start;
    while (!eof && (int32_t)pos < cue_end) {
        int type = r8(), nread;
        int32_t elength = rv32(&nread);
        if (type < 0 || elength < 0 || nread <= 0) goto read_failed;
        switch (type) {
        case 0xf0: {                    // CUE_TIMING
            int bit0_hz = r16(), bit1_hz = r16();
            if (bit0_hz <= 0 || bit1_hz <= 0) goto read_failed;
            elength -= 4;
            cue_set_timing(IDIV_ROUND(CAS_RATE, bit0_hz), IDIV_ROUND(CAS_RATE, bit1_hz));
        } break;
        case 0x00: {                    // CUE_SILENCE
            int silence_ms = r16();
            if (silence_ms < 0) goto read_failed;
            elength -= 2;
            cue_add_silence(silence_ms);
        } break;
        case 0x0d: {                    // CUE_DATA
            int32_t start = r31(), end = r31();
            if (start < 0 || end < 0) goto read_failed;
            elength -= 8;
            if (end > start) cue_add_raw_section(end - start, start);
        } break;
        default:
            pos += elength; eof = 0;
            elength = 0;
        }
        if (elength != 0) goto read_failed;
    }
    return 1;
read_failed:
    ncue = 0;
    return 0;
}

static void write_cue_data(void)
{
    if (!ncue) return;
    bit0_cw = bit1_cw = bit_av_pw = 0;
    int32_t cue_start = size;
    pos = cue_start;
    wbyte('['); wbyte('C'); wbyte('U'); wbyte('E');
    for (int i = 0; i < ncue; i++) {
        struct cw_cue *e = &cw_cues[i];
        if (e->type == cue_silence) {
            int32_t n = e->nsamples;
            while (i + 1 < ncue && cw_cues[i + 1].type == cue_silence) n += cw_cues[++i].nsamples;   // coalesce
            uint32_t q = (uint32_t)n / CAS_RATE, r = (uint32_t)n % CAS_RATE;
            wbyte(0x00); wbyte(2);
            w16(q * 1000 + (2000 * r + CAS_RATE) / (2 * CAS_RATE));
        } else if (e->type == cue_raw_section) {
            int32_t start = e->offset, end = start + e->size;
            if (start == end) continue;
            if (bit0_cw != e->bit0_cw || bit1_cw != e->bit1_cw) {
                wbyte(0xf0); wbyte(4);
                bit0_cw = e->bit0_cw; bit1_cw = e->bit1_cw;
                w16(bit0_cw ? IDIV_ROUND(CAS_RATE, bit0_cw) : 0);
                w16(bit1_cw ? IDIV_ROUND(CAS_RATE, bit1_cw) : 0);
            }
            wbyte(0x0d); wbyte(8);
            w16(start >> 16); w16(start); w16(end >> 16); w16(end);
        }
    }
    w16(cue_start >> 16); w16(cue_start);
    wbyte('C'); wbyte('U'); wbyte('E'); wbyte(']');
    pos = cue_start;
}

// ---- writing ----------------------------------------------------------------

static void write_byte(int v) { wbyte(v); size++; }

static void bit_out(int bit)
{
    obyte = ((obyte >> 1) & 0x7f) | (bit ? 0x80 : 0);
    if (++nbits == 8) { nbits = 0; write_byte(obyte); }
}

static void commit_silence(void)
{
    int ticks = silence_ticks + last_pulse_ticks;
    silence_ticks = last_pulse_ticks = 0;
    uint32_t q = (uint32_t)ticks / TPS, r = (uint32_t)ticks % TPS;
    int ms = q * 1000 + (100 * r + 715909) / 1431818;
    if (ms == 0) return;
    if (ms >= 10) bit_av_pw = 0;        // force a resync after long silence
    cue_add_silence(ms);
    for (int i = ticks / 80200; i > 0; i--) write_byte(0x55);   // dummy leader
    data_start = pos;
}

static void process_pulse_buffer(void);

static void commit_data(void)
{
    if (npb > 0) process_pulse_buffer();
    while (nbits > 0) bit_out(0);
    if (pos > data_start) {
        cue_add_raw_section(pos - data_start, data_start);
        data_start = pos;
    }
}

static void add_silence(int ticks)
{
    silence_ticks += ticks + last_pulse_ticks;
    last_pulse_ticks = 0;
    bit_av_pw = 0;
    if (silence_ticks >= TPS * 2) {     // flush any silence longer than 2 s
        int remain = silence_ticks - TPS * 2;
        silence_ticks = TPS * 2;
        commit_silence();
        silence_ticks = remain;
    }
}

static void add_pulse(int ticks)
{
    if (last_pulse_ticks == 0) { last_pulse_ticks = ticks; return; }
    int bit_cw = IDIV_ROUND(last_pulse_ticks + ticks, 64);
    silence_ticks = last_pulse_ticks = 0;
    bit_out(bit_cw < bit_av_pw * 2);
}

// XRoar int_mean: float sum += v[i], then (int)((sum + n / 2) / n), in IEEE
// single precision.  Emulated exactly in integers (no soft-float in the
// helper's 48 KiB): every partial sum is an integer, so a float add is the
// exact sum rounded to 24 significant bits (to nearest, ties to even); the
// quotient, rounded to 24 bits and truncated, is floor(A / n) plus 1 when the
// rounding carries it up to the next integer.
static uint32_t f_round(uint32_t r)
{
    int k = 0;
    while (r >> (24 + k)) k++;
    if (!k) return r;
    uint32_t rem = r & ((1u << k) - 1), half = 1u << (k - 1);
    r >>= k;
    if (rem > half || (rem == half && (r & 1))) r++;
    return r << k;
}
static int int_mean(const int32_t *v, int n)
{
    if (n == 0) return -0x7fffffff - 1;  // (0/0: NaN -> INT_MIN on x86; callers take it as <= 0)
    uint32_t a = 0;
    for (int i = 0; i < n; i++) a = f_round(a + v[i]);
    a = f_round(a + n / 2);
    uint32_t q = a / n, r = a % n;
    int f = 24;                         // fraction bits of the rounded quotient
    while (f > 0 && q >> (24 - f)) f--;
    if (r && (f ? ((uint64_t)(n - r) << (f + 1)) <= (uint64_t)n
                : 2 * (n - r) < (uint32_t)n || (2 * (n - r) == (uint32_t)n && (q & 1)))) q++;
    return q;
}

static void process_pulse_buffer(void)
{
    int n = npb;
    if (n == 0) return;
    npb = 0;
    // int_split: sort a copy, split at the mean, drop 5 % at each end of each set
    int32_t *b = cw_pcopy;
    for (int i = 0; i < n; i++) {       // insertion sort (any sort gives qsort's order of ints)
        int32_t x = cw_pbuf[i];
        int j = i;
        for (; j > 0 && b[j - 1] > x; j--) b[j] = b[j - 1];
        b[j] = x;
    }
    int mean = int_mean(b, n), low0 = 0, low1 = 0;
    while (low1 < n && b[low1] < mean) low1++;
    int high0 = low1, high1 = n, drop = (high1 - high0) / 20;
    high0 += drop; high1 -= drop;
    drop = (low1 - low0) / 20;
    low0 += drop; low1 -= drop;
    int bit0_pwt = int_mean(b + high0, high1 - high0), bit1_pwt = int_mean(b + low0, low1 - low0);
    if (bit0_pwt <= 0) bit0_pwt = bit1_pwt > 0 ? bit1_pwt * 2 : 6403;
    if (bit1_pwt <= 0) bit1_pwt = bit0_pwt >= 2 ? bit0_pwt / 2 : 3489;
    int bit_av_pwt = (bit0_pwt + bit1_pwt + 1) >> 1;
    int start;
    for (start = 0; start < n - 1; start++) {   // two pulses in the same category
        if ((cw_pbuf[start] <= bit_av_pwt) == (cw_pbuf[start + 1] <= bit_av_pwt)) break;
        add_silence(cw_pbuf[start]);
    }
    commit_silence();
    cue_set_timing(IDIV_ROUND(bit0_pwt * 2, 64), IDIV_ROUND(bit1_pwt * 2, 64));
    for (int i = start; i < n; i++) add_pulse(cw_pbuf[i]);
}

static void pulse_out(int ticks)
{
    if (ticks > TPS / 100 || ticks < TPS / 9600) {   // < 50 Hz or > 4800 Hz: silence
        commit_data();
        add_silence(ticks);
        return;
    }
    if (bit_av_pw == 0) {
        cw_pbuf[npb++] = ticks;         // buffer_pulse
        if (npb >= PULSE_BUFFER_SIZE) process_pulse_buffer();
        return;
    }
    add_pulse(ticks);
}

static void rewind_tape(void)           // only ever after an open of an empty tape
{
    rewnd = 0;
    cw_len = 0; pos = 0; cw_lo = 0;     // fs_truncate(fd, 0)
    bit_av_pw = 0;
    ncue = 0;
    size = 0;
    data_start = 0;
    obyte = nbits = silence_ticks = last_pulse_ticks = 0;
}

void cw_rec(uint32_t r)
{
    int k = r >> 30, v = r & 0xffffff;
    if (k != CW_M || (r >> 29 & 1)) {   // records that come from cas_sample_out
        if (rewnd) rewind_tape();
        if (k == CW_S) { commit_data(); add_silence(v); }
        else pulse_out(v);
    }
    if (k == CW_M) {                    // cas_motor_off
        commit_data();
        commit_silence();
        write_cue_data();
        silence_ticks = last_pulse_ticks = 0;
        bit_av_pw = 0;
        if (r >> 28 & 1) {              // a close (reset): tape_close_writing, then open the file again
            uint32_t lo = cw_lo;
            int e = cw_err;
            cw_open(0);
            if (lo < cw_lo) cw_lo = lo;
            cw_err |= e;
        }
    }
}

void cw_open(int new_file)
{
    size = new_file ? 0 : cw_len;
    if (new_file) cw_len = 0;
    pos = 0; eof = 0; rewnd = 0; ncue = 0; cw_err = 0; cw_lo = cw_len;
    bit0_cw = bit1_cw = bit_av_pw = 0;  // writing: cycle widths unknown
    npb = silence_ticks = last_pulse_ticks = obyte = nbits = 0;
    data_start = 0;
    if (!new_file && !read_cue_data()) cue_add_raw_section(cw_len, 0);
    int32_t tsize = 0;                  // cue_data_size
    for (int i = 0; i < ncue; i++) tsize += cw_cues[i].nsamples;
    if (tsize == 0) rewnd = 1;         // cas_seek(t, 0, SEEK_END): "rewound": the file is zeroed at the first sample
    else { data_start = size; pos = size; }
}

int cw_table(uint8_t *img, uint32_t len, uint8_t *tab, uint32_t cap)
{
    uint8_t *si = cw_img;               // (the recorder's state: it may be recording another file)
    uint32_t sl = cw_len, sp = pos;
    int32_t ss = size;
    int se = eof, sn = ncue, s0 = bit0_cw, s1 = bit1_cw, sa = bit_av_pw;
    cw_img = img; cw_len = len; size = len;
    ptab = tab; pcap = cap; pn = 0; pend = 0; pw0 = 203; pw1 = 109;
    cue_set_timing(203, 109);           // reading: IDIV_ROUND(813 * 16, 64), IDIV_ROUND(435 * 16, 64)
    int r = read_cue_data();
    pbyte(0, 1);
    ptab = 0;
    cw_img = si; cw_len = sl; pos = sp; size = ss; eof = se; ncue = sn; bit0_cw = s0; bit1_cw = s1; bit_av_pw = sa;
    return !r ? 0 : pn > cap ? -1 : (int)pn;
}
