# D32Next M1 system test: rtl/dragon_core.v cold boot vs sim/golden/d32_boot
#   make            build + run FRAMES frames + compare with the golden (tracediff)
#   make build      Verilator model only
#   make run        run only (outputs in $(OUT))
#   make lint       verilator -Wall on the whole core
#   make m2         M2: PRINT 1+1 key script on XRoar and the RTL, compared
#   make cputest    6809 instruction-coverage ROMs on XRoar and the RTL, compared
#   make cart       test cartridges (tools/cart/mkcart.py) on XRoar and the RTL:
#                   autostart (CART FIRQ, keys) and a plain one run by EXEC
#   make warm       warm reset: POKE a marker, soft reset (XRoar reset button,
#                   xroar-ref --soft-reset), PRINT PEEK the marker; compared
#                   with stock XRoar (its soft reset includes mc6847_reset)
#   make dos        DragonDOS 1.0 and 1.2a cartridge + disk vs XRoar (below)
#   make ghost      several keys held at once (ghosting rectangles, a 14-key
#                   row/column chain, SHIFT combinations, SHIFT held while
#                   typing) on XRoar (xroar-ref --keydown) and the RTL, compared
#   make tape       CAS tapes (tools/tape/mkcas.py) on XRoar (xroar-ref --tape:
#                   -load-tape, tape fast/pad/rewrite off; patch 0006) and the
#                   RTL (media model behind dsk_*), compared incl. TAPE/MOTOR
#                   events: CLOAD+RUN then CLOAD at end of tape; CLOADM+EXEC;
#                   CLOAD"SECOND" from a two-file tape (dsk_size known);
#                   gapped ASCII file (motor stop/start between blocks);
#                   warm reset while the motor runs, then CLOAD again.
#                   TAPES='basic mc two gap warm' selects scenarios
#   FRAMES=n KEYS='F:TEXT' OUT=dir TBARGS='extra tb options'
ROOT    := $(abspath ../..)
FRAMES  ?= 70
OUT     ?= out
GOLDEN  ?= $(ROOT)/sim/golden/d32_boot
ROM     ?= $(ROOT)/roms/d32.rom
KEYS    ?=
TBARGS  ?=
B       := build
RTL     := $(addprefix $(ROOT)/rtl/,dragon_core.v mc6809i.v sam6883.v vdg6847.v pia6821.v wd2797.v cas_player.v)
VFLAGS  := -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal \
           -CFLAGS "-O2 -march=native" $(ROOT)/rtl/lint.vlt

.PHONY: all build run cmp lint clean m2 cart warm ghost tape
all: cmp

$(B)/ram_init.hex: $(GOLDEN)/ram_init.bin
	mkdir -p $(B)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

$(B)/Vdragon_core: tb.cpp $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module dragon_core \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/obj $(RTL) $(abspath tb.cpp) -o ../Vdragon_core
build: $(B)/Vdragon_core

run: $(B)/Vdragon_core
	mkdir -p $(OUT) && rm -f $(OUT)/last_*.ppm
	$(B)/Vdragon_core --rom $(ROM) --frames $(FRAMES) --out $(OUT) --events $(if $(KEYS),--keys '$(KEYS)') $(TBARGS)
	python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(OUT)/frames.bin $(OUT)/last --last --crop --ydouble > /dev/null
	mv $(OUT)/last_f*.ppm $(OUT)/last_frame.ppm

cmp: run
	python3 $(ROOT)/tools/tracediff --bus $(GOLDEN)/bus.txt.gz $(OUT)/bus.txt \
	  --frames $(GOLDEN)/frames.bin.gz $(OUT)/frames.bin --events $(GOLDEN)/events.txt.gz

lint:
	verilator --lint-only -Wall --top-module dragon_core $(ROOT)/rtl/lint.vlt $(RTL)

# M2: type PRINT 1+1 by key script on XRoar and the RTL, compare everything
M2KEYS := 66:PRINT 1+1\n
m2:
	$(ROOT)/tools/xroar-ref/run.sh --frames 150 --keys '$(M2KEYS)' --out out_m2/xroar > /dev/null 2>&1
	$(MAKE) run FRAMES=150 KEYS='$(M2KEYS)' OUT=out_m2/rtl
	python3 $(ROOT)/tools/tracediff --bus out_m2/xroar/bus.txt out_m2/rtl/bus.txt \
	  --frames out_m2/xroar/frames.bin out_m2/rtl/frames.bin --events out_m2/xroar/events.txt

clean:
	rm -rf $(B) out out_m2 out_cpu out_cart out_warm out_ghost out_dos out_tape

# Cartridges: name, frames, keys, cart args (run.sh and tb take the same ones)
CA := out_cart
cart: $(B)/Vdragon_core
	@mkdir -p $(CA); fail=0; \
	python3 $(ROOT)/tools/cart/mkcart.py auto $(CA)/auto.rom && \
	python3 $(ROOT)/tools/cart/mkcart.py exec $(CA)/exec.rom || exit 1; \
	one() { n=$$1; fr=$$2; k=$$3; shift 3; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --keys "$$k" "$$@" --out $(CA)/x$$n > /dev/null 2>&1 || return 1; \
	  $(MAKE) -s run FRAMES=$$fr KEYS="$$k" OUT=$(CA)/r$$n TBARGS="$$*" > /dev/null || return 1; \
	  echo "$$n: $$(grep -c ' c[0-9a-f]\{3\} R' $(CA)/x$$n/bus.txt) cartridge reads, $$(grep -c ' fff6 R' $(CA)/x$$n/bus.txt) FIRQs"; \
	  python3 $(ROOT)/tools/tracediff --bus $(CA)/x$$n/bus.txt $(CA)/r$$n/bus.txt \
	    --frames $(CA)/x$$n/frames.bin $(CA)/r$$n/frames.bin --events $(CA)/x$$n/events.txt | sed 's/^/    /'; \
	  python3 $(ROOT)/tools/tracediff --bus $(CA)/x$$n/bus.txt $(CA)/r$$n/bus.txt \
	    --frames $(CA)/x$$n/frames.bin $(CA)/r$$n/frames.bin --events $(CA)/x$$n/events.txt > /dev/null; }; \
	one auto 200 '140:A;165:\e' --cart $(CA)/auto.rom --cart-autorun || fail=1; \
	one exec 150 '66:EXEC 49152\n' --cart $(CA)/exec.rom || fail=1; \
	exit $$fail

# 6809 instruction coverage vs XRoar (tools/cputest/gen.py): PARTS ROMs, each
# run on XRoar (tools/xroar-ref) and the RTL twice, bus traces compared:
#   p<k>  HS IRQ only;   s<k>  plus the random scripted IRQ/FIRQ/NMI/HALT
#   schedule gen.py writes (xroar-ref patch 0003 / tb.cpp --irq/--firq/--nmi/--halt);
#   h<k>  HCF ROMs ($14/$15/$CD on pages 0/2/3) under the same kind of schedule;
#   a<k>_<v>  NMI arming ROMs (gen.py --arm k) with NMI asserted from tick 0
#         (v=0: held; v=1: released before the candidate, again at 60000);
#         a0_2 also holds HALT over the reset vector fetch;
#   y<k>  SYNC loops (gen.py --sync k) woken every 3000 ticks with a HALT pulse
#         swept around each wake-up.
PARTS ?= 8
SEED  ?= 1
CPUFRAMES ?= 22
CT    := out_cpu
HCF   := 14 15 cd 10,14 10,15 10,cd 11,14 11,15 11,cd
.PHONY: cputest
cputest: $(B)/Vdragon_core
	@mkdir -p $(CT); fail=0; \
	run() { n=$$1; rom=$$2; st=$$3; fr=$$4; end=$$5; set --; \
	  [ -n "$$st" ] && set -- --irq "$$(sed -n 's/^irq //p' $$st)" --firq "$$(sed -n 's/^firq //p' $$st)" \
	    --nmi "$$(sed -n 's/^nmi //p' $$st)" --halt "$$(sed -n 's/^halt //p' $$st)"; \
	  $(ROOT)/tools/xroar-ref/run.sh --rom $$rom --frames $$fr --no-frames --no-events "$$@" --out $(CT)/x$$n > /dev/null 2>&1 || return 1; \
	  mkdir -p $(CT)/r$$n; $(B)/Vdragon_core --rom $$rom --frames $$fr --no-frames "$$@" --out $(CT)/r$$n > /dev/null || return 1; \
	  x=$(CT)/x$$n/bus.txt; \
	  echo "$$n: IRQ $$(grep -c ' fff8 R' $$x), FIRQ $$(grep -c ' fff6 R' $$x), NMI $$(grep -c ' fffc R' $$x)," \
	    "SWIx $$(grep -c ' fff[24a] R' $$x), RESET $$(grep -c ' fffe R' $$x) vector reads;" \
	    "$$(grep -c ' ffff R' $$x) NVMA cycles; $$(if [ -z "$$end" ]; then echo "no end check"; elif grep -q " $$end R" $$x; then echo completed; else echo 'DID NOT COMPLETE'; fi)"; \
	  python3 $(ROOT)/tools/tracediff --bus $$x $(CT)/r$$n/bus.txt --context 12 | sed 's/^/    /'; \
	  python3 $(ROOT)/tools/tracediff --bus $$x $(CT)/r$$n/bus.txt > /dev/null; }; \
	for p in $$(seq 0 $$(($(PARTS)-1))); do \
	  end=$$(python3 $(ROOT)/tools/cputest/gen.py $(CT)/p$$p.rom --seed $(SEED) --part $$p --parts $(PARTS) --list $(CT)/p$$p.lst | sed 's/.*end loop at .//') || exit 1; \
	  run p$$p $(CT)/p$$p.rom "" $(CPUFRAMES) $$end || fail=1; \
	  end=$$(python3 $(ROOT)/tools/cputest/gen.py $(CT)/s$$p.rom --seed $(SEED) --part $$p --parts $(PARTS) --list $(CT)/s$$p.lst \
	    --stim $(CT)/s$$p.stim --stim-ticks $$(($(CPUFRAMES)*284544+300000)) | sed 's/.*end loop at .//') || exit 1; \
	  run s$$p $(CT)/s$$p.rom $(CT)/s$$p.stim $(CPUFRAMES) $$end || fail=1; \
	done; \
	i=0; for h in $(HCF); do \
	  python3 $(ROOT)/tools/cputest/gen.py $(CT)/h$$i.rom --seed $(SEED) --part $$i --hcf $$h --stim $(CT)/h$$i.stim --stim-ticks 600000 > /dev/null || exit 1; \
	  echo "h$$i = HCF $$h"; run h$$i $(CT)/h$$i.rom $(CT)/h$$i.stim 1 "" || fail=1; i=$$((i+1)); \
	done; \
	printf 'nmi 0-100000\n' > $(CT)/a_0.stim; printf 'nmi 0-40,60000-60100\n' > $(CT)/a_1.stim; \
	printf 'nmi 0-100000\nhalt 0-300\n' > $(CT)/a_2.stim; \
	k=0; while python3 $(ROOT)/tools/cputest/gen.py $(CT)/a$$k.rom --arm $$k 2> /dev/null; do \
	  for v in 0 1; do run a$${k}_$$v $(CT)/a$$k.rom $(CT)/a_$$v.stim 1 "" || fail=1; done; \
	  [ $$k = 0 ] && { run a0_2 $(CT)/a0.rom $(CT)/a_2.stim 1 "" || fail=1; }; k=$$((k+1)); \
	done; \
	for k in 0 1; do \
	  python3 $(ROOT)/tools/cputest/gen.py $(CT)/y$$k.rom --seed $(SEED) --sync $$k --stim $(CT)/y$$k.stim --stim-ticks 3000000 > /dev/null || exit 1; \
	  run y$$k $(CT)/y$$k.rom $(CT)/y$$k.stim 10 "" || fail=1; \
	done; exit $$fail

# Warm reset: the marker 77 at 30000 must survive; reset at tick WARM_T (mid-frame,
# BASIC idle at OK), XRoar resets after the CPU step containing that tick.
WARM_T    := 43100000
WARM_KEYS := 66:POKE30000,77\n;160:?PEEK(30000)\n
WO        := out_warm
warm: $(B)/Vdragon_core
	@mkdir -p $(WO)
	$(ROOT)/tools/xroar-ref/run.sh --frames 250 --keys '$(WARM_KEYS)' --soft-reset $(WARM_T) --out $(WO)/xroar > /dev/null 2>&1
	@t=$$(sed -n 's/^\([0-9]*\) RESET soft.*/\1/p' $(WO)/xroar/events.txt); echo "XRoar soft reset after the cycle ending at $$t"; \
	$(MAKE) -s run FRAMES=250 KEYS='$(WARM_KEYS)' OUT=$(WO)/rtl TBARGS="--warm-reset $$t" > /dev/null
	python3 $(ROOT)/tools/tracediff --bus $(WO)/xroar/bus.txt $(WO)/rtl/bus.txt \
	  --frames $(WO)/xroar/frames.bin $(WO)/rtl/frames.bin --events $(WO)/xroar/events.txt

# Ghosting: DSCAN = row*8+col held together (the ghost key in brackets).
# Row 6 only has ENTER, CLEAR, BREAK and SHIFT (cols 0,1,2,7; XRoar unmaps
# 0x33-0x36, the CoCo 3 keys).
#   A,B,9 [:]; SHIFT,SPACE,ENTER [X]; a 14-key chain joining every row and
#   column in one path (0,0)(0,1)(1,1)(1,3)(2,3)(2,4)(3,4)(3,5)(4,5)(4,6)(5,6)
#   (5,2)(6,2)(6,7), the longest propagation; BREAK,CLEAR,Z [Y]; SHIFT held
#   while "PRINT 1" is typed; SHIFT + / + ENTER
GHOST_DOWN := 70-76:0x11,0x12,0x09;82-88:0x37,0x2f,0x30;94-100:0,1,9,11,19,20,28,29,37,38,46,42,50,55;106-112:0x32,0x31,0x2a;118-160:0x37;166-172:0x37,0x0f,0x30
GHOST_KEYS := 120:PRINT 1\n
GO := out_ghost
ghost: $(B)/Vdragon_core
	@mkdir -p $(GO)
	$(ROOT)/tools/xroar-ref/run.sh --frames 180 --keys '$(GHOST_KEYS)' --keydown '$(GHOST_DOWN)' --out $(GO)/xroar > /dev/null 2>&1
	$(MAKE) -s run FRAMES=180 KEYS='$(GHOST_KEYS)' OUT=$(GO)/rtl TBARGS="--keydown '$(GHOST_DOWN)'" > /dev/null
	@echo "XRoar key matrix changes: $$(grep -c KEYS $(GO)/xroar/events.txt)"
	python3 $(ROOT)/tools/tracediff --bus $(GO)/xroar/bus.txt $(GO)/rtl/bus.txt \
	  --frames $(GO)/xroar/frames.bin $(GO)/rtl/frames.bin --events $(GO)/xroar/events.txt

# DragonDOS (rtl/wd2797.v) vs XRoar's DragonDOS cartridge, for each DOS ROM:
#   a<v>  boot with the DOS and no disk (200 frames)
#   d<v>  test disk (tools/dos/mkdisk.py --test) in drive 0: DIR, LOAD"HELLO",
#         RUN, SAVE"NEW", DIR; bus trace and frames compared, and the image
#         after the run (XRoar writes it back to its copy) compared with the
#         RTL's disk memory.  Disk-port acks come after random 1..63 clks.
#   v<v>  (DOS_VDK_ROMS) the same disk as a VDK image: DIR, LOAD"HELLO",
#         SAVE"V" (650 frames), image compared too (XRoar rewrites the header)
# The runs of one ROM go in parallel.  DOS_ROMS: ddos10 = DragonDOS 1.0,
# ddos12a = DragonDOS 1.2a (roms/, not committed).
DOS_ROMS ?= ddos10 ddos12a
DOS_KEYS := 130:DIR\n;300:LOAD"HELLO"\n;450:RUN\n;550:SAVE"NEW"\n;750:DIR\n
DOS_FRAMES := 900
DOS_VDK_ROMS ?= ddos10
DOS_VKEYS := 130:DIR\n;300:LOAD"HELLO"\n;450:SAVE"V"\n
DO := out_dos
.PHONY: dos
dos: $(B)/Vdragon_core
	@mkdir -p $(DO); python3 $(ROOT)/tools/dos/mkdisk.py $(DO)/test.dsk --test && \
	python3 $(ROOT)/tools/dos/mkdisk.py $(DO)/test.vdk --test || exit 1; \
	one() { n=$$1; fr=$$2; rom=$$3; disk=$$4; k=$$5; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --dos $(ROOT)/roms/$$rom.rom $${disk:+--disk $$disk} --keys "$$k" \
	    --out $(DO)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  mkdir -p $(DO)/r$$n; $(B)/Vdragon_core --rom $(ROM) --frames $$fr --dos $(ROOT)/roms/$$rom.rom --keys "$$k" \
	    $${disk:+--disk $$disk --disk-out $(DO)/r$$n/disk.dsk} --out $(DO)/r$$n > $(DO)/r$$n/tb.log || return 1; \
	  python3 $(ROOT)/tools/tracediff --bus $(DO)/x$$n/bus.txt $(DO)/r$$n/bus.txt \
	    --frames $(DO)/x$$n/frames.bin $(DO)/r$$n/frames.bin --events $(DO)/x$$n/events.txt > $(DO)/r$$n/diff.txt; r=$$?; \
	  if [ -n "$$disk" ]; then if cmp -s $(DO)/x$$n/disk.$${disk##*.} $(DO)/r$$n/disk.dsk; then echo "disk image: IDENTICAL" >> $(DO)/r$$n/diff.txt; \
	    else echo "disk image: DIFFERENT" >> $(DO)/r$$n/diff.txt; r=1; fi; fi; \
	  return $$r; }; \
	fail=0; for v in $(DOS_ROMS); do \
	  one a$$v 200 $$v "" "" & pa=$$!; \
	  one d$$v $(DOS_FRAMES) $$v $(DO)/test.dsk '$(DOS_KEYS)' & pd=$$!; \
	  wait $$pa || fail=1; wait $$pd || fail=1; \
	  for n in a$$v d$$v; do echo "$$n: $$(grep -c ' ff4[0-3] [RW]' $(DO)/x$$n/bus.txt) FDC accesses, $$(grep -c ' fffc R' $(DO)/x$$n/bus.txt) NMIs, $$(grep -c ' fff6 R' $(DO)/x$$n/bus.txt) FIRQs"; \
	    sed 's/^/    /' $(DO)/r$$n/diff.txt; grep -h wd2797 $(DO)/r$$n/tb.log | sed 's/^/    /'; done; \
	done; \
	for v in $(DOS_VDK_ROMS); do one v$$v 650 $$v $(DO)/test.vdk '$(DOS_VKEYS)' || fail=1; \
	  echo "v$$v: $$(grep -c ' ff4[0-3] [RW]' $(DO)/xv$$v/bus.txt) FDC accesses (VDK)"; \
	  sed 's/^/    /' $(DO)/rv$$v/diff.txt; grep -h wd2797 $(DO)/rv$$v/tb.log | sed 's/^/    /'; done; \
	exit $$fail

# Tapes: name, frames, keys, tb args (the media model's seed; dsk_size given
# or not), XA = extra run.sh args.  XRoar and the RTL run the same key script
# (and soft reset); bus trace, frames and the TAPE/MOTOR event lines must be
# identical.  dos: the same with the DragonDOS cartridge (roms/ddos10.rom) in
# and no disk, as the board's default build runs a tape.
TA := out_tape
TAPES ?= basic mc two gap warm dos
tape: $(B)/Vdragon_core
	@mkdir -p $(TA); fail=0; \
	for k in basic mc two gap; do python3 $(ROOT)/tools/tape/mkcas.py $$k $(TA)/$$k.cas > /dev/null || exit 1; done; \
	one() { n=$$1; fr=$$2; k=$$3; c=$$4; shift 4; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --keys "$$k" --tape $(TA)/$$c.cas $$XA --out $(TA)/x$$n > /dev/null 2>&1 || return 1; \
	  w=$$(sed -n 's/^\([0-9]*\) RESET soft.*/--warm-reset \1/p' $(TA)/x$$n/events.txt); \
	  $(MAKE) -s run FRAMES=$$fr KEYS="$$k" OUT=$(TA)/r$$n TBARGS="--tape $(TA)/$$c.cas $$w $$*" > /dev/null || return 1; \
	  grep -E ' (MOTOR|TAPE) ' $(TA)/x$$n/events.txt > $(TA)/x$$n/tape.txt; \
	  grep -E ' (MOTOR|TAPE) ' $(TA)/r$$n/events.txt > $(TA)/r$$n/tape.txt; \
	  echo "$$n: $$(grep -c 'MOTOR 1' $(TA)/x$$n/tape.txt) motor-on, $$(grep -c ' TAPE ' $(TA)/x$$n/tape.txt) level changes" \
	    "(last $$(grep ' TAPE ' $(TA)/x$$n/tape.txt | tail -1 | cut -d' ' -f1)), $$(grep -c ' ff20 R' $(TA)/x$$n/bus.txt) PIA1 PA reads"; \
	  if cmp -s $(TA)/x$$n/tape.txt $(TA)/r$$n/tape.txt; then echo "    TAPE/MOTOR events IDENTICAL"; \
	  else echo "    TAPE/MOTOR events DIFFER:"; diff $(TA)/x$$n/tape.txt $(TA)/r$$n/tape.txt | head -5; return 1; fi; \
	  python3 $(ROOT)/tools/tracediff --bus $(TA)/x$$n/bus.txt $(TA)/r$$n/bus.txt \
	    --frames $(TA)/x$$n/frames.bin $(TA)/r$$n/frames.bin --events $(TA)/x$$n/events.txt | sed 's/^/    /'; \
	  python3 $(ROOT)/tools/tracediff --bus $(TA)/x$$n/bus.txt $(TA)/r$$n/bus.txt \
	    --frames $(TA)/x$$n/frames.bin $(TA)/r$$n/frames.bin --events $(TA)/x$$n/events.txt > /dev/null; }; \
	for t in $(TAPES); do XA=; case $$t in \
	  basic) one basic 300 '66:CLOAD\n;220:RUN\n;250:CLOAD\n' basic --tape-seed 1 ;; \
	  mc)    one mc 410 '66:CLOADM\n;365:EXEC\n' mc --tape-seed 2 ;; \
	  two)   one two 370 '66:CLOAD"SECOND"\n;335:RUN\n' two --tape-seed 3 --tape-size ;; \
	  gap)   one gap 380 '66:CLOAD\n;345:RUN\n' gap --tape-seed 4 ;; \
	  warm)  XA='--soft-reset 32000000'; one warm 320 '66:CLOAD\n;140:CLOAD\n' basic --tape-seed 5 ;; \
	  dos)   XA='--dos $(ROOT)/roms/ddos10.rom'; one dos 330 '130:CLOAD\n;290:RUN\n' basic --tape-seed 6 --dos $(ROOT)/roms/ddos10.rom ;; \
	  *) echo "tape: unknown scenario $$t"; false ;; \
	  esac || fail=1; done; \
	exit $$fail
