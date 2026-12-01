#!/bin/sh
# Run the instrumented headless XRoar and collect reference traces.
#
#   tools/xroar-ref/run.sh [options] --out DIR [-- extra xroar args]
#
#   --machine M        dragon32 (default) | dragon64 | coco (PAL) | cocous
#                      (NTSC) | coco2b (PAL, 6847T1) | coco2bus (NTSC, T1)
#   --rom FILE         Extended BASIC ROM, 16K (default roms/d32.rom; for
#                      dragon64 built from roms/dragon_{ext,bas}64.bin; for
#                      the CoCo machines a 16K image $8000-$BFFF, split into
#                      -extbas (first 8K) and -bas (second 8K); default
#                      roms/extbas11.rom + roms/bas13.rom)
#   --altbas FILE      Dragon 64 64K-mode ROM (default from dragon_alt_*64.bin)
#   --frames N         stop after N complete frames (frame 0 starts at the
#                      first FS rising edge after reset)       [default 10]
#   --ticks N          stop at the end of the first CPU cycle ending at or
#                      after tick N (overrides --frames)
#   --ram-init M       pattern (XRoar default) | clear | set
#   --keys SPEC        scripted typing, "FRAME:TEXT[;FRAME:TEXT]" (README)
#   --irq/--firq/--nmi/--halt SPEC   scripted CPU lines, "A-B[,A-B]" tick
#                      intervals in which the line is asserted (README, 0003)
#   --keydown SPEC     matrix keys held together, "F-G:SCAN[,SCAN][;...]"
#                      (DSCAN = row*8+col, pressed frame F, released frame G; 0004)
#   --cart FILE        plain ROM cartridge (-cart-type rom -cart-rom FILE)
#   --cart-autorun     ... with XRoar's autorun CART FIRQ toggle (default off)
#   --mmu immunity     (M9.2, patch 0009) i-MMU-nity 2 MB (-machine-opt
#                      immunity, upstream fix 8c7d3751); its RAM starts as $FF
#                      (XREF_EXTMEM_SET)
#   --dos ROM          DragonDOS cartridge (-cart-type dragondos -cart-rom ROM,
#                      no autorun): WD2797 at $FF40, NMI/CART from the FDC;
#                      CoCo machines: RS-DOS (-cart-type rsdos): WD2793 at
#                      $FF48, latch $FF40, NMI/HALT from the FDC
#   --disk IMAGE       disk in drive 0 (-load-fd0).  The image is copied to
#                      DIR/disk.<ext> first; XRoar writes the changes back to
#                      that copy on exit (the extension selects VDK/JVC)
#   --disk1..3 IMAGE   disk in drive 1..3 (-load-fdN), copied to DIR/diskN.<ext>
#   --soft-reset T[,T] soft reset (reset button) after the CPU step that
#                      contains the first cycle ending at or after tick T (0004)
#   --soft-reset-vdg 0|1  0: the soft reset leaves the VDG alone   [1 = stock]
#   --tape FILE        .CAS tape image in the input deck (-load-tape FILE, not
#                      autorun) with XRoar's tape speed-ups off: -no-tape-fast
#                      (no ROM-call traps), -no-tape-pad-auto (no leader
#                      padding traps), -no-tape-rewrite; TAPE/MOTOR events (0006)
#   --tape-fast        with --tape: XRoar's fast loading on (-tape-fast
#                      -no-tape-pad-auto: pad_auto adds nothing to fast);
#                      DIR/tapefast.txt logs each ROM intercept and
#                      DIR/ram_end.bin is $0000-$7FFF and S at exit (0011)
#   --tape-fast-off    the same logs with fast loading off (no intercepts:
#                      tapefast.txt empty), the reference for a run whose
#                      ROM routines are not BASIC's (sim/system tapefast m64x)
#   --tape-write F     tape output (-tape-write DIR/tapeout.cas): F = new (a new
#                      file) or a .CAS whose copy is appended to, as XRoar does
#   --dbg-pc SPEC, --dbg-ticks SPEC, --dbg-edit SPEC, --dbg-wp SPEC   (0008)
#                      debug monitor reference: DIR/dbg.txt logs the CPU
#                      registers at the instruction hooks at these PCs
#                      ("P[@A-B],..") / in these tick intervals ("A-B,.."),
#                      applies the edits "P:N:E,..;.." and logs the hits of
#                      the watchpoints "L-H:r|w|rw[@A-B],.." (README, XREF_DBG*)
#   --key-hold N, --key-gap N   frames per key down / up       [3, 3]
#   --frames-from-reset   frame dump also contains the lines before frame 0
#   --no-bus, --no-events, --no-frames   skip that output
#   --gzip             gzip bus.txt, events.txt and frames.bin afterwards
#   --gzip-live        write them gzip-compressed while XRoar runs (FIFOs into
#                      gzip -1; long runs, e.g. OS-9, never hold the raw traces)
#   --ppm              write last_frame.ppm (cropped, line-doubled) too
#   --xroar PATH       binary (default $XROAR, else $D32_REF/xroar-build/src/xroar, D32_REF default ../ref beside the repo)
#
# Outputs in DIR: bus.txt, events.txt, frames.bin, ram_init.bin, cmdline.txt
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
XROAR=${XROAR:-${D32_REF:-$(cd "$(dirname "$0")/../../.." && pwd)/ref}/xroar-build/src/xroar}
MACHINE=dragon32
ROM= ALTBAS= OUT= FRAMES=10 TICKS= RAMINIT=pattern KEYS= HOLD=3 GAP=3
SIRQ= SFIRQ= SNMI= SHALT=
MMU= DOS= DISK= DISK1= DISK2= DISK3= CART= CARTAUTO=0 SRESET= SRVDG=1 KEYDOWN= TAPE= TAPEW= TFAST=
DBGPC= DBGTK= DBGED= DBGWP=
FROMRESET=0 BUS=1 EVENTS=1 DUMP=1 GZIP=0 GZLIVE=0 PPM=0

while [ $# -gt 0 ]; do
	case $1 in
	--machine) MACHINE=$2; shift ;;
	--rom) ROM=$2; shift ;;
	--altbas) ALTBAS=$2; shift ;;
	--frames) FRAMES=$2; shift ;;
	--ticks) TICKS=$2; shift ;;
	--ram-init) RAMINIT=$2; shift ;;
	--keys) KEYS=$2; shift ;;
	--irq) SIRQ=$2; shift ;;
	--firq) SFIRQ=$2; shift ;;
	--nmi) SNMI=$2; shift ;;
	--halt) SHALT=$2; shift ;;
	--cart) CART=$2; shift ;;
	--tape) TAPE=$2; shift ;;
	--tape-write) TAPEW=$2; shift ;;
	--tape-fast) TFAST=1 ;;
	--tape-fast-off) TFAST=0 ;;
	--keydown) KEYDOWN=$2; shift ;;
	--cart-autorun) CARTAUTO=1 ;;
	--mmu) MMU=$2; shift ;;
	--dos) DOS=$2; shift ;;
	--disk) DISK=$2; shift ;;
	--disk1) DISK1=$2; shift ;;
	--disk2) DISK2=$2; shift ;;
	--disk3) DISK3=$2; shift ;;
	--soft-reset) SRESET=$2; shift ;;
	--soft-reset-vdg) SRVDG=$2; shift ;;
	--dbg-pc) DBGPC=$2; shift ;;
	--dbg-ticks) DBGTK=$2; shift ;;
	--dbg-edit) DBGED=$2; shift ;;
	--dbg-wp) DBGWP=$2; shift ;;
	--key-hold) HOLD=$2; shift ;;
	--key-gap) GAP=$2; shift ;;
	--frames-from-reset) FROMRESET=1 ;;
	--no-bus) BUS=0 ;;
	--no-events) EVENTS=0 ;;
	--no-frames) DUMP=0 ;;
	--gzip) GZIP=1 ;;
	--gzip-live) GZLIVE=1 ;;
	--ppm) PPM=1 ;;
	--out) OUT=$2; shift ;;
	--xroar) XROAR=$2; shift ;;
	--) shift; break ;;
	-h|--help) sed -n '2,/^set -eu/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	*) echo "run.sh: unknown option $1" >&2; exit 2 ;;
	esac
	shift
done

[ -n "$OUT" ] || { echo "run.sh: --out DIR required" >&2; exit 2; }
[ -x "$XROAR" ] || { echo "run.sh: $XROAR missing; run build.sh first" >&2; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
case $MACHINE in
dragon32) : "${ROM:=$REPO/roms/d32.rom}" ;;
dragon64)
	# Combine the 8K halves into temporary 16K images (never into --out)
	if [ -z "$ROM" ]; then
		ROM=$TMP/d64_1.rom
		cat "$REPO/roms/dragon_ext64.bin" "$REPO/roms/dragon_bas64.bin" > "$ROM"
	fi
	if [ -z "$ALTBAS" ]; then
		ALTBAS=$TMP/d64_2.rom
		cat "$REPO/roms/dragon_alt_ext64.bin" "$REPO/roms/dragon_alt_bas64.bin" > "$ALTBAS"
	fi ;;
coco|cocous|coco2b|coco2bus)
	# two 8K slots (coco.c): Extended Colour BASIC at $8000, Colour BASIC at $A000
	if [ -n "$ROM" ]; then
		head -c 8192 "$ROM" > "$TMP/extbas.rom"; tail -c +8193 "$ROM" | head -c 8192 > "$TMP/bas.rom"
	else
		cat "$REPO/roms/extbas11.rom" "$REPO/roms/bas13.rom" > "$TMP/coco.rom"; ROM=$TMP/coco.rom
		cp "$REPO/roms/extbas11.rom" "$TMP/extbas.rom"; cp "$REPO/roms/bas13.rom" "$TMP/bas.rom"
	fi ;;
*) echo "run.sh: unsupported machine $MACHINE" >&2; exit 2 ;;
esac
LINES=312
case $MACHINE in coco*) COCO=1; case $MACHINE in *us) TV=ntsc LINES=262 ;; *) TV=pal ;; esac ;; *) COCO=0 TV=pal ;; esac
[ -f "$ROM" ] || { echo "run.sh: ROM $ROM not found" >&2; exit 1; }
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
rm -f "$OUT"/dbg.txt "$OUT"/bus.txt* "$OUT"/events.txt* "$OUT"/frames.bin* "$OUT"/ram_init.bin "$OUT"/last_frame.ppm

# ROMs are given explicitly; -rompath points nowhere so nothing else (e.g. a
# DOS ROM picked up as a default cartridge) can be found.
set -- -ui null -ao null -no-ratelimit -q \
	-default-machine "$MACHINE" -machine "$MACHINE" -tv-type $TV -rompath "$TMP" \
	-no-machine-cart -ram-init "$RAMINIT" "$@"
if [ $COCO = 1 ]; then set -- "$@" -extbas "$TMP/extbas.rom" -bas "$TMP/bas.rom"
else set -- "$@" -extbas "$ROM" ${ALTBAS:+-altbas "$ALTBAS"}; fi
[ "$MACHINE" = dragon32 ] && set -- "$@" -ram 32
if [ -n "$CART" ]; then
	[ -f "$CART" ] || { echo "run.sh: cartridge $CART not found" >&2; exit 1; }
	CART=$(cd "$(dirname "$CART")" && pwd)/$(basename "$CART")
	if [ "$CARTAUTO" = 1 ]; then AR=-cart-autorun; else AR=-no-cart-autorun; fi
	set -- "$@" -cart d32next-cart -cart-type rom -cart-rom "$CART" $AR
fi
case $MMU in ''|immunity) ;; *) echo "run.sh: unknown --mmu $MMU" >&2; exit 2 ;; esac
[ "$MMU" = immunity ] && set -- "$@" -machine-opt immunity   # (-ram 2048: dragon64's video and RAM dump see no RAM in 1.12.1)
[ -n "$MMU" ] && export XREF_EXTMEM_SET=1   # external RAM $FF after the hard reset, as the tb's SRAM
if [ -n "$DOS" ]; then
	[ -f "$DOS" ] || { echo "run.sh: DOS ROM $DOS not found" >&2; exit 1; }
	DOS=$(cd "$(dirname "$DOS")" && pwd)/$(basename "$DOS")
	if [ $COCO = 1 ]; then CT=rsdos; else CT=dragondos; fi
	set -- "$@" -cart d32next-dos -cart-type $CT -cart-rom "$DOS" -no-cart-autorun
fi
if [ -n "$DISK" ]; then
	[ -f "$DISK" ] || { echo "run.sh: disk image $DISK not found" >&2; exit 1; }
	rm -f "$OUT"/disk.*
	cp "$DISK" "$OUT/disk.${DISK##*.}"
	set -- "$@" -load-fd0 "$OUT/disk.${DISK##*.}"
fi
for n in 1 2 3; do
	eval "D=\$DISK$n"
	[ -n "$D" ] || continue
	[ -f "$D" ] || { echo "run.sh: disk image $D not found" >&2; exit 1; }
	rm -f "$OUT"/disk$n.*
	cp "$D" "$OUT/disk$n.${D##*.}"
	set -- "$@" -load-fd$n "$OUT/disk$n.${D##*.}"
done

if [ -n "$TAPE" ]; then
	[ -f "$TAPE" ] || { echo "run.sh: tape $TAPE not found" >&2; exit 1; }
	TAPE=$(cd "$(dirname "$TAPE")" && pwd)/$(basename "$TAPE")
	if [ "$TFAST" = 1 ]; then set -- "$@" -load-tape "$TAPE" -tape-fast -no-tape-pad-auto -no-tape-rewrite
	else set -- "$@" -load-tape "$TAPE" -no-tape-fast -no-tape-pad-auto -no-tape-rewrite; fi
fi

if [ -n "$TAPEW" ]; then
	rm -f "$OUT/tapeout.cas"
	if [ "$TAPEW" != new ]; then
		[ -f "$TAPEW" ] || { echo "run.sh: tape $TAPEW not found" >&2; exit 1; }
		cp "$TAPEW" "$OUT/tapeout.cas"
	fi
	set -- "$@" -tape-write "$OUT/tapeout.cas"
fi

[ "$TFAST" = 0 ] && : > "$OUT/tapefast.txt"
if [ -n "$TICKS" ]; then STOPF=; else STOPF=$FRAMES; fi
env_set() { [ "$2" = 1 ] && echo "$OUT/$1" || echo ""; }
GZP=
if [ "$GZLIVE" = 1 ]; then
	for f in bus.txt:$BUS events.txt:$EVENTS frames.bin:$DUMP; do
		[ "${f#*:}" = 1 ] || continue; f=${f%:*}
		mkfifo "$OUT/$f"; gzip -1n < "$OUT/$f" > "$OUT/$f.gz" & GZP="$GZP $!"
	done
fi
XREF_BUS=$(env_set bus.txt $BUS) \
XREF_EVENTS=$(env_set events.txt $EVENTS) \
XREF_FRAMES=$(env_set frames.bin $DUMP) \
XREF_FRAMES_FROM_RESET=$FROMRESET \
XREF_RAMDUMP="$OUT/ram_init.bin" \
XREF_TAPEFAST=$([ -n "$TFAST" ] && echo "$OUT/tapefast.txt") XREF_RAMEND=$([ -n "$TFAST" ] && echo "$OUT/ram_end.bin") \
XREF_STOP_FRAMES=$STOPF \
XREF_STOP_TICKS=$TICKS \
XREF_KEYS=$KEYS XREF_KEY_HOLD=$HOLD XREF_KEY_GAP=$GAP \
XREF_IRQ=$SIRQ XREF_FIRQ=$SFIRQ XREF_NMI=$SNMI XREF_HALT=$SHALT \
XREF_SOFT_RESET=$SRESET XREF_SOFT_RESET_VDG=$SRVDG XREF_KEYDOWN=$KEYDOWN \
XREF_DBG=$([ -n "$DBGPC$DBGTK$DBGED$DBGWP" ] && echo "$OUT/dbg.txt") XREF_DBG_PC=$DBGPC XREF_DBG_TICKS=$DBGTK XREF_DBG_EDIT=$DBGED XREF_DBG_WP=$DBGWP \
	"$XROAR" "$@" || XRC=$?
if [ -n "$GZP" ]; then
	if [ -n "${XRC:-}" ]; then kill $GZP 2> /dev/null || :; fi
	wait $GZP || :; rm -f "$OUT/bus.txt" "$OUT/events.txt" "$OUT/frames.bin"
fi
[ -z "${XRC:-}" ] || exit "$XRC"

{
	echo "# xroar-ref run.sh"
	echo "machine=$MACHINE rom_md5=$(md5sum < "$ROM" | cut -c1-32)${CART:+ cart_md5=$(md5sum < "$CART" | cut -c1-32) cart_autorun=$CARTAUTO}${MMU:+ mmu=$MMU}${DOS:+ dos_md5=$(md5sum < "$DOS" | cut -c1-32)}${DISK:+ disk_md5=$(md5sum < "$DISK" | cut -c1-32)}${DISK1:+ disk1_md5=$(md5sum < "$DISK1" | cut -c1-32)}${DISK2:+ disk2_md5=$(md5sum < "$DISK2" | cut -c1-32)}${DISK3:+ disk3_md5=$(md5sum < "$DISK3" | cut -c1-32)}${SRESET:+ soft_reset=$SRESET vdg=$SRVDG}${TAPE:+ tape_md5=$(md5sum < "$TAPE" | cut -c1-32)}${TFAST:+ tape_fast=$TFAST}${TAPEW:+ tape_write=$TAPEW}${ALTBAS:+ altbas_md5=$(md5sum < "$ALTBAS" | cut -c1-32)} frames=$FRAMES ticks=$TICKS ram_init=$RAMINIT keys=$KEYS${KEYDOWN:+ keydown=$KEYDOWN} hold=$HOLD gap=$GAP"
	echo "xroar $*" | sed "s|$TMP|<tmp>|g; s|$REPO/|<repo>/|g"
} > "$OUT/cmdline.txt"

if [ "$PPM" = 1 ] && [ "$DUMP" = 1 ] && [ -s "$OUT/frames.bin" ]; then
	python3 "$HERE/frame2ppm.py" "$OUT/frames.bin" "$OUT/last" --lines $LINES --last --crop --ydouble > /dev/null
	mv "$OUT"/last_f*.ppm "$OUT/last_frame.ppm"
fi
if [ "$GZIP" = 1 ]; then
	for f in bus.txt events.txt frames.bin; do
		[ -f "$OUT/$f" ] && gzip -9nf "$OUT/$f"
	done
fi
ls -l "$OUT"
