#!/bin/sh
# walks-chooser.sh [PATTERN] : the JNext walks of the file chooser (shots 23-chooser-*.png in emu/shots, which git ignores).
# Needs: `make -C tools/installer nex TEST=1`, the test zips in /home/claude/inst-pkg, `sh emu/fixtures.sh /tmp/fx` (ch-tree).
# The chooser opens in the folder INSTALL.NEX is in: the stub's folder holds the zips and ch-tree's folders
# (FOLDERAA MANY ROMS SWAP, then the zip), so the first items are: 1 Switch to D:, 2 Use this folder, 3 FOLDERAA/, 4 MANY/, 5 ROMS/, 6 SWAP/.
# The stub serves one host folder as C: and as D: (the same files); its names are 8.3 short names.
here=$(cd "$(dirname "$0")" && pwd); cd "$here"
pat=${1:-}
ZD=/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip; ZC=/home/claude/inst-pkg/D32Next-1.2-test-CoCo.zip
FX=${FX:-/tmp/fx}; mkdir -p shots
# w NAME ZIP F0 KEY... : the Dragon (or CoCo) package alone, no ROMs found, real checks, then the keys
w() {
    n=$1; z=$2; f0=$3; shift 3
    case $n in *$pat*) ;; *) return ;; esac
    EXTRA="$z $FX/ch-tree/*" F0=$f0 OUT=/tmp/wk/$n sh run.sh scen/real.tst "$@" >/dev/null 2>&1 || echo "FAILED $n"
    for p in /tmp/wk/$n/*.png; do cp "$p" "shots/$n-$(basename "$p")"; done
    echo "done $n"
}
F=6000
w 23-chooser-list       $ZD $F enter enter 1
w 23-chooser-folder     $ZD $F enter enter 1 5 DELETE DELETE DELETE
w 23-chooser-choose     $ZD $F enter enter 1 5 8
w 23-chooser-zip        $ZD $F enter enter 2 5 6
w 23-chooser-usefolder  $ZD $F enter enter 1 5 2
w 23-chooser-unknown    $ZD $F enter enter 1 5 4 1
w 23-chooser-unknown-no $ZD $F enter enter 1 5 4 2
w 23-chooser-size       $ZD $F enter enter 1 5 5 1
w 23-chooser-nozip      $ZD $F enter enter 1 5 6
w 23-chooser-swap       $ZD $F enter enter 2 6 3 1
w 23-chooser-pages      $ZD $F enter enter 1 4 down down down down down down down down up
w 23-chooser-long       $ZD $F enter enter 1 3 3 3 3 4 1 3
w 23-chooser-drive      $ZD $F enter enter 1 1 5 DELETE DELETE DELETE
w 23-chooser-break      $ZD $F enter enter 1 5 BREAK 2 BREAK 1
w 23-chooser-coco       $ZC $F enter enter 1 5 2
w 23-chooser-coco-other $ZC $F enter enter 1 5 3
