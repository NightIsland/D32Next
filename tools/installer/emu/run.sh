#!/bin/sh
# run.sh SCENARIO KEY... : run INSTALL.NEX (TEST build) in JNext; SCENARIO = INSTALL.TST file ("-" = none).
# jnext keeps only ONE delayed screenshot per run, so this does N+1 runs (~8 s each): shot NN.png is taken
# 30 frames after key NN (00 = before any key). Keys are jnext names: ENTER, SPACE, UP, DOWN, 1-9,
# caps+space = BREAK, caps+0 = DELETE; key k is pressed at frame 600+60*(k-1).
# OUT defaults to /tmp/inst-run. Card is read-only; the original is never written.
set -e
sc=${1:?scenario}; shift
here=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-/tmp/inst-run}
rm -rf "${OUT:?}"; mkdir -p "$OUT/w"
cp "$here/../build/INSTALL.NEX" "$OUT/w/"
[ "$sc" = - ] || cp "$sc" "$OUT/w/INSTALL.TST"
cd "$OUT/w"
for n in $(seq 0 $#); do
  nn=$(printf %02d $n); f=600; i=0; keys=""
  for k in "$@"; do
    i=$((i+1)); [ $i -gt $n ] && break
    keys="$keys --delayed-keypress-frames $f $k"; f=$((f+60))
  done
  [ $n = 0 ] && f=590 || f=$((f-30))
  QT_QPA_PLATFORM=offscreen timeout 600 jnext --headless --sdcard "$HOME/.jnext/sdcard/jnext-sdcard.img" \
    --sdcard-readonly --load INSTALL.NEX --esxdos-stub $keys --delayed-screenshot "$OUT/$nn.png" \
    --delayed-screenshot-frames $f --delayed-automatic-exit-frames $((f+10)) >"$OUT/log$nn.txt" 2>&1
done
ls "$OUT"/*.png
