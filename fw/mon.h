// mon.h - the CPU debug monitor overlay (M11): ABI between the resident
// helper firmware (BRAM) and d32mon.bin, which runs in place from SRAM
// (docs/investigations/debug-monitor.md section 2.1).  The resident loads
// the file at start-up (main.c) and calls hdr->entry with its API table; the
// overlay links nothing of the resident's (so LTO can do as it likes there).
#pragma once
#include <stdint.h>
#include "blockdev.h"

#define MON_BASE  0x112000u                 // SRAM byte address: pages 68-71 (media.c map; snap2:
#define MON_MAX   0xE000u                   //   0x112000 from 0x114000), 56 KiB: code, data, bss
#define MON_MAGIC 0x4d32334du               // "M32M"

struct mon_api {
    int      (*bd_open)(const char *path, int mode);
    int      (*bd_read)(int h, uint32_t ofs, void *buf, uint32_t n);
    int      (*bd_write)(int h, uint32_t ofs, const void *buf, uint32_t n);
    uint32_t (*bd_size)(int h);
    int      (*bd_close)(int h);
    void     (*media_poll)(void);           // write-back etc., while the monitor runs
    void     (*menu_show)(void);            // F11 inside the monitor: the media menu
    void     (*menu_key)(int k);
    int      (*key_ev)(uint32_t ev);        // a HW_KBD event -> menu key (K_*), for the media menu
    void     (*con_puts)(const char *s);
    // snapshots (snap2): the media manager (media.h) and blockdev.h's listing
    int      (*bd_list)(const char *dir, bd_list_cb cb, void *ctx);
    void     (*media_init)(int pass);
    int      (*media_mount)(int s, const char *path, const char *name, int save);
    void     (*media_eject)(int s, int save);
    void     (*media_rewind)(void);
    void     (*media_save)(void);
    int      (*media_roms)(int force);
    uint32_t (*crc32)(uint32_t c, const volatile uint8_t *p, uint32_t n);   // zlib CRC-32 state c (~0 to start)
    const char **media_msg;
    uint8_t  *fastfp, *fp_new;
    uint32_t *fp_crc;
    uint8_t  coco, ntsc;                    // CoCo bitstream; NTSC frames (262 lines)
    int      (*bd_mkdir)(const char *path); // snap3: 0 = created or already there, else an error
    uint8_t  *other;                        // room (newmedia.c): media.h other, the card new images go to
    const char **cfg_err;                   // room: media.h cfg_err, the failed settings save
};

struct mon_hdr {
    uint32_t magic, id, end;                // id = BUILD_ID of both images; end = SRAM end of .bss + .noinit
    void (*entry)(const struct mon_api *api);   // returns when the user resumes the machine (go)
    // M10.4 (fastfp, 5 Dec): the fast FP multiply patcher lives here, outside the
    // resident's BRAM: page 19 from DIR fastfp.pat for the BASIC ROM CRC crc;
    // returns the value for FASTFP (media register 0x021), 0 = no patch
    // snap2: wr 0 only checks that the patch has a section for crc (nothing written)
    uint32_t (*fastfp)(const struct mon_api *api, uint32_t crc, const char *dir, int wr);
    // snapshots (snap2, snap.c): op = MENU [4:3] (F6 / F5: quick load / save, snaps/quick; snap3),
    // 1 the Snapshots page (from the media menu), 0 the tape counter (SLOT_TCTR)
    void (*snap)(const struct mon_api *api, int op);
    void (*test)(const struct mon_api *api, uint32_t bits);   // testbench requests (HW_TEST [1:0])
    // room (newmedia.c): the media menu's New disk (kind 1) / New tape (2) form and the image it makes;
    // returns the main screen row to select (media_msg: the status) or -1 (nothing made; menu closed or not)
    int (*newmedia)(const struct mon_api *api, int kind);
};
#ifdef MON_OVERLAY
// overlay-internal (mon.c, snap.c, newmedia.c): the header's functions, the 40/80-column OSD text,
// keys (ASCII or KY_*), keys held
void snap(const struct mon_api *api, int op);
void test(const struct mon_api *api, uint32_t bits);
int newmedia(const struct mon_api *api, int kind);
uint32_t fp_patch(const struct mon_api *api, uint32_t crc, const char *dir, int wr);
enum { KY_RET = 13, KY_BS = 8, KY_TAB = 9, KY_ESC = 27, KY_UP = 0x80, KY_DN, KY_LF, KY_RT, KY_PGUP, KY_PGDN };
void text(int x, int y, int w, const char *s, uint8_t a);
void cls(uint8_t a);
int  key(void);
int  any_held(void);
extern char __bss_start[], __bss_end[], __ovl_end[];
#endif

extern struct mon_api mon_api;              // main.c (the resident)
extern int mon_ok;
#define MON_HDR ((const struct mon_hdr *)(SRAM + MON_BASE))
