#!/bin/sh
# run.sh SCENARIO KEY... : run INSTALL.NEX (TEST build) in JNext with a generated .jds script, one run (~10 s).
# SCENARIO = INSTALL.TST file ("-" = none). KEY = a jnext script key name (enter, down, up, 1-9, caps+0 ...)
# or BREAK / DELETE (the Next's extended keys). Key k is pressed at frame 600+60*(k-1); shot NN.png is taken
# 30 frames after key NN (00 = before any key); LAST.png 150 frames after the last key (late screens).
# OUT defaults to /tmp/inst-run. Card is read-only; the original is never written.
# LAST=N: frames from the last key to LAST.png and the exit (default 90; the work stage needs thousands).
# MID="N ...": also shots N frames after the last key (MIDn.png; the work screen).  TMO=seconds: the run's limit (default 600).
# WRITABLE=1: the guest may change the files in $OUT/w (the stub's C:, a per-run copy: EXTRA files are copied there; the card image is never touched).
set -e
sc=${1:?scenario}; shift
here=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-/tmp/inst-run}
rm -rf "${OUT:?}"; mkdir -p "$OUT/w"
cp "${NEX:-$here/../build/INSTALL.NEX}" "$OUT/w/"
[ -z "$EXTRA" ] || cp -r $EXTRA "$OUT/w/"   # EXTRA="files..." beside INSTALL.NEX (e.g. the test zips)
[ "$sc" = - ] || cp "$sc" "$OUT/w/INSTALL.TST"
j=$OUT/w/run.jds; f=${F0:-600}; n=0   # F0: first key frame (a slow start, e.g. the CRC check, needs more)
echo "on frame $((f-10)) do screenshot \"$OUT/00.png\" end" >$j
for k in "$@"; do
  n=$((n+1)); nn=$(printf %02d $n)
  case $k in
    BREAK) echo "on frame $f do press \"ext:break\" end
on frame $((f+5)) do release \"ext:break\" end" >>$j ;;
    DELETE) echo "on frame $f do press \"ext:delete\" end
on frame $((f+5)) do release \"ext:delete\" end" >>$j ;;
    *) echo "on frame $f do press \"$k\" for 5 end" >>$j ;;
  esac
  echo "on frame $((f+30)) do screenshot \"$OUT/$nn.png\" end" >>$j
  f=$((f+60))
done
for m in $MID; do echo "on frame $((f+m)) do screenshot \"$OUT/MID$m.png\" end" >>$j; done
echo "on frame $((f+${LAST:-90})) do screenshot \"$OUT/LAST.png\" end
on frame $((f+${LAST:-90}+5)) do exit 0 end" >>$j
cd "$OUT/w"
QT_QPA_PLATFORM=offscreen timeout ${TMO:-600} jnext --headless --sdcard "$HOME/.jnext/sdcard/jnext-sdcard.img" \
  --sdcard-readonly --load INSTALL.NEX --esxdos-stub ${WRITABLE:+--esxdos-stub-writable} --script run.jds >"$OUT/log.txt" 2>&1
ls "$OUT"/*.png
