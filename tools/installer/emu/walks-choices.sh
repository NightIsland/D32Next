#!/bin/sh
# walks-choices.sh [PATTERN] : the JNext walks of screens 3a-3f (shots 19-22 in emu/shots, which git ignores like every png).
# Needs: `make -C tools/installer nex TEST=1`, the test zips in /home/claude/inst-pkg, fixtures made by `sh emu/fixtures.sh /tmp/fx`.
# Each walk is one run.sh run; only the walks whose name contains PATTERN run.  ~25 s per walk.
here=$(cd "$(dirname "$0")" && pwd); cd "$here"
pat=${1:-}
ZD=/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip; ZC=/home/claude/inst-pkg/D32Next-1.2-test-CoCo.zip
FX=${FX:-/tmp/fx}; mkdir -p shots
# w NAME SCENARIO ZIPS INSTALLED ROMS F0 KEY... ; INSTALLED = inst-<d>-<c> or -, ROMS = rom-<set> or -
w() {
    n=$1; sc=$2; z=$3; i=$4; r=$5; f0=$6; shift 6
    case $n in *$pat*) ;; *) return ;; esac
    x="$z"; [ "$i" = - ] || x="$x $FX/$i/machines"; [ "$r" = - ] || x="$x $FX/$r/*"
    EXTRA="$x" F0=$f0 OUT=/tmp/wk/$n sh run.sh "$sc" "$@" >/dev/null 2>&1 || echo "FAILED $n"
    for p in /tmp/wk/$n/*.png; do cp "$p" "shots/$n-$(basename "$p")"; done
    echo "done $n"
}
R=scen/real.tst; C=scen/cancel.tst; B="$ZD $ZC"; F=6000
# 19: 3a Which core (real C5-C7)
w 19-3a-menu      $R "$B" inst-11-none -        $F enter enter up up
w 19-3a-dragon    $R "$B" inst-11-none rom-all  $F enter enter 1
w 19-3a-coco      $R "$B" inst-11-none rom-all  $F enter enter 2
w 19-3a-both      $R "$B" inst-11-none rom-all  $F enter enter 3
w 19-3a-oneonly   scen/oneonly.tst "$B" - -   $F enter enter
w 19-3a-romsonly  $R "$B" inst-same-none -      7500 enter enter
w 19-3a-nomenu    scen/nomenu.tst "$B" - -      $F enter enter
w 19-3a-delete    $R "$B" inst-11-none -        $F enter enter DELETE
w 19-3a-break     $R "$B" inst-11-none -        $F enter enter BREAK 2 BREAK 1
# 20: 3b Replace a newer version
w 20-3b-dragon    $R "$B" inst-99-none rom-all  $F enter enter 1
w 20-3b-yes       $R "$B" inst-99-none rom-all  $F enter enter 1 1
w 20-3b-no        $R "$B" inst-99-none rom-all  $F enter enter 1 2
w 20-3b-both-no   $R "$B" inst-99-none rom-all  $F enter enter 3 2
w 20-3b-delete    $R "$B" inst-99-none rom-all  $F enter enter 3 DELETE
w 20-3b-single    $R "$ZD" inst-99-none rom-all $F enter enter
w 20-3b-single-no $R "$ZD" inst-99-none rom-all $F enter enter 2
w 20-3b-two       $R "$B" inst-99-99 rom-all    $F enter enter 3 1
w 20-3b-roms      $R "$ZD" inst-99-none -       $F enter enter 1
# 21: 3c Dragon ROM files (Dragon package alone, new install)
w 21-3c-empty     $R "$ZD" - -                  $F enter enter
w 21-3c-d32       $R "$ZD" - -    $F enter enter 1
w 21-3c-d64       $R "$ZD" - -    $F enter enter 2 3
w 21-3c-d64-one   $R "$ZD" - -    $F enter enter 2
w 21-3c-ddos      $R "$ZD" - -    $F enter enter 4
w 21-3c-done      $R "$ZD" - -    $F enter enter 1 4 5
w 21-3c-cancel    $C "$ZD" - -                  $F enter enter 1 5
w 21-3c-found     $R "$ZD" - rom-ddos           $F enter enter
w 21-3c-found-d64 $R "$ZD" - rom-d64            $F enter enter
w 21-3c-found-zip $R "$ZD" - rom-zip              $F enter enter
w 21-3c-delete    $R "$ZD" - -    $F enter enter 1 DELETE
w 21-3c-both      $R "$B" - -     $F enter enter 3 1 5
w 21-3c-from3b    $R "$ZD" inst-99-none - $F enter enter 1 1
# 22: 3d-3f CoCo ROM files (CoCo package alone)
w 22-3d-color     $R "$ZC" - -                  $F enter enter
w 22-3e-ext       $R "$ZC" - -    $F enter enter 1
w 22-3f-disk      $R "$ZC" - -    $F enter enter 1 1
w 22-3f-set       $R "$ZC" - -    $F enter enter 1 1 1
w 22-3e-skip      $R "$ZC" - -    $F enter enter 1 2
w 22-3f-skip      $R "$ZC" - -    $F enter enter 1 1 2
w 22-3-delete     $R "$ZC" - -    $F enter enter 1 1 DELETE DELETE DELETE
w 22-3d-cancel    $C "$ZC" - -                  $F enter enter 1
w 22-3e-found     $R "$ZC" - rom-color          $F enter enter
w 22-3-allfound   $R "$ZC" - rom-coco           $F enter enter
w 22-3-update     $R "$ZC" inst-none-11 rom-color $F enter enter
w 22-3-update-nocolor $R "$ZC" inst-none-11 -   $F enter enter 1
