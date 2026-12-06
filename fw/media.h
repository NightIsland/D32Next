// media.h - media manager: disk images on drives 1-4, a tape, a cartridge,
// a tape being recorded (M5f);
// images live whole in SRAM (region map in media.c and docs/BOARD.md), the
// core reads/writes them there (dragon_core mr_* registers); disk writes go
// back to the image file on the SD card (write-back), the last mounts are
// kept in the settings file (ROM_DIR d32next.cfg; read at start-up from
// the copy the Next firmware preloads into SRAM page 15, main.c).
#pragma once
#include <stdint.h>

enum { M_DRV1, M_DRV2, M_DRV3, M_DRV4, M_TAPE, M_CART, M_REC, M_SLOTS };

struct mslot {
    char path[128];         // "<vol>:/SFN/SFN" (opens the file), "" = empty
    char name[32];          // long name, shown in the menu
    uint32_t size;
    uint16_t hsize;         // JVC header bytes (size % 128, as the core takes it)
    uint8_t ro;             // never written back (read-only file / VDK flag)
};
// helper buffers in SRAM page 14 (M5h; the config block is its first 256 B)
#define SLOT_MSLOT  0x038100u          // the media slots (tapefast, 1 Dec: out of the helper's BRAM), < 1792 B
#define mslot ((struct mslot *)(SRAM + SLOT_MSLOT))   // (cleared by main() at start-up)
#define SLOT_TCTR   0x0387F0u          // snap2: the tape counter text (the overlay writes it, menu.c shows it), 16 B
#define SLOT_HBUF   0x038800u          // media transfer buffer, 2 KiB
#define HBUF_SIZE   2048u
#define SLOT_ENTS   0x039000u          // menu entry list (menu.c), < 7 KiB
#define SLOT_CFGT   SLOT_ENTS          // at start-up: the settings text (main.c -> media_init)
#define CFG_MAX     4096
extern const char *media_msg;          // result of the last mount/eject (for the menu)
extern const char *cfg_err;            // "" or the failed settings save (shown on the menu)

void media_init(int pass);             // settings file: 0 the machine ROMs (starts the core), 1 remount the media
int  media_mount(int s, const char *path, const char *name, int save);   // 0 = ok
void media_eject(int s, int save);
void media_rewind(void);
void media_poll(void);                 // write-back, deferred tape insertion, reboot
// create a blank disk (VDK, all data 0) "<other>:/<name>.VDK" and mount it on drive d;
// d = M_REC: an empty "<other>:/<name>.CAS", recorded to
int  media_new(int d, const char *name, int tracks, int sides);   // 0 = ok

// machine ROMs (M5d): files chosen in the settings file (rom=, dos=; dos=none:
// no DOS; Dragon 64: d64rom1=, d64rom2=; blank: not chosen yet); see media.c "Machine ROMs"
// M7: the CoCo bitstream uses 0:/machines/coco/ (BASIC = ext= Extended Colour
// BASIC 8K at $8000 + rom= Colour BASIC 8K at $A000, dos= the RS-DOS ROM)
// romsimp: the family folder is on C: (volume 0, the boot card; board_cfg.h);
// other: D: once the menu has mounted it, else C: (menu start, new disks/tapes)
extern char rom_dir[24];               // "0:/machines/dragon/" or .../coco/ (also the fb builds)
extern uint8_t other;
#define ROM_DIR rom_dir
// a ROM setting: a file name in ROM_DIR, "/SFN/SFN" elsewhere on C:, "1:/SFN/SFN" on D:
// (only chosen on the ROM page)
#define ROMN 40                        // "1:/" + two 8.3 folders + an 8.3 name
char *basename_(const char *n);        // the file name of a ROM setting (after the last '/'; "-" if blank)
extern char rom_name[ROMN], dos_name[ROMN], ext_name[ROMN], d64_name[2][ROMN];   // d64_name: settings d64rom1=, d64rom2= (romsel)
extern uint8_t turbo;                  // CPU turbo 0..4 (settings turbo=, HW_TURBO; M10.2)
extern char scratch[176];              // shared scratch: media_init's line, then menu.c's path (see media.c)
extern uint8_t becker;                 // Becker port off / Pi 0/1 (settings becker=, HW_BECKER; P1)
extern uint8_t fastdisk;               // fast media 0/1 (settings fastdisk=, HW_TURBO bit 3; M10.3)
extern uint8_t fasttape;               // fast tape loading 0/1 (settings fasttape=, media reg 0x020; tapefast)
extern uint8_t fastfp, fp_new;         // M10.4: the patched BASIC page is set up (FASTFP valid); make it (main.c)
extern uint32_t fp_crc;                // the BASIC ROM CRC it is for
void tape_fast(void);                  // set the core's fast tape registers (ROM CRC, the tape's leader, fasttape)
extern uint8_t mmu;                    // i-MMU-nity 0 none, 1 512K, 2 2 MB (settings mmu=, HW_MMU; M9.2)
#define M_DRIVES (mmu == 2 ? 1 : mmu ? 3 : 4)   // drives whose SRAM slot is clear of the MMU RAM
extern uint8_t art_mode;               // artefact colours (CoCo; settings artefact=, HW_VIDEO)
extern uint8_t machine64;              // settings machine=d64: Dragon 64 (M6; ROMs d64_1.rom + d64_2.rom)
extern char rom_msg[48];               // ROM status (base names) for the menu ("" = all well)
extern uint8_t rom_err;                // no usable BASIC ROM (rom_msg says which file)
int  rom_known(uint32_t crc, int kind); // a known-good image: CRC-32; 0 D32 BASIC, 1 D64 IC17, 2 D64 IC18, 3 DOS
void media_save(void);                 // write the settings file (M7: exported for the menu)
int  media_roms(int force);            // load the chosen ROMs; restart the Dragon if they changed (or force)
uint32_t crc32(uint32_t c, const volatile uint8_t *p, uint32_t n);   // zlib CRC-32: state c (~0 at the start) over n bytes
