# System/Next 26.11 distribution: what it changes for D32Next (6 Nov 2026)

Sources: the user's copy of sn-complete-26.11 (Mac: D32Next/Resources/),
the strings in its TBBLUE.FW (dated 5 Nov), machines/ql*/, docs/extracores/,
src/firmware/; specnext.com/latestdistro and /multicore. The src/firmware
shipped in the distro is older than the binary: it still loads only
core.bit and allows extra cores on issue 2 only. So the new behaviour below
comes from the TBBLUE.FW binary and the QL core folders, and needs
confirming on a KS3 running 26.11.

## Findings

1. **The bitstream file name depends on the board.** TBBLUE.FW maps
   "ZX Next Issue 2" and "Issue 3" to `core.bit`, "Issue 4" to `core2.bit`
   and "Issue 5" to `core3.bit`. It checks the part in the .bit header
   (7a15tcsg324 / 7a35tcsg324) and refuses a core for another board ("This
   core is for another board"). The QL core ships core.bit (KS1), core2.bit
   and core3.bit.
   → **Done (6 Nov):** package.sh writes `core3.bit`, plus `core.bit` for
   older firmware. `core2.bit` is gone: it was our 35T bitstream offered to
   issue 4 (A15T) boards.
2. **New core.cfg keys:**
   - `maker=`, `year=`, `copyright=`, `licence=`, `author=`: details for
     the core browser.
   - `splash=` (off, or an image), `splashsound=off`, `splashtime=`, with
     `core.nxi` / `splash.nxi` images.
   - `filetypes=` with `userfile=`.
   - `resource=`, `config=` and `userfile=` are unchanged.

   Separately, `roms.inf` holds per-core ROM lists for the firmware's
   "Select ROM slot", with `name=`, `need=yes`, `with=`, `slots=`, `parts=`
   and `about=`.
   → **Done:** maker/year/licence added to both core.cfg files. Still open:
   `author=` (the user's choice), a `core.nxi` splash, and checking whether
   the `config=` block layout is unchanged on hardware.
3. **The HDMI and VGA builds of the Next core are separate cores** (slot 1
   HDMI, slot 2 VGA; "NEXTVGA") to make flash space on KS1. Extra cores still
   go in slots 8+. Our core keeps both outputs in one bitstream: no change.
4. **The QL FAT32 driver calls the internal card C: and the external D:.**
   Our helper uses FatFs volumes 0/1, labelled "Internal"/"External" in the
   menu (fw/board_cfg.h). Option for v1.0: label them "C: Internal" and
   "D: External" to match the distro's convention.
5. **SRAM:** the firmware still uses pages 16, 18 and 21 while loading.
   Ours are 12-15 (resource/config), with the helper overlay at page 69+, so
   there is no clash.
6. **Video timing** still comes from config.ini (`timing=`, `50_60hz=`,
   `scandoubler=`) into the config block. Check on hardware that bytes 0-6
   are unchanged.

## To check on the first KS3 with 26.11
- The core lists and flashes from machines/dragon and machines/coco
  (core3.bit), and the core browser shows maker/year/licence.
- The config block bytes 0-6 match the config.ini settings.
- Leaving the core and reset behave as before.
