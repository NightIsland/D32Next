#!/bin/sh
# tools/os9l2/build.sh - build the NitrOS-9 Level 2 boot disk for the Dragon 64
# with an i-MMU-nity (NitrOS-9 recipes/immunity/dragon, DragonDOS BOOT) for
# the M9.2 gates (sim/system make os9l2).  The image is generated: never
# commit it.
#   sh tools/os9l2/build.sh OUT.dsk
# Needs: NITROS9DIR (a NitrOS-9 checkout; default $D32_REF/nitros9-src/nitros9,
# built in a copy at $D32_REF/tools/nitros9 so the checkout stays clean) and
# lwasm/lwlink/lwar (lwtools 4.25) and os9 (ToolShed) on PATH (default
# $D32_REF/tools/bin).  Tested with NitrOS-9 ded6a14, lwtools 4.25+
# (github dougmasten/lwtools 25681f7), ToolShed 8b8d608.
# krn padding (in the build copy only; the checkout is untouched): at ded6a14
# krn assembles to $EE0 bytes with lwtools 4.25, not the fixed $F00 its layout
# needs (level2/immunity/modules/README.md), so its vector table lands at
# $FECE instead of $FEEE and the first SWI2 crashes (the CoCo floppy recipe
# too: "KREL *4" in XRoar).  Inserting the bytes after the module end does not
# help (the table's BRAs are relative to the handlers), so the immunity padding
# string in krn.asm gets the missing bytes, which moves the whole module up.
# The script checks krn is $F00 afterwards.  Report upstream; drop the
# padding once krn is $F00 again.
set -eu
OUT=$1
REF=${D32_REF:-/home/claude/ref}
SRC=${NITROS9DIR:-$REF/nitros9-src/nitros9}
W=$REF/tools/nitros9
PATH=$REF/tools/bin:$PATH
# a fixed build date (the boot banner shows it): the checkout's commit time
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$SRC" log -1 --format=%ct 2> /dev/null || echo 0)}
export SOURCE_DATE_EPOCH
if [ ! -d $W ]; then
	cp -a "$SRC" $W
	K=$W/level2/modules/kernel/krn.asm
	grep -q "^                    fcc       /www.nit/$" $K || { echo "krn.asm padding line not found"; exit 1; }
	sed -i 's#^                    fcc       /www.nit/$#                    fcc       /www.nit/\n                    fcc       /D32Next: krn $EE0 -> $F00 pad!!!/#' $K
fi
R=$W/recipes/immunity/dragon
NITROS9DIR=$W make -C $R -j1 > $R/build.log 2>&1 || { tail -20 $R/build.log; exit 1; }
[ "$(stat -c %s $R/.mods/krn)" = 3840 ] || { echo "krn is not \$F00 bytes: $(stat -c %s $R/.mods/krn)"; exit 1; }
cp $R/l2_immunity_dragon.dsk "$OUT"
