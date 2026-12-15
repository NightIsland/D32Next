#!/bin/sh
# walks-space.sh before|after [PATTERN] : one shot of every distinct screen (shots 26-space-<before|after>-<name>.png in emu/shots).
# The build to shoot is out/<before|after>/INSTALL.NEX (TEST build; `make nex TEST=1`, then copy build/INSTALL.NEX there).
# Stub part: scenario overrides (no real checks), ~3 s a walk.  Real part (REAL=1): real checks, the file chooser and a real
# Dragon install into the stub's writable C: (~10 min); needs the test zips in /home/claude/inst-pkg and `sh emu/fixtures.sh /tmp/fx`.
here=$(cd "$(dirname "$0")" && pwd); cd "$here"
v=${1:?before|after}; pat=${2:-}
mkdir -p shots out/sp
# s NAME "SCENARIO LINES" "IDX:label ..." KEY... : keys as run.sh; IDX 00 = before any key, LAST = at the end
s() {
    n=$1; sc=$2; k=$3; shift 3
    case $n in *$pat*) ;; *) return ;; esac
    printf '%s\n' $sc >out/sp/$n.tst
    NEX=$here/out/$v/INSTALL.NEX OUT=$here/out/sp/$n sh run.sh out/sp/$n.tst "$@" >/dev/null 2>&1 || echo "FAILED $n"
    for p in $k; do cp "out/sp/$n/${p%%:*}.png" "shots/26-space-$v-${p##*:}.png"; done
}
B="os=1 m=1 j=0 d=0 c=0 di=0 ci=0 sp=0"
s both   "$B roms=034"       "00:1-intro 01:2-checks 02:3a-which 03:3e-ext"  enter enter 3
s quit   "$B roms=034"       "02:quit-ask"                                   enter BREAK
s dragon "$B c=1 roms=13"    "00:1-intro-one 01:2-checks-one 02:3c-partly"   enter enter
s dragon3 "$B c=1 roms="     "01:2-checks-none 02:3c-empty"                  enter enter
s coco   "$B d=1 roms="      "02:3d-color"                                   enter enter
s coco2  "$B d=1 roms=45"    "02:3f-disk"                                    enter enter
s stopos "os=0 m=1 j=0 d=0 c=0 di=0 ci=0 sp=0" "01:2s-os"                    enter
s stopm  "os=1 m=0 j=0 d=0 c=0 di=0 ci=0 sp=0" "01:2s-machines"              enter
s stopj  "os=1 m=1 j=3 d=0 c=0 di=0 ci=0 sp=0" "01:2s-undo"                  enter
s stopp  "os=1 m=1 j=0 d=1 c=1 di=0 ci=0 sp=0" "01:2s-nopkg"                 enter
s stopd  "os=1 m=1 j=0 d=2 c=3 di=0 ci=0 sp=0" "01:2s-damaged"               enter
s stops  "$B sp=3 roms=034"  "01:2s-space"                                   enter
s nobody "$B sp=1 roms=034"  "01:2-checks-nospace"                           enter
s fail   "$B roms=034 failat=3" "04:5-notfinished"                           enter enter 3 2
[ -n "$REAL" ] || exit 0
# real part: r NAME SCENARIO ZIPS EXTRA-DIRS F0 LAST "IDX:label ..." KEY...   (real checks; WRITABLE: the work stage really installs)  (the stub has no D:, so the chooser has no "Switch to D:" item and the numbers are one less than in walks-chooser.sh)
ZD=/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip; ZC=/home/claude/inst-pkg/D32Next-1.2-test-CoCo.zip; FX=${FX:-/tmp/fx}; F=6000
r() {
    n=$1; sc=$2; x=$3; f0=$4; last=$5; k=$6; shift 6
    case $n in *$pat*) ;; *) return ;; esac
    NEX=$here/out/$v/INSTALL.NEX WRITABLE=1 EXTRA="$x" F0=$f0 LAST=$last MID=${MID:-2500} TMO=2400 OUT=$here/out/sp/$n sh run.sh "$sc" "$@" >/dev/null 2>&1 || echo "FAILED $n"
    for p in $k; do cp "out/sp/$n/${p%%:*}.png" "shots/26-space-$v-${p##*:}.png"; done
}
r chooser   scen/real.tst "$ZD $FX/ch-tree/*" $F 90 "03:ch-list 04:ch-folder 05:ch-unknown" enter enter 1 4 3
r chsize    scen/real.tst "$ZD $FX/ch-tree/*" $F 90 "05:ch-size" enter enter 1 4 4
r chnozip   scen/real.tst "$ZD $FX/ch-tree/*" $F 90 "05:ch-nozip" enter enter 1 4 5
r chquit    scen/real.tst "$ZD $FX/ch-tree/*" $F 90 "04:ch-quit" enter enter 1 BREAK
r work      scen/nomenu.tst "$ZD $FX/inst-none-none/machines $FX/rom-all/*" $F 40000 "MID2500:4-work LAST:5-done" enter enter
# installed versions as real files (VERSION.TXT 1.1 / 9.9): the version text on screens 2, 3a, 3b; a complete install: screen 2n
r update    scen/real.tst "$ZD $ZC $FX/inst-11-11/machines $FX/rom-all/*" $F 90 "01:2-checks-update 02:3a-update" enter enter
r newer     scen/real.tst "$ZD $ZC $FX/inst-99-none/machines $FX/rom-all/*" $F 90 "01:2-checks-newer 02:3a-newer 03:3b-newer" enter enter 1
rm -rf $FX/inst-done; cp -r $FX/inst-same-same $FX/inst-done
for c in dragon coco; do cp $FX/rom-all/* $FX/inst-done/machines/$c/; done
printf 'machine=d32\nrom=d32.rom\ndos=ddos10.rom\n' >$FX/inst-done/machines/dragon/d32next.cfg
printf 'machine=coco\nrom=bas13.rom\next=extbas11.rom\ndos=disk11.rom\n' >$FX/inst-done/machines/coco/d32next.cfg
r nothing   scen/real.tst "$ZD $ZC $FX/inst-done/machines" $F 90 "02:2n-nothing" enter enter
