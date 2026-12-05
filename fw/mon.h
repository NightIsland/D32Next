// mon.h - the CPU debug monitor overlay (M11): ABI between the resident
// helper firmware (BRAM) and d32mon.bin, which runs in place from SRAM
// (docs/investigations/debug-monitor.md section 2.1).  The resident loads
// the file at start-up (main.c) and calls hdr->entry with its API table; the
// overlay links nothing of the resident's (so LTO can do as it likes there).
#pragma once
#include <stdint.h>

#define MON_BASE  0x114000u                 // SRAM byte address: pages 69-71 (media.c map)
#define MON_MAX   0xC000u                   // 48 KiB: code, data, bss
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
    uint8_t  coco, ntsc;                    // CoCo bitstream; NTSC frames (262 lines)
};

struct mon_hdr {
    uint32_t magic, id, end;                // id = BUILD_ID of both images; end = SRAM end of .bss + .noinit
    void (*entry)(const struct mon_api *api);   // returns when the user resumes the machine (go)
    // M10.4 (fastfp, 5 Dec): the fast FP multiply patcher lives here, outside the
    // resident's BRAM: page 19 from DIR fastfp.pat for the BASIC ROM CRC crc;
    // returns the value for FASTFP (media register 0x021), 0 = no patch
    uint32_t (*fastfp)(const struct mon_api *api, uint32_t crc, const char *dir);
};
