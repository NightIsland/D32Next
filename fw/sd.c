// sd.c - SD card block driver over the helper's SPI master (both slots share
// SCLK/MOSI/MISO; one CS each).  Commands: CMD0, CMD8, CMD55+ACMD41, CMD58,
// CMD16, CMD17, CMD24.  CRCs are sent only where SPI mode needs them (CMD0,
// CMD8); data CRCs are dummies.  Block addressing for SDHC, byte for SDSC.
#include "sd.h"
#include "hw.h"
#include "board_cfg.h"
#include "console.h"

static uint8_t sd_type[2];          // 0 none, 1 SDSC, 2 SDHC (block address)
static uint8_t cur_div = SD_DIV_SLOW;

// hold_t0 (main.c): the core waits for media_roms since then; a card that is
// slow (or hangs) must not keep it waiting longer than HOLD_CAP: start it with
// the firmware's ROMs (media_roms then reloads if the choice differs)
uint32_t hold_t0;
static uint8_t xfer(uint8_t b)
{
    if (hold_t0 && HW_TIMER - hold_t0 > HOLD_CAP) { HW_ROM = 1; hold_t0 = 0; con_puts("rom: card slow, core started\n"); }
    HW_SPI = b;
    return (uint8_t)HW_SPI;
}

static void select(int cs) { HW_SPICTL = (cur_div << 8) | (cs < 0 ? 0 : 1u << cs); }

static int wait_ready(uint32_t ms)
{
    uint32_t t0 = HW_TIMER;
    do { if (xfer(0xff) == 0xff) return 0; } while (HW_TIMER - t0 < ms * (TIMER_HZ / 1000));
    return -1;
}

static void deselect(void) { select(-1); xfer(0xff); }

// send a command (selects cs first); returns R1, 0xff on timeout
static uint8_t cmd(int cs, uint8_t c, uint32_t arg)
{
    if (c & 0x80) {                                   // ACMD: CMD55 first
        uint8_t r = cmd(cs, 55, 0);
        if (r > 1) return r;
        c &= 0x7f;
    }
    deselect();
    select(cs);
    xfer(0xff);
    if (c != 0 && wait_ready(500)) return 0xff;
    xfer(0x40 | c);
    xfer(arg >> 24); xfer(arg >> 16); xfer(arg >> 8); xfer(arg);
    xfer(c == 0 ? 0x95 : c == 8 ? 0x87 : 0x01);
    uint8_t r;
    for (int i = 0; i < 10; i++) if (!((r = xfer(0xff)) & 0x80)) return r;
    return 0xff;
}

int sd_init(int cs)
{
    uint8_t ocr[4];
    sd_type[cs] = 0;
    cur_div = SD_DIV_SLOW;
    select(-1);
    for (int i = 0; i < 10; i++) xfer(0xff);          // >= 74 clocks with CS high
    int r = 0xff;
    for (int i = 0; i < 5 && r != 1; i++) r = cmd(cs, 0, 0);
    int t = 0;
    if (r == 1) {
        int v2 = 0;
        if (cmd(cs, 8, 0x1aa) == 1) {                 // v2: R7 echoes 0x1AA
            for (int i = 0; i < 4; i++) ocr[i] = xfer(0xff);
            if (ocr[2] != 0x01 || ocr[3] != 0xaa) goto out;
            v2 = 1;
        }
        uint32_t t0 = HW_TIMER;
        while ((r = cmd(cs, 0x80 | 41, v2 ? 0x40000000u : 0)) == 1)
            if (HW_TIMER - t0 > TIMER_HZ) goto out;   // 1 s
        if (r) goto out;
        t = 1;
        if (v2 && cmd(cs, 58, 0) == 0) {
            for (int i = 0; i < 4; i++) ocr[i] = xfer(0xff);
            if (ocr[0] & 0x40) t = 2;                 // CCS
        }
        if (t == 1 && cmd(cs, 16, 512)) t = 0;
    }
out:
    deselect();
    sd_type[cs] = t;
    cur_div = SD_DIV_FAST;
    return t ? 0 : -1;
}

int sd_ready(int cs) { return sd_type[cs] != 0; }

int sd_read(int cs, uint32_t lba, uint8_t *buf, uint32_t n)
{
    if (!sd_type[cs]) return -1;
    for (; n; n--, lba++) {
        if (cmd(cs, 17, sd_type[cs] == 2 ? lba : lba << 9)) goto err;
        uint32_t t0 = HW_TIMER;
        uint8_t tok;
        while ((tok = xfer(0xff)) == 0xff)
            if (HW_TIMER - t0 > TIMER_HZ / 5) goto err;
        if (tok != 0xfe) goto err;
        for (int i = 0; i < 512; i++) *buf++ = xfer(0xff);
        xfer(0xff); xfer(0xff);                       // CRC
    }
    deselect();
    return 0;
err:
    deselect();
    return -1;
}

int sd_write(int cs, uint32_t lba, const uint8_t *buf, uint32_t n)
{
    if (!sd_type[cs]) return -1;
    for (; n; n--, lba++) {
        if (cmd(cs, 24, sd_type[cs] == 2 ? lba : lba << 9)) goto err;
        xfer(0xff);
        xfer(0xfe);
        for (int i = 0; i < 512; i++) xfer(*buf++);
        xfer(0xff); xfer(0xff);                       // CRC (ignored)
        if ((xfer(0xff) & 0x1f) != 0x05) goto err;    // data accepted
        if (wait_ready(500)) goto err;                // programming
    }
    deselect();
    return 0;
err:
    deselect();
    return -1;
}

int sd_sync(int cs)
{
    if (!sd_type[cs]) return -1;
    select(cs);
    int r = wait_ready(500);
    deselect();
    return r;
}
