#!/bin/sh
# tools/dw/build.sh - build a NitrOS-9 Level 1 that boots over a Becker port
# (DriveWire) for the D32Next P1 gates (sim/system make becker).  Generated
# images: never commit them.
#   sh tools/dw/build.sh d64|coco OUTDIR
# OUTDIR/boot.dsk: a floppy holding only the kernel track (rel krn krnp2
# init boot_dw, Becker build: DragonDOS BOOT / RS-DOS DOS loads it);
# OUTDIR/x0.dsk: a 2.3 MB DriveWire hard disk (512 tracks x 18) with
# OS9Boot (rbdw + dwio Becker, /DD = /X0, no floppy driver), CMDS, startup.
# Becker base: d64 $FF49 (DragonDOS cartridge), coco $FF41 (RS-DOS).
# Needs: NITROS9DIR (default $D32_REF/nitros9-src/nitros9, used read-only:
# the recipe and its objects live in OUTDIR/n9), lwtools + ToolShed `os9` on
# PATH (default $D32_REF/tools/bin).  The init module's build line comes
# from the checkout (SOURCE_DATE_EPOCH = its commit time, GIT_DIR = its .git),
# so the images are reproducible.
set -eu
M=$1; OUT=$2
REF=${D32_REF:-/home/claude/ref}
N=${NITROS9DIR:-$REF/nitros9-src/nitros9}
PATH=$REF/tools/bin:$PATH
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$N" log -1 --format=%ct)}
GIT_DIR=$N/.git
export SOURCE_DATE_EPOCH GIT_DIR
case $M in
d64)  PORT=d64;   DEFS=dragon.d; BASE=65353; HZ=50; MACH='Dragon 64' ;;
coco) PORT=coco1; DEFS=coco.d;   BASE=65345; HZ=60; MACH='Color Computer 1/2' ;;
*) echo "build.sh: d64 or coco"; exit 1 ;;
esac
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/n9/recipes/coco/becker_$M
rm -rf "$OUT/n9"; mkdir -p "$OUT/n9"; cp -a "$N/recipes" "$OUT/n9/"; mkdir -p "$R"
printf 'Level equ 1\n use os9.d\n use scf.d\n use rbf.d\n use %s\n' $DEFS > "$R/defsfile"
printf '* NitrOS-9 Level 1 over DriveWire (D32Next Becker gate)\necho * NitrOS-9 L1 on Becker DriveWire: %s *\ndate -t\n' "$MACH" > "$R/startup"
cat > "$R/makefile" <<MK
PORT = $PORT
LEVEL = 1
RECIPE = becker
STARTUP = \$(CURDIR)/startup
KERNEL_TRACK = rel krn krnp2 init boot_dwb
RBF = rbf rbdw.dr dwio_b.sb ddx0 x1
CLOCK = clock_${HZ}hz clock2_dw
CMDS_BASE = date dir echo free mdir mfree procs copy cmp list dcheck
include ../coco.mak
vpath %.asm \$(NITROS9DIR)/level1/coco1/modules
\$(MODDIR)/boot_dwb: boot_dw.asm | \$(MODDIR)
	\$(AS) \$(AFLAGS) \$< \$(ASOUT)\$@ -DBECKER=1 -DBECKBASE=$BASE
\$(MODDIR)/dwio_b.sb: dwio.asm | \$(MODDIR)
	\$(AS) \$(AFLAGS) \$< \$(ASOUT)\$@ -DBECKER=1 -DBECKBASE=$BASE
x0.dsk: libs kernelfile bootfile \$(addprefix \$(MODDIR)/,\$(CMDS)) \$(STARTUP)
	\$(RM) \$@
	\$(OS9FORMAT) -t512 -ss -dd -q \$@ -n"NitrOS-9 Becker x0"
	\$(OS9GEN) \$@ -b=bootfile
	\$(MAKDIR) \$@,CMDS
	\$(OS9COPY) \$(addprefix \$(MODDIR)/,\$(CMDS)) \$@,CMDS
	\$(OS9ATTR_EXEC) \$(foreach file,\$(CMDS),\$@,CMDS/\$(file))
	\$(CPL) \$(STARTUP) \$@,startup
	\$(OS9ATTR_TEXT) \$@,startup
MK
NITROS9DIR=$N make -C "$R" -j1 libs > "$OUT/build.log" 2>&1 &&
NITROS9DIR=$N make -C "$R" -j1 x0.dsk >> "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; exit 1; }
cp "$R/x0.dsk" "$OUT/x0.dsk"
rm -f "$OUT/boot.dsk"
if [ $M = d64 ]; then os9 format -e -t40 -ds -dd -q "$OUT/boot.dsk" -n"Becker boot"; os9 gen -d "$OUT/boot.dsk" -t="$R/kerneltrack"
else os9 format -e -t35 -ss -dd -q "$OUT/boot.dsk" -n"Becker boot"; os9 gen "$OUT/boot.dsk" -t="$R/kerneltrack"; fi
ls -l "$OUT/boot.dsk" "$OUT/x0.dsk" | awk '{print $5, $9}'
