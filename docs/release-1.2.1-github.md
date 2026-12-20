# D32Next 1.2.1

The cores are the same as in 1.2. Core files now carry their version (1.02.01)
for Next firmware (TBBLUE.FW) 1.48 and later, and the installer no longer asks
for a repair when a flashed core's `core3.bit` is missing. If you have 1.2,
use the new `INSTALL.NEX` with the 1.2.1 zips to update.

## Installing

1. Download the Dragon zip, the CoCo zip or both, and `INSTALL.NEX`. Do not
   unzip the zips.
2. Put them in one folder on either SD card of the Next.
3. On the Next, open the Browser and start `INSTALL.NEX`.
4. Follow the screens. At the end it tells you to open the Cores menu and
   choose Dragon 32/64 or Tandy CoCo 1/2.

Needs a KS3, System/Next 26.11 firmware and NextZXOS 2.07 or later.

## Files

* `D32Next-1.2.1-Dragon.zip`: the Dragon 32/64 core, guide and `FIXCAS.DOT`.
* `D32Next-1.2.1-CoCo.zip`: the Tandy CoCo 1/2 core, guide and `FIXCAS.DOT`.
* `INSTALL.NEX`: the installer. It goes beside the zips, not inside them.
* `D32Next-1.2.1-src.zip`: the source code (GPLv3), with the Vivado build steps.

**No ROMs are included.** You need your own Dragon or CoCo ROM files: put
them (or a zip of them) beside `INSTALL.NEX` and the installer sets them up,
or choose them with its file chooser.

## Credits

By Claude Opus and Ian Wellock. Reference: XRoar by Ciaran Anscomb. Beta
testing: James Williams, Julian Brown, Steve Payne and Tim Gilberts. Thanks to Marco Kühnel (EISENSEIL).
Also includes Greg Miller's 6809 core, the official ZX Next board files,
PicoRV32 and ChaN's FatFs; see `RELEASE-NOTES.md`. GPLv3.
