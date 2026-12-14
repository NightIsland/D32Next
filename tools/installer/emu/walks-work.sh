#!/bin/sh
# walks-work.sh [PATTERN] : the JNext walks of screens 4 and 5 (shots 24-work-*, 25-summary-* in emu/shots; the work stage really writes to the stub's C:).
# Needs: `make -C tools/installer nex TEST=1`, test zips in /home/claude/inst-pkg, fixtures (`sh emu/fixtures.sh /tmp/fx`), the ROM set.
# Each walk: a fresh copy of the card folder (run.sh WRITABLE=1), then checkc.py on what it left.  Inflating takes ~7 min per core at 28 MHz.
here=$(cd "$(dirname "$0")" && pwd); cd "$here"
pat=${1:-}
ZD=/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip; ZC=/home/claude/inst-pkg/D32Next-1.2-test-CoCo.zip
FX=${FX:-/tmp/fx}; mkdir -p shots out    # out/: the runs' folders (git ignores it); log: out/walks-work.log
# user files beside a 1.1 Dragon core: they must survive the update
rm -rf $FX/inst-11-user; cp -r $FX/inst-11-none $FX/inst-11-user; u=$FX/inst-11-user/machines/dragon
mkdir -p $u/carts $u/disks; echo mine >$u/carts/MINE.ROM; echo mine >$u/disks/MINE.DSK; echo old >$u/CORE3.BIT; echo "rom=mine.rom" >$u/d32next.cfg
# w NAME SCENARIO ZIPS INSTALLED ROMS F0 LAST KEY... ; INSTALLED = inst-<d>-<c> or -, ROMS = rom-<set> or -; LAST = frames after the last key
w() {
    n=$1; sc=$2; z=$3; i=$4; r=$5; f0=$6; last=$7; shift 7
    case $n in *$pat*) ;; *) return ;; esac
    x="$z"; [ "$i" = - ] || x="$x $FX/$i/machines"; [ "$r" = - ] || x="$x $FX/$r/*"
    WRITABLE=1 EXTRA="$x" F0=$f0 LAST=$last MID=${MID:-2500} TMO=2400 OUT=$here/out/$n sh run.sh "$sc" "$@" >/dev/null 2>&1 || echo "FAILED $n"
    for p in $here/out/$n/*.png; do cp "$p" "shots/$n-$(basename "$p")"; done
    echo "== $n"; python3 -I checkc.py $here/out/$n/w
}
R=scen/real.tst; N=scen/nomenu.tst; B="$ZD $ZC"; F=6000
# a complete install with its ROMs set (nothing to do: screen 2n), and one whose ROM files are found beside INSTALL.NEX but not set (ROMs only)
rm -rf $FX/inst-done; cp -r $FX/inst-same-same $FX/inst-done
for c in dragon coco; do cp $FX/rom-all/* $FX/inst-done/machines/$c/; done
printf 'machine=d32\nrom=d32.rom\ndos=ddos10.rom\n' >$FX/inst-done/machines/dragon/d32next.cfg
printf 'machine=coco\nrom=bas13.rom\next=extbas11.rom\ndos=disk11.rom\n' >$FX/inst-done/machines/coco/d32next.cfg
w 25-nothing         $R "$B" inst-done -         $F 300 enter enter
w 24-work-romsonly   $R "$B" inst-same-same rom-all $F 1500 enter enter 3
w 24-work-break-yes  $N "$ZD" inst-none-none rom-all $F 600 enter enter BREAK 1
w 24-work-fail       scen/failat.tst "$ZD" inst-none-none rom-all $F 6000 enter enter
w 24-work-fail-undo  scen/failall.tst "$ZD" inst-none-none rom-all $F 6000 enter enter
w 24-work-new-dragon $N "$ZD" inst-none-none rom-all $F 40000 enter enter
w 24-work-update     $R "$B" inst-11-user rom-all $F 40000 enter enter 1
w 24-work-repair     $R "$B" inst-12-none rom-all $F 40000 enter enter 1
w 24-work-both       $R "$B" inst-none-none rom-all $F 80000 enter enter 3
w 24-work-break-no   $N "$ZD" inst-none-none rom-all $F 40000 enter enter BREAK 2
