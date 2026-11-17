#!/bin/sh
# nitros9.sh - build the NitrOS-9 DriveWire recipes of plan P3 (Becker port)
# from the NitrOS-9 source, for tools/os9dw/test.sh and the GUIDE section
# "OS-9 and NitrOS-9 with DriveWire".  The images are generated: never
# commit them.
#   sh tools/os9dw/nitros9.sh OUTDIR [coco1] [dragon-l2]
#   coco1      NitrOS-9 Level 1 for a 64K CoCo 1/2 booted over DriveWire: the
#              recipe coco/dw (bootlist dw.bl: boot_dw, rbdw, dwio, /DD =
#              DriveWire drive 0, x1-x3, clock2_dw) built with BECKER=1
#              (Becker port $FF41), plus /X0, rb1773 + /D0 and scdwv + /N,
#              /N1-/N4.
#              OUTDIR/coco1-x0.dsk is the DriveWire disk (drive 0: OS9Boot,
#              CMDS, startup); OUTDIR/coco1-boot.dsk a 35-track floppy that
#              holds only the kernel track, for Disk BASIC's DOS command (or
#              put the kernel track in the DW image and boot with HDB-DOS).
#   dragon-l2  NitrOS-9 Level 2 for the Dragon 64 with i-MMU-nity (the build
#              of tools/os9l2/build.sh) + dwgen.sh dragon-l2 (Becker $FF49):
#              OUTDIR/dragon-l2.dsk, booted with DragonDOS BOOT
# NitrOS-9 Level 1 for the Dragon 64 has no recipe in the current tree:
# run dwgen.sh dragon on an existing D64 NitrOS-9 Level 1 boot disk.
# Needs what tools/os9l2/build.sh needs (NITROS9DIR, lwtools, ToolShed).
# Level 1 builds run in a copy of the checkout at $D32_REF/tools/nitros9-dw.
# Copyright (C) 2026 D32Next contributors.  GPLv3 or later (COPYING).
set -eu
OUT=$(mkdir -p "$1" && cd "$1" && pwd); shift
D=$(cd "$(dirname "$0")" && pwd)
REF=${D32_REF:-/home/claude/ref}
SRC=${NITROS9DIR:-$REF/nitros9-src/nitros9}
W=$REF/tools/nitros9-dw
PATH=$REF/tools/bin:$PATH
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$SRC" log -1 --format=%ct 2> /dev/null || echo 0)}
export SOURCE_DATE_EPOCH
[ -d $W ] || cp -a "$SRC" $W
[ $# -gt 0 ] || set -- coco1 dragon-l2
for R; do
case $R in
coco1)
	# recipe coco/dw with the Becker port: our recipe dir beside it
	C=$W/recipes/coco/d32dw; mkdir -p $C
	cp $W/recipes/coco/dw/makefile $W/recipes/coco/dw/defsfile $C/
	cat > $C/recipe.mak <<'EOF'
# D32Next (tools/os9dw/nitros9.sh): recipe coco/dw over the Becker port
RECIPE = coco_d32dw
STARTUP = $(NITROS9DIR)/level1/$(PORT)/startup.dw
OS9FORMAT_CMD = os9 format -t1024 -ss -dd
KERNEL_TRACK = rel krn krnp2 init boot_dw
AFLAGS_EXTRA = -DBECKER=1
RBF = rbf rbdw dwio ddx0 x0 x1 x2 x3 rb1773 d0_35s
CLOCK = clock_60hz clock2_dw
BOOTMODS_EXTRA = scdwv n n1 n2 n3 n4
CMDS_EXTRA += dw inetd telnet httpd
$(MODDIR)/n: scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=255
$(addprefix $(MODDIR)/,n1 n2 n3 n4): scdwvdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DAddr=$(subst $(MODDIR)/n,,$@)
EOF
	NITROS9DIR=$W make -C $C -j1 > $C/build.log 2>&1 || { tail -20 $C/build.log; exit 1; }
	cp $C/l1_coco_d32dw.dsk $OUT/coco1-x0.dsk
	rm -f $OUT/coco1-boot.dsk
	os9 format -q -t35 -ss -dd -n"NitrOS-9 DW boot" $OUT/coco1-boot.dsk > /dev/null
	os9 gen -t=$C/kerneltrack $OUT/coco1-boot.dsk > /dev/null
	echo "coco1: $OUT/coco1-x0.dsk (DriveWire drive 0), $OUT/coco1-boot.dsk (kernel track)" ;;
dragon-l2)
	sh "$D/../os9l2/build.sh" $OUT/dragon-l2.dsk
	sh "$D/dwgen.sh" dragon-l2 $OUT/dragon-l2.dsk ;;
*) echo "nitros9.sh: unknown recipe $R" >&2; exit 2 ;;
esac
done
