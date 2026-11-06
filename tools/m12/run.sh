#!/bin/sh
# M12 profiles: XRoar reference runs of BASIC / DragonDOS / OS-9 workloads,
# profiled by m12.py.  Restart-safe: a scenario with out/NAME.summary is kept.
#   D32_REF=/home/claude/ref sh tools/m12/run.sh [NAME ...]
# Window modes: mark = POKE1535,1 .. POKE1535,2 (bus writes $05FF);
#   boot = reset .. first hook at $BBC8; enter = last key release .. first hook at the Dragon 32 BASIC input wait
#   loop ($BBC8); kev:I:J = KEYS event I .. KEYS event J (J empty = run end).
set -eu
cd "$(dirname "$0")/../.."
R=tools/xroar-ref/run.sh
O=tools/m12/out
mkdir -p $O
K="--key-hold 2 --key-gap 2"
D64="--machine dragon64 --rom roms/d64_1.rom --altbas roms/d64_2.rom"
[ -f $O/big.dsk ] || python3 - <<'EOF'
import subprocess
d = bytes([0x55, 2, 0x30, 0, 0x20, 0, 0x30, 0, 0xaa]) + bytes((i * 7) & 0xff for i in range(0x2000))
open('tools/m12/out/big.bin', 'wb').write(d)
subprocess.check_call(['python3', 'tools/dos/mkdisk.py', 'tools/m12/out/big.dsk', 'BIG.BIN=tools/m12/out/big.bin'])
EOF
WT=bbc0-bbcf    # Dragon 32 BASIC keyboard wait loop

one() {
	n=$1 mode=$2 waits=$3 frames=$4 keys=$5; shift 5
	[ -s $O/$n.summary ] && return 0
	d=$O/$n; rm -rf $d
	sh $R "$@" $K --frames $frames --keys "$keys" --no-frames --gzip-live --out $d > /dev/null 2>&1
	case $mode in
	mark)
		A=$(zcat $d/bus.txt.gz | awk '$2=="05ff" && $3=="W" && $4=="01" {print $1; exit}')
		B=$(zcat $d/bus.txt.gz | awk '$2=="05ff" && $3=="W" && $4=="02" {print $1; exit}') ;;
	boot) A=0 B= ;;
	enter)
		A=$(zcat $d/events.txt.gz | awk '$2=="KEYS" {t=$1} END {print t}')
		B= ;;
	kev:*)
		I=$(echo $mode | cut -d: -f2) J=$(echo $mode | cut -d: -f3)
		A=$(zcat $d/events.txt.gz | awk -v i=$I '$2=="KEYS" {if (k++==i) {print $1; exit}}')
		B=$( [ -n "$J" ] && zcat $d/events.txt.gz | awk -v i=$J '$2=="KEYS" {if (k++==i) {print $1; exit}}' || :) ;;
	esac
	[ -n "$B" ] || B=$(zcat $d/bus.txt.gz | tail -1 | cut -d' ' -f1)
	# pass 2: instruction hooks in the window only
	sh $R "$@" $K --frames $frames --keys "$keys" --no-frames --no-events --gzip-live \
		--dbg-ticks "$A-$B" --ticks $B --out $d > /dev/null 2>&1
	if [ $mode = enter ] || [ $mode = boot ]; then
		B=$(awk '$3=="bbc8" {print $1; exit}' $d/dbg.txt)
		[ -n "$B" ] || B=$(tail -1 $d/dbg.txt | cut -d' ' -f1)
	fi
	gzip -f $d/dbg.txt
	{ echo "# $n: window $A-$B ($(( (B - A) / 16 )) 1x cycles), waits $waits"; echo "# run.sh $* --frames $frames --keys '$keys'"
	  python3 tools/m12/m12.py prof $d/dbg.txt.gz $d/bus.txt.gz --win $A-$B --wait $waits; } > $O/$n.tmp
	mv $O/$n.tmp $O/$n.summary
	echo "$n: done"
}

sc() { case $1 in
boot)   one boot boot $WT 66 '' ;;
for)    one for mark $WT 900 '66:10 POKE1535,1:FORI=1TO1000:NEXT:POKE1535,2\nRUN\n' ;;
arith)  one arith mark $WT 900 '66:10 POKE1535,1:FORI=1TO200:A=A+I*2-I/3:NEXT:POKE1535,2\nRUN\n' ;;
fp)     one fp mark $WT 1100 '66:10 POKE1535,1:FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT:POKE1535,2\nRUN\n' ;;
print)  one print mark $WT 900 '66:10 POKE1535,1:FORI=1TO40:PRINT"HELLO WORLD";I:NEXT:POKE1535,2\nRUN\n' ;;
str)    one str mark $WT 1100 '66:10 POKE1535,1:FORI=1TO100:A$=A$+"X":B$=MID$(A$,I,1)+LEFT$(A$,5):NEXT:POKE1535,2\nRUN\n' ;;
gfx)    one gfx mark $WT 2400 '66:10 POKE1535,1:PMODE4,1:PCLS:FORI=0TO255STEP8:LINE(0,0)-(I,191),PSET:NEXT:CIRCLE(128,96),80:POKE1535,2\nRUN\n' ;;
sort)   one sort mark $WT 2600 '66:10 POKE1535,1:DIMA(30):FORI=1TO30:A(I)=RND(100):NEXT:FORI=1TO29:FORJ=I+1TO30:IFA(I)>A(J)THENT=A(I):A(I)=A(J):A(J)=T\n20 NEXTJ,I:POKE1535,2\nRUN\n' ;;
dosdir) one dosdir enter $WT 400 '90:DIR\n' --dos roms/ddos10.rom --disk $O/big.dsk ;;
dosload) one dosload enter $WT 600 '90:LOAD"BIG.BIN"\n' --dos roms/ddos10.rom --disk $O/big.dsk ;;
dossave) one dossave enter $WT 900 '90:SAVE"X.BIN",&H3000,&H4FFF,&H3000\n' --dos roms/ddos10.rom --disk $O/big.dsk ;;
os9boot) one os9boot kev:9:10 ffff-ffff 1100 '130:BOOT\n;1089:86/10/31 12:00:00\n' $D64 --dos roms/ddos10.rom --disk /home/claude/ref/os9/OS9-1.DSK ;;
os9dir) one os9dir kev:53: ffff-ffff 1460 '130:BOOT\n;1089:86/10/31 12:00:00\n;1224:DIR\n' $D64 --dos roms/ddos10.rom --disk /home/claude/ref/os9/OS9-1.DSK ;;
*) echo "unknown $1"; exit 2 ;;
esac; }

[ $# -gt 0 ] || set -- boot for arith fp print str gfx sort dosdir dosload dossave os9boot os9dir
for s; do sc $s; done
