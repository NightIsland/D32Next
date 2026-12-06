#!/bin/sh
# tools/turbo/run.sh - D32Next M10.2 CPU turbo gates on the sim/system tb
# (sim/system: make turbo / turbo-short; ROOT, B set by the Makefile).
#   sh run.sh OUT SCENARIO...
# XRoar has no turbo, so these are functional checks: each scenario runs the
# RTL at 1x and in turbo (tb --turbo: the board's ce cadence) and compares
# what the software computed, plus the turbo invariants the tb checks online
# (--iocheck: devices see the CPU's I/O accesses in order; auto 1x within
# two SAM cycles).  Restart-safe: OUT/summary.txt keeps a PASS line per
# finished scenario (skipped on a rerun); speed-ups go to OUT/speed.txt.
#   basic W  (for arith fp print str gfx sort; docs/investigations/hotspot-jit.md)
#            1x: the window between the POKE1535 markers must equal XRoar's
#            (tools/m12/out/W.summary); 2/4/8/16x: the BASIC results (screen,
#            graphics, program/variables/arrays, strings) = 1x's, one IRQ per
#            frame in the window, speed-up vs the model (+posted writes, +-TOL %)
#   cpu P    cputest ROM part P (tools/cputest/gen.py) without its HS IRQ: every
#            CPU cycle (address, R/W, data) at 2x/16x = 1x's, in order (the
#            bus traces without ticks)
#   m2       PRINT 1+1 at 16x: results = 1x's, HS/FS (the video timing) =
#            1x's tick for tick
#   sw       a BASIC loop with turbo switched 16x/1x/4x/1x/8x on the fly: results = 1x's
#   firq     the autostart test cartridge (CART line -> FIRQ) counting its FIRQs
#            and polled frames: one FIRQ per 10 frames (the CART edge every
#            200 ms) at 1x and at 16x
#   dos      DragonDOS DIR, LOAD, RUN, SAVE, DIR at 16x (auto 1x on the FDC):
#            screen and the written disk image = 1x's
#   tape     CLOAD + RUN at 16x (auto 1x on the motor): results = 1x's
#   dbg      the debug unit at 16x: breakpoints, steps, next; the stops'
#            registers = 1x's in order (ticks aside), the tb's stop checks
#   coco     cocous (COCO = 1 build): for, print at 16x: results = 1x's, speed
#   d64      Dragon 64 (ROM 0, the PIA1 ROM select): PRINT at 16x = 1x
#   fdos     M10.3 fast media: DragonDOS DIR, COPY of a 32-sector file, DIR
#            (a program between the POKE1535 markers) at 16x with and
#            without --fastdisk: screen and disk image equal, the window's
#            speed-up (fast/plain) >= FMIN (default 2); at 1x (fd1x, 16 Nov)
#            the same: 1x --fastdisk's screen and disk image = plain 1x's,
#            its window >= FMIN times shorter (plain 1x = XRoar: dos, dos-short)
#   frsdos   fast media on the CoCo (cocous, RS-DOS 1.1) at 1x with and
#            without --fastdisk: LOADM of a 33-sector file (8K to $4000), DIR,
#            then the window: DSKI$ of the 36 sectors of tracks 0-1 (LOADM
#            itself is CPU-bound); the file in RAM and the screen equal, the
#            window >= RMIN (1.5) times shorter
#   ffp32 ffp64 ffpcc  M10.4 fast FP multiply (tools/fastfp; Dragon 32, Dragon
#            64, CoCo on cocous): fp and arith at 16x without and with --fastfp
#            (fastfp.pat): the BASIC results equal, a swap to the patched page,
#            the patched speed-up (speed.txt); d32 also at 1x with --fastfp:
#            the window = XRoar's (the patch is used only in turbo), no swap
#   ffpsw    sw's loop (SQR, so multiplies; 200 times) with --fastfp and the turbo
#            switched 16x/1x/4x/1x/8x/1x/16x: results = plain 1x's, >= 6 swaps
#   fos9     M10.3 fast media under OS-9 (Dragon 64, the user's OS9-1.DSK, OS-9
#            Level One V1.2; ${OS9D:-$D32_REF/os9}): BOOT, the date, COPY STARTUP X
#            at XRoar's key frames (sim/board os9's), at 1x and at 16x with
#            --fastdisk: 1x's disk image = XRoar's after the same keys; 16x
#            fast: the OS-9 screen ($B800) and the disk image = 1x's
set -u
O=$1; shift
mkdir -p $O
S=$O/summary.txt
touch $S
# D1=1: the M10.2b build (dragon_core DEAD1 = 1, build/d1): speed model with dead cycles at 1 clk
TB=$B/${D1:+d1/}Vdragon_core
CK="python3 $ROOT/tools/turbo/check.py"
TOL=${TOL:-5}   # speed-up vs model, % (print: 4 x TOL)
FMIN=${FMIN:-2}   # fdos: least fast media speed-up (1x, 16x)
RMIN=${RMIN:-1.5}   # frsdos: the same at 1x (DSKI$ in BASIC is partly CPU-bound: 1.73)
K2="--hold 2 --gap 2"
fail=0

# BASIC lines ('|'-separated) typed as tools/m12/run.sh does (from frame $2, default 66), then RUN
keys() { python3 -c '
import sys; f, out = int(sys.argv[2]), []
for l in [x for x in sys.argv[1].split("|") if x] + ["RUN"]:
    out.append("%d:%s\\n" % (f, l.replace(";", "\\;"))); f += 4 * (len(l) + 1) + 40
print(";".join(out))' "$1" ${2:-66}; }
mark() { sed -n "s/^tb: mark \([0-9]*\) 0$2 fs=\([0-9]*\) irq=\([0-9]*\).*/\1 \2 \3/p" $1 | head -1; }

# tb NAME ARGS...: one run, log in OUT/NAME.log (the tb's own checks: exit status)
tb() { tn=$1; shift; mkdir -p $O/$tn; $TB "$@" --out $O/$tn > $O/$tn.log 2>&1 || { echo "$tn: tb failed: $(tail -1 $O/$tn.log)"; return 1; }; }
ok() { echo "PASS $*" >> $S; echo "PASS $*"; }

basic() {
	w=$1 p=$2 fr=$3; k=$(keys "$p")
	grep -q "^PASS basic $w " $S && return 0
	tb $w.1 --keys "$k" $K2 --frames $fr --mark 5ff --no-bus --no-frames --dump $O/$w.1.ram || return 1
	set -- $(mark $O/$w.1.log 1) $(mark $O/$w.1.log 2); a1=$1 b1=$4
	x=$(sed -n 's/^# .*: window \([0-9]*\)-\([0-9]*\) .*/\1 \2/p' $ROOT/tools/m12/out/$w.summary)
	[ "$x" = "$a1 $b1" ] || { echo "$w: 1x window $a1-$b1, XRoar $x"; return 1; }
	r="1x window = XRoar's ($((b1 - a1)) ticks)"
	for t in 1 2 3 4; do
		tb $w.t$t --keys "$k" $K2 --frames $fr --mark 5ff --no-bus --no-frames --turbo $t --iocheck --dump $O/$w.t$t.ram || return 1
		$CK same $O/$w.1.ram $O/$w.t$t.ram > $O/$w.t$t.same || { cat $O/$w.t$t.same; return 1; }
		set -- $(mark $O/$w.t$t.log 1) $(mark $O/$w.t$t.log 2)
		# every frame's IRQ is taken (more: XRoar's PIA IRQ delay can repeat one, see speed.md section 5)
		[ $(($6 - $3)) -ge $(($5 - $2 - 1)) ] || { echo "$w x$t: $(($6 - $3)) IRQs in $(($5 - $2)) frames"; return 1; }
		# print: its mode-set routine writes 6 I/O registers back to back; with one
		# posted-write buffer writes 2-6 wait a SAM cycle each, which the model
		# (free posting) leaves out: a wider tolerance
		tl=$TOL; [ $w = print ] && tl=$((TOL * 4))
		sp=$($CK speed${D1:+1} $ROOT/tools/m12/out/$w.summary $((b1 - a1)) $(($4 - $1)) $t $tl) || { echo "$w: $sp"; return 1; }
		echo "$w $sp" >> $O/speed.txt; r="$r; $sp"
		rm -f $O/$w.t$t.ram
	done
	ok basic $w "$r"
}

# cpu P: cputest part P with PIA0's HS IRQ off (CRA $04: no interrupts at
# all), 1x vs 2x and 16x: every CPU cycle (address, R/W, data) in order
cpu() {
	grep -q "^PASS cpu $1 " $S && return 0
	mkdir -p $O/cpu; python3 $ROOT/tools/cputest/gen.py $O/cpu/p$1.rom --seed 1 --part $1 --parts 8 > /dev/null || return 1
	python3 -c 'import sys; f = sys.argv[1]; d = open(f, "rb").read(); i = d.index(bytes.fromhex("8605b7ff01"))
open(f, "wb").write(d[:i + 1] + b"\x04" + d[i + 2:])' $O/cpu/p$1.rom || return 1
	tb c$1.1 --rom $O/cpu/p$1.rom --frames 22 --no-frames || return 1
	cut -d' ' -f2- $O/c$1.1/bus.txt > $O/c$1.1/c.txt; nc=$(wc -l < $O/c$1.1/c.txt)
	grep -q ' fff8 R' $O/c$1.1/c.txt && { echo "cpu $1: an IRQ"; return 1; }
	for t in 1 4; do
		tb c$1.t$t --rom $O/cpu/p$1.rom --frames 22 --no-frames --turbo $t --iocheck || return 1
		cut -d' ' -f2- $O/c$1.t$t/bus.txt | head -n $nc | cmp -s - $O/c$1.1/c.txt || { echo "cpu $1 x$t: cycles differ"; return 1; }
		rm -f $O/c$1.t$t/bus.txt
	done
	rm -f $O/c$1.1/bus.txt $O/c$1.1/c.txt
	ok cpu $1 "$nc cycles (22 frames at 1x) = at 2x and 16x"
}

# pair NAME TURBO-SPEC CHECK-ARGS TB-ARGS...: 1x and turbo runs, RAM results compared
pair() {
	n=$1 ts=$2 ca=$3; shift 3
	tb $n.1 "$@" --dump $O/$n.1.ram || return 1
	tb $n.t "$@" --turbo $ts --iocheck --dump $O/$n.t.ram || return 1
	$CK same $ca $O/$n.1.ram $O/$n.t.ram
}

sc() { case $1 in
for)   basic for '10 POKE1535,1:FORI=1TO1000:NEXT:POKE1535,2|' 2000 ;;
arith) basic arith '10 POKE1535,1:FORI=1TO200:A=A+I*2-I/3:NEXT:POKE1535,2|' 2000 ;;
fp)    basic fp '10 POKE1535,1:FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT:POKE1535,2|' 2000 ;;
print) basic print '10 POKE1535,1:FORI=1TO40:PRINT"HELLO WORLD";I:NEXT:POKE1535,2|' 2000 ;;
str)   basic str '10 CLEAR1000:POKE1535,1:FORI=1TO100:A$=A$+"X":B$=MID$(A$,I,1)+LEFT$(A$,5):NEXT:POKE1535,2|' 2000 ;;
gfx)   basic gfx '10 POKE1535,1:PMODE4,1:PCLS:FORI=0TO255STEP8:LINE(0,0)-(I,191),PSET:NEXT:CIRCLE(128,96),80:POKE1535,2|' 2000 ;;
sort)  basic sort '10 POKE1535,1:DIMA(30):FORI=1TO30:A(I)=RND(100):NEXT:FORI=1TO29:FORJ=I+1TO30:IFA(I)>A(J)THENT=A(I):A(I)=A(J):A(J)=T|20 NEXTJ,I:POKE1535,2|' 6000 ;;
cpu)   for p in 0 1 2 3 4 5 6 7; do cpu $p || return 1; done ;;
cpu0)  cpu 0 ;;
m2)    grep -q "^PASS m2 " $S && return 0
       r=$(pair m2 4 "" --frames 150 --keys '66:PRINT 1+1\n' --events --no-bus --no-frames) || { echo "m2: $r"; return 1; }
       for v in 1 t; do grep -E ' (HS|FS) ' $O/m2.$v/events.txt > $O/m2.$v/video.txt; done
       cmp -s $O/m2.1/video.txt $O/m2.t/video.txt || { echo "m2: HS/FS differ"; return 1; }
       ok m2 "$r; HS/FS = 1x ($(wc -l < $O/m2.1/video.txt) edges)"; rm -f $O/m2.*/events.txt ;;
sw)    grep -q "^PASS sw " $S && return 0
       k=$(keys '10 FORI=1TO100:A=A+SQR(I):NEXT:PRINTA|')
       r=$(pair sw 4@0,0@77000000,4@78000000,0@79000000,2@80000000,0@81000000,3@82000000 "" --keys "$k" $K2 --frames 650 --no-bus --no-frames) ||
         { echo "sw: $r"; return 1; }
       ok sw "$r; $(grep -h '^tb: turbo' $O/sw.t.log)" ;;
firq)  grep -q "^PASS firq " $S && return 0
       # tools/cart/mkcart.py auto: enables the CART FIRQ itself, counts FIRQs at $0420 and FS polls at $0421
       python3 $ROOT/tools/cart/mkcart.py auto $O/firq.rom || return 1
       tb firq.1 --cart $O/firq.rom --cart-autorun --frames 240 --no-bus --no-frames --dump $O/firq.1.ram || return 1
       tb firq.t --cart $O/firq.rom --cart-autorun --frames 240 --no-bus --no-frames --dump $O/firq.t.ram --turbo 4 --iocheck || return 1
       r=$(python3 -c 'import sys; a, b = (open(f, "rb").read()[0x420:0x422] for f in sys.argv[1:]); print("FIRQs %d / %d, frames %d / %d" % (a[0], b[0], a[1], b[1]))
sys.exit(not all(m[1] >= 100 and abs(m[0] - m[1] / 10) <= 1.5 for m in (a, b)))' $O/firq.1.ram $O/firq.t.ram) ||
         { echo "firq: $r"; return 1; }
       ok firq "cartridge 1x / 16x: $r" ;;
dos)   grep -q "^PASS dos " $S && return 0
       python3 $ROOT/tools/dos/mkdisk.py $O/test.dsk --test > /dev/null || return 1
       dk='130:DIR\n;300:LOAD"HELLO"\n;450:RUN\n;550:SAVE"NEW"\n;750:DIR\n'
       tb dos.1 --dos $ROOT/roms/ddos10.rom --disk $O/test.dsk --disk-out $O/dos.1.dsk --keys "$dk" --frames 900 --no-bus --no-frames --dump $O/dos.1.ram || return 1
       tb dos.t --dos $ROOT/roms/ddos10.rom --disk $O/test.dsk --disk-out $O/dos.t.dsk --keys "$dk" --frames 900 --no-bus --no-frames --dump $O/dos.t.ram --turbo 4 --iocheck || return 1
       cmp -s $O/dos.1.dsk $O/dos.t.dsk || { echo "dos: disk images differ"; return 1; }
       $CK text $O/dos.1.ram > $O/dos.1.txt; $CK text $O/dos.t.ram > $O/dos.t.txt
       cmp -s $O/dos.1.txt $O/dos.t.txt || { echo "dos: screens differ"; diff $O/dos.1.txt $O/dos.t.txt | head; return 1; }
       ok dos "screen and disk image = 1x; $(grep -h '^tb: turbo' $O/dos.t.log)" ;;
tape)  grep -q "^PASS tape " $S && return 0
       python3 $ROOT/tools/tape/mkcas.py basic $O/basic.cas > /dev/null || return 1
       r=$(pair tape 4 "" --tape $O/basic.cas --tape-seed 1 --keys '66:CLOAD\n;220:RUN\n' --frames 300 --no-bus --no-frames) ||
         { echo "tape: $r"; return 1; }
       ok tape "$r; $(grep -h '^tb: turbo' $O/tape.t.log)" ;;
dbg)   grep -q "^PASS dbg " $S && return 0
       # in code with the interrupts masked (BASIC's cold start from the reset
       # entry) and at an EXECed RTS: the stops do not depend on the speed
       printf '%s\n' 'bp 0 b3b4' '40*s 1' '20*n' 's 500' '10*n' 'bc 0' 'bp 1 4e20' 'go' '3*s 1' > $O/dbg.dbg
       for v in 1 t; do a=; [ $v = t ] && a="--turbo 4"
         tb dbg.$v --keys '66:POKE20000,57:EXEC20000\n' --frames 160 --no-bus --no-frames --dbg $O/dbg.dbg $a || return 1
         cut -d' ' -f2- $O/dbg.$v/dbg.txt | grep -v '^END' > $O/dbg.$v.regs; done
       cmp -s $O/dbg.1.regs $O/dbg.t.regs || { echo "dbg: stops differ"; diff $O/dbg.1.regs $O/dbg.t.regs | head -4; return 1; }
       ok dbg "$(wc -l < $O/dbg.1.regs) stops: registers = 1x" ;;
coco)  grep -q "^PASS coco " $S && return 0
       for w in for print; do
         case $w in for) p='10 POKE1535,1:FORI=1TO1000:NEXT:POKE1535,2|' ;; print) p='10 POKE1535,1:FORI=1TO40:PRINT"HELLO WORLD";I:NEXT:POKE1535,2|' ;; esac
         k=$(keys "$p" 140)
         TB=$B/cocous${D1:+-d1}/Vdragon_core
         r=$(pair co$w 4 "" --machine cocous --rom $B/coco.rom --keys "$k" $K2 --frames 2000 --mark 5ff --no-bus --no-frames) ||
           { echo "coco $w: $r"; TB=$B/${D1:+d1/}Vdragon_core; return 1; }
         TB=$B/${D1:+d1/}Vdragon_core
         set -- $(mark $O/co$w.1.log 1) $(mark $O/co$w.1.log 2) $(mark $O/co$w.t.log 1) $(mark $O/co$w.t.log 2)
         v="$w x16 $(python3 -c "print('%.2f' % (($4 - $1) / (${10} - $7)))")"; echo "coco $v" >> $O/speed.txt; c="$c$v; "
       done
       ok coco "results = 1x; $c" ;;
fdos)  grep -q "^PASS fdos " $S && return 0
       python3 -c 'import sys; open(sys.argv[1], "wb").write(bytes([0x55, 2, 0x30, 0, 0x20, 0, 0x30, 0, 0xaa]) + bytes(range(256)) * 32)' $O/big.bin
       python3 $ROOT/tools/dos/mkdisk.py $O/fd.dsk BIG.BIN=$O/big.bin > /dev/null || return 1
       k=$(keys '10 POKE1535,1:DIR:COPY"BIG.BIN"TO"BIG2.BIN":DIR:POKE1535,2|' 130)
       fa="--dos $ROOT/roms/ddos10.rom --disk $O/fd.dsk $K2 --mark 5ff --no-frames"
       for v in 1 1f; do f=; [ $v = 1f ] && f=--fastdisk
         tb fd.$v $fa --keys "$k" --no-bus --frames 1300 --disk-out $O/fd.$v.dsk --dump $O/fd.$v.ram $f || return 1; done
       for v in t tf; do f=; [ $v = tf ] && f=--fastdisk
         tb fd.$v $fa --keys "$k" --no-bus --frames 1000 --disk-out $O/fd.$v.dsk --dump $O/fd.$v.ram --turbo 4 --iocheck $f || return 1; done
       for v in 1f t tf; do
         cmp -s $O/fd.1.dsk $O/fd.$v.dsk || { echo "fdos $v: disk images differ"; return 1; }
         $CK text $O/fd.1.ram > $O/fd.1.txt; $CK text $O/fd.$v.ram > $O/fd.$v.txt
         cmp -s $O/fd.1.txt $O/fd.$v.txt || { echo "fdos $v: screens differ"; diff $O/fd.1.txt $O/fd.$v.txt | head; return 1; }
       done
       set -- $(for v in 1 1f t tf; do mark $O/fd.$v.log 1; mark $O/fd.$v.log 2; done)
       [ -n "${24:-}" ] || { echo "fdos: a window is missing"; return 1; }
       r=$(python3 -c "import sys; a = [int(x) for x in sys.argv[1:]]; w1, wf1, wt, wf = (a[6 * i + 3] - a[6 * i] for i in range(4)); print('1x fast %.2f, 16x %.2f, 16x fast %.2f (x%.2f)' % (w1 / wf1, w1 / wt, w1 / wf, wt / wf)); sys.exit(min(w1 / wf1, wt / wf) < $FMIN)" "$@") ||
         { echo "fdos: $r"; return 1; }
       echo "fdos $r" >> $O/speed.txt
       ok fdos "1x fast and 16x (fast): screen and disk = 1x; windows vs 1x: $r" ;;
frsdos) grep -q "^PASS frsdos " $S && return 0
       python3 -c 'import sys
d = bytearray(b"\xff" * 161280); f = bytes([0, 0x20, 0, 0x40, 0]) + bytes(range(256)) * 32 + bytes([0xff, 0, 0, 0x40, 0])
d[:len(f)] = f; d[307 * 256:307 * 256 + 4] = bytes([1, 2, 3, 0xc6])   # granules 0-3 (track 0-1), FAT at 17/2
d[308 * 256:308 * 256 + 16] = b"BIG     BIN" + bytes([2, 0, 0, 0, 10])   # directory at 17/3
open(sys.argv[1], "wb").write(d)' $O/rs.dsk
       k=$(keys '10 CLEAR1000:LOADM"BIG":DIR:POKE1535,1:FORT=0TO1:FORS=1TO18:DSKI$0,T,S,A$,B$:NEXTS,T:POKE1535,2|' 170)
       TB=$B/cocous/Vdragon_core
       for v in 1 1f; do f=; [ $v = 1f ] && f=--fastdisk
         tb rs.$v --machine cocous --rom $B/coco.rom --dos $ROOT/roms/disk11.rom --disk $O/rs.dsk --keys "$k" $K2 --frames 2000 \
           --mark 5ff --no-bus --no-frames --dump $O/rs.$v.ram $f || { TB=$B/${D1:+d1/}Vdragon_core; return 1; }; done
       TB=$B/${D1:+d1/}Vdragon_core
       for v in 1 1f; do
         python3 -c 'import sys; sys.exit(open(sys.argv[1], "rb").read()[0x4000:0x6000] != bytes(range(256)) * 32)' $O/rs.$v.ram ||
           { echo "frsdos $v: the file is not in RAM"; return 1; }
         $CK text $O/rs.$v.ram > $O/rs.$v.txt; done
       cmp -s $O/rs.1.txt $O/rs.1f.txt || { echo "frsdos: screens differ"; diff $O/rs.1.txt $O/rs.1f.txt | head; return 1; }
       set -- $(mark $O/rs.1.log 1) $(mark $O/rs.1.log 2) $(mark $O/rs.1f.log 1) $(mark $O/rs.1f.log 2)
       [ -n "${12:-}" ] || { echo "frsdos: a window is missing"; return 1; }
       r=$(python3 -c "import sys; a = [int(x) for x in sys.argv[1:]]; x = (a[3] - a[0]) / (a[9] - a[6]); print('1x fast %.2f' % x); sys.exit(x < $RMIN)" "$@") ||
         { echo "frsdos: $r"; return 1; }
       echo "frsdos $r" >> $O/speed.txt
       ok frsdos "1x fast: the file in RAM and the screen = plain 1x; DSKI$ window vs 1x: $r" ;;
fos9)  grep -q "^PASS fos9 " $S && return 0
       cp ${OS9D:-$D32_REF/os9}/OS9-1.DSK $O/o9.dsk && chmod 644 $O/o9.dsk || return 1
       k='130:BOOT\n;1089:86/10/31 12:00:00\n;1224:COPY STARTUP X\n'
       m="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom --dos $ROOT/roms/ddos10.rom"
       $ROOT/tools/xroar-ref/run.sh $m --disk $O/o9.dsk --keys "$k" --frames 1800 --no-bus --no-events --no-frames --out $O/o9.x > /dev/null 2>&1 ||
         { echo "fos9: xroar failed"; return 1; }
       tb o9.1 $m --disk $O/o9.dsk --keys "$k" --frames 1800 --no-bus --no-frames --disk-out $O/o9.1.dsk --dump $O/o9.1.ram || return 1
       cmp -s $O/o9.x/disk.dsk $O/o9.1.dsk || { echo "fos9: 1x disk image != XRoar's"; return 1; }
       cmp -s $O/o9.dsk $O/o9.1.dsk && { echo "fos9: COPY wrote nothing"; return 1; }
       tb o9.tf $m --disk $O/o9.dsk --keys "$k" --frames 1800 --no-bus --no-frames --disk-out $O/o9.tf.dsk --dump $O/o9.tf.ram --turbo 4 --iocheck --fastdisk || return 1
       cmp -s $O/o9.1.dsk $O/o9.tf.dsk || { echo "fos9: 16x fast disk image != 1x's"; return 1; }
       cmp -s -i 47104 -n 512 $O/o9.1.ram $O/o9.tf.ram || { echo "fos9: 16x fast OS-9 screen != 1x's"; return 1; }
       rm -f $O/o9.dsk $O/o9.x/disk.dsk
       ok fos9 "1x disk image = XRoar's; 16x fast: OS-9 screen and disk image = 1x; $(grep -h '^tb: turbo' $O/o9.tf.log)" ;;
ffp32|ffp64|ffpcc) m=${1#ffp}; m=${m%%cc}; m=${m:-coco}; [ $m = 32 ] && m=d32; [ $m = 64 ] && m=d64
       grep -q "^PASS ffp $m " $S && return 0
       [ -s $O/fastfp.pat ] || python3 $ROOT/tools/fastfp/mkpat.py $O/fastfp.pat || return 1
       c=
       case $m in
       d32)  a= f0=66 ;;
       d64)  a="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom" f0=66 ;;
       coco) a="--machine cocous --rom $B/coco.rom" f0=140; TB=$B/cocous${D1:+-d1}/Vdragon_core ;;
       esac
       for w in fp arith; do
         case $w in fp) p='10 POKE1535,1:FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT:POKE1535,2|' ;; arith) p='10 POKE1535,1:FORI=1TO200:A=A+I*2-I/3:NEXT:POKE1535,2|' ;; esac
         k=$(keys "$p" $f0) n=f$m$w
         for v in t tp; do f=; [ $v = tp ] && f="--fastfp $O/fastfp.pat"
           tb $n.$v $a --keys "$k" $K2 --frames 2000 --mark 5ff --no-bus --no-frames --turbo 4 --iocheck --dump $O/$n.$v.ram $f ||
             { TB=$B/${D1:+d1/}Vdragon_core; return 1; }; done
         $CK same $O/$n.t.ram $O/$n.tp.ram > $O/$n.same || { cat $O/$n.same; TB=$B/${D1:+d1/}Vdragon_core; return 1; }
         grep -q '^tb: fastfp: [1-9]' $O/$n.tp.log || { echo "ffp $m $w: no swap"; TB=$B/${D1:+d1/}Vdragon_core; return 1; }
         set -- $(mark $O/$n.t.log 1) $(mark $O/$n.t.log 2) $(mark $O/$n.tp.log 1) $(mark $O/$n.tp.log 2)
         rm -f $O/$n.t.ram $O/$n.tp.ram
         v="$w 16x window $(($4 - $1)) -> $((${10} - $7)) ticks (x$(python3 -c "print('%.3f' % (($4 - $1) / (${10} - $7)))"))"
         echo "ffp $m $v" >> $O/speed.txt; c="$c$v; "
       done
       TB=$B/${D1:+d1/}Vdragon_core
       if [ $m = d32 ]; then
         tb fd32.1p --keys "$(keys '10 POKE1535,1:FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT:POKE1535,2|')" $K2 --frames 2000 --mark 5ff --no-bus --no-frames \
           --fastfp $O/fastfp.pat || return 1
         set -- $(mark $O/fd32.1p.log 1) $(mark $O/fd32.1p.log 2)
         x=$(sed -n 's/^# .*: window \([0-9]*\)-\([0-9]*\) .*/\1 \2/p' $ROOT/tools/m12/out/fp.summary)
         [ "$x" = "$1 $4" ] || { echo "ffp: 1x window with the patch $1-$4, XRoar $x"; return 1; }
         grep -q '^tb: fastfp: 0 swaps' $O/fd32.1p.log || { echo "ffp: a swap at 1x"; return 1; }
         c="${c}1x with the patch: fp window = XRoar's, no swap"
       fi
       ok ffp $m "results = without the patch; $c" ;;
ffpsw) grep -q "^PASS ffpsw " $S && return 0
       [ -s $O/fastfp.pat ] || python3 $ROOT/tools/fastfp/mkpat.py $O/fastfp.pat || return 1
       # RUN's Enter is at ~78M ticks (typing from frame 258); 1x phases of >= 1M ticks (62k cycles, 2 statements; a SQR statement is ~33k cycles at 1x: a
       # shorter one can end before a statement does, so no swap, as designed); 1x run ~900 frames
       k=$(keys '10 FORI=1TO200:A=A+SQR(I):NEXT:PRINTA|')
       r=$(pair ffpsw 4@0,0@80000000,2@82000000,0@83000000,3@84000000,0@85000000,4@87000000 "" --keys "$k" $K2 --frames 1100 --no-bus --no-frames \
         --fastfp $O/fastfp.pat) || { echo "ffpsw: $r"; return 1; }
       n=$(sed -n 's/^tb: fastfp: \([0-9]*\) swaps/\1/p' $O/ffpsw.t.log)
       [ "${n:-0}" -ge 6 ] || { echo "ffpsw: $n swaps"; return 1; }
       ok ffpsw "$r; $n swaps; $(grep -h '^tb: turbo' $O/ffpsw.t.log)" ;;
d64)   grep -q "^PASS d64 " $S && return 0
       r=$(pair d64 4 "" --machine dragon64 --rom $ROOT/roms/d64_1.rom --frames 150 --keys '66:PRINT 1+1\n' --no-bus --no-frames) ||
         { echo "d64: $r"; return 1; }
       ok d64 "$r" ;;
*) echo "unknown scenario $1"; return 1 ;;
esac; }

c=
for s; do sc $s || { echo "FAIL $s" >> $S; fail=1; }; done
exit $fail
