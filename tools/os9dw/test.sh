#!/bin/sh
# test.sh - plan P3/P4 in XRoar 1.12.1: OS-9 and NitrOS-9 with DriveWire
# over the Becker port (tools/os9dw/dwserver.py), checked on the disk images.
#   sh tools/os9dw/test.sh [SCENARIO...]       (make -C tools/os9dw ...)
# Scenarios (inputs are local only: a scenario whose ROMs or disks are
# missing is SKIPPED, with the reason):
#   n9coco1  NitrOS-9 L1 coco1, booted over DriveWire (nitros9.sh coco1)
#   n9l2     NitrOS-9 L2 Dragon 64 + i-MMU-nity (nitros9.sh dragon-l2)
#   n9d64    NitrOS-9 L1 Dragon 64: the user's NITR09.DSK + dwgen.sh dragon
#   v12 v20  Dragon 64 OS-9 V1.2 (OS9-1.DSK), V2.0 (OS9_V20.VDK), dwgen dragon
#   t100 t101 t200 t201   Tandy OS-9 Level One V1.00, V1.01, V2.00, V2.01
#            (the system disks, *M.DSK, in $D32_REF/os9-tandy), dwgen coco
#   <name>-ns  the same disk with a server that never answers (--server
#            mute): DIR /X0 must reach the port and fail, then a floppy
#            COPY must still complete
# Each run boots from the floppy (CoCo 1 NitrOS-9: kernel track on the
# floppy, the rest from /X0), types DIR /X0, COPY /D0/DWT /X0/S1 (a 2 KB
# test file put on the floppy first), COPY /X0/S1 /D0/S2, COPY /D0/DWT /N1
# and DIR /X0, then checks: S1 on the DriveWire disk and S2 on the floppy
# equal DWT; the server got DWT on virtual channel 1; the server saw virtual
# channel polls (dwio's poller runs: VIRQ, or the D.Clock hook of
# os9l1.patch).  Results: out/<name>.log (PASS / FAIL / SKIP lines), run
# directories out/<name>/ (screen.ppm, server.log).  Each run starts
# afresh; with KEEP=1 a scenario whose log says PASS or SKIP is not run
# again (resuming an interrupted run).  Each run is real time (run.sh):
# ~1.5-2 min.
# Copyright (C) 2026 D32Next contributors.  GPLv3 or later (COPYING).
set -u
D=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$D/../.." && pwd)
REF=${D32_REF:-$REPO/../ref}
OS9D=${OS9D:-$REF/os9}
OS9T=${OS9T:-$REF/os9-tandy}
PATH=$REF/tools/bin:$PATH
O=$D/out; mkdir -p "$O"
[ $# -gt 0 ] || set -- n9coco1 n9l2 n9d64 v12 v20 t100 t101 t200 t201 v12-ns v20-ns t100-ns t101-ns t200-ns t201-ns
python3 -I -c 'import sys; sys.stdout.write("".join("D32Next DriveWire test line %04d\r" % i for i in range(64)))' > "$O/DWT"
[ -n "${KEEP:-}" ] || for N; do rm -f "$O/$N.log"; done
fail=0
for N; do
	L=$O/$N.log
	if [ -n "${KEEP:-}" ] && grep -qE '^(PASS|SKIP)' "$L" 2> /dev/null; then cat "$L"; continue; fi
	R=$O/$N; rm -rf "$R"; mkdir -p "$R"
	M=dragon64 MMU= SET=dragon F=0 X0= DATE= SRV=dw MOVE=
	DOSK='130:BOOT\n' TD='86/10/31 12:00:00'
	case ${N%-ns} in
	n9coco1) M=cocous F=$O/n9/coco1-boot.dsk X0=$O/n9/coco1-x0.dsk SET= Y=1600 ;;
	n9l2)    MMU=immunity F=$O/n9/dragon-l2.dsk SET= Y=1900 ;;
	n9d64)   F=$OS9D/NITR09.DSK DATE=1250 TD='2004/11/28 12:00:00' Y=1450 ;;
	v12)     F=$OS9D/OS9-1.DSK DATE=1089 Y=1224 ;;
	v20)     F=$OS9D/OS9_V20.VDK Y=950 ;;
	t100)    M=cocous F=$OS9T/l1-v01.00.00/*/OS9L1V1M.DSK DATE=2100 Y=2550 ;;
	t101)    M=cocous F=$OS9T/l1-v01.01.00/*/OS9L1V1M.DSK Y=1600 ;;
	t200)    M=cocous F=$OS9T/l1-v02.00.00/*/OS9L1V2M.DSK DATE=1900 Y=2150 ;;
	t201)    M=cocous F=$OS9T/l1-v02.01.00/*/OS9-L1V201M.DSK DATE=2000 Y=2250
	         MOVE='SYS/errmsg SYS/motd SYS/password SYS/logbook startup' ;;
	*) echo "FAIL $N: unknown scenario" | tee "$L"; fail=1; continue ;;
	esac
	case $N in *-ns) SRV=mute ;; esac
	case $M in cocous) SET=${SET:+coco}; DOSK='100:DOS\n'; G=840; ROMS="extbas11.rom bas13.rom disk11.rom" ;;
	           *) G=700; ROMS="dragon_ext64.bin dragon_bas64.bin dragon_alt_ext64.bin dragon_alt_bas64.bin ddos10.rom" ;; esac
	FS=$F; F=$(ls $F 2> /dev/null | head -1); [ -n "$F" ] || F=$FS
	miss=; for r in $ROMS; do [ -f "$REPO/roms/$r" ] || miss="$miss roms/$r"; done
	case $N in
	n9*) N9=${NITROS9DIR:-$REF/nitros9-src/nitros9}
	     [ -d "$N9" ] || miss="$miss $N9 (NitrOS-9 checkout)" ;;
	*)   [ -f "$F" ] || miss="$miss $FS" ;;
	esac
	if [ -n "$miss" ]; then echo "SKIP $N: input missing:$miss" | tee "$L"; continue; fi
	if [ ! -f "$F" ]; then
		sh "$D/nitros9.sh" "$O/n9" coco1 dragon-l2 > "$O/n9.log" 2>&1 && [ -f "$F" ] \
			|| { echo "FAIL $N: nitros9.sh (out/n9.log)" | tee "$L"; tail -5 "$O/n9.log"; fail=1; continue; }
	fi
	# the floppy: raw sectors (a VDK header dropped), DriveWire added, DWT
	tail -c +$(( $(stat -c %s "$F") % 256 + 1 )) "$F" > "$R/floppy.dsk"
	# MOVE: files taken off and put back, so that OS9Boot finds one free run
	# (what a user does with a full disk; V2.01's system disk has 49 free
	# sectors after the old boot file's 55, and needs 65)
	for f in $MOVE; do os9 copy "$R/floppy.dsk,$f" "$R/m_${f##*/}" && os9 del "$R/floppy.dsk,$f"; done > "$R/os9.log" 2>&1
	[ -z "$SET" ] || sh "$D/dwgen.sh" $SET "$R/floppy.dsk" > "$R/dwgen.log" 2>&1 \
		|| { echo "FAIL $N: dwgen.sh: $(tail -1 "$R/dwgen.log")" | tee "$L"; fail=1; continue; }
	for f in $MOVE; do os9 copy "$R/m_${f##*/}" "$R/floppy.dsk,$f" && os9 attr -q -pr "$R/floppy.dsk,$f"; done >> "$R/os9.log" 2>&1
	os9 copy "$O/DWT" "$R/floppy.dsk,DWT" >> "$R/os9.log" 2>&1 && os9 attr -q -pr "$R/floppy.dsk,DWT" >> "$R/os9.log" 2>&1 \
		|| { echo "FAIL $N: os9 copy DWT: $(tail -1 "$R/os9.log")" | tee "$L"; fail=1; continue; }
	if [ -n "$X0" ]; then cp "$X0" "$R/x0.dsk"; else os9 format -q -t256 -ss -dd -n"DW X0" "$R/x0.dsk" > /dev/null; fi
	K="$DOSK${DATE:+;$DATE:$TD\\n}"
	if [ $SRV = dw ]; then
		C='DIR /X0;COPY /D0/DWT /X0/S1;COPY /X0/S1 /D0/S2;COPY /D0/DWT /N1;DIR /X0'
	else
		C='DIR /X0;COPY /D0/DWT /D0/S3'
	fi
	i=0; IFS=';'; for c in $C; do K="$K;$((Y + i * G)):$c\\n"; i=$((i + 1)); done; unset IFS
	s=$(date +%s)
	sh "$D/run.sh" --machine $M ${MMU:+--mmu $MMU} --server $SRV --disk "$R/floppy.dsk" --x0 "$R/x0.dsk" \
		--frames $((Y + i * G + G)) --keys "$K" --ppm --out "$R" > "$R/run.out" 2>&1
	# the checks (ToolShed reads the images XRoar and the server wrote back)
	e=
	for f in $( [ $SRV = dw ] && echo x0.dsk,S1 disk.dsk,S2 || echo disk.dsk,S3); do
		os9 copy "$R/$f" "$R/${f#*,}" > /dev/null 2>&1 && cmp -s "$R/${f#*,}" "$O/DWT" || e="$e ${f%.dsk*}:${f#*,} wrong or missing;"
	done
	if [ $SRV = dw ]; then
		grep -q 'D32Next DriveWire test line 0063' "$R/n1.txt" 2> /dev/null || e="$e /N1 output missing;"
		grep -q 'serread=[1-9]' "$R/run.out" || e="$e no virtual channel polls;"
	else
		grep -q 'muted=[1-9]' "$R/run.out" || e="$e DIR /X0 never reached the Becker port;"
	fi
	r="$N (${F##*/}, $M, server $SRV, $(( $(date +%s) - s )) s): $(grep dwserver: "$R/run.out" | cut -d' ' -f2-)"
	if [ -z "$e" ]; then echo "PASS $r" | tee "$L"; else echo "FAIL $r:$e" | tee "$L"; fail=1; fi
done
exit $fail
