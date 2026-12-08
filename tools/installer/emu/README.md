# INSTALL.NEX in JNext 1.5.0 (headless)

Build: `make -C tools/installer nex TEST=1` -> build/INSTALL.NEX.
Run (card read-only, NEX served by the esxDOS stand-in from its own directory):

    mkdir -p /tmp/inst1 && cp tools/installer/build/INSTALL.NEX /tmp/inst1/ && cd /tmp/inst1
    QT_QPA_PLATFORM=offscreen jnext --headless --sdcard ~/.jnext/sdcard/jnext-sdcard.img \
      --sdcard-readonly --load INSTALL.NEX --esxdos-stub \
      --delayed-screenshot s1.png --delayed-screenshot-frames 600 --delayed-automatic-exit-frames 610

~8 s per run. Screens:
- shots/01-welcome.png: screen 1 "D32Next 1.2 installer", ENTER start / BREAK quit. OK.

Scripted walk: `tools/installer/emu/run.sh SCENARIO.TST KEY...` (see header of run.sh; shots in $OUT, default
/tmp/inst-run). jnext keeps only one delayed screenshot per run, so each shot is its own run.
