# D32Next 1.2

Released 12 December 2026.

D32Next is a Dragon 32/64 and Tandy CoCo 1/2 core for the ZX Spectrum Next
KS3, checked cycle by cycle against the XRoar emulator. Version 1.2 follows
1.0 and adds an installer, snapshots, fast tape loading and fixes found by
testers. Full notes: `RELEASE-NOTES.md` in the zips.

## What's new since 1.0

* New installer, `INSTALL.NEX`: checks first, asks only what it must,
  installs to `C:/machines`, finds your ROM files (or lets you choose them),
  and BREAK puts the old core back.
* Snapshots: save the whole machine and carry on later; quick save and load
  (F5 / F6), undo last load, saving works with the tape motor on.
* Fast tape loading (optional), also on the Dragon 64 in 64K mode.
* Fast floating-point multiply above 1x turbo (about 1.6 times faster BASIC).
* A reset no longer upsets HDMI or VGA monitors.
* The boot card is found automatically on Nexts where it sits on the other
  SD slot (Next core 3.02.04).
* A clearer ROM page, menus that name the Next's own keys, and a message
  when the settings could not be saved.
* The fallback HDMI cores are no longer included.

## Installing

1. Download the Dragon zip, the CoCo zip or both, and `INSTALL.NEX`. Do not
   unzip the zips.
2. Put them in one folder on either SD card of the Next.
3. On the Next, open the Browser and start `INSTALL.NEX`.
4. Follow the screens. At the end it tells you to open the Cores menu and
   choose Dragon 32/64 or Tandy CoCo 1/2.

Needs a KS3, System/Next 26.11 firmware and NextZXOS 2.07 or later.

## Files

* `D32Next-1.2-Dragon.zip`: the Dragon 32/64 core, guide and `FIXCAS.DOT`
  (a tape fixer).
* `D32Next-1.2-CoCo.zip`: the Tandy CoCo 1/2 core, guide and `FIXCAS.DOT`.
* `INSTALL.NEX`: the installer. It goes beside the zips, not inside them.
* `D32Next-1.2-src.zip`: the source code (GPLv3), with the Vivado build steps.

**No ROMs are included.** You need your own Dragon or CoCo ROM files: put
them (or a zip of them) beside `INSTALL.NEX` and the installer sets them up,
or choose them with its file chooser.

## Credits

By Claude Opus and Ian Wellock. Reference: XRoar by Ciaran Anscomb. Beta
testing: James Williams, Julian Brown, Steve Payne and Tim Gilberts. Thanks to Marco Kühnel (EISENSEIL).
Also includes Greg Miller's 6809 core, the official ZX Next board files,
PicoRV32 and ChaN's FatFs; see `RELEASE-NOTES.md`. GPLv3.
