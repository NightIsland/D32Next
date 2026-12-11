# D32Next M1 system test: rtl/dragon_core.v cold boot vs sim/golden/d32_boot
#   make            build + run FRAMES frames + compare with the golden (tracediff)
#   make build      Verilator model only
#   make run        run only (outputs in $(OUT))
#   make lint       verilator -Wall on the whole core
#   make m2         M2: PRINT 1+1 key script on XRoar and the RTL, compared
#   make cputest    6809 instruction-coverage ROMs on XRoar and the RTL, compared
#   make cart       test cartridges (tools/cart/mkcart.py) on XRoar and the RTL:
#                   autostart (CART FIRQ, keys) and a plain one run by EXEC;
#                   midrow (M5g): text-row bytes rewritten between the row's
#                   scanlines (HS-synced loop), no HAZARD fetches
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
#   make fmt        M5e disk formatting: DragonDOS DSKINIT on blank disks vs
#                   XRoar, incl. image growth (below; ~1.5 h, 2 cores)
#   make rec        M5f tape recording: CSAVE / CSAVEM / a BASIC POKE saver on
#                   XRoar (-tape-write, xroar-ref --tape-write) and the RTL
#                   (recorder ring -> fw/caswr.c), bus trace and the .CAS file
#                   compared byte for byte (below; RECS='...' selects)
#   make cue        M5g CUE playback: .CAS files with a CUE trailer (written
#                   by XRoar's -tape-write, and a synthetic one) mounted as the
#                   helper does (tb --tape-cue) vs XRoar -load-tape (below)
#   make tapefast   fast tape loading (XRoar -tape-fast, rtl/cas_fast.v) vs
#                   XRoar with fast on: trap logs and RAM compared (below;
#                   TFS='...' selects; needs xroar-ref with patch 0011)
#   make rate       M10.1 SAM rate pokes: R0=1 (POKE 65495,0, address-dependent
#                   fast) with a TIMER loop printed at that rate, back with
#                   POKE 65494,0; R1=1 (POKE 65497,0, no video DMA) loop, back
#                   with POKE 65496,0.  Bus + frames vs XRoar (R1 lines masked,
#                   frames after the return compared); RATES='r0 r1' selects
#   make media      M5b media service: two drives, 80T DS, write protect,
#                   disk + tape, random pauses (below); MEDIA='...' selects
#   make d64        M6 Dragon 64 (XRoar -machine dragon64) vs XRoar: boot,
#                   64K mode + RAM test, ACIA, warm reset, DragonDOS (below)
#   make tmgtest    Stewart Orchard's tmgtest v1.3 (PAL Dragon video timing) on
#                   Dragon 32 and 64 vs XRoar, every menu page (below)
#   make mmu        M9.2 i-MMU-nity vs XRoar iMMUnity; mmuoff, os9l2 (below)
#   make becker     P1 Becker port (DriveWire) vs XRoar -cart-becker (below);
#                   BKS='...' selects
#   make snap       snapshot round trip (snap1, below): save at random ticks,
#                   load into a fresh run, continue = the uninterrupted run;
#                   snap-short (2 ticks, 6 scenarios + mutants); snapchain:
#                   tools/snap/chain.py --check (completeness, layout)
#   make coco       M7 Tandy CoCo (dragon_core COCO = 1) vs XRoar -machine
#                   cocous / coco / coco2bus (below); COS='...' selects
#   make fmt-short / os9-short / media-short / coco-short: the smoke-tier
#                   subsets of fmt / os9 / media / coco (5-15 min each);
#                   dos-short / d64-short / turbo-d1-short / mmuoff-short /
#                   os9l2-short: the per-branch subsets (tools/gates.sh table)
#   FRAMES=n KEYS='F:TEXT' OUT=dir TBARGS='extra tb options'
#   J=1: the scenarios of a target one at a time (default 2: two at once;
#   tools/gates.sh uses 1 so that at most two heavy sims run)
#   Every scenario deletes its bus/event/frame traces once compared.
ROOT    := $(abspath ../..)
FRAMES  ?= 70
OUT     ?= out
GOLDEN  ?= $(ROOT)/sim/golden/d32_boot
ROM     ?= $(ROOT)/roms/d32.rom
KEYS    ?=
TBARGS  ?=
J       ?= 2
B       := build
RTL     := $(addprefix $(ROOT)/rtl/,dragon_core.v mc6809i.v sam6883.v vdg6847.v pia6821.v wd2797.v cas_player.v cas_fast.v)
VFLAGS  := -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal \
           -CFLAGS "-O2" $(ROOT)/rtl/lint.vlt

.PHONY: all build run cmp lint clean m2 cart tmgtest tmgtest-short warm ghost tape media fmt rec cue rate d64 coco os9 mmu
all: cmp

$(B)/ram_init.hex: $(GOLDEN)/ram_init.bin
	mkdir -p $(B)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

$(B)/Vdragon_core: tb.cpp $(ROOT)/fw/caswr.c $(ROOT)/fw/caswr.h $(ROOT)/tools/dw/dwserver.h $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module dragon_core \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/obj $(RTL) $(abspath tb.cpp) $(ROOT)/fw/caswr.c -o ../Vdragon_core
build: $(B)/Vdragon_core

run: $(B)/Vdragon_core
	mkdir -p $(OUT) && rm -f $(OUT)/last_*.ppm
	$(B)/Vdragon_core --rom $(ROM) --frames $(FRAMES) --out $(OUT) --events $(if $(KEYS),--keys '$(KEYS)') $(TBARGS)
	python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(OUT)/frames.bin $(OUT)/last --last --crop --ydouble > /dev/null
	mv $(OUT)/last_f*.ppm $(OUT)/last_frame.ppm

# XRoar's Dragon 32 cold boot (ROM-derived, so not committed): made from roms/ on
# first use and checked against the committed md5sums.txt
$(GOLDEN)/bus.txt.gz:
	$(ROOT)/tools/xroar-ref/run.sh --frames 70 --gzip --out $(GOLDEN) > /dev/null 2>&1
	cd $(GOLDEN) && for f in bus.txt events.txt frames.bin; do zcat $$f.gz | md5sum | sed "s/-$$/$$f/"; done > md5.new && \
	  md5sum ram_init.bin >> md5.new && cmp md5.new md5sums.txt && rm md5.new

cmp: run $(GOLDEN)/bus.txt.gz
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
	rm -f out_m2/*/bus.txt out_m2/*/events.txt out_m2/*/frames.bin

clean:
	rm -rf $(B) out out_m2 out_cpu out_cart out_warm out_ghost out_dos out_tape out_media out_fmt out_rec out_cue out_rate out_d64 out_coco out_os9 out_tmgtest out_becker out_snap

# Cartridges: name, frames, keys, cart args (run.sh and tb take the same ones)
CA := out_cart
cart: $(B)/Vdragon_core
	@mkdir -p $(CA); fail=0; \
	python3 $(ROOT)/tools/cart/mkcart.py auto $(CA)/auto.rom && \
	python3 $(ROOT)/tools/cart/mkcart.py exec $(CA)/exec.rom && \
	python3 $(ROOT)/tools/cart/mkcart.py midrow $(CA)/midrow.rom || exit 1; \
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
	one midrow 160 '66:EXEC 49152\n' --cart $(CA)/midrow.rom || fail=1; \
	h=$$(awk '/HAZARD/ && $$1 > 20000000' $(CA)/xmidrow/events.txt | wc -l); \
	echo "    midrow: $$(grep -c ' 04b[fa] W' $(CA)/xmidrow/bus.txt) row-5 writes, $$h HAZARD fetches after the boot"; [ $$h = 0 ] || fail=1; \
	rm -f $(CA)/[xr]*/bus.txt $(CA)/[xr]*/events.txt $(CA)/[xr]*/frames.bin; exit $$fail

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
	  python3 $(ROOT)/tools/tracediff --bus $$x $(CT)/r$$n/bus.txt > /dev/null; r=$$?; rm -f $$x $(CT)/r$$n/bus.txt; return $$r; }; \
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
	rm -f $(WO)/*/bus.txt $(WO)/*/events.txt $(WO)/*/frames.bin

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
	rm -f $(GO)/*/bus.txt $(GO)/*/events.txt $(GO)/*/frames.bin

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
	  if [ $(J) -gt 1 ]; then \
	    one a$$v 200 $$v "" "" & pa=$$!; \
	    one d$$v $(DOS_FRAMES) $$v $(DO)/test.dsk '$(DOS_KEYS)' & pd=$$!; \
	    wait $$pa || fail=1; wait $$pd || fail=1; \
	  else one a$$v 200 $$v "" "" || fail=1; one d$$v $(DOS_FRAMES) $$v $(DO)/test.dsk '$(DOS_KEYS)' || fail=1; fi; \
	  for n in a$$v d$$v; do echo "$$n: $$(grep -c ' ff4[0-3] [RW]' $(DO)/x$$n/bus.txt) FDC accesses, $$(grep -c ' fffc R' $(DO)/x$$n/bus.txt) NMIs, $$(grep -c ' fff6 R' $(DO)/x$$n/bus.txt) FIRQs"; \
	    sed 's/^/    /' $(DO)/r$$n/diff.txt; grep -h wd2797 $(DO)/r$$n/tb.log | sed 's/^/    /'; \
	    rm -f $(DO)/[xr]$$n/bus.txt $(DO)/[xr]$$n/events.txt $(DO)/[xr]$$n/frames.bin; done; \
	done; \
	for v in $(DOS_VDK_ROMS); do one v$$v 650 $$v $(DO)/test.vdk '$(DOS_VKEYS)' || fail=1; \
	  echo "v$$v: $$(grep -c ' ff4[0-3] [RW]' $(DO)/xv$$v/bus.txt) FDC accesses (VDK)"; \
	  sed 's/^/    /' $(DO)/rv$$v/diff.txt; grep -h wd2797 $(DO)/rv$$v/tb.log | sed 's/^/    /'; \
	  rm -f $(DO)/[xr]v$$v/bus.txt $(DO)/[xr]v$$v/events.txt $(DO)/[xr]v$$v/frames.bin; done; \
	exit $$fail

# per-branch: dos-short = DragonDOS 1.0 only (a, d: boot, DIR, LOAD, RUN, SAVE)
.PHONY: dos-short
dos-short:
	$(MAKE) dos DOS_ROMS=ddos10 DOS_VDK_ROMS=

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
	    --frames $(TA)/x$$n/frames.bin $(TA)/r$$n/frames.bin --events $(TA)/x$$n/events.txt > /dev/null; r=$$?; \
	  rm -f $(TA)/[xr]$$n/bus.txt $(TA)/[xr]$$n/events.txt $(TA)/[xr]$$n/frames.bin; return $$r; }; \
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

# M5b media (D32Next): XRoar vs the RTL with the media descriptors (drives at
# unaligned SRAM bases, dirty bitmap checked by the tb at the end of every
# run).  Disk images after the run compared with XRoar's write-back (data
# after the header: XRoar writes a JVC header for a DS disk).  <v> = DOS ROM.
#   two<v>  drive 1 test disk, drive 2 empty: DIR, COPY HELLO.BAS to drive 2,
#           DIR2, LOAD"HELLO:2", RUN
#   ds<v>   80T DS 720K headerless (XRoar's >= 88 cylinders rule): DIR, LOAD
#           and RUN FAR.BAS (side 1, cylinder 79), SAVE"NEW", DIR
#   wp      write protect: RTL JVC + CTRL write-protect bit, XRoar the same
#           disk as a VDK with the write-protect flag: DIR, SAVE -> ?WP ERROR
#   wpv     the RTL with that VDK (header flag) itself
#   dt      tape + disk: CLOAD, RUN, SAVE"T" to disk, DIR
#   dtp     dt with 60 random pauses (pause input; an XRoar run as dt's)
MO := out_media
MEDIA ?= twoddos10 twoddos12a dsddos10 dsddos12a wp wpv dt dtp
MK2 := 130:DIR\n;250:COPY"HELLO.BAS"TO"HELLO.BAS:2"\n;620:DIR2\n;770:LOAD"HELLO:2"\n;900:RUN\n
MKDS := 130:DIR\n;280:LOAD"FAR"\n;400:RUN\n;480:SAVE"NEW"\n;800:DIR\n
MKWP := 130:DIR\n;250:SAVE"X"\n
MKDT := 130:CLOAD\n;290:RUN\n;330:SAVE"T"\n;560:DIR\n
media: $(B)/Vdragon_core
	@mkdir -p $(MO); M=$(ROOT)/tools/dos/mkdisk.py; \
	python3 $$M $(MO)/t.dsk --test && python3 $$M $(MO)/e.dsk --empty && python3 $$M $(MO)/ds.dsk --test-ds && \
	python3 $$M --wp $(MO)/twp.vdk --test && python3 $(ROOT)/tools/tape/mkcas.py basic $(MO)/basic.cas > /dev/null || exit 1; \
	one() { n=$$1; fr=$$2; rom=$$3; k=$$4; xa=$$5; ra=$$6; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --dos $(ROOT)/roms/$$rom.rom $$xa --keys "$$k" \
	    --out $(MO)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  mkdir -p $(MO)/r$$n; $(B)/Vdragon_core --rom $(ROM) --frames $$fr --dos $(ROOT)/roms/$$rom.rom --keys "$$k" \
	    $$ra --out $(MO)/r$$n > $(MO)/r$$n/tb.log 2>&1 || { tail -2 $(MO)/r$$n/tb.log; return 1; }; \
	  python3 $(ROOT)/tools/tracediff --bus $(MO)/x$$n/bus.txt $(MO)/r$$n/bus.txt \
	    --frames $(MO)/x$$n/frames.bin $(MO)/r$$n/frames.bin --events $(MO)/x$$n/events.txt > $(MO)/r$$n/diff.txt; r=$$?; \
	  for d in 0 1; do [ -f $(MO)/r$$n/disk$$d.dsk ] || continue; x=$$(ls $(MO)/x$$n/disk$$( [ $$d = 0 ] || echo $$d).* | grep -v bak); \
	    if python3 -c "import sys; a=open(sys.argv[1],'rb').read(); b=open(sys.argv[2],'rb').read(); sys.exit(a[len(a)%256:]!=b[len(b)%256:])" $$x $(MO)/r$$n/disk$$d.dsk; \
	    then echo "drive $$d image: IDENTICAL" >> $(MO)/r$$n/diff.txt; else echo "drive $$d image: DIFFERENT" >> $(MO)/r$$n/diff.txt; r=1; fi; done; \
	  if [ -f $(MO)/r$$n/events.txt ]; then grep -E ' (MOTOR|TAPE) ' $(MO)/x$$n/events.txt > $(MO)/x$$n/tape.txt; \
	    grep -E ' (MOTOR|TAPE) ' $(MO)/r$$n/events.txt > $(MO)/r$$n/tape.txt; \
	    if cmp -s $(MO)/x$$n/tape.txt $(MO)/r$$n/tape.txt; then echo "TAPE/MOTOR events ($$(wc -l < $(MO)/x$$n/tape.txt)): IDENTICAL" >> $(MO)/r$$n/diff.txt; \
	    else echo "TAPE/MOTOR events: DIFFERENT" >> $(MO)/r$$n/diff.txt; r=1; fi; fi; \
	  echo "$$n: $$(grep -c ' ff4[0-3] [RW]' $(MO)/x$$n/bus.txt) FDC accesses, $$(grep -c ' ff48 W' $(MO)/x$$n/bus.txt) latch writes"; \
	  sed 's/^/    /' $(MO)/r$$n/diff.txt; grep -h 'wd2797\|tb: [0-9]* media\|pauses' $(MO)/r$$n/tb.log | sed 's/^/    /'; \
	  rm -f $(MO)/[xr]$$n/frames.bin $(MO)/[xr]$$n/bus.txt $(MO)/[xr]$$n/events.txt; return $$r; }; \
	sc() { case $$1 in \
	  two*) one $$1 1000 $${1#two} '$(MK2)' "--disk $(MO)/t.dsk --disk1 $(MO)/e.dsk" \
	          "--disk $(MO)/t.dsk --disk1 $(MO)/e.dsk --disk0-out $(MO)/r$$1/disk0.dsk --disk1-out $(MO)/r$$1/disk1.dsk --dsk-seed 11" ;; \
	  ds*)  one $$1 900 $${1#ds} '$(MKDS)' "--disk $(MO)/ds.dsk" "--disk $(MO)/ds.dsk --disk0-out $(MO)/r$$1/disk0.dsk --dsk-seed 12" ;; \
	  wp)   one wp 400 ddos10 '$(MKWP)' "--disk $(MO)/twp.vdk" "--disk $(MO)/t.dsk --wp 0 --disk0-out $(MO)/rwp/disk0.dsk" ;; \
	  wpv)  one wpv 400 ddos10 '$(MKWP)' "--disk $(MO)/twp.vdk" "--disk $(MO)/twp.vdk --disk0-out $(MO)/rwpv/disk0.dsk" ;; \
	  dt)   one dt 700 ddos10 '$(MKDT)' "--disk $(MO)/t.dsk --tape $(MO)/basic.cas" \
	          "--disk $(MO)/t.dsk --tape $(MO)/basic.cas --disk0-out $(MO)/rdt/disk0.dsk --tape-seed 7 --events" ;; \
	  dtp)  one dtp 700 ddos10 '$(MKDT)' "--disk $(MO)/t.dsk --tape $(MO)/basic.cas" \
	          "--disk $(MO)/t.dsk --tape $(MO)/basic.cas --disk0-out $(MO)/rdtp/disk0.dsk --tape-seed 8 --pause 60,3 --events" ;; \
	  *) echo "media: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(MEDIA); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(MO)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(MO)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(MO)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(MO)/$$b.log; fi; \
	done; exit $$fail

# media-short (smoke tier): dtp only, tape + disk arbitration with pauses
.PHONY: media-short
media-short:
	$(MAKE) media MEDIA=dtp

# M5e disk formatting (D32Next): DSKINIT on a blank disk (all bytes 0: raw
# 40 x 1 b.dsk, or a VDK with XRoar's header b.vdk, as the menu's "New blank
# disk" makes), until DSKINIT has printed OK.  The bus traces must be
# identical and the RTL's image (written as XRoar's vdisk_save writes it when
# the image grew; tb --diskN-out) byte-identical to the file XRoar saved.
#   f<v>   DSKINIT (40 x 1) on b.dsk (no growth); f12v the same on b.vdk
#   t12    DSKINIT1,2 (40 x 2) on b.dsk: grows a side (split layout, JVC header)
#   s12    DSKINIT1,1,80 (80 x 1) on b.dsk: grows cylinders
#   g10    DSKINIT1,2,80 (80 x 2) on b.vdk: both, VDK header rewritten
#   q10    short (fmt-short): DSKINIT1,2 on b4.vdk (4 x 1), stopped at frame
#          485, between Write Tracks: 7 cylinders x 2 sides formatted, grows
#          sides and cylinders (VDK header rewritten).  No verify reads, no
#          directory writes, no OK.
#   w      short: tools/cart/mkcart.py wtrack as the DOS ROM (DSKINIT's Write
#          Track loop, cylinders 0-2 both sides) on b.vdk: grows a side
FO := out_fmt
FMT ?= g10 s12 t12 f10 f12v
fmt: $(B)/Vdragon_core
	@mkdir -p $(FO); python3 -c "open('$(FO)/b.dsk','wb').write(bytes(184320)); \
	  open('$(FO)/b.vdk','wb').write(bytes([0x64,0x6b,12,0,0x10,0x10,0x58,0,40,1,0,0])+bytes(184320)); \
	  open('$(FO)/b4.vdk','wb').write(bytes([0x64,0x6b,12,0,0x10,0x10,0x58,0,4,1,0,0])+bytes(18432))" && \
	python3 $(ROOT)/tools/cart/mkcart.py wtrack $(FO)/wt.rom || exit 1; \
	one() { n=$$1; fr=$$2; rom=$(ROOT)/roms/$$3.rom; k=$$4; img=$(FO)/$${6:-b}.$$5; [ $$3 = wt ] && rom=$(FO)/wt.rom; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --dos $$rom --disk $$img --keys "130:$$k\n" \
	    --no-frames --no-events --out $(FO)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  mkdir -p $(FO)/r$$n; $(B)/Vdragon_core --rom $(ROM) --frames $$fr --dos $$rom --keys "130:$$k\n" \
	    --disk $$img --disk0-out $(FO)/r$$n/disk.$$5 --dsk-seed 13 --no-frames --out $(FO)/r$$n > $(FO)/r$$n/tb.log 2>&1 \
	    || { tail -2 $(FO)/r$$n/tb.log; return 1; }; \
	  python3 $(ROOT)/tools/tracediff --bus $(FO)/x$$n/bus.txt $(FO)/r$$n/bus.txt > $(FO)/r$$n/diff.txt; r=$$?; \
	  if cmp -s $(FO)/x$$n/disk.$$5 $(FO)/r$$n/disk.$$5; then echo "image ($$(wc -c < $(FO)/x$$n/disk.$$5) bytes): IDENTICAL" >> $(FO)/r$$n/diff.txt; \
	  else echo "image: DIFFERENT ($$(wc -c < $(FO)/x$$n/disk.$$5) / $$(wc -c < $(FO)/r$$n/disk.$$5) bytes)" >> $(FO)/r$$n/diff.txt; r=1; fi; \
	  echo "$$n ($$3 $$k, $$5): $$(grep -c ' ff4[0-3] [RW]' $(FO)/x$$n/bus.txt) FDC accesses"; \
	  sed 's/^/    /' $(FO)/r$$n/diff.txt; grep -h 'wd2797\|tb: drive' $(FO)/r$$n/tb.log | sed 's/^/    /'; \
	  rm -f $(FO)/x$$n/bus.txt $(FO)/r$$n/bus.txt; return $$r; }; \
	sc() { case $$1 in \
	  f10)  one f10 3300 ddos10 DSKINIT dsk ;; \
	  f12v) one f12v 3300 ddos12a DSKINIT vdk ;; \
	  t12)  one t12 4500 ddos12a DSKINIT1,2 dsk ;; \
	  s12)  one s12 6500 ddos12a DSKINIT1,1,80 dsk ;; \
	  g10)  one g10 8500 ddos10 DSKINIT1,2,80 vdk ;; \
	  q10)  one q10 485 ddos10 DSKINIT1,2 vdk b4 ;; \
	  w)    one w 260 wt G vdk ;; \
	  *) echo "fmt: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(FMT); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(FO)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(FO)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(FO)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(FO)/$$b.log; fi; \
	done; exit $$fail

# fmt-short (smoke tier): q10 w, a few cylinders formatted, image growth
.PHONY: fmt-short
fmt-short:
	$(MAKE) fmt FMT='q10 w'

# M5f tape recording (D32Next): XRoar writes DIR/tapeout.cas (-tape-write,
# opened after the start-up reset, closed at exit); the RTL's recorder,
# armed from the reset, feeds fw/caswr.c (tb --rec).  Bus traces identical and
# the two .CAS files byte-identical (CUE trailer included).
#   csave   10 PRINT"HI", CSAVE"A", CSAVEM"B",1024,3071,1024 (2 KiB, 9 blocks)
#           to a new file
#   poke    a BASIC saver: motor on by POKE 65313, 150 PA7 pulse pairs by
#           POKE 65312, motor off (slow irregular pulses, no ROM routine)
#   app     CSAVE"C" appended to csave's file (with CUE data: appended)
#   plain   CSAVE"C" onto a plain .CAS (tools/tape/mkcas.py; no CUE data:
#           XRoar's writer zeroes it at the first sample, then writes)
#   warm    soft reset during CSAVEM's data (XRoar closes the output; the
#           RTL's close + re-open must leave the same file)
#   pause   app with 60 random pauses (no XRoar run of its own)
RO := out_rec
RECS ?= csave poke app plain warm pause
RK_C := 66:10 PRINT"HI"\n;160:CSAVE"A"\n;400:CSAVEM"B",1024,3071,1024\n
RK_P := 66:POKE65313,60:FORI=1TO150:POKE65312,252:POKE65312,0:NEXT:POKE65313,52\n
RK_A := 66:20 PRINT"YO"\n;160:CSAVE"C"\n
RK_W := 66:CSAVEM"W",1024,3071,1024\n
rec: $(B)/Vdragon_core
	@mkdir -p $(RO); python3 $(ROOT)/tools/tape/mkcas.py basic $(RO)/plain.cas > /dev/null || exit 1; \
	one() { n=$$1; fr=$$2; k=$$3; tw=$$4; xn=$$5; shift 5; \
	  if [ $$xn = $$n ]; then $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --keys "$$k" --tape-write $$tw $$XA \
	    --no-frames --out $(RO)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; fi; \
	  w=$$(sed -n 's/^\([0-9]*\) RESET soft.*/--warm-reset \1/p' $(RO)/x$$xn/events.txt); \
	  mkdir -p $(RO)/r$$n; $(B)/Vdragon_core --rom $(ROM) --frames $$fr --keys "$$k" --no-frames $$w \
	    --rec $(RO)/r$$n/rec.cas $$([ $$tw = new ] || echo --rec-in $$tw) "$$@" --out $(RO)/r$$n > $(RO)/r$$n/tb.log 2>&1 \
	    || { tail -2 $(RO)/r$$n/tb.log; return 1; }; \
	  python3 $(ROOT)/tools/tracediff --bus $(RO)/x$$xn/bus.txt $(RO)/r$$n/bus.txt > $(RO)/r$$n/diff.txt; r=$$?; \
	  if cmp -s $(RO)/x$$xn/tapeout.cas $(RO)/r$$n/rec.cas; then echo ".CAS ($$(wc -c < $(RO)/r$$n/rec.cas) bytes): IDENTICAL" >> $(RO)/r$$n/diff.txt; \
	  else echo ".CAS: DIFFERENT ($$(wc -c < $(RO)/x$$xn/tapeout.cas) / $$(wc -c < $(RO)/r$$n/rec.cas) bytes)" >> $(RO)/r$$n/diff.txt; r=1; fi; \
	  echo "$$n: $$(grep -c 'MOTOR 1' $(RO)/x$$xn/events.txt) motor-on, $$(grep -c ' ff20 W' $(RO)/x$$xn/bus.txt) PIA1 PA writes"; \
	  sed 's/^/    /' $(RO)/r$$n/diff.txt; grep -h 'recorder\|pauses' $(RO)/r$$n/tb.log | sed 's/^/    /'; \
	  rm -f $(RO)/r$$n/bus.txt; return $$r; }; \
	sc() { XA=; case $$1 in \
	  csave) one csave 1320 '$(RK_C)' new csave ;; \
	  poke)  one poke 660 '$(RK_P)' new poke ;; \
	  app)   one app 380 '$(RK_A)' $(RO)/xcsave/tapeout.cas app ;; \
	  plain) one plain 380 '$(RK_A)' $(RO)/plain.cas plain ;; \
	  warm)  XA='--soft-reset 85000000'; one warm 420 '$(RK_W)' new warm ;; \
	  pause) one pause 380 '$(RK_A)' $(RO)/xcsave/tapeout.cas app --pause 60,9 ;; \
	  *) echo "rec: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(RECS); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(RO)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(RO)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(RO)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(RO)/$$b.log; fi; \
	done; rm -f $(RO)/x*/bus.txt $(RO)/x*/events.txt; exit $$fail

# M5g CUE playback (D32Next): XRoar's own CUE files, recorded here with
# -tape-write as in `make rec` (csave: two files, "A" BASIC and "B" 2 KiB
# CSAVEM, 500 ms silences; app: + "C" appended; warm: cut by a soft reset
# during CSAVEM, ends in a silence), played back by XRoar (-load-tape) and by
# the RTL with the tape mounted as the helper firmware does (tb --tape-cue:
# fw/caswr.c cw_table, CUE register): bus trace, frames and TAPE/MOTOR events
# identical.  Scenarios:
#   csave   CLOAD, RUN, CLOADM (B onto the screen)
#   app     CLOAD"C" (finds C after A and B), RUN
#   warm    CLOADM: the name block, the silence, then the end of the tape
#   synth   tools/tape/mkcas.py cue (timing changes inside blocks, odd CUE
#           entries, 65535 Hz and 50 Hz sections, EOF): CLOADM, EXEC, MOTORON
#   plain   a plain .CAS mounted the same way (no CUE: as `make tape` basic)
CU := out_cue
CUES ?= csave app warm synth plain
cue: $(B)/Vdragon_core
	@mkdir -p $(CU); python3 $(ROOT)/tools/tape/mkcas.py basic $(CU)/plain.cas > /dev/null && \
	python3 $(ROOT)/tools/tape/mkcas.py cue $(CU)/synth.cas > /dev/null || exit 1; \
	w() { $(ROOT)/tools/xroar-ref/run.sh --frames $$2 --keys "$$3" --tape-write $$4 $$5 --no-frames --no-bus --no-events \
	  --out $(CU)/w$$1 > /dev/null 2>&1 && cp $(CU)/w$$1/tapeout.cas $(CU)/$$1.cas || { echo "cue: xroar -tape-write $$1 failed"; exit 1; }; }; \
	w csave 1320 '$(RK_C)' new; w app 380 '$(RK_A)' $(CU)/csave.cas; w warm 420 '$(RK_W)' new '--soft-reset 85000000'; \
	one() { n=$$1; fr=$$2; k=$$3; shift 3; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --keys "$$k" --tape $(CU)/$$n.cas --out $(CU)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  $(MAKE) -s run FRAMES=$$fr KEYS="$$k" OUT=$(CU)/r$$n TBARGS="--tape $(CU)/$$n.cas --tape-cue $$*" > $(CU)/r$$n.log 2>&1 || { tail -3 $(CU)/r$$n.log; return 1; }; \
	  grep -E ' (MOTOR|TAPE) ' $(CU)/x$$n/events.txt > $(CU)/x$$n/tape.txt; \
	  grep -E ' (MOTOR|TAPE) ' $(CU)/r$$n/events.txt > $(CU)/r$$n/tape.txt; \
	  echo "$$n: $$(grep '^tape:' $(CU)/r$$n.log), $$(grep -c 'MOTOR 1' $(CU)/x$$n/tape.txt) motor-on, $$(grep -c ' TAPE ' $(CU)/x$$n/tape.txt) level changes" \
	    "(last $$(grep ' TAPE ' $(CU)/x$$n/tape.txt | tail -1 | cut -d' ' -f1))"; \
	  r=0; if cmp -s $(CU)/x$$n/tape.txt $(CU)/r$$n/tape.txt; then echo "    TAPE/MOTOR events IDENTICAL"; \
	  else echo "    TAPE/MOTOR events DIFFER:"; diff $(CU)/x$$n/tape.txt $(CU)/r$$n/tape.txt | head -5; r=1; fi; \
	  python3 $(ROOT)/tools/tracediff --bus $(CU)/x$$n/bus.txt $(CU)/r$$n/bus.txt \
	    --frames $(CU)/x$$n/frames.bin $(CU)/r$$n/frames.bin --events $(CU)/x$$n/events.txt > $(CU)/r$$n/diff.txt || r=1; \
	  sed 's/^/    /' $(CU)/r$$n/diff.txt; \
	  rm -f $(CU)/[xr]$$n/bus.txt $(CU)/[xr]$$n/events.txt $(CU)/[xr]$$n/frames.bin; return $$r; }; \
	sc() { case $$1 in \
	  csave) one csave 1100 '66:CLOAD\n;250:RUN\n;300:CLOADM\n' --tape-seed 21 ;; \
	  app)   one app 1180 '66:CLOAD"C"\n;1150:RUN\n' --tape-seed 22 ;; \
	  warm)  one warm 260 '66:CLOADM\n' --tape-seed 23 ;; \
	  synth) one synth 540 '66:CLOADM\n;360:EXEC\n;390:MOTORON\n' --tape-seed 24 ;; \
	  plain) one plain 300 '66:CLOAD\n;220:RUN\n;250:CLOAD\n' --tape-seed 25 ;; \
	  *) echo "cue: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(CUES); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(CU)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(CU)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(CU)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(CU)/$$b.log; fi; \
	done; exit $$fail

# M10.1 SAM rate pokes (no RTL involved beyond the existing sam6883 rate logic).
# Keys typed at 2+2 frames per key on both sides.  Each scenario reports the
# cycle-length histogram of XRoar's bus trace (8 = fast, 15/17/25 = the
# slow<->fast transitions) so a run that never went fast can't pass silently.
RATES ?= r0 r1
RA := out_rate
RK0 := 66:POKE65495,0:T=TIMER:FORI=1TO99:NEXT:?TIMER-T:POKE65494,0:?TIMER-T\n
RK1 := 66:POKE65497,0:T=TIMER:FORI=1TO99:NEXT:POKE65496,0:?TIMER-T\n
rate: $(B)/Vdragon_core
	@mkdir -p $(RA); fail=0; \
	one() { n=$$1; fr=$$2; k=$$3; \
	  $(ROOT)/tools/xroar-ref/run.sh --frames $$fr --keys "$$k" --key-hold 2 --key-gap 2 --ppm --out $(RA)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  $(MAKE) -s run FRAMES=$$fr KEYS="$$k" OUT=$(RA)/r$$n TBARGS="--hold 2 --gap 2" > $(RA)/r$$n.log 2>&1 || { tail -3 $(RA)/r$$n.log; return 1; }; \
	  echo "$$n: cycle lengths (ticks:count) $$(awk 'NR>1{d[$$1-p]++}{p=$$1}END{for(k in d)if(k==8||k==15||k==17||k==25)printf " %d:%d",k,d[k]}' $(RA)/x$$n/bus.txt)"; \
	  r=0; awk 'NR>1&&$$1-p==8{f=1}{p=$$1}END{exit !f}' $(RA)/x$$n/bus.txt || { echo "    no fast cycles"; r=1; }; \
	  python3 $(ROOT)/tools/tracediff --bus $(RA)/x$$n/bus.txt $(RA)/r$$n/bus.txt \
	    --frames $(RA)/x$$n/frames.bin $(RA)/r$$n/frames.bin --events $(RA)/x$$n/events.txt > $(RA)/r$$n/diff.txt || r=1; \
	  sed 's/^/    /' $(RA)/r$$n/diff.txt; \
	  rm -f $(RA)/[xr]$$n/bus.txt $(RA)/[xr]$$n/events.txt $(RA)/[xr]$$n/frames.bin; return $$r; }; \
	for s in $(RATES); do case $$s in \
	  r0) one r0 420 '$(RK0)' || fail=1 ;; \
	  r1) one r1 400 '$(RK1)' || fail=1 ;; \
	  *) echo "rate: unknown scenario $$s"; fail=1 ;; esac; done; exit $$fail

# M6 Dragon 64 (D32Next): XRoar -machine dragon64 (run.sh --machine dragon64,
# ROMs roms/d64_1.rom = IC17 32K BASIC, roms/d64_2.rom = IC18 64K BASIC) vs
# the RTL (tb --machine dragon64); bus trace, frames and events compared.
#   boot   cold boot to OK (100 frames)
#   m64    EXEC (the D64's default EXEC address boots 64K mode: PB2 -> IC18,
#          ROM copied to RAM, map type 1), then a RAM test across the upper
#          32K (POKE/PEEK $8000-$BB80 in 97-byte steps, sum printed), then
#          the VDG shown from the upper bank (SAM F6: $8400, frames ~860-919)
#   acia   ACIA registers after the ROM's set-up: status, command, control,
#          receive data, a mirror ($FF0D); command/control writes,
#          programmed reset ($FF05), PIA1's unused A2 = 1 half ($FF24)
#   warm   64K mode, then the reset button (XRoar soft reset): back to IC17
#          (PB2 input, pulled up), BASIC's D64 warm start; ?MEM
#   warmp  the same with the reset inside a PAL padding block (HS inhibited:
#          XRoar's padding HS rises call set_cx1 with the pin unchanged); bus
#          and events only: the padding line handed over 496 ticks after the
#          reset is cut short in the RTL's pixel stream by the VDG line at
#          R+912 (docs/ISSUES.md VDG soft reset #4; the Dragon 32 does the same)
#   dos    DragonDOS 1.0 + test disk: DIR, LOAD"HELLO", RUN, SAVE"NEW", DIR;
#          the disk image after the run compared too
# D64S='...' selects.  Two runs at a time.
D6 := out_d64
D64S ?= boot m64 acia warm warmp dos
D64R := --machine dragon64 --rom $(ROOT)/roms/d64_1.rom --altbas $(ROOT)/roms/d64_2.rom
K64M := 66:EXEC\n;140:FORA=32768TO48000STEP97:POKEA,A/256:S=S+PEEK(A):NEXT:?S:POKE&HFFD3,0:FORI=1TO999:NEXT:POKE&HFFD2,0\n
K64A := 66:?PEEK(65285)\;PEEK(65286)\;PEEK(65287)\;PEEK(65284)\;PEEK(65293)\n;460:POKE65286,11:POKE65287,30:?PEEK(65286)\;PEEK(65287)\n;780:POKE65285,0:?PEEK(65286)\;PEEK(65316)\n
d64: $(B)/Vdragon_core
	@mkdir -p $(D6); python3 $(ROOT)/tools/dos/mkdisk.py $(D6)/test.dsk --test || exit 1; \
	one() { n=$$1; fr=$$2; k=$$3; xa=$$4; ra=$$5; \
	  $(ROOT)/tools/xroar-ref/run.sh $(D64R) --frames $$fr --keys "$$k" $$xa --out $(D6)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  w=$$(sed -n 's/^\([0-9]*\) RESET soft.*/--warm-reset \1/p' $(D6)/x$$n/events.txt); \
	  mkdir -p $(D6)/r$$n; $(B)/Vdragon_core $(D64R) --frames $$fr --keys "$$k" --events $$w $$ra --out $(D6)/r$$n > $(D6)/r$$n/tb.log 2>&1 \
	    || { tail -2 $(D6)/r$$n/tb.log; return 1; }; \
	  f=; [ -f $(D6)/r$$n/frames.bin ] && f="--frames $(D6)/x$$n/frames.bin $(D6)/r$$n/frames.bin"; \
	  python3 $(ROOT)/tools/tracediff --bus $(D6)/x$$n/bus.txt $(D6)/r$$n/bus.txt \
	    $$f --events $(D6)/x$$n/events.txt > $(D6)/r$$n/diff.txt; r=$$?; \
	  if [ -f $(D6)/r$$n/disk.dsk ]; then if cmp -s $(D6)/x$$n/disk.dsk $(D6)/r$$n/disk.dsk; then echo "disk image: IDENTICAL" >> $(D6)/r$$n/diff.txt; \
	    else echo "disk image: DIFFERENT" >> $(D6)/r$$n/diff.txt; r=1; fi; fi; \
	  x=$(D6)/x$$n/bus.txt; echo "$$n: $$(grep -c ' ff0[4-7cdef] [RW]' $$x) ACIA accesses, $$(grep -c ' ff2[0-3] W' $$x) PIA1 writes," \
	    "$$(grep -c ' ffdf W' $$x) map type 1 sets, $$(awk '$$2 ~ /^[89ab]/ && $$3 == "W"' $$x | wc -l) writes to \$$8000-\$$BFFF," \
	    "$$(grep -c ' ff4[0-3] [RW]' $$x) FDC accesses"; \
	  sed 's/^/    /' $(D6)/r$$n/diff.txt; \
	  python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(D6)/x$$n/frames.bin $(D6)/$$n --last --crop --ydouble > /dev/null 2>&1; \
	  rm -f $(D6)/[xr]$$n/bus.txt $(D6)/[xr]$$n/events.txt $(D6)/[xr]$$n/frames.bin; return $$r; }; \
	sc() { case $$1 in \
	  boot) one boot 100 "" "" "" ;; \
	  m64)  one m64 960 '$(K64M)' "" "" ;; \
	  acia) one acia 1060 '$(K64A)' "" "" ;; \
	  warm) one warm 400 '66:EXEC\n;190:?MEM\n' "--soft-reset 40000000" "" ;; \
	  warmp) one warmp 400 '66:EXEC\n;190:?MEM\n' "--soft-reset 40070000 --no-frames" "--no-frames" ;; \
	  dos)  one dos $(DOS_FRAMES) '$(DOS_KEYS)' "--dos $(ROOT)/roms/ddos10.rom --disk $(D6)/test.dsk" \
	          "--dos $(ROOT)/roms/ddos10.rom --disk $(D6)/test.dsk --disk-out $(D6)/rdos/disk.dsk" ;; \
	  *) echo "d64: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(D64S); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(D6)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(D6)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(D6)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(D6)/$$b.log; fi; \
	done; exit $$fail

# per-branch: d64-short = boot, m64 (64K mode, RAM test, map type 1, fast rate)
.PHONY: d64-short
d64-short:
	$(MAKE) d64 D64S='boot m64'

# M7 Tandy CoCo 1/2 (dragon_core COCO = 1) vs XRoar.  Models: build/cocous
# (NTSC), build/coco (PAL: COCO_PAL = 1), build/coco2bus (NTSC, VDG_T1 = 1).
# ROM = Extended Colour BASIC 1.1 + Colour BASIC 1.3 (16K, $8000-$BFFF).
# Bus + frames + events vs XRoar; scenarios (COS='...' selects; OK at ~130):
#   boot   cold boot, 150 frames (banner, OK)
#   keys   every printable key typed (all matrix rows/columns, SHIFT chords)
#   ghost  keys held together (XRoar --keydown, DSCAN codes: the CoCo rows)
#   auto   autostart cartridge (CART FIRQ, keyboard matrix shown)
#   exec   plain cartridge, EXEC 49152
#   warm   POKE a marker, reset button (soft reset), PRINT PEEK
#   mc     CLOADM + EXEC from a .CAS (machine code)
#   gap    CLOAD of a gapped ASCII BASIC file (motor stops), RUN
#   rec    CSAVEM recorded to a new .CAS (the .CAS compared byte for byte)
#   cpu    the 6809 coverage ROM p0 (tools/cputest) as the CoCo's BASIC ROM
#   pal    PAL CoCo (XRoar -machine coco: padding 16/24, 256/26, HS inverted
#          to PIA0 CA1) cold boot and PRINT 1+1
#   t1     CoCo 2B (MC6847T1, XRoar coco2bus): lower case typed
#   rsdos  RS-DOS 1.1 (disk11.rom, WD2793, HALT/NMI) on a disk XRoar DSKINIed
#          (35 tracks): type a line, SAVE"HELLO", DIR, LOAD"HELLO", RUN; the
#          disk image after the run compared too
#   dskini DSKINI0 on a blank 35-track .DSK (write track, interleave 5); the
#          image compared (~2600 frames, slow)
CO   := out_coco
COS  ?= boot keys ghost auto exec warm mc gap rec cpu pal t1 rsdos dskini
CODISK := $(ROOT)/roms/disk11.rom
CORS := 170:10 PRINT"DISK OK"\n;300:SAVE"HELLO"\n;560:DIR\n;760:LOAD"HELLO"\n;1000:RUN\n
COROM := $(B)/coco.rom
COKEYS := 140:ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789 !"\#$$%&()*+,-./:\;<=>?@\n;440:PRINT 1+1\n
COGHOST := 150-156:0x11,0x12,0x09;162-168:0x37,0x2f,0x30;174-180:0,1,9,11,19,20,28,29,37,38,46,42,50,55;186-192:0x32,0x31,0x2a
$(COROM): $(ROOT)/roms/extbas11.rom $(ROOT)/roms/bas13.rom
	mkdir -p $(B) && cat $^ > $@
$(B)/%/Vdragon_core: tb.cpp $(ROOT)/fw/caswr.c $(ROOT)/fw/caswr.h $(ROOT)/tools/dw/dwserver.h $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex
	mkdir -p $(B)/$*
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module dragon_core -GCOCO=1 \
	  $(if $(filter coco coco2b,$*),-GCOCO_PAL=1) $(if $(filter coco2b coco2bus,$*),-GVDG_T1=1) \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/$*/obj $(RTL) $(abspath tb.cpp) $(ROOT)/fw/caswr.c -o ../Vdragon_core
coco: $(COROM) $(foreach m,$(sort $(if $(filter-out pal t1,$(COS)),cocous) $(if $(filter pal,$(COS)),coco) $(if $(filter t1,$(COS)),coco2bus)),$(B)/$(m)/Vdragon_core)
	@mkdir -p $(CO); python3 $(ROOT)/tools/cart/mkcart.py auto $(CO)/auto.rom > /dev/null && \
	python3 $(ROOT)/tools/cart/mkcart.py exec $(CO)/exec.rom > /dev/null && \
	python3 $(ROOT)/tools/tape/mkcas.py mc $(CO)/mc.cas > /dev/null && \
	python3 $(ROOT)/tools/tape/mkcas.py gap $(CO)/gap.cas > /dev/null || exit 1; \
	one() { n=$$1; m=$$2; fr=$$3; k=$$4; xa=$$5; ra=$$6; rom=$(COROM); \
	  case $$n in cpu) rom=$(CO)/cpu.rom ;; esac; \
	  $(ROOT)/tools/xroar-ref/run.sh --machine $$m --rom $$rom --frames $$fr --keys "$$k" $$xa --out $(CO)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  w=$$(sed -n 's/^\([0-9]*\) RESET soft.*/--warm-reset \1/p' $(CO)/x$$n/events.txt); \
	  mkdir -p $(CO)/r$$n; $(B)/$$m/Vdragon_core --machine $$m --rom $$rom --frames $$fr --keys "$$k" --events $$w $$ra --out $(CO)/r$$n > $(CO)/r$$n/tb.log 2>&1 \
	    || { tail -2 $(CO)/r$$n/tb.log; return 1; }; \
	  f=; [ -s $(CO)/r$$n/frames.bin ] && f="--frames $(CO)/x$$n/frames.bin $(CO)/r$$n/frames.bin"; \
	  python3 $(ROOT)/tools/tracediff --bus $(CO)/x$$n/bus.txt $(CO)/r$$n/bus.txt \
	    $$f --events $(CO)/x$$n/events.txt > $(CO)/r$$n/diff.txt; r=$$?; \
	  if grep -qE ' (MOTOR|TAPE) ' $(CO)/x$$n/events.txt; then \
	    grep -E ' (MOTOR|TAPE) ' $(CO)/x$$n/events.txt > $(CO)/x$$n/tape.txt; grep -E ' (MOTOR|TAPE) ' $(CO)/r$$n/events.txt > $(CO)/r$$n/tape.txt; \
	    if cmp -s $(CO)/x$$n/tape.txt $(CO)/r$$n/tape.txt; then echo "TAPE/MOTOR events ($$(wc -l < $(CO)/x$$n/tape.txt)): IDENTICAL" >> $(CO)/r$$n/diff.txt; \
	    else echo "TAPE/MOTOR events: DIFFERENT" >> $(CO)/r$$n/diff.txt; r=1; fi; fi; \
	  if [ -f $(CO)/r$$n/disk.dsk ]; then if cmp -s $(CO)/x$$n/disk.dsk $(CO)/r$$n/disk.dsk; then echo "disk image: IDENTICAL" >> $(CO)/r$$n/diff.txt; \
	    else echo "disk image: DIFFERENT ($$(cmp $(CO)/x$$n/disk.dsk $(CO)/r$$n/disk.dsk | head -1))" >> $(CO)/r$$n/diff.txt; r=1; fi; fi; \
	  if [ -f $(CO)/r$$n/rec.cas ]; then if cmp -s $(CO)/x$$n/tapeout.cas $(CO)/r$$n/rec.cas; then echo ".CAS ($$(wc -c < $(CO)/r$$n/rec.cas) bytes): IDENTICAL" >> $(CO)/r$$n/diff.txt; \
	    else echo ".CAS: DIFFERENT" >> $(CO)/r$$n/diff.txt; r=1; fi; fi; \
	  x=$(CO)/x$$n/bus.txt; echo "$$n ($$m): $$(wc -l < $$x) cycles, $$(grep -c ' ff0[0-3] R' $$x) PIA0 reads, $$(grep -c ' ff2[0-3] [RW]' $$x) PIA1 accesses," \
	    "$$(grep -c ' c[0-9a-f]\{3\} R' $$x) cartridge-area reads, $$(grep -c ' fff[67] R' $$x) FIRQ vectors"; \
	  sed 's/^/    /' $(CO)/r$$n/diff.txt; \
	  python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(CO)/x$$n/frames.bin $(CO)/$$n --lines $$(case $$m in *us) echo 262;; *) echo 312;; esac) --last --crop --ydouble > /dev/null 2>&1; \
	  rm -f $(CO)/[xr]$$n/bus.txt $(CO)/[xr]$$n/events.txt $(CO)/[xr]$$n/frames.bin; return $$r; }; \
	sc() { case $$1 in \
	  boot)  one boot cocous 150 "" "" "" ;; \
	  keys)  one keys cocous 500 '$(COKEYS)' "" "" ;; \
	  ghost) one ghost cocous 200 "" "--keydown $(COGHOST)" "--keydown $(COGHOST)" ;; \
	  auto)  one auto cocous 260 '200:A;225:\e' "--cart $(CO)/auto.rom --cart-autorun" "--cart $(CO)/auto.rom --cart-autorun" ;; \
	  exec)  one exec cocous 220 '140:EXEC 49152\n' "--cart $(CO)/exec.rom" "--cart $(CO)/exec.rom" ;; \
	  warm)  one warm cocous 300 '140:POKE30000,77\n;230:?PEEK(30000)\n' "--soft-reset 50000000" "" ;; \
	  mc)    one mc cocous 520 '140:CLOADM\n;480:EXEC\n' "--tape $(CO)/mc.cas" "--tape $(CO)/mc.cas --tape-seed 2" ;; \
	  gap)   one gap cocous 500 '140:CLOAD\n;460:RUN\n' "--tape $(CO)/gap.cas" "--tape $(CO)/gap.cas --tape-seed 4" ;; \
	  rec)   one rec cocous 700 '140:CSAVEM"B",1024,1535,1024\n' "--tape-write new --no-frames" "--no-frames --rec $(CO)/rrec/rec.cas" ;; \
	  cpu)   python3 $(ROOT)/tools/cputest/gen.py $(CO)/cpu.rom --seed 1 --part 0 --parts 8 > /dev/null || return 1; \
	         one cpu cocous 27 "" "--no-frames" "--no-frames" ;; \
	  pal)   one pal coco 200 '140:PRINT 1+1\n' "" "" ;; \
	  t1)    one t1 coco2bus 260 '140:PRINT "hello WORLD"\n' "" "" ;; \
	  rsdos) head -c 161280 /dev/zero > $(CO)/blank35.dsk; \
	         $(ROOT)/tools/xroar-ref/run.sh --machine cocous --dos $(CODISK) --disk $(CO)/blank35.dsk --frames 2600 --keys '170:DSKINI0\n' \
	           --no-bus --no-events --no-frames --out $(CO)/xfmt > /dev/null 2>&1 && cp $(CO)/xfmt/disk.dsk $(CO)/fmt.dsk || return 1; \
	         one rsdos cocous 1060 '$(CORS)' "--dos $(CODISK) --disk $(CO)/fmt.dsk" "--dos $(CODISK) --disk $(CO)/fmt.dsk --disk-out $(CO)/rrsdos/disk.dsk" ;; \
	  dskini) head -c 161280 /dev/zero > $(CO)/blank35.dsk; \
	         one dskini cocous 2600 '170:DSKINI0\n' "--dos $(CODISK) --disk $(CO)/blank35.dsk" "--dos $(CODISK) --disk $(CO)/blank35.dsk --disk-out $(CO)/rdskini/disk.dsk" ;; \
	  *) echo "coco: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(COS); \
	while [ $$# -gt 0 ]; do \
	  sc $$1 > $(CO)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ]; then sc $$1 > $(CO)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(CO)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(CO)/$$b.log; fi; \
	done; exit $$fail

# coco-short (smoke tier): boot, rsdos (no dskini: DSKINI0 runs on XRoar only)
# os9-short (smoke tier): seek, v12s (OS-9 boot to the shell + one DIR)
.PHONY: coco-short os9-short
coco-short:
	$(MAKE) coco COS='boot rsdos'
os9-short:
	$(MAKE) os9 OS9S='seek v12s'

# M9.1 OS-9 (D32Next): the user's OS-9 disks (never committed; $(OS9D), the
# Architect's copy in $D32_REF/os9) booted with DragonDOS 1.0's BOOT on XRoar
# -machine dragon64 and the RTL; the shell script typed with the screen idle
# (keys typed during disk I/O are lost on both, as on hardware: IRQ masked).
# Bus trace, frames (HAZARD mask) and the disk images after the run (data
# after any header) compared.  Traces are written gzip-compressed through
# FIFOs (run.sh --gzip-live; the tb the same here): an OS-9 run is ~1.2 MB
# per frame raw.
#   v12     OS9-1.DSK, OS-9 Level One V1.2 (Dragon Data): TIME, DIR, MDIR, FREE,
#           COPY STARTUP X, DIR, LIST X, PROCS
#   nitro   NITR09.DSK, NitrOS-9/6809 Level 1 V03.02.05, 32 columns (40T DS
#           360K headerless): TIME, DIR, MDIR, FREE, COPY STARTUP X, DIR,
#           LIST X, PROCS
#   nitro51 NITR0951.DSK, the same with the 51-column graphics screen (co51):
#           TIME, DIR, FREE, COPY STARTUP X, DIR, PROCS
#   b09     v12 + BASIC09.DSK in drive 1: LOAD /D1/CMDS/BASIC09, BASIC09,
#           DIR, MEM, $DIR /D1, BYE (both images compared)
#   flex    FLEXV132.DSK, Compusense FLEX 1.2.0 for the Dragon 64 (a BOOT disk,
#           not OS-9): date, the welcome pages
#   v12s    short (os9-short, with seek): v12's BOOT, date and DIR, to frame
#           1460 (DIR done)
#   seek    regression for ISSUES M9.1 (no user disk): tools/dos/mkdisk.py
#           --seekpoll, BOOTed: 34 seeks polled every 17 cycles at all phases,
#           status and track reads at the ticks of stepping and final events
# OS9S='...' selects; J as above.  Restart-safe: a scenario whose
# out_os9/<name>.log already says PASS (an interrupted run) is not run again
# (make clean or rm -rf out_os9 for a fresh run; the gate scripts do).  ~1 h each on the RTL: in the
# full tier of tools/gates.sh (os9-short in the smoke tier).
O9 := out_os9
OS9D ?= $(or $(D32_REF),$(ROOT)/../ref)/os9
OS9S ?= seek v12 nitro nitro51 b09 flex
K9V := 130:BOOT\n;1089:86/10/31 12:00:00\n;1224:DIR\n;1477:MDIR\n;1674:FREE\n;1923:COPY STARTUP X\n;2437:DIR\n;2679:LIST X\n;2945:PROCS\n
K9N := 130:BOOT\n;1114:2004/11/28 12:00:00\n;1450:DIR\n;1730:MDIR\n;1942:FREE\n;2218:COPY STARTUP X\n;2987:DIR\n;3286:LIST X\n;3582:PROCS\n
K9M := 130:BOOT\n;1111:2004/11/28 12:00:00\n;1454:DIR\n;1750:FREE\n;2013:COPY STARTUP X\n;2797:DIR\n;3106:PROCS\n
K9B := 130:BOOT\n;1089:86/10/31 12:00:00\n;1224:LOAD /D1/CMDS/BASIC09\n;1965:BASIC09\n;2045:DIR\n;2095:MEM\n;2145:$$DIR /D1\n;2436:BYE\n
K9S := 130:BOOT\n;1089:86/10/31 12:00:00\n;1224:DIR\n
K9F := 130:BOOT\n;420:10,31,86\n;1050:\n
os9: $(B)/Vdragon_core
	@mkdir -p $(O9); python3 $(ROOT)/tools/dos/mkdisk.py $(O9)/SEEK.dsk --seekpoll || exit 1; \
	for f in OS9-1 NITR09 NITR0951 BASIC09 FLEXV132; do \
	  [ -f $(OS9D)/$$f.DSK ] || { echo "os9: $(OS9D)/$$f.DSK missing"; exit 1; }; \
	  cp $(OS9D)/$$f.DSK $(O9)/$$f.dsk; chmod 644 $(O9)/$$f.dsk; done; \
	one() { n=$$1; fr=$$2; k=$$3; d0=$$4; d1=$$5; \
	  $(ROOT)/tools/xroar-ref/run.sh $(D64R) --dos $(ROOT)/roms/ddos10.rom --frames $$fr --keys "$$k" --gzip-live \
	    --disk $(O9)/$$d0.dsk $${d1:+--disk1 $(O9)/$$d1.dsk} --out $(O9)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  r=$(O9)/r$$n; rm -rf $$r; mkdir -p $$r; for f in bus.txt frames.bin; do mkfifo $$r/$$f; gzip -1n < $$r/$$f > $$r/$$f.gz & done; \
	  s=$$(date +%s); $(B)/Vdragon_core $(D64R) --dos $(ROOT)/roms/ddos10.rom --frames $$fr --keys "$$k" \
	    --disk $(O9)/$$d0.dsk --disk-out $$r/disk.dsk $${d1:+--disk1 $(O9)/$$d1.dsk --disk1-out $$r/disk1.dsk} --out $$r > $$r/tb.log 2>&1 \
	    || { tail -2 $$r/tb.log; kill $$(jobs -p) 2> /dev/null; return 1; }; \
	  wait; rm -f $$r/bus.txt $$r/frames.bin; \
	  python3 $(ROOT)/tools/tracediff --bus $(O9)/x$$n/bus.txt.gz $$r/bus.txt.gz \
	    --frames $(O9)/x$$n/frames.bin.gz $$r/frames.bin.gz --events $(O9)/x$$n/events.txt.gz > $$r/diff.txt; e=$$?; \
	  for d in "" 1; do [ -f $$r/disk$$d.dsk ] || continue; \
	    if python3 -c "import sys; a=open(sys.argv[1],'rb').read(); b=open(sys.argv[2],'rb').read(); sys.exit(a[len(a)%256:]!=b[len(b)%256:])" $(O9)/x$$n/disk$$d.dsk $$r/disk$$d.dsk; \
	    then echo "drive $${d:-0} image: IDENTICAL$$(cmp -s $(O9)/$$( [ -z "$$d" ] && echo $$d0 || echo $$d1).dsk $$r/disk$$d.dsk && echo ', unchanged' || echo ', written')" >> $$r/diff.txt; \
	    else echo "drive $${d:-0} image: DIFFERENT" >> $$r/diff.txt; e=1; fi; done; \
	  echo "$$n ($$d0$${d1:+ + $$d1}, $$fr frames, RTL $$(( $$(date +%s) - s )) s): $$(zgrep -c ' ff4[0-3] [RW]' $(O9)/x$$n/bus.txt.gz) FDC accesses," \
	    "$$(zgrep -c ' fffc R' $(O9)/x$$n/bus.txt.gz) NMIs, $$(zgrep -c ' fff8 R' $(O9)/x$$n/bus.txt.gz) IRQs, $$(zgrep -c ' fff6 R' $(O9)/x$$n/bus.txt.gz) FIRQs"; \
	  sed 's/^/    /' $$r/diff.txt; grep -h 'wd2797' $$r/tb.log | sort | uniq -c | sed 's/^/    /'; \
	  zcat $(O9)/x$$n/frames.bin.gz | tail -c 284544 > $(O9)/x$$n/last.bin; \
	  python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(O9)/x$$n/last.bin $(O9)/$$n --last --crop --ydouble > /dev/null 2>&1; \
	  rm -f $(O9)/[xr]$$n/*.gz $(O9)/x$$n/last.bin; return $$e; }; \
	sc() { case $$1 in \
	  v12)     one v12 3160 '$(K9V)' OS9-1 ;; \
	  v12s)    one v12s 1460 '$(K9S)' OS9-1 ;; \
	  nitro)   one nitro 3835 '$(K9N)' NITR09 ;; \
	  nitro51) one nitro51 3340 '$(K9M)' NITR0951 ;; \
	  b09)     one b09 2490 '$(K9B)' OS9-1 BASIC09 ;; \
	  flex)    one flex 1700 '$(K9F)' FLEXV132 ;; \
	  seek)    one seek 540 '130:BOOT\n' SEEK ;; \
	  *) echo "os9: unknown scenario $$1"; false ;; esac; }; \
	fail=0; set -- $(OS9S); \
	ok() { grep -q 'tracediff: PASS' $(O9)/$$1.log 2> /dev/null && ! grep -q DIFFERENT $(O9)/$$1.log; }; \
	while [ $$# -gt 0 ]; do \
	  if ok $$1; then echo "$$1: PASS kept from an interrupted run (out_os9/$$1.log)"; cat $(O9)/$$1.log; shift; continue; fi; \
	  sc $$1 > $(O9)/$$1.log 2>&1 & p1=$$!; a=$$1; shift; \
	  if [ $(J) -gt 1 ] && [ $$# -gt 0 ] && ! ok $$1; then sc $$1 > $(O9)/$$1.log 2>&1 & p2=$$!; b=$$1; shift; else p2=; b=; fi; \
	  wait $$p1 || fail=1; cat $(O9)/$$a.log; \
	  if [ -n "$$p2" ]; then wait $$p2 || fail=1; cat $(O9)/$$b.log; fi; \
	done; rm -f $(O9)/*.dsk; exit $$fail

# ---------------------------------------------------------------------------
# M11 CPU debug monitor (dbg.sh: tb --dbg, tools/dbgcheck.py, XRoar with
# tools/xroar-ref patch 0008 = XDBG).  Every stop is held 1..20000 clks; the
# bus trace, frames and events must equal XRoar's (a stop changes nothing),
# no cycle ends while stopped, and the first tick after a resume starts the
# opcode fetch at PC; and:
#   dbgbp    breakpoints in ROM, RAM, the IRQ handler, BASIC's poll loop (just
#            after an RTI) and at the reset entry: the stops (tick, registers,
#            hits per PC) = XRoar's hooks at those PCs; Dragon 32 and CoCo
#   dbgstep  2000 single steps through a cputest ROM under the random
#            IRQ/FIRQ/NMI/HALT schedule, then step N; next / finish / until /
#            step N in BASIC: every stop = the hook its command selects in
#            XRoar's per-instruction log; dis6809 = XRoar's -trace listing of
#            the cputest ROMs; the asm6809 round trip over every opcode and
#            addressing mode (asmtest.c; the canonical lines = lwasm's bytes)
#   dbgedit  register and RAM edits at breakpoints = XRoar's XREF_DBG_EDIT
#            (Dragon 32 SAM M=2; Dragon 64 in 64K mode, map type 1)
#   dbgbrk   break requests at random ticks (BASIC, a SYNC loop); in HCF the
#            stop is mid-instruction after a frame
#   dbgwp    watchpoints (phase 2): every hit {address, data, R/W, PC} and
#            stop = XRoar's own watchpoint check (0008 XREF_DBG_WP), screen
#            writes, PIA reads, vectors + dead $FFFF cycles, 4 on the stack
#   dbghist  the trace ring at IRQ-handler breakpoints, a tick stop and
#            after steps = XRoar's hooks (PC, cycles, vector)
#   dbgmut   mutants: a stop one tick late must fail the resume check; dead
#            $FFFF cycles not watched must fail dbgwp's vector scenario
# DBGS='...' selects scenarios (see dbg.sh).
XDBG ?= $(or $(D32_REF),$(ROOT)/../ref)/xroar-build/src/xroar   # 0001-0008 (merged 6 Nov)
DBGT := dbgbp dbgstep dbgedit dbgbrk dbgmut dbgwp dbghist
.PHONY: $(DBGT)
$(B)/Vdragon_core $(B)/cocous/Vdragon_core: $(ROOT)/fw/dbg.h $(ROOT)/fw/dbg_hw.c $(ROOT)/fw/dis6809.c $(ROOT)/fw/dis6809.h
dbgbp: $(B)/cocous/Vdragon_core $(COROM)
$(DBGT): $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) XDBG=$(XDBG) J=$(J) sh dbg.sh $@

# M10.2 CPU turbo (D32Next; tools/turbo/run.sh, which lists the scenarios).
# XRoar has no turbo: each scenario runs the RTL at 1x and in turbo (tb
# --turbo, ce every other clk as on the board) and compares what the
# software computed (BASIC results, cputest pass-1 bus cycles, disk image,
# debug stops), with the tb's online checks (--iocheck: I/O order; auto 1x
# within two SAM cycles); the BASIC workloads also check the 1x window
# against XRoar's (tools/m12) and the speed-up against hotspot-jit.md's
# model (TOL %).  turbo-short (smoke): cputest part 0 and PRINT 1+1.
TURBOS ?= cpu m2 sw firq dos tape dbg d64 coco for arith fp print str gfx sort fdos frsdos
.PHONY: turbo turbo-short
turbo: $(B)/Vdragon_core $(B)/cocous/Vdragon_core $(COROM)
	ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_turbo $(TURBOS)
turbo-short: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_turbo cpu0 m2
# M10.4 fast FP multiply (tools/fastfp; the turbo scenarios ffp32 ffp64 ffpcc
# ffpsw: fp/arith at 16x with and without tb --fastfp, results equal, the
# speed-up; Dragon 32 at 1x with the patch = XRoar; turbo switched mid-run).
# fastfp-short (per branch): ffp32 ffpsw; fastfp (full tier): all four (~3 h)
.PHONY: fastfp fastfp-short
fastfp: $(B)/Vdragon_core $(B)/cocous/Vdragon_core $(COROM)
	ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_fastfp ffp32 ffp64 ffpcc ffpsw
fastfp-short: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_fastfp ffp32 ffpsw
# M10.3 fast media (the turbo scenarios fdos, frsdos: DragonDOS at 1x and 16x,
# RS-DOS at 1x, with and without it; per-branch gate for FDC and turbo changes)
.PHONY: fastdisk
fastdisk: $(B)/Vdragon_core $(B)/cocous/Vdragon_core $(COROM)
	ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_fastdisk fdos frsdos
# M10.2b: the same scenarios on dragon_core DEAD1 = 1 (dead cycles in 1 clk)
TURBOS_D1 ?= cpu m2 dbg firq for fp print sort
.PHONY: turbo-d1
$(B)/d1/Vdragon_core: tb.cpp $(ROOT)/fw/caswr.c $(ROOT)/fw/caswr.h $(ROOT)/tools/dw/dwserver.h $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex
	mkdir -p $(B)/d1
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module dragon_core -GDEAD1=1 \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/d1/obj $(RTL) $(abspath tb.cpp) $(ROOT)/fw/caswr.c -o ../Vdragon_core
turbo-d1: $(B)/d1/Vdragon_core
	D1=1 TOL=10 ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_turbo-d1 $(TURBOS_D1)
# M10.3 fast media under OS-9 (turbo scenario fos9: BOOT, COPY at 1x = XRoar's
# image, at 16x --fastdisk = 1x's screen and image; ~1 h; per-branch gate for
# FDC and turbo changes)
.PHONY: os9fast
os9fast: $(B)/Vdragon_core
	OS9D=$(OS9D) ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_os9fast fos9
# per-branch: turbo-short's scenarios on DEAD1 = 1
.PHONY: turbo-d1-short
turbo-d1-short: $(B)/d1/Vdragon_core
	D1=1 TOL=10 ROOT=$(ROOT) B=$(B) sh $(ROOT)/tools/turbo/run.sh out_turbo-d1 cpu0 m2

# M9.2 MMU (D32Next; tools/mmutest/run.sh lists the scenarios): the
# i-MMU-nity (dragon_core mmu = 1 512K / 2 2 MB) vs XRoar's iMMUnity
# (-machine-opt immunity with the upstream fix): a register/mapping test ROM
# and a 2 MB walk (tools/mmutest/gen.py); the core without it vs plain XRoar;
# 512K aliasing; turbo 2x/16x (and DEAD1) = 1x.  XMMU = an XRoar built with
# tools/xroar-ref 0001-0009.
XMMU ?= $(or $(D32_REF),$(ROOT)/../ref)/xroar-build/src/xroar
MMUS ?= imm off walk walk512 turbo
.PHONY: mmu
mmu: $(B)/Vdragon_core $(B)/d1/Vdragon_core
	ROOT=$(ROOT) B=$(B) XMMU=$(XMMU) sh $(ROOT)/tools/mmutest/run.sh out_mmu $(MMUS)
# M9.2: OS-9 with the i-MMU-nity (tools/mmutest/os9.sh): mmuoff = OS-9 V1.2,
# V2.0 (Spanish) and NitrOS-9 L1 with the board fitted, MMU off: RTL = XRoar immunity, and
# = plain XRoar except reads of the board's registers; os9l2 = NitrOS-9 L2
# (tools/os9l2/build.sh, needs lwtools 4.25 + ToolShed) booted on the RTL
# and XRoar immunity.  ~20 min (mmuoff) / ~1 h (os9l2).
.PHONY: mmuoff os9l2 mmuoff-short os9l2-short
mmuoff: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) XMMU=$(XMMU) OS9D=$(OS9D) sh $(ROOT)/tools/mmutest/os9.sh out_mmuoff v12s v20 nitro
os9l2: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) XMMU=$(XMMU) OS9D=$(OS9D) sh $(ROOT)/tools/mmutest/os9.sh out_os9l2 l2
# per-branch: mmuoff-short = one OS-9 V1.2 boot to the date prompt (v12b);
# os9l2-short = NitrOS-9 L2 to MFREE (l2s)
mmuoff-short: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) XMMU=$(XMMU) OS9D=$(OS9D) sh $(ROOT)/tools/mmutest/os9.sh out_mmuoff v12b
os9l2-short: $(B)/Vdragon_core
	ROOT=$(ROOT) B=$(B) XMMU=$(XMMU) OS9D=$(OS9D) sh $(ROOT)/tools/mmutest/os9.sh out_os9l2 l2s

# Stewart Orchard's tmgtest v1.3 (PAL Dragon video timing tests, 2014; not
# shipped: $(TMGBIN)), carried on a plain cart (mkcart.py bin: copied to
# $4000) and started with EXEC 49152.  The key script walks the menus: digit
# M, then a space per test page (10 frames each).  TMGM = menu:pages list,
# TMGS = machines.  Bus + frames vs XRoar.  Skips (exit 0) without the .bin.
TG     := out_tmgtest
TMGBIN ?= $(or $(D32_REF),$(ROOT)/../ref)/tmgtest/tmgtest_v1_3/tmgtest_v1_3.bin
TMGM   ?= 1:5 2:9 3:38 4:3 5:6
TMGS   ?= d32 d64
tmgtest: $(B)/Vdragon_core
	@[ -f $(TMGBIN) ] || { echo "tmgtest: SKIP: $(TMGBIN) missing (Stewart Orchard's tmgtest_v1_3, not shipped)"; exit 0; }; \
	mkdir -p $(TG); python3 $(ROOT)/tools/cart/mkcart.py bin $(TMGBIN) $(TG)/tmg.rom || exit 1; \
	t=150; k='66:EXEC 49152\n'; for m in $(TMGM); do k="$$k;$$t:$${m%:*}"; t=$$((t + 20)); i=0; \
	  while [ $$i -lt $${m#*:} ]; do k="$$k;$$t: "; t=$$((t + 10)); i=$$((i + 1)); done; t=$$((t + 10)); done; \
	fail=0; for n in $(TMGS); do a=; [ $$n = d64 ] && a="$(D64R)"; \
	  $(ROOT)/tools/xroar-ref/run.sh $$a --cart $(TG)/tmg.rom --frames $$t --keys "$$k" --out $(TG)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; fail=1; continue; }; \
	  mkdir -p $(TG)/r$$n; $(B)/Vdragon_core $$a --cart $(TG)/tmg.rom --frames $$t --keys "$$k" --out $(TG)/r$$n > $(TG)/r$$n/tb.log 2>&1 \
	    || { echo "$$n: rtl failed"; tail -2 $(TG)/r$$n/tb.log; fail=1; continue; }; \
	  echo "$$n: $$t frames, menus $(TMGM), $$(grep -c ' ff22 W' $(TG)/x$$n/bus.txt) PIA1 PB (VDG mode) writes"; \
	  python3 $(ROOT)/tools/tracediff --bus $(TG)/x$$n/bus.txt $(TG)/r$$n/bus.txt \
	    --frames $(TG)/x$$n/frames.bin $(TG)/r$$n/frames.bin --events $(TG)/x$$n/events.txt > $(TG)/r$$n/diff.txt || fail=1; \
	  sed 's/^/    /' $(TG)/r$$n/diff.txt; \
	  [ -n "$(TMGKEEP)" ] || rm -f $(TG)/[xr]$$n/bus.txt $(TG)/[xr]$$n/events.txt $(TG)/[xr]$$n/frames.bin; \
	done; exit $$fail

# per-branch: menus 1 (sync and frame timing), 2 (IRQ 3 & 6 phase), 3 (IRQ
# 19 phase with the flag read in the stream: 8.7 / 9.7 caught piafix's first
# version, 28 Nov) and 4 (HSYNC IRQ count, D32) on the Dragon 32
tmgtest-short:
	$(MAKE) tmgtest TMGS=d32 TMGM='1:5 2:9 3:38 4:3'

# P1 Becker port (tools/dw/gate.sh; DriveWire server tools/dw/dwserver.h, in
# the tb and as tools/dw/dwsrv for XRoar): dec / cdec = the port's decode on
# the Dragon 32 / CoCo against XRoar's bus trace, d64 / coco = NitrOS-9 L1
# booted over DriveWire from x0 (tools/dw/build.sh: lwtools + ToolShed and
# the NitrOS-9 checkout, never committed), COPY + CMP + DIR, DriveWire
# transactions and the x0 image compared with XRoar's.  ~1 h.
BKS ?= dec cdec d64 coco
.PHONY: becker
becker: $(B)/Vdragon_core $(B)/cocous/Vdragon_core $(COROM)
	sh $(ROOT)/tools/dw/gate.sh out_becker $(B) $(BKS)

# tapefast (D32Next, 1 Dec): fast tape loading.  The same ROM and .CAS on
# XRoar with its fast loading on (run.sh --tape-fast: -tape-fast, patch 0011
# logs every ROM intercept and the RAM at exit) and on the RTL (tb
# --tape-fast: configured as fw/media.c does from the ROM's CRC and the
# tape's leader).  tools/tape/tfcmp.py: the trap logs (registers after the
# RTS, pwcount/bcount/bphase, the tape's level and the remaining width of its
# pulse) identical line for line, the RAM identical outside TIMER, the blink
# counter and the IRQ frames below S (the trap costs CPU cycles where XRoar's
# costs none, so the idle machine's time differs), the screen shown.  The
# RTL's load takes a few frames (~140 CPU cycles a byte), so the keys after
# it come >= 30 frames after the command.
#   basic   CLOAD, RUN                    mc      CLOADM, EXEC
#   two     CLOAD"SECOND" (skips FIRST)   gap     gapped file: motor stops,
#                                                 delay + sync per block
#   short   TOSEC-style: 16-byte leaders, no byte after the EOF block
#           (XRoar's short leader: no motor delay, no leader sync)
#   eot     CLOAD, then CLOAD at the end of the tape (trap loop: log prefix)
#   cue     the CUE-trailer tape (tb --tape-cue; silences, odd bit timings)
#   d64     Dragon 64 (32K mode, IC17 BASIC), CLOAD, RUN
#   coco    CoCo (NTSC; Colour BASIC 1.3 + Extended 1.1), CLOADM, EXEC
# Dragon 64 in 64K mode (EXEC first: IC18 BASIC copied to RAM at $C000; the
# reference is XRoar with xroar-ref 0012, the 64K BASIC's symbols; the D64
# scenarios leave out $011E, the D64 ROM's per-frame IRQ countdown: tfcmp.py):
#   m64b    CLOAD, RUN               m64m    CLOADM, EXEC
#   m64s    the short-leader file, CLOAD, RUN
#   m64x    negative: a BASIC program puts a JMP at each of the five routines
#           (to a copy of its first instruction, then back), so the RAM
#           there is not BASIC's: the opcode check refuses every trap and the
#           RTL equals XRoar with fast loading off (run.sh --tape-fast-off:
#           XRoar traps by PC alone and would replace the routines)
TF := out_tapefast
TFS ?= basic mc two gap short eot cue d64 coco m64b m64m m64s m64x
TFX := 66:EXEC\n;150:1READL,T:E=64512+L:A=24576+T:B=PEEK(E):C=PEEK(E+1):X=18:IFB=141THENB=189:X=(L+2+C)AND255:C=252\n;455:2POKEA,B:POKEA+1,C:POKEA+2,X:POKEA+3,126:POKEA+4,252:POKEA+5,L+2:POKEE,126:POKEE+1,96:IFL<242THEN1\n;772:3DATA158,36,170,214,178,151,220,22,242,141\n;921:RUN\n;1021:CLOAD\n;1241:RUN\n
tapefast: $(B)/Vdragon_core $(if $(filter coco,$(TFS)),$(B)/cocous/Vdragon_core $(COROM))
	@mkdir -p $(TF); for k in basic mc two gap short cue; do python3 $(ROOT)/tools/tape/mkcas.py $$k $(TF)/$$k.cas > /dev/null || exit 1; done; \
	fail=0; one() { n=$$1; fr=$$2; k=$$3; c=$$4; xa=$$5; ra=$$6; v=$$7; \
	  $(ROOT)/tools/xroar-ref/run.sh $$xa --frames $$fr --keys "$$k" --tape $(TF)/$$c.cas $${tf:---tape-fast} --no-bus --no-events --no-frames \
	    --out $(TF)/x$$n > /dev/null 2>&1 || { echo "$$n: xroar failed"; return 1; }; \
	  [ -f $(TF)/x$$n/tapefast.txt ] || { echo "$$n: XRoar without xroar-ref patch 0011 (tools/xroar-ref/build.sh)"; return 1; }; \
	  mkdir -p $(TF)/r$$n; $(B)/$${m:-.}/Vdragon_core $$ra --frames $$fr --keys "$$k" --tape $(TF)/$$c.cas --tape-fast --no-bus --no-frames \
	    --dump $(TF)/r$$n/dump.bin --out $(TF)/r$$n > $(TF)/r$$n/tb.log 2>&1 || { tail -2 $(TF)/r$$n/tb.log; return 1; }; \
	  echo "$$n: $$(grep '^tape-fast:' $(TF)/r$$n/tb.log)"; python3 $(ROOT)/tools/tape/tfcmp.py $(TF)/x$$n $(TF)/r$$n $$v; }; \
	for t in $(TFS); do m=; tf=; case $$t in \
	  basic) one basic 160 '66:CLOAD\n;130:RUN\n' basic "" "--tape-seed 1" ;; \
	  mc)    one mc 160 '66:CLOADM\n;130:EXEC\n' mc "" "--tape-seed 2" ;; \
	  two)   one two 240 '66:CLOAD"SECOND"\n;200:RUN\n' two "" "--tape-seed 3 --tape-size" ;; \
	  gap)   one gap 170 '66:CLOAD\n;140:RUN\n' gap "" "--tape-seed 4" ;; \
	  short) one short 160 '66:CLOAD\n;130:RUN\n' short "" "--tape-seed 5" ;; \
	  eot)   one eot 160 '66:CLOAD\n;130:CLOAD\n' basic "" "--tape-seed 6" --prefix ;; \
	  cue)   one cue 160 '66:CLOADM\n;130:EXEC\n' cue "" "--tape-seed 7 --tape-cue" ;; \
	  d64)   one d64 160 '66:CLOAD\n;130:RUN\n' basic "$(D64R)" "$(D64R) --tape-seed 8" "--skip 0x11e" ;; \
	  coco)  m=cocous; one coco 250 '140:CLOADM\n;210:EXEC\n' mc "--machine cocous --rom $(COROM)" \
	           "--machine cocous --rom $(COROM) --tape-seed 9" "--blink 0x94" ;; \
	  m64b)  one m64b 260 '66:EXEC\n;140:CLOAD\n;210:RUN\n' basic "$(D64R)" "$(D64R) --tape-seed 10" "--skip 0x11e" ;; \
	  m64m)  one m64m 260 '66:EXEC\n;140:CLOADM\n;210:EXEC\n' mc "$(D64R)" "$(D64R) --tape-seed 11" "--skip 0x11e" ;; \
	  m64s)  one m64s 270 '66:EXEC\n;140:CLOAD\n;210:RUN\n' short "$(D64R)" "$(D64R) --tape-seed 12" "--skip 0x11e" ;; \
	  m64x)  tf=--tape-fast-off; one m64x 1281 '$(TFX)' basic "$(D64R) --key-hold 2 --key-gap 1" \
	           "$(D64R) --tape-seed 13 --hold 2 --gap 1" "--skip 0x11e" && \
	         { grep -q ' [1-9][0-9]* refused' $(TF)/rm64x/tb.log || { echo "m64x: no trap refused"; false; }; } ;; \
	  *) echo "tapefast: unknown scenario $$t"; false ;; \
	  esac || fail=1; done; \
	exit $$fail
.PHONY: tapefast

# snap1: snapshot round trip (tools/snap/snaprt.sh; docs/investigations/
# snapshots.md section 6).  Per scenario a run without snapshots, a run with
# NT saves at random ticks (it must equal the first), and per save a fresh
# run that loads it (it must continue as the first: bus, frames, events,
# RAM); "mut": five mutants that must be caught.  SNAPS='...' selects.
# snapchain: the chain's completeness check and generated layout are current,
# and a new flop that is neither chained nor skipped fails the check (mutant).
SNAPS ?= bas raster cart d64 dos tape tapem tapef coco mmu mut
NT    ?= 8
.PHONY: snap snap-short snapchain
snap: $(B)/Vdragon_core $(B)/cocous/Vdragon_core $(COROM)
	python3 $(ROOT)/tools/snap/chain.py --check
	ROOT=$(ROOT) B=$(B) NT=$(NT) sh $(ROOT)/tools/snap/snaprt.sh out_snap $(SNAPS)
snap-short:
	$(MAKE) snap NT=2 SNAPS='bas d64 dos tape tapem coco mut'
snapchain:
	python3 $(ROOT)/tools/snap/chain.py --check
	python3 $(ROOT)/tools/snap/chain.py --mutant
