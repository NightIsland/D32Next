# D32Next M3 board-logic tests: rtl/board/ks3_board.v + dragon_core, Verilator.
#   make            all tests below
#   make video      FRAMES frames: loader, 576p timing, genlock, every output
#                   frame vs the input frame it shows, audio model; then the
#                   core's pixel stream (ce = every other clk) vs the XRoar
#                   golden with tracediff, and its bus trace vs the golden's
#   make scan       as video with config scanline weight 2 and VGA 15 kHz
#   make nocfg      no firmware config block (defaults), pix clock phase 30
#   make keys       PS/2 + membrane -> Dragon matrix, function keys, joysticks
#   make buttons    reset button short / long press
#   make sound      type "PRINT 1+1" and "SOUND 100,5" over PS/2 after boot
#   make media      4000 random accesses through the board's media port (the
#                   arbiter path of dragon_core med_*) against a model of the
#                   drive 0 slot while the video runs
#   make fb         VIDEO_FB build (625-line 27 MHz output, SRAM frame buffer),
#                   async clocks at the nominal ratio, diagnostics screen on
#                   (every frame distinct), DragonDOS loaded from page 13,
#                   media accesses meanwhile; fbfast/fbslow: clk_pix +8 %/-8 %
#                   so frames are repeated / dropped (never torn);
#                   fbrate (M5h): the frame buffer with the SAM at the fast
#                   rate (POKE 65497,0: R1, every cycle 8 ticks, so the most
#                   ROM port reads), then F10 (diagnostics: every frame
#                   distinct) and media accesses: whole frames in order, the
#                   ROM port latency (< e_fall) and the writer FIFO (repeats
#                   and drops are not counted: the BASIC screen before F10
#                   repeats itself; fb checks them)
#   make standalone STANDALONE build (ROM in BRAM, none in SRAM): boot vs golden
#   make sados      STANDALONE with DragonDOS in BRAM: loader check
#   make e2e        end to end media service (DOS_LOAD build, e2e.script; slow,
#                   not in all): SD cards from mkcards.py; menu -> TEST.DSK on
#                   drive 1 -> DIR, LOAD"HELLO", RUN, SAVE"NEW" -> write-back;
#                   SAVE"NEW2" + eject, SAVE"NEW3" + F1 (both write back first);
#                   tape CLOAD via the menu; cartridge load; power cycle ->
#                   remount from d32next.cfg.  Then on the host: the disk image
#                   on the card (mtools) lists NEW/NEW2/NEW3 and equals XRoar's
#                   after the same commands; the core's WD2797 accesses equal
#                   XRoar's (bus trace, status reads aside); the settings file;
#                   fsck.fat -n on both cards.  make dos / make cas = make e2e
#   make fmt        disk formatting (DOS_LOAD build, fmt.script; slow, ~3 h,
#                   not in all): menu "New blank disk" FMT.VDK 40 x 1 on drive
#                   1 -> DSKINIT1,2 (grows to 40 x 2) -> grown write-back; the
#                   card's FMT.VDK must equal XRoar's image after DSKINIT1,2
#                   on the same blank VDK, the WD2797 accesses XRoar's
#   make rec        tape recording (M5f; rec.script, mkcards.py cards; slow, not
#                   in all): menu "New tape" REC.CAS -> 10 PRINT"HI", CSAVE"A"
#                   -> write-back 2 s after the motor stops -> eject, REC.CAS
#                   on the tape slot -> CLOAD"A", RUN prints HI; the card's
#                   REC.CAS must equal XRoar's -tape-write file for the same
#                   commands (CSAVE's output does not depend on when it is typed)
#   make rate       M10.1: SAM rate pokes typed over PS/2 (R1=1 loop then back,
#                   R0=1 loop then back): genlock/576p/output frames must hold
#                   (not in all; 640 frames, ~45 min)
#   make os9        M9.1: OS-9 Level One V1.2 (the user's OS9-1.DSK) booted via
#                   the menu on the Dragon 64, COPY, write-back; card image and
#                   WD2797 accesses vs XRoar (os9.script; slow, not in all)
#   make roms       machine ROMs from the SD card (M5d; DOS_LOAD build, slow, not
#                   in all): romfw romsd rom12a romnone rom64 (below)
#   make tape       EAR pin conditioning -> cas_in (square wave, glitch, relaxation)
#   make helper     helper SoC + firmware (fw/): two SD cards (tools/helper/
#                   mkcards.py FAT32 images: internal SDSC, external SDHC with
#                   MBR) on the SPI pins; boot, mount, FatFs write test, SRAM
#                   window test, menu driven by PS/2 and membrane keys
#                   (menu.script) with OSD text and frame render checks; then
#                   the written file is checked with mtools and both images
#                   with fsck.fat
#   make dac        rtl/board/sd_dac.v (audio DAC) bit for bit vs a C model of
#                   the XAPP154 DAC it replaced (tb_dac.cpp)
#   make diag       NMI held at power-on: diagnostics screen vs the template
#                   render, live values, test tone, F10 (out/diag/diag.ppm)
#   Every run also checks that each dragon_core flip-flop of the multicycle set
#   (rtl/board/ks3_timing.xdc) changes only on edges ending a ce clk.
#   make cocoall    M7 CoCo bitstream (COCO = 1 builds; --coco): coco (NTSC
#                   480p video, core stream + bus vs XRoar cocous), cocoscan
#                   (scanlines, VGA 15 kHz NTSC), cocoart (PMODE 4 artefact
#                   colours typed in BASIC, output frames vs XRoar's 2-bit
#                   renderer), cocofb (VIDEO_FB 858 x 525 27 MHz), cocopal
#                   (COCO_PAL = 1: 576p, core vs XRoar coco)
#   make mmu        M9.2: the MMU row (512K, then 2 MB) and BASIC POKE/PEEK of
#                   external blocks through the board's arbiter (mmu.script;
#                   not in all)
#   make mmu-short / all-short: per-branch subsets of mmu / all (below)
#   make xadc       (xadcfix) the XADC readings: tb --xadc models the DRP and
#                   drops the first reads; menu row 1 and the monitor's io
#                   page row 17 must show the model's codes (xadc.script)
#   make ce-mutant  proves that check: the warm-reset CPU strobe without ce
#                   (the glue before the multicycle change) must fail it
ROOT    := $(abspath ../..)
FRAMES  ?= 70
GOLDEN  ?= $(ROOT)/sim/golden/d32_boot
ROM     ?= $(ROOT)/roms/d32.rom
DOS     ?= $(ROOT)/roms/ddos10.rom
B       := build
# CORE_REV=<git rev>: build against the machine RTL of that commit (copied to
# build/core/) instead of the working tree, e.g. while another agent edits it.
CORE_REV ?=
ifeq ($(CORE_REV),)
CORE    := $(wildcard $(ROOT)/rtl/*.v)
else
CORE    := $(shell cd $(ROOT) && mkdir -p sim/board/$(B)/core && rm -f sim/board/$(B)/core/*.v.new && \
             for f in $$(git ls-tree --name-only $(CORE_REV) rtl/ | grep '\.v$$'); do d=sim/board/$(B)/core/$$(basename $$f); \
             git show $(CORE_REV):$$f > $$d.new; cmp -s $$d.new $$d && rm $$d.new || mv $$d.new $$d; echo $(abspath $(B))/core/$$(basename $$f); done)
endif
# ks3_board connects the core's media ports when it has them (as build.tcl)
CORE_DEFS := $(if $(shell grep -l dsk_req $(filter %dragon_core.v,$(CORE))),-DD32_CORE_MEDIA) \
             $(if $(shell grep -l tape_present $(filter %dragon_core.v,$(CORE))),-DD32_CORE_TAPE) \
             $(if $(shell grep -l cart_dos $(filter %dragon_core.v,$(CORE))),-DD32_CORE_DOS)
HELPER  := $(ROOT)/rtl/board/helper/helper.v $(ROOT)/rtl/board/helper/picorv32.v $(ROOT)/rtl/board/helper/osd_font.v
RTL     := $(ROOT)/rtl/board/ks3_board.v $(ROOT)/rtl/board/sram_ctl.v $(ROOT)/rtl/board/diag_rom.v $(HELPER) $(CORE)
# sim timing: short debounce / long press, and a 100 ms NMI-at-start diagnostics
# window (hardware: 2 s) so that the helper test's NMI+M is not taken for it
# VNCE: the builds of the long --no-ce runs (e2e, fmt, roms, rec) without the
# ce check's ~500 public flip-flops, ~10 % faster (tb.cpp NO_CE)
VBASE   := -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal $(ROOT)/rtl/lint.vlt public.vlt \
           -GDB_PERIOD=19\'d255 -GLONG_PRESS=7\'d10 -GDIAG_WIN=26\'d2843750 $(CORE_DEFS)
VFLAGS  := $(VBASE) -CFLAGS "-O2 -I$(abspath $(B))" $(B)/ce_check.vlt
VNCE    := $(VBASE) -CFLAGS "-O2 -DNO_CE -I$(abspath $(B))"

.PHONY: becker turbo turbo-d1 synth-coco depth-coco lint-coco coco cocoscan cocoart cocofb cocopal cocoall roms bootcard romfw romsd rom12a romnone rom64 romsel romcoco helper all video scan nocfg keys buttons sound media fb fb64 fbfast fbslow fbrate standalone sados diag dos cas e2e fmt rec tape dac synth depth build lint clean ce-mutant rate os9 mmu
all: video scan nocfg keys buttons sound media fb fb64 fbfast fbslow fbrate standalone sados diag tape dac helper

# $(call same_bus,A,B,N): bus traces A and B (plain or .gz) agree over the
# shorter one's length, which must be >= N cycles
same_bus = n=$$(zcat -f $(1) | wc -l); m=$$(zcat -f $(2) | wc -l); k=$$((n < m ? n : m)); \
	[ $$k -ge $(3) ] || { echo "bus: $(2): only $$k cycles to compare"; exit 1; }; \
	zcat -f $(1) | head -n $$k > $(2).k; zcat -f $(2) | head -n $$k | cmp - $(2).k; r=$$?; rm -f $(2).k; \
	[ $$r = 0 ] && echo "bus: $(2) equals $(1) for $$k cycles"; exit $$r

$(B)/ram_init.hex: $(GOLDEN)/ram_init.bin
	mkdir -p $(B)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

# dragon_core flip-flops (yosys proc) and the multicycle exclusions -> ce check
$(B)/ce_check.h: $(RTL) $(ROOT)/rtl/board/ks3_timing.xdc $(ROOT)/tools/board/ce_flops.py
	mkdir -p $(B)
	yosys -q -p 'read_verilog $(CORE); hierarchy -top dragon_core; proc; flatten; write_json $(B)/ce_ff.json'
	python3 $(ROOT)/tools/board/ce_flops.py $(B)/ce_ff.json $(ROOT)/rtl/board/ks3_timing.xdc $(B)

$(B)/diag_ref.h: $(ROOT)/tools/board/diag_gen.py $(ROOT)/rtl/vdg6847.v
	mkdir -p $(B)
	python3 $(ROOT)/tools/board/diag_gen.py --c $@
$(B)/%.hex: $(ROOT)/roms/%.rom
	mkdir -p $(B)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

# helper firmware image (fw/Makefile; committed, rebuilt when the toolchain is there)
FW      := $(ROOT)/fw/helper_fw.hex
$(FW): $(wildcard $(ROOT)/fw/*.[chS] $(ROOT)/fw/fatfs/*.[ch]) $(ROOT)/fw/link.ld $(ROOT)/fw/Makefile
	$(MAKE) -C $(ROOT)/fw

# helper.v reads it as MEM_KB / 4 banks of 1K words (FW_HEX_bb.hex, zero-padded;
# MEM_KB from fw/Makefile, = ks3_board HELPER_KB: build.tcl checks that)
MEM_KB  := $(shell sed -n 's/^MEM_KB ?= *//p' $(ROOT)/fw/Makefile)
FWB     := $(B)/fw/helper_fw
$(FWB)_00.hex: $(FW) $(ROOT)/fw/Makefile
	mkdir -p $(B)/fw
	awk -v p=$(FWB) -v nb=$$(( $(MEM_KB) / 4 )) '{ w[NR - 1] = $$0 } END { \
	  if (NR > nb * 1024) { print "helper_fw.hex: " NR " words > " nb " KiW" > "/dev/stderr"; exit 1 } \
	  for (b = 0; b < nb; b++) { f = sprintf("%s_%02d.hex", p, b); \
	    for (i = 0; i < 1024; i++) print ((b * 1024 + i) in w ? w[b * 1024 + i] : "00000000") > f; close(f) } }' $(FW)

TBDEPS := tb.cpp sdcard.h $(ROOT)/tools/dw/dwserver.h $(FWB)_00.hex public.vlt $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex $(B)/ce_check.h $(B)/diag_ref.h
# $(call vbuild,dir,extra -G flags[,VNCE flags])
vbuild = mkdir -p $(1)/obj && verilator --cc --exe --build -j 2 $(or $(3),$(VFLAGS)) --top-module ks3_board \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -GFW_HEX='"$(abspath $(FWB))"' $(2) -Mdir $(1)/obj $(RTL) $(abspath tb.cpp) -o ../Vks3_board
$(B)/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B),)
$(B)/fb/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/fb,-GVIDEO_FB=1 -GDOS_LOAD=1)
$(B)/dos/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/dos,-GDOS_LOAD=1,$(VNCE))
$(B)/nce/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/nce,,$(VNCE))
$(B)/d1/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/d1,-GDEAD1=1,$(VNCE))
$(B)/sa/Vks3_board: $(TBDEPS) $(B)/d32.hex
	$(call vbuild,$(B)/sa,-GSTANDALONE=1 -GROM_HEX='"$(abspath $(B)/d32.hex)"')
$(B)/sados/Vks3_board: $(TBDEPS) $(B)/d32.hex $(B)/ddos10.hex
	$(call vbuild,$(B)/sados,-GSTANDALONE=1 -GDOS_LOAD=1 -GROM_HEX='"$(abspath $(B)/d32.hex)"' -GDOS_HEX='"$(abspath $(B)/ddos10.hex)"')
build: $(B)/Vks3_board

# M7: CoCo builds and golden runs (XRoar -machine cocous / coco)
COROM := $(B)/coco.rom
$(COROM): $(ROOT)/roms/extbas11.rom $(ROOT)/roms/bas13.rom
	mkdir -p $(B) && cat $^ > $@
$(B)/coco/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/coco,-GCOCO=1)
$(B)/cocofb/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/cocofb,-GCOCO=1 -GVIDEO_FB=1 -GDOS_LOAD=1)
$(B)/cocodos/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/cocodos,-GCOCO=1 -GDOS_LOAD=1,$(VNCE))
$(B)/cocopal/Vks3_board: $(TBDEPS)
	$(call vbuild,$(B)/cocopal,-GCOCO=1 -GCOCO_PAL=1)
CO_FR := 40
coco: $(B)/coco/Vks3_board $(COROM)
	mkdir -p out/coco && rm -f out/coco/*.ppm
	$(ROOT)/tools/xroar-ref/run.sh --machine cocous --frames $(CO_FR) --out out/coco/x > /dev/null 2>&1
	$(B)/coco/Vks3_board --coco --rom $(COROM) --frames $(CO_FR) --out out/coco --ppm -1 --bus out/coco/bus
	python3 $(ROOT)/tools/tracediff --frames out/coco/x/frames.bin out/coco/frames.bin --events out/coco/x/events.txt
	$(call same_bus,out/coco/x/bus.txt,out/coco/bus.0.txt,500000)
	rm -f out/coco/bus.*.txt out/coco/x/bus.txt out/coco/x/events.txt out/coco/x/frames.bin
cocoscan: $(B)/coco/Vks3_board $(COROM)
	mkdir -p out/cocoscan && rm -f out/cocoscan/*.ppm
	$(B)/coco/Vks3_board --coco --rom $(COROM) --frames 6 --scan 2 --sd 0 --out out/cocoscan --ppm 4
cocoart: $(B)/coco/Vks3_board $(COROM)
	mkdir -p out/cocoart && rm -f out/cocoart/*.ppm
	$(B)/coco/Vks3_board --coco --rom $(COROM) --frames 800 --type 135 \
	  '10 PMODE4,1:PCLS:SCREEN1,1|20 FORI=1536TO1567:POKEI,102:NEXT|30 GOTO30|RUN|' --out out/cocoart --ppm -1
cocofb: $(B)/cocofb/Vks3_board $(COROM)
	mkdir -p out/cocofb
	$(B)/cocofb/Vks3_board --coco --rom $(COROM) --dos $(ROOT)/roms/disk11.rom --fb --nmi --media 3000 \
	  --frames 16 --halfs 17460 18519 --out out/cocofb --ppm 12
cocopal: $(B)/cocopal/Vks3_board $(COROM)
	mkdir -p out/cocopal && rm -f out/cocopal/*.ppm
	$(ROOT)/tools/xroar-ref/run.sh --machine coco --frames 30 --out out/cocopal/x > /dev/null 2>&1
	$(B)/cocopal/Vks3_board --cocopal --rom $(COROM) --frames 30 --out out/cocopal --ppm -1 --bus out/cocopal/bus
	python3 $(ROOT)/tools/tracediff --frames out/cocopal/x/frames.bin out/cocopal/frames.bin --events out/cocopal/x/events.txt
	$(call same_bus,out/cocopal/x/bus.txt,out/cocopal/bus.0.txt,400000)
	rm -f out/cocopal/bus.*.txt out/cocopal/x/bus.txt out/cocopal/x/events.txt out/cocopal/x/frames.bin
cocoall: coco cocoscan cocoart cocofb cocopal

# XRoar's Dragon 32 cold boot (ROM-derived, so not committed): made from roms/ on
# first use and checked against the committed md5sums.txt
$(GOLDEN)/bus.txt.gz:
	$(ROOT)/tools/xroar-ref/run.sh --frames 70 --gzip --out $(GOLDEN) > /dev/null 2>&1
	cd $(GOLDEN) && for f in bus.txt events.txt frames.bin; do zcat $$f.gz | md5sum | sed "s/-$$/$$f/"; done > md5.new && \
	  md5sum ram_init.bin >> md5.new && cmp md5.new md5sums.txt && rm md5.new

video: $(B)/Vks3_board $(GOLDEN)/bus.txt.gz
	mkdir -p out/video && rm -f out/video/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames $(FRAMES) --out out/video --ppm -1 --bus out/video/bus
	python3 $(ROOT)/tools/tracediff --frames $(GOLDEN)/frames.bin.gz out/video/frames.bin \
	  --events $(GOLDEN)/events.txt.gz
	$(call same_bus,$(GOLDEN)/bus.txt.gz,out/video/bus.0.txt,1000000)
	rm -f out/video/bus.*.txt

scan: $(B)/Vks3_board
	mkdir -p out/scan && rm -f out/scan/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames 6 --scan 2 --sd 0 --out out/scan --ppm 4

nocfg: $(B)/Vks3_board
	mkdir -p out/nocfg && rm -f out/nocfg/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames 6 --nocfg --phase 30 --out out/nocfg

keys: $(B)/Vks3_board
	mkdir -p out/keys && rm -f out/keys/*.ppm
	$(B)/Vks3_board --rom $(ROM) --test keys --out out/keys

buttons: $(B)/Vks3_board
	mkdir -p out/buttons && rm -f out/buttons/*.ppm
	$(B)/Vks3_board --rom $(ROM) --test buttons --out out/buttons

# The check must catch a real violation: rebuild with the warm-reset extra
# CPU e_fall in the clk after the reset (no ce on the board), run buttons.
ce-mutant: $(B)/ce_check.h $(B)/ram_init.hex $(B)/diag_ref.h
	mkdir -p $(B)/mutant out/mutant
	sed 's/(ce \& (~started | warm_d))/(ce \& ~started) | warm_d/' $(filter %dragon_core.v,$(CORE)) > $(B)/mutant/dragon_core.v
	! cmp -s $(filter %dragon_core.v,$(CORE)) $(B)/mutant/dragon_core.v
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module ks3_board \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/mutant/obj \
	  $(filter-out %dragon_core.v,$(RTL)) $(abspath $(B)/mutant/dragon_core.v) $(abspath tb.cpp) -o ../Vks3_board
	if $(B)/mutant/Vks3_board --rom $(ROM) --test buttons --out out/mutant; then \
	  echo "ce-mutant: the check did NOT catch the violation"; exit 1; \
	else echo "ce-mutant: violation caught (expected)"; fi

lint:
	verilator --lint-only -Wall $(CORE_DEFS) $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board
	verilator --lint-only -Wall $(CORE_DEFS) $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board -GVIDEO_FB=1 -GDOS_LOAD=1

clean:
	rm -rf $(B) out

media: $(B)/Vks3_board
	mkdir -p out/media
	$(B)/Vks3_board --rom $(ROM) --frames 8 --media 4000 --out out/media

# clk_sys 28.4375 MHz, clk_pix 27.000 MHz (half periods in ps), then +-8 %
FB_RUN = $(B)/fb/Vks3_board --rom $(ROM) --dos $(DOS) --fb --nmi --media 3000
fb: $(B)/fb/Vks3_board
	mkdir -p out/fb
	$(FB_RUN) --frames 14 --halfs 17582 18519 --out out/fb --ppm 12
# pkg2: the board starts on the Dragon 32 clocks (tb: clk_sys half x 970/977);
# fb64 runs that chain at the Dragon 64 rate (28.4375 MHz) instead: the pre-pkg2 fb
fb64: $(B)/fb/Vks3_board
	mkdir -p out/fb64
	$(FB_RUN) --frames 14 --halfs 17709 18519 --out out/fb64
fbfast: $(B)/fb/Vks3_board
	mkdir -p out/fbfast
	$(FB_RUN) --frames 30 --halfs 17582 17100 --want rep --out out/fbfast
fbslow: $(B)/fb/Vks3_board
	mkdir -p out/fbslow
	$(FB_RUN) --frames 30 --halfs 17582 20100 --want drop --out out/fbslow
fbrate: $(B)/fb/Vks3_board
	mkdir -p out/fbrate
	$(B)/fb/Vks3_board --rom $(ROM) --dos $(DOS) --fb --media 3000 --type 110 'POKE 65497,0|^' --want any \
	  --frames 230 --halfs 17582 18519 --out out/fbrate > out/fbrate/log.txt || { tail -n 40 out/fbrate/log.txt; exit 1; }
	grep -E "^(fb|rom port|sam|media|RESULT)" out/fbrate/log.txt; grep -q "^sam: R1 R0 = 10" out/fbrate/log.txt

standalone: $(B)/sa/Vks3_board $(GOLDEN)/bus.txt.gz
	mkdir -p out/standalone
	$(B)/sa/Vks3_board --rom $(ROM) --standalone --frames $(FRAMES) --out out/standalone
	python3 $(ROOT)/tools/tracediff --frames $(GOLDEN)/frames.bin.gz out/standalone/frames.bin \
	  --events $(GOLDEN)/events.txt.gz
sados: $(B)/sados/Vks3_board
	mkdir -p out/sados
	$(B)/sados/Vks3_board --rom $(ROM) --dos $(DOS) --standalone --frames 2 --out out/sados

E2E_KEYS := 130:DIR\n;300:LOAD"HELLO"\n;450:RUN\n;550:SAVE"NEW"\n;800:SAVE"NEW2"\n;1050:SAVE"NEW3"\n
E2E_MT  := MTOOLS_SKIP_CHECK=1
dos cas: e2e
# tapefast (1 Dec): fast tape loading through the firmware: the menu row,
# tape_fast() (ROM CRC, leader) and a fast CLOAD (tapefast.script)
tapefast: $(B)/Vks3_board
	rm -rf out/tapefast && mkdir -p out/tapefast
	python3 $(ROOT)/tools/helper/mkcards.py out/tapefast --roms $(ROOT)/roms
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/tapefast/internal.img:sdsc --fwcfg \
	  --sd0 out/tapefast/external.img --script tapefast.script --no-ce --out out/tapefast
.PHONY: tapefast

e2e: $(B)/dos/Vks3_board
	rm -rf out/e2e && mkdir -p out/e2e
	python3 $(ROOT)/tools/helper/mkcards.py out/e2e --roms $(ROOT)/roms
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --sd1 out/e2e/internal.img:sdsc --fwcfg \
	  --sd0 out/e2e/external.img --script e2e.script --fdc out/e2e/fdc.txt --no-ce --out out/e2e
	rm -f out/e2e/frames.bin
	$(E2E_MT) mcopy -i out/e2e/external.img@@1M ::/disks/TEST.DSK out/e2e/TEST.DSK
	python3 $(ROOT)/tools/dos/mkdisk.py --list out/e2e/TEST.DSK | tee out/e2e/dir.txt
	for f in NEW NEW2 NEW3; do grep -q "^$$f *\.BAS" out/e2e/dir.txt || { echo "e2e: $$f.BAS missing"; exit 1; }; done
	$(E2E_MT) mtype -i out/e2e/internal.img ::/machines/dragon/d32next.cfg | tee out/e2e/d32next.cfg
	grep -q '^drive1=1:/DISKS/TEST.DSK|TEST.DSK$$' out/e2e/d32next.cfg && grep -q '^tape=1:/TAPES/TEST.CAS|' out/e2e/d32next.cfg && \
	  grep -q '^cart=1:/CARTS/TESTAUTO.ROM|' out/e2e/d32next.cfg
	dd if=out/e2e/external.img of=out/e2e/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/e2e/ext_part.img > out/e2e/fsck_ext.txt && fsck.fat -n out/e2e/internal.img > out/e2e/fsck_int.txt
	rm -f out/e2e/ext_part.img
	echo "e2e: NEW, NEW2, NEW3 on the card's TEST.DSK; d32next.cfg; fsck.fat -n clean on both cards"
	# XRoar with the same disk and commands: the same image, the same WD2797 accesses
	python3 $(ROOT)/tools/dos/mkdisk.py out/e2e/xtest.dsk --test
	$(ROOT)/tools/xroar-ref/run.sh --frames 1300 --dos $(DOS) --disk out/e2e/xtest.dsk --keys '$(E2E_KEYS)' --no-frames --no-events --out out/e2e/x > /dev/null 2>&1
	cmp out/e2e/x/disk.dsk out/e2e/TEST.DSK && echo "e2e: card image equals XRoar's after the same commands"
	awk '$$2 ~ /^ff4[0-3]$$/ && !($$2 == "ff40" && $$3 == "R") { print $$2, $$3, $$4 }' out/e2e/x/bus.txt > out/e2e/x/fdc.txt
	rm -f out/e2e/x/bus.txt out/e2e/x/frames.bin out/e2e/x/events.txt
	head -n $$(wc -l < out/e2e/x/fdc.txt) out/e2e/fdc.txt | cmp - out/e2e/x/fdc.txt && \
	  echo "e2e: $$(wc -l < out/e2e/x/fdc.txt) WD2797 accesses equal XRoar's (status reads aside)"

fmt: $(B)/dos/Vks3_board
	rm -rf out/fmt && mkdir -p out/fmt
	python3 $(ROOT)/tools/helper/mkcards.py out/fmt --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --sd1 out/fmt/internal.img:sdsc --fwcfg \
	  --sd0 out/fmt/external.img --script fmt.script --fdc out/fmt/fdc.txt --no-ce --out out/fmt
	rm -f out/fmt/frames.bin
	$(E2E_MT) mcopy -i out/fmt/external.img@@1M ::/FMT.VDK out/fmt/FMT.VDK
	dd if=out/fmt/external.img of=out/fmt/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/fmt/ext_part.img > out/fmt/fsck_ext.txt && rm -f out/fmt/ext_part.img
	# XRoar: DSKINIT1,2 on the same blank VDK (XRoar's header, 40 x 1, all 0)
	python3 -c "open('out/fmt/b.vdk','wb').write(bytes([0x64,0x6b,12,0,0x10,0x10,0x58,0,40,1,0,0])+bytes(184320))"
	$(ROOT)/tools/xroar-ref/run.sh --frames 4500 --dos $(DOS) --disk out/fmt/b.vdk --keys '130:DSKINIT1,2\n' \
	  --no-frames --no-events --out out/fmt/x > /dev/null 2>&1
	cmp out/fmt/x/disk.vdk out/fmt/FMT.VDK && echo "fmt: card FMT.VDK ($$(wc -c < out/fmt/FMT.VDK) bytes) equals XRoar's image after DSKINIT1,2"
	awk '$$2 ~ /^ff4[0-3]$$/ && !($$2 == "ff40" && $$3 == "R") { print $$2, $$3, $$4 }' out/fmt/x/bus.txt > out/fmt/x/fdc.txt
	rm -f out/fmt/x/bus.txt
	head -n $$(wc -l < out/fmt/x/fdc.txt) out/fmt/fdc.txt | cmp - out/fmt/x/fdc.txt && echo "fmt: $$(wc -l < out/fmt/x/fdc.txt) WD2797 accesses equal XRoar's (status reads aside)"

# fmt-short (smoke tier): fmt with tools/cart/mkcart.py wtrack as the card's
# DOS ROM (fmts.script): 3 cylinders x 2 sides written by DSKINIT's Write
# Track loop instead of the whole DSKINIT1,2; the same menu, growth and
# grown write-back, card image and WD2797 accesses vs XRoar
.PHONY: fmt-short
fmt-short: $(B)/dos/Vks3_board
	rm -rf out/fmts && mkdir -p out/fmts
	python3 $(ROOT)/tools/helper/mkcards.py out/fmts --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	python3 $(ROOT)/tools/cart/mkcart.py wtrack out/fmts/wt.rom
	$(E2E_MT) mcopy -o -i out/fmts/internal.img out/fmts/wt.rom ::/machines/dragon/ddos10.rom
	$(B)/dos/Vks3_board --rom $(ROM) --dos out/fmts/wt.rom --frames 100000 --sd1 out/fmts/internal.img:sdsc --fwcfg \
	  --sd0 out/fmts/external.img --script fmts.script --fdc out/fmts/fdc.txt --no-ce --out out/fmts > out/fmts/log.txt \
	  || { tail -n 40 out/fmts/log.txt; exit 1; }
	rm -f out/fmts/frames.bin
	$(E2E_MT) mcopy -i out/fmts/external.img@@1M ::/FMT.VDK out/fmts/FMT.VDK
	dd if=out/fmts/external.img of=out/fmts/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/fmts/ext_part.img > out/fmts/fsck_ext.txt && rm -f out/fmts/ext_part.img
	python3 -c "open('out/fmts/b.vdk','wb').write(bytes([0x64,0x6b,12,0,0x10,0x10,0x58,0,40,1,0,0])+bytes(184320))"
	$(ROOT)/tools/xroar-ref/run.sh --frames 260 --dos out/fmts/wt.rom --disk out/fmts/b.vdk --keys '130:G' \
	  --no-frames --no-events --out out/fmts/x > /dev/null 2>&1
	cmp out/fmts/x/disk.vdk out/fmts/FMT.VDK && echo "fmt-short: card FMT.VDK ($$(wc -c < out/fmts/FMT.VDK) bytes) equals XRoar's image"
	awk '$$2 ~ /^ff4[0-3]$$/ && !($$2 == "ff40" && $$3 == "R") { print $$2, $$3, $$4 }' out/fmts/x/bus.txt > out/fmts/x/fdc.txt
	rm -f out/fmts/x/bus.txt out/fmts/*.img
	head -n $$(wc -l < out/fmts/x/fdc.txt) out/fmts/fdc.txt | cmp - out/fmts/x/fdc.txt && echo "fmt-short: $$(wc -l < out/fmts/x/fdc.txt) WD2797 accesses equal XRoar's (status reads aside)"

# os9-short (targeted, not smoke: ~15 min): os9.script cut 11 s into the
# OS-9 boot (os9s.script); the board's WD2797 accesses must be the start of
# XRoar's (BOOT .. the TIME prompt); no COPY, no write-back
.PHONY: os9-short
os9-short: $(B)/dos/Vks3_board
	rm -rf out/os9s && mkdir -p out/os9s
	python3 $(ROOT)/tools/helper/mkcards.py out/os9s --roms $(ROOT)/roms --d64
	printf 'machine=d64\nrom=d32.rom\ndos=ddos10.rom\nd64rom1=d64_1.rom\nd64rom2=d64_2.rom\n' > out/os9s/d32next.cfg
	$(E2E_MT) mcopy -o -i out/os9s/internal.img out/os9s/d32next.cfg ::/machines/dragon/d32next.cfg
	cp $(OS9D)/OS9-1.DSK out/os9s/os9.dsk && chmod 644 out/os9s/os9.dsk
	$(E2E_MT) mcopy -o -i out/os9s/external.img@@1M out/os9s/os9.dsk ::/disks/TEST.DSK
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --sd1 out/os9s/internal.img:sdsc --fwcfg \
	  --sd0 out/os9s/external.img --script os9s.script --fdc out/os9s/fdc.txt --no-ce --out out/os9s > out/os9s/log.txt \
	  || { tail -n 40 out/os9s/log.txt; exit 1; }
	rm -f out/os9s/frames.bin
	$(ROOT)/tools/xroar-ref/run.sh --machine dragon64 --rom $(ROOT)/roms/d64_1.rom --altbas $(ROOT)/roms/d64_2.rom \
	  --frames 1100 --dos $(DOS) --disk out/os9s/os9.dsk --keys '130:BOOT\n' --no-frames --no-events --out out/os9s/x > /dev/null 2>&1
	awk '$$2 ~ /^ff4[0-3]$$/ && !($$2 == "ff40" && $$3 == "R") { print $$2, $$3, $$4 }' out/os9s/x/bus.txt > out/os9s/x/fdc.txt
	rm -f out/os9s/x/bus.txt out/os9s/*.img out/os9s/os9.dsk
	n=$$(wc -l < out/os9s/fdc.txt); [ $$n -gt 10000 ] && head -n $$n out/os9s/x/fdc.txt | cmp - out/os9s/fdc.txt && \
	  echo "os9-short: $$n WD2797 accesses equal the first of XRoar's $$(wc -l < out/os9s/x/fdc.txt) (status reads aside)"

# P2: NitrOS-9 L1 over the Pi UART (becker.script; tb --becker: our DriveWire
# server, tools/dw/dwserver.h, behind a PL011 model: no Python 2 here for
# pyDriveWire).  The NitrOS-9 images come from tools/dw/build.sh (lwtools +
# ToolShed, the NitrOS-9 checkout; never committed).  ~40 min.
.PHONY: becker
becker: $(B)/dos/Vks3_board
	rm -rf out/becker && mkdir -p out/becker
	sh $(ROOT)/tools/dw/build.sh d64 out/becker/n9 > out/becker/n9.log 2>&1 || { tail -5 out/becker/n9.log; exit 1; }
	python3 $(ROOT)/tools/helper/mkcards.py out/becker --roms $(ROOT)/roms --d64
	printf 'machine=d64\nrom=d32.rom\ndos=ddos10.rom\nd64rom1=d64_1.rom\nd64rom2=d64_2.rom\nbecker=1\ndrive1=1:/DISKS/TEST.DSK|TEST.DSK\n' > out/becker/d32next.cfg
	$(E2E_MT) mcopy -o -i out/becker/internal.img out/becker/d32next.cfg ::/machines/dragon/d32next.cfg
	$(E2E_MT) mcopy -o -i out/becker/external.img@@1M out/becker/n9/boot.dsk ::/disks/TEST.DSK
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --sd1 out/becker/internal.img:sdsc --fwcfg \
	  --sd0 out/becker/external.img --script becker.script --no-ce --out out/becker \
	  --becker out/becker/n9/x0.dsk --becker-out out/becker/x0.dsk --becker-log out/becker/dw.txt > out/becker/log.txt \
	  || { tail -n 20 out/becker/log.txt; exit 1; }
	rm -f out/becker/frames.bin out/becker/*.img
	PATH=$(or $(D32_REF),$(ROOT)/../ref)/tools/bin:$$PATH; os9 copy out/becker/x0.dsk,STARTUP out/becker/s.txt > /dev/null && \
	  os9 copy out/becker/x0.dsk,X out/becker/x.txt > /dev/null && cmp out/becker/s.txt out/becker/x.txt && \
	  grep -q 'cfg: remount drive1 ok' out/becker/log.txt && grep -h '^becker:' out/becker/log.txt && echo "becker: NitrOS-9 booted over the Pi UART, X = STARTUP on x0"

# M9.1: OS-9 Level One V1.2 booted through the menu on the Dragon 64 (os9.script):
# the user's OS9-1.DSK (never committed; $(OS9D)) as the card's TEST.DSK
OS9D ?= $(or $(D32_REF),$(ROOT)/../ref)/os9
OS9_KEYS := 130:BOOT\n;1089:86/10/31 12:00:00\n;1224:COPY STARTUP X\n;2000:DIR\n
os9: $(B)/dos/Vks3_board
	rm -rf out/os9 && mkdir -p out/os9
	python3 $(ROOT)/tools/helper/mkcards.py out/os9 --roms $(ROOT)/roms --d64
	printf 'machine=d64\nrom=d32.rom\ndos=ddos10.rom\nd64rom1=d64_1.rom\nd64rom2=d64_2.rom\n' > out/os9/d32next.cfg
	$(E2E_MT) mcopy -o -i out/os9/internal.img out/os9/d32next.cfg ::/machines/dragon/d32next.cfg
	cp $(OS9D)/OS9-1.DSK out/os9/os9.dsk && chmod 644 out/os9/os9.dsk
	$(E2E_MT) mcopy -o -i out/os9/external.img@@1M out/os9/os9.dsk ::/disks/TEST.DSK
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --sd1 out/os9/internal.img:sdsc --fwcfg \
	  --sd0 out/os9/external.img --script os9.script --fdc out/os9/fdc.txt --no-ce --out out/os9 > out/os9/log.txt \
	  || { tail -n 40 out/os9/log.txt; exit 1; }
	rm -f out/os9/frames.bin
	$(E2E_MT) mcopy -i out/os9/external.img@@1M ::/disks/TEST.DSK out/os9/TEST.DSK
	! cmp -s out/os9/os9.dsk out/os9/TEST.DSK && echo "os9: the card's image was written back"
	$(ROOT)/tools/xroar-ref/run.sh --machine dragon64 --rom $(ROOT)/roms/d64_1.rom --altbas $(ROOT)/roms/d64_2.rom \
	  --frames 2300 --dos $(DOS) --disk out/os9/os9.dsk --keys '$(OS9_KEYS)' --no-frames --no-events --out out/os9/x > /dev/null 2>&1
	cmp out/os9/x/disk.dsk out/os9/TEST.DSK && echo "os9: card image equals XRoar's after the same commands"
	awk '$$2 ~ /^ff4[0-3]$$/ && !($$2 == "ff40" && $$3 == "R") { print $$2, $$3, $$4 }' out/os9/x/bus.txt > out/os9/x/fdc.txt
	rm -f out/os9/x/bus.txt
	head -n $$(wc -l < out/os9/x/fdc.txt) out/os9/fdc.txt | cmp - out/os9/x/fdc.txt && \
	  echo "os9: $$(wc -l < out/os9/x/fdc.txt) WD2797 accesses equal XRoar's (status reads aside)"
	rm -f out/os9/*.img out/os9/os9.dsk

# MOTOR/TAPE events from the motor-on before the first TAPE event, ticks relative to it
export REL_MOTOR := import sys; L = [l.split() for l in open(sys.argv[1])]; \
  i = next(i for i, l in enumerate(L) if l[1] == 'TAPE'); \
  b = max(j for j in range(i) if L[j][1:] == ['MOTOR', '1']); \
  print(''.join(f'{int(l[0]) - int(L[b][0])} {l[1]} {l[2]}\n' for l in L[b:]), end='')
rec: $(B)/nce/Vks3_board
	rm -rf out/rec && mkdir -p out/rec
	python3 $(ROOT)/tools/helper/mkcards.py out/rec --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/nce/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/rec/internal.img:sdsc --fwcfg \
	  --sd0 out/rec/external.img --script rec.script --tapelog out/rec/tape.txt --no-ce --out out/rec
	rm -f out/rec/frames.bin
	$(E2E_MT) mcopy -i out/rec/external.img@@1M ::/REC.CAS out/rec/REC.CAS
	dd if=out/rec/external.img of=out/rec/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/rec/ext_part.img > out/rec/fsck_ext.txt && rm -f out/rec/ext_part.img
	$(ROOT)/tools/xroar-ref/run.sh --frames 400 --keys '66:10 PRINT"HI"\n;160:CSAVE"A"\n' --tape-write new \
	  --no-bus --no-frames --no-events --out out/rec/x > /dev/null 2>&1
	cmp out/rec/x/tapeout.cas out/rec/REC.CAS && echo "rec: card REC.CAS ($$(wc -c < out/rec/REC.CAS) bytes) equals XRoar's -tape-write file"
	$(ROOT)/tools/xroar-ref/run.sh --frames 400 --keys '66:CLOAD"A"\n;330:RUN\n' --tape out/rec/REC.CAS \
	  --no-bus --no-frames --out out/rec/xp > /dev/null 2>&1
	grep -E ' (MOTOR|TAPE) ' out/rec/xp/events.txt > out/rec/xp/tape.txt && rm -f out/rec/xp/events.txt
	for f in out/rec/xp/tape.txt out/rec/tape.txt; do python3 -c "$$REL_MOTOR" $$f > $$f.rel || exit 1; done
	cmp out/rec/xp/tape.txt.rel out/rec/tape.txt.rel && echo "rec: CLOAD plays REC.CAS as XRoar does: $$(grep -c TAPE out/rec/tape.txt.rel) level changes," \
	  "$$(grep -c MOTOR out/rec/tape.txt.rel) motor changes identical (ticks from the CLOAD's motor-on)"

# Machine ROMs from the SD card (M5d; DOS_LOAD build; cards from mkcards.py).
#   Each case: exactly one cold start at power-on, already in the d32next.cfg
#   choice (the core waits until the helper has read it; bus.1 only from the
#   menu's own resets).  romsimp: the boot card C: (internal.img) is on CS1,
#   D: (external.img) on CS0; d32next.cfg is preloaded in page 15 as the Next
#   firmware does (core.cfg resource=d32next.cfg,15; tb --fwcfg reads it from
#   the boot card at power-on and at each restart); mkcards.py's names
#   d32.rom + ddos10.rom (no default names in the firmware).
#   romfw   the same ROMs already in pages 12/13 (kept in SRAM): no reload;
#           bus trace from the cold reset = XRoar's d32 + DragonDOS 1.0 boot
#   romsd   no ROMs in SRAM: the core waits until the helper has loaded both
#           from C:; bus trace from the cold reset = XRoar's (= romfw's); the
#           menu is not opened and D: is never read (sd0: 0 block reads)
#   rom12a  firmware ROMs, d32next.cfg dos=ddos12a.rom: the helper loads it
#           before the core starts; bus trace from that start =
#           XRoar's d32 + DragonDOS 1.2a boot.  Then the menu's ROMs row and DOS
#           chooser: an unknown 8 KiB file (warning, its CRC as loaded), then
#           none (bus trace from that reset = the golden plain Dragon 32 boot up to
#           the CC the CPU keeps across a reset, as XRoar);
#           d32next.cfg keeps dos=none
#   romnone no ROMs in SRAM, none chosen (blank d32next.cfg) and none on the
#           card: the menu opens on the ROM page ("Choose your ROM files")
#   rom64   (M6) firmware ROMs, d32next.cfg machine=d64: the core starts as a
#           Dragon 64 (bus trace = XRoar dragon64 + DragonDOS 1.0); menu
#           Machine -> Dragon 32 (= XRoar d32 + DragonDOS 1.0, as romfw);
#           d32next.cfg ends with machine=d32; pkg2: two machine clock
#           switches (Dragon 64 chain before the first start, Dragon 32 for
#           the menu change), the genlock re-acquired once after the change
#   romsel  (romsel) the menu's ROM page with copies of the ROMs under other
#           names (made here in the card image, never committed): Dragon 32
#           MYBASIC.ROM (bus = XRoar d32 + DragonDOS 1.0), Dragon 64
#           ED64_1.ROM + its partner ED64_2.ROM (= XRoar dragon64), Dragon 32
#           d32.rom; d32next.cfg keeps the choices; a second power-on with
#           machine=d64 loads ED64_1/ED64_2 at once (= XRoar dragon64)
#   romcoco (tidy) the CoCo ROM page (COCO = 1 DOS_LOAD build, NTSC), the
#           CoCo ROMs in 0:/machines/coco/ plus copies MYBAS.ROM = bas13.rom,
#           MYEXT.ROM = extbas11.rom (made here, never committed): Color
#           BASIC -> MYBAS.ROM, Ext. BASIC -> MYEXT.ROM, Color BASIC ->
#           bas13.rom; every boot (power-on and the three menu resets) = XRoar
#           cocous + RS-DOS 1.1; d32next.cfg keeps rom=BAS13.ROM, ext=MYEXT.ROM
#   romhome (romsimp) a ROM chosen on D:: d32next.cfg rom=1:/ROMS/D32.ROM,
#           dos=ddos10.rom: loaded from D: and C: (bus trace from the start =
#           XRoar's, as romsd); the ROM page shows "D:D32.ROM".  Run 2, an fb
#           build (config path /MACHINES/DRAGONFB/, nothing preloaded): the
#           helper reads machines/dragon/d32next.cfg from C: (no ROMs chosen),
#           the menu opens on the ROM page, which picks the BASIC ROM from
#           D:/ROMS/D32.ROM (card list, folders; romhome2.script), saved as
#           rom=1:/ROMS/D32.ROM in C:'s machines/dragon/d32next.cfg
roms: romfw romsd rom12a romnone rom64 romsel romcoco romhome
ROMRUN = $(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --no-ce --sd0 out/$@/external.img \
	  --sd1 out/$@/internal.img:sdsc --fwcfg --bus out/$@/bus --out out/$@
ROMLOG = > out/$@/log.txt || { tail -n 40 out/$@/log.txt; exit 1; }; grep -E "^fw: rom|^rom:|^bus|^rom port|^helper: stack|^clock|^video: [0-9]|RESULT" out/$@/log.txt
out/x%/bus.txt:
	$(ROOT)/tools/xroar-ref/run.sh --frames 110 --dos $(ROOT)/roms/ddos$*.rom --no-frames --no-events --out out/x$* > /dev/null 2>&1
romfw romsd: $(B)/dos/Vks3_board out/x10/bus.txt
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms
	sed '/^# the menu/,/^wait menu closed/d' roms.script > out/$@/romsd.script
	$(ROMRUN) --script $(if $(filter romsd,$@),out/$@/romsd.script --no-fwrom,roms.script) $(ROMLOG)
	$(if $(filter romsd,$@),,!) grep -q "fw: rom: loaded" out/$@/log.txt
	$(if $(filter romsd,$@),grep -q "^sd0: 0 block reads" out/$@/log.txt && echo "romsd: D: (sd0) never read")
	$(call same_bus,out/x10/bus.txt,out/$@/bus.0.txt,1800000)
	test ! -e out/$@/bus.1.txt
	rm -f out/$@/bus.*.txt out/$@/frames.bin
rom12a: $(B)/dos/Vks3_board out/x12a/bus.txt $(GOLDEN)/bus.txt.gz
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms
	printf 'rom=d32.rom\ndos=ddos12a.rom\n' > out/$@/d32next.cfg
	python3 -c "import sys; sys.stdout.buffer.write(bytes((i * 37 + 11) & 255 for i in range(8192)))" > out/$@/random.rom
	$(E2E_MT) mcopy -o -i out/$@/internal.img out/$@/d32next.cfg ::/machines/dragon/d32next.cfg
	$(E2E_MT) mcopy -i out/$@/internal.img out/$@/random.rom ::/machines/dragon/RANDOM.ROM
	$(ROMRUN) --script rom12a.script $(ROMLOG)
	$(call same_bus,out/x12a/bus.txt,out/$@/bus.0.txt,1800000)
	test ! -e out/$@/bus.3.txt
	# bus.2 (no DOS) vs the golden plain boot: up to its first push of CC (cycle 1 120 262), whose
	# H bit the CPU kept from before the reset, as XRoar's mc6809_reset does (only F, I are set)
	head -n 1120261 out/$@/bus.2.txt > out/$@/bus.2.txt.k
	zcat $(GOLDEN)/bus.txt.gz | head -n 1120261 | cmp - out/$@/bus.2.txt.k
	rm -f out/$@/bus.2.txt.k; echo "bus: out/$@/bus.2.txt equals the golden plain boot for 1120261 cycles (to the cartridge check)"
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/dragon/d32next.cfg | tee out/$@/d32next.cfg | head -n 2
	grep -q '^rom=d32.rom$$' out/$@/d32next.cfg && grep -q '^dos=none$$' out/$@/d32next.cfg
	rm -f out/$@/bus.*.txt out/$@/frames.bin
out/x64/bus.txt:
	$(ROOT)/tools/xroar-ref/run.sh --machine dragon64 --rom $(ROOT)/roms/d64_1.rom --altbas $(ROOT)/roms/d64_2.rom \
	  --frames 110 --dos $(ROOT)/roms/ddos10.rom --no-frames --no-events --out out/x64 > /dev/null 2>&1
rom64: $(B)/dos/Vks3_board out/x64/bus.txt out/x10/bus.txt
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms --d64
	printf 'machine=d64\nrom=d32.rom\ndos=ddos10.rom\nd64rom1=d64_1.rom\nd64rom2=d64_2.rom\n' > out/$@/d32next.cfg
	$(E2E_MT) mcopy -o -i out/$@/internal.img out/$@/d32next.cfg ::/machines/dragon/d32next.cfg
	$(ROMRUN) --script rom64.script $(ROMLOG)
	# pkg2: Dragon 64 clocks before the first start, Dragon 32 clocks for the
	# menu's machine change; the picture re-locks once (after that cold reset)
	grep -q '^clock: 2 machine clock switches' out/$@/log.txt
	grep -q 'lock acquired 2 time(s), lost 0' out/$@/log.txt
	$(call same_bus,out/x64/bus.txt,out/$@/bus.0.txt,1800000)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.1.txt,1800000)
	test ! -e out/$@/bus.2.txt
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/dragon/d32next.cfg | tee out/$@/d32next.cfg | head -n 3
	grep -q '^machine=d32$$' out/$@/d32next.cfg && grep -q '^rom=d32.rom$$' out/$@/d32next.cfg
	rm -f out/$@/bus.*.txt out/$@/frames.bin
romsel: $(B)/dos/Vks3_board out/x64/bus.txt out/x10/bus.txt
	rm -rf out/$@ && mkdir -p out/$@/p2
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms --d64
	$(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/d32.rom ::/machines/dragon/MYBASIC.ROM
	$(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/d64_1.rom ::/machines/dragon/ED64_1.ROM
	$(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/d64_2.rom ::/machines/dragon/ED64_2.ROM
	$(ROMRUN) --script romsel.script $(ROMLOG)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.0.txt,1800000)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.1.txt,1800000)
	$(call same_bus,out/x64/bus.txt,out/$@/bus.2.txt,1800000)
	$(call same_bus,out/x64/bus.txt,out/$@/bus.3.txt,1800000)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.4.txt,1800000)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.5.txt,1800000)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.6.txt,1800000)
	test ! -e out/$@/bus.7.txt
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/dragon/d32next.cfg | tr -d '\r' > out/$@/d32next.cfg; head -n 5 out/$@/d32next.cfg
	grep -q '^machine=d32$$' out/$@/d32next.cfg && grep -q '^rom=D32.ROM$$' out/$@/d32next.cfg
	grep -q '^d64rom1=ED64_1.ROM$$' out/$@/d32next.cfg && grep -q '^d64rom2=ED64_2.ROM$$' out/$@/d32next.cfg
	sed -i 's/^machine=d32$$/machine=d64/' out/$@/d32next.cfg
	$(E2E_MT) mcopy -o -i out/$@/internal.img out/$@/d32next.cfg ::/machines/dragon/d32next.cfg
	printf 'wait rom: 0:/machines/dragon/ED64_1.ROM 84f68bf9\nwait rom: 0:/machines/dragon/ED64_2.ROM 17893a42\nwait ready\nsleep 2500\ncrc e6f290da 6db4b13a\nend\n' > out/$@/p2.script
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --no-ce --sd0 out/$@/external.img --sd1 out/$@/internal.img:sdsc --fwcfg \
	  --bus out/$@/p2/bus --out out/$@/p2 --script out/$@/p2.script > out/$@/p2/log.txt || { tail -n 40 out/$@/p2/log.txt; exit 1; }
	grep -E "^rom:|^helper: stack|RESULT" out/$@/p2/log.txt
	$(call same_bus,out/x64/bus.txt,out/$@/p2/bus.0.txt,1800000)
	test ! -e out/$@/p2/bus.1.txt
	rm -f out/$@/bus.*.txt out/$@/frames.bin out/$@/p2/bus.*.txt out/$@/p2/frames.bin
out/xcoco/bus.txt:
	$(ROOT)/tools/xroar-ref/run.sh --machine cocous --frames 130 --dos $(ROOT)/roms/disk11.rom --no-frames --no-events --out out/xcoco > /dev/null 2>&1
romcoco: $(B)/cocodos/Vks3_board $(COROM) out/xcoco/bus.txt
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@
	$(E2E_MT) mmd -i out/$@/internal.img ::/machines/coco
	for f in bas13 extbas11 disk11; do $(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/$$f.rom ::/machines/coco/$$f.rom || exit 1; done
	$(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/bas13.rom ::/machines/coco/MYBAS.ROM
	$(E2E_MT) mcopy -i out/$@/internal.img $(ROOT)/roms/extbas11.rom ::/machines/coco/MYEXT.ROM
	printf 'machine=coco\next=extbas11.rom\nrom=bas13.rom\ndos=disk11.rom\n' > out/$@/d32next.cfg
	$(E2E_MT) mcopy -i out/$@/internal.img out/$@/d32next.cfg ::/machines/coco/d32next.cfg
	$(B)/cocodos/Vks3_board --coco --rom $(COROM) --dos $(ROOT)/roms/disk11.rom --frames 100000 --no-ce --sd0 out/$@/external.img \
	  --sd1 out/$@/internal.img:sdsc --fwcfg --bus out/$@/bus --out out/$@ --script romcoco.script $(ROMLOG)
	$(call same_bus,out/xcoco/bus.txt,out/$@/bus.0.txt,1800000)
	# bus.1-3 (menu cold resets): the IRQ flags of Color BASIC's first CRA / CRB reads
	# ($$FF1D, $$FF1F) may be set: XRoar's mc6821_reset keeps irq1_received (HS / FS
	# edges before the reset), as pia6821.v; the rest = XRoar's power-on boot
	for i in 1 2 3; do sed -i '17s/^272 ff1d R 80$$/272 ff1d R 00/; 24s/^384 ff1f R 80$$/384 ff1f R 00/' out/$@/bus.$$i.txt || exit 1; done
	$(call same_bus,out/xcoco/bus.txt,out/$@/bus.1.txt,1800000)
	$(call same_bus,out/xcoco/bus.txt,out/$@/bus.2.txt,1800000)
	$(call same_bus,out/xcoco/bus.txt,out/$@/bus.3.txt,1800000)
	test ! -e out/$@/bus.4.txt
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/coco/d32next.cfg | tr -d '\r' > out/$@/d32next.cfg; head -n 4 out/$@/d32next.cfg
	grep -q '^machine=coco$$' out/$@/d32next.cfg && grep -q '^rom=BAS13.ROM$$' out/$@/d32next.cfg
	grep -q '^ext=MYEXT.ROM$$' out/$@/d32next.cfg && grep -q '^dos=disk11.rom$$' out/$@/d32next.cfg
	rm -f out/$@/bus.*.txt out/$@/frames.bin

romhome: $(B)/dos/Vks3_board out/x10/bus.txt
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms
	$(E2E_MT) mmd -i out/$@/external.img@@1M ::/ROMS
	$(E2E_MT) mcopy -i out/$@/external.img@@1M $(ROM) ::/ROMS/D32.ROM
	printf 'machine=d32\nrom=1:/ROMS/D32.ROM\ndos=ddos10.rom\n' > out/$@/d32next.cfg
	$(E2E_MT) mcopy -o -i out/$@/internal.img out/$@/d32next.cfg ::/machines/dragon/d32next.cfg
	$(ROMRUN) --script romhome.script --no-fwrom $(ROMLOG)
	$(call same_bus,out/x10/bus.txt,out/$@/bus.0.txt,1800000)
	test ! -e out/$@/bus.1.txt
	rm -f out/$@/bus.*.txt out/$@/frames.bin
	printf 'machine=d32\nrom=\ndos=\n' > out/$@/d32next.cfg
	$(E2E_MT) mcopy -o -i out/$@/internal.img out/$@/d32next.cfg ::/machines/dragon/d32next.cfg
	$(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --no-ce --sd0 out/$@/external.img \
	  --sd1 out/$@/internal.img:sdsc --cfgpath /MACHINES/DRAGONFB/ --out out/$@ --script romhome2.script --no-fwrom $(ROMLOG)
	rm -f out/$@/frames.bin
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/dragon/d32next.cfg | tr -d '\r' > out/$@/d32next.cfg; head -n 3 out/$@/d32next.cfg
	grep -q '^rom=1:/ROMS/D32.ROM$$' out/$@/d32next.cfg
# bootcard (1 Dec): the boot card C: found at start-up (fw/main.c), DOS_LOAD
#   build, no ROMs in SRAM.  Run 1: the cards swapped (mkcards.py's boot card
#   on CS0, preloaded from there: tb --fwcfg0; the other card on CS1): ROMs
#   from C:, D: is the CS1 card, the Turbo row saves d32next.cfg on the CS0
#   card (bootcard.script).  Run 2: only CS0 has a card.  Run 3: both cards
#   have machines/dragon/ with core3.bit, CS1's d32next.cfg differs from the
#   preload: C: is CS0 (bootcard2.script).  Run 4: a CS1 card without the
#   folder, nothing preloaded: the ROM page; a save fails and the menu says
#   so; a long RESET press with no ROM chosen: the helper answers (reboot)
#   at once (bootcard4.script).
BCRUN = $(B)/dos/Vks3_board --rom $(ROM) --dos $(DOS) --frames 100000 --no-ce --no-fwrom
bootcard: $(B)/dos/Vks3_board
	rm -rf out/$@ && mkdir -p out/$@/r2 out/$@/r3 out/$@/r4
	python3 $(ROOT)/tools/helper/mkcards.py out/$@ --roms $(ROOT)/roms
	cp out/$@/internal.img out/$@/r2/boot.img && cp out/$@/internal.img out/$@/r3/boot.img
	cp out/$@/internal.img out/$@/r3/other.img && cp out/$@/internal.img out/$@/r4/nofolder.img
	printf 'machine=d32\nrom=OTHER.ROM\ndos=\n' > out/$@/r3/d32next.cfg
	$(E2E_MT) mcopy -o -i out/$@/r3/other.img out/$@/r3/d32next.cfg ::/machines/dragon/d32next.cfg
	$(E2E_MT) mdeltree -i out/$@/r4/nofolder.img ::/machines
	$(BCRUN) --sd0 out/$@/internal.img:sdsc --sd1 out/$@/external.img --fwcfg0 --out out/$@ --script bootcard.script > out/$@/log.txt || { tail -n 40 out/$@/log.txt; exit 1; }
	grep -E "^fw: (boot card|C:|cfg|rom)|RESULT" out/$@/log.txt
	$(E2E_MT) mtype -i out/$@/internal.img ::/machines/dragon/d32next.cfg | tr -d '\r' | grep '^turbo=1$$'
	! $(E2E_MT) mdir -i out/$@/external.img@@1M ::/machines > /dev/null 2>&1
	$(BCRUN) --sd0 out/$@/r2/boot.img:sdsc --fwcfg0 --out out/$@/r2 --script bootcard2.script > out/$@/r2/log.txt || { tail -n 40 out/$@/r2/log.txt; exit 1; }
	grep -E "^fw: boot card: CS0 \(CS1 0, CS0 7\)" out/$@/r2/log.txt
	$(BCRUN) --sd0 out/$@/r3/boot.img:sdsc --sd1 out/$@/r3/other.img:sdsc --fwcfg0 --out out/$@/r3 --script bootcard2.script > out/$@/r3/log.txt || { tail -n 40 out/$@/r3/log.txt; exit 1; }
	grep -E "^fw: boot card: CS0 \(CS1 3, CS0 7\)" out/$@/r3/log.txt
	$(BCRUN) --sd0 out/$@/external.img --sd1 out/$@/r4/nofolder.img:sdsc --out out/$@/r4 --script bootcard4.script > out/$@/r4/log.txt || { tail -n 40 out/$@/r4/log.txt; exit 1; }
	grep -E "^fw: (boot card|cfg|reboot)|RESULT" out/$@/r4/log.txt
	rm -f out/$@/frames.bin out/$@/r?/frames.bin out/$@/r?/*.img
romnone: $(B)/dos/Vks3_board
	rm -rf out/$@ && mkdir -p out/$@
	python3 $(ROOT)/tools/helper/mkcards.py out/$@
	grep -q '^rom=$$' out/$@/d32next.cfg
	$(ROMRUN) --script romnone.script --no-fwrom $(ROMLOG)
	test ! -e out/$@/bus.1.txt
	rm -f out/$@/bus.*.txt out/$@/frames.bin

tape: $(B)/Vks3_board
	mkdir -p out/tape
	$(B)/Vks3_board --rom $(ROM) --test tape --frames 100 --out out/tape


diag: $(B)/Vks3_board
	mkdir -p out/diag
	$(B)/Vks3_board --rom $(ROM) --test diag --frames 40 --out out/diag

# end to end: type SOUND 100,5 over PS/2 at frame 66 (after OK) and check
# the frames and the mixer while the DAC plays; the last frame shows the line
sound: $(B)/Vks3_board
	mkdir -p out/sound && rm -f out/sound/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames 230 --type 66 'PRINT 1+1|SOUND 100,5|' --out out/sound --ppm -1

rate: $(B)/Vks3_board
	mkdir -p out/rate && rm -f out/rate/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames 640 --type 66 'POKE65497,0:FORI=1TO99:NEXT:POKE65496,0|~~POKE65495,0:FORI=1TO99:NEXT:POKE65494,0|' --out out/rate --ppm -1

$(B)/dac/Vsd_dac: tb_dac.cpp $(ROOT)/rtl/board/sd_dac.v
	verilator --cc --exe --build -j 2 -O3 -Wall -GW=12 -Mdir $(B)/dac $(ROOT)/rtl/board/sd_dac.v $(abspath tb_dac.cpp) > /dev/null
dac: $(B)/dac/Vsd_dac
	$(B)/dac/Vsd_dac

# dragon_core (and helper SoC) logic depth per register endpoint (yosys, tools/board/logic_depth.py):
# a proxy for the c1_sys (35.2 ns) timing paths, ~30 LUT levels max.
# yosys-abc's abc9 mapping can fail on this netlist ("Mapping of GIA has
# failed", box order; snap1, 5 Dec: main gives an assertion warning there
# too): then the map is redone with plain abc, whose levels are not timing
# driven (larger; compare them only with another plain-abc run)
ABC9_OR_ABC = yosys -q -l $(1).log $(1).ys || { echo "depth: abc9 mapping failed, plain abc (levels not comparable with abc9 runs)"; \
	sed -i 's| -abc9||' $(1).ys && yosys -q -l $(1).log $(1).ys; }
depth:
	mkdir -p $(B)
	sed 's|^read_verilog .*|read_verilog $(CORE)|; s|build/core_depth.json|$(B)/core_depth.json|' depth.ys > $(B)/depth.ys
	$(call ABC9_OR_ABC,$(B)/depth)
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/core_depth.json dragon_core --top 30
	# the single-cycle paths only (into or out of the ce_excl flops, BRAM, ports)
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/core_depth.json dragon_core --top 30 --xdc $(ROOT)/rtl/board/ks3_timing.xdc
	# helper SoC (board level, outside the multicycle set: single-cycle at clk_sys)
	sed 's|\.\./\.\./|$(ROOT)/|g; s|build/|$(B)/|g' depth_helper.ys > $(B)/depth_helper.ys
	yosys -q -l $(B)/depth_helper.log $(B)/depth_helper.ys
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/helper_depth.json helper --top 15
	grep -E "LUT|RAMB|CARRY|FD|Number of cells" $(B)/helper_stat.txt

# yosys + GHDL plugin: synth_xilinx -family xc7 of ks3_top (resource estimate,
# synthesis-only errors).  Needs: apt-get install yosys yosys-plugin-ghdl ghdl-gcc
synth:
	mkdir -p $(B)
	sed 's|^read_verilog \.\./\.\./rtl/mc6809i.v.*|read_verilog $(CORE)|; s|\.\./\.\./|$(ROOT)/|g; s|read_verilog synth_stubs.v|read_verilog $(abspath synth_stubs.v)|; s|-DGHDL_GENERICS|-DGHDL_GENERICS $(CORE_DEFS)|; s|build/synth_stat.txt|$(B)/synth_stat.txt|' synth.ys > $(B)/synth.ys
	yosys -m ghdl -q -l $(B)/synth.log $(B)/synth.ys
	cat $(B)/synth_stat.txt

# M7: the CoCo bitstream's synthesis (D32_COCO=1) and core depth (COCO = 1)
synth-coco:
	mkdir -p $(B)/coco
	sed 's|^read_verilog \.\./\.\./rtl/mc6809i.v.*|read_verilog $(CORE)|; s|\.\./\.\./|$(ROOT)/|g; s|read_verilog synth_stubs.v|read_verilog $(abspath synth_stubs.v)|; s|-DGHDL_GENERICS|-DGHDL_GENERICS -DD32_COCO=1 $(CORE_DEFS)|; s|build/synth_stat.txt|$(B)/coco/synth_stat.txt|' synth.ys > $(B)/coco/synth.ys
	yosys -m ghdl -q -l $(B)/coco/synth.log $(B)/coco/synth.ys
	cat $(B)/coco/synth_stat.txt
depth-coco:
	mkdir -p $(B)/coco
	sed 's|^read_verilog .*|read_verilog $(CORE)\nchparam -set COCO 1 dragon_core|; s|build/core_depth.json|$(B)/coco/core_depth.json|' depth.ys > $(B)/coco/depth.ys
	$(call ABC9_OR_ABC,$(B)/coco/depth)
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/coco/core_depth.json dragon_core --top 30
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/coco/core_depth.json dragon_core --top 30 --xdc $(ROOT)/rtl/board/ks3_timing.xdc
lint-coco:
	verilator --lint-only -Wall $(CORE_DEFS) $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board -GCOCO=1
	verilator --lint-only -Wall $(CORE_DEFS) $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board -GCOCO=1 -GVIDEO_FB=1 -GDOS_LOAD=1
	verilator --lint-only -Wall $(CORE_DEFS) $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board -GCOCO=1 -GCOCO_PAL=1 -GVDG_T1=1

# helper SoC, SD cards, FatFs, OSD menu (menu.script); then the host checks the
# file the firmware wrote (mtools) and both file systems (fsck.fat -n).  snap2:
# d32mon.bin on the card (the write and SRAM tests are in the overlay)
helper: $(B)/Vks3_board
	mkdir -p out/helper && rm -f out/helper/*.ppm
	python3 $(ROOT)/tools/helper/mkcards.py out/helper --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/helper/internal.img:sdsc --fwcfg --sd0 out/helper/external.img \
	  --script menu.script --out out/helper
	python3 -c 'import sys; sys.stdout.buffer.write(b"".join(b"D32Next FatFs write test, #%03d\r\n" % i for i in range(100)))' > out/helper/wrtest.want
	MTOOLS_SKIP_CHECK=1 mtype -i out/helper/external.img@@1M "::/A long-named directory with spaces/Written by D32Next.txt" > out/helper/wrtest.got
	cmp out/helper/wrtest.want out/helper/wrtest.got && echo "helper: written file equals the expected 3200 bytes (mtools)"
	python3 -c 'd = open("out/helper/external.img", "rb").read()[80000 * 512:][:512]; assert d == bytes((i ^ 0x5a) & 255 for i in range(512)); print("helper: raw block 80000 written as expected")'
	dd if=out/helper/external.img of=out/helper/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/helper/ext_part.img > out/helper/fsck_ext.txt && fsck.fat -n out/helper/internal.img > out/helper/fsck_int.txt
	echo "helper: fsck.fat -n clean on both images"

# ---------------------------------------------------------------------------
# M11 CPU debug monitor on the board (dbg.script; fw/d32mon.bin on the
# internal card's machines/dragon/): F9 / NMI+9, breakpoints, edits, steps,
# save / load in every format (files checked against the ROM with mtools:
# tools/helper/dbgfiles.py), a breakpoint at the first instruction after a
# power cycle; video, frames and the ce check throughout (~1 h).
# Phase 2b: the `e` editor (bytes checked by backdoor RAM reads and `m`) and the
# 80-column pages; the help and editor frames are compared with the golden OSD
# windows in sim/golden/mon (palette index a pixel, made by tb `frame <name>`).
# dbgfb: the VIDEO_FB build: no 80 columns there, `v` shows the frozen frame,
# the resume is seamless (no machine frame lost; tb mfr model, dbgfb.script).
.PHONY: dbg dbgfb
# M10.2 turbo on the board (turbo.script): the menu's Turbo row, a BASIC
# loop at 16x and back at 1x (TIMER), with the ce check, genlock and frames
turbo: $(B)/Vks3_board
	rm -rf out/turbo && mkdir -p out/turbo
	python3 $(ROOT)/tools/helper/mkcards.py out/turbo --roms $(ROOT)/roms
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/turbo/internal.img:sdsc --fwcfg --sd0 out/turbo/external.img \
	  --script turbo.script --out out/turbo
	MTOOLS_SKIP_CHECK=1 mtype -i out/turbo/internal.img ::/machines/dragon/d32next.cfg | grep -q '^turbo=0$$'
	rm -f out/turbo/frames.bin
# M10.4 fast FP multiply (fastfp.script): fastfp.pat (tools/fastfp/mkpat.py)
# and d32mon.bin (its patcher) on the internal card: page 19, FASTFP, the
# Turbo row's "+FP", an FP program at 16x and at 1x = XRoar's result, the
# swaps; run 2 (fastfp-bad.script): a fastfp.pat matching no ROM CRC is refused
fastfp: $(B)/Vks3_board
	rm -rf out/fastfp && mkdir -p out/fastfp/bad
	python3 $(ROOT)/tools/helper/mkcards.py out/fastfp --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	cp out/fastfp/internal.img out/fastfp/external.img out/fastfp/bad/
	python3 $(ROOT)/tools/fastfp/mkpat.py out/fastfp/fastfp.pat
	python3 $(ROOT)/tools/fastfp/mkpat.py out/fastfp/bad/fastfp.pat --wrong-crc
	for d in out/fastfp out/fastfp/bad; do MTOOLS_SKIP_CHECK=1 mcopy -i $$d/internal.img $$d/fastfp.pat ::/machines/dragon/fastfp.pat || exit 1; done
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/fastfp/internal.img:sdsc --fwcfg --sd0 out/fastfp/external.img \
	  --script fastfp.script --out out/fastfp
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/fastfp/bad/internal.img:sdsc --fwcfg --sd0 out/fastfp/bad/external.img \
	  --script fastfp-bad.script --out out/fastfp/bad
	rm -f out/fastfp/frames.bin out/fastfp/bad/frames.bin
.PHONY: fastfp
# snapshots (snap2, snap3; fw/snap.c): run 1 (snap.script): the card has no
# snaps/; F5 twice (snaps/quick/SNAP0001-2.D32S), F6, the Snapshots page (a named
# save, Replace, the Load lists), tape position and counter, undo; the files are
# checked (tools/snap/d32s.py); run 2 (snap-b.script) on cards without TEST.DSK
# and with fastfp.pat: snaps/FPON.D32S = SNAP0001 with fp_on = 1 (loads after the
# "missing" prompt, FASTFP and fp_on as saved), snaps/BADCRC.D32S = the same with
# a BASIC CRC fastfp.pat has no section for (refused)
SNAP_MT := MTOOLS_SKIP_CHECK=1
SNAP_D := ::/machines/dragon
snap: $(B)/Vks3_board
	rm -rf out/snap && mkdir -p out/snap/b
	python3 $(ROOT)/tools/helper/mkcards.py out/snap --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	printf 'fasttape=1\ndrive1=1:/DISKS/TEST.DSK|TEST.DSK\ntape=1:/TAPES/TEST.CAS|TEST.CAS\n' >> out/snap/d32next.cfg
	$(SNAP_MT) mcopy -o -i out/snap/internal.img out/snap/d32next.cfg $(SNAP_D)/d32next.cfg
	if $(SNAP_MT) mdir -i out/snap/internal.img $(SNAP_D)/snaps >/dev/null 2>&1; then echo "snaps/ exists before the first save"; exit 1; fi
	cp out/snap/internal.img out/snap/external.img out/snap/d32next.cfg out/snap/b/
	stdbuf -oL $(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/snap/internal.img:sdsc --fwcfg --sd0 out/snap/external.img \
	  --script snap.script --no-ce --out out/snap
	cd out/snap && for f in quick/SNAP0001 quick/SNAP0002 TEST UNDO; do \
	  $(SNAP_MT) mcopy -o -i internal.img $(SNAP_D)/snaps/$$f.D32S $$(basename $$f).D32S || exit 1; done && \
	  $(SNAP_MT) mcopy -o -i internal.img $(SNAP_D)/d32next.cfg . && cat d32next.cfg
	python3 $(ROOT)/tools/snap/d32s.py out/snap/SNAP0001.D32S --want fp_on=0 --want tape.pos=317 \
	  --conf 'drive1=1:/DISKS/TEST.DSK|TEST.DSK' --conf 'tape=1:/TAPES/TEST.CAS|TEST.CAS' --conf fasttape=1
	python3 $(ROOT)/tools/snap/d32s.py out/snap/SNAP0002.D32S
	python3 $(ROOT)/tools/snap/d32s.py out/snap/TEST.D32S
	python3 $(ROOT)/tools/snap/d32s.py out/snap/UNDO.D32S
	python3 $(ROOT)/tools/snap/d32s.py out/snap/SNAP0001.D32S --set fp_on=1 -o out/snap/b/FPON.D32S
	python3 $(ROOT)/tools/snap/d32s.py out/snap/SNAP0001.D32S --set fp_on=1 --meda 14=0x12345678 -o out/snap/b/BADCRC.D32S
	python3 $(ROOT)/tools/fastfp/mkpat.py out/snap/b/fastfp.pat
	cd out/snap/b && $(SNAP_MT) mmd -i internal.img $(SNAP_D)/snaps && \
	  $(SNAP_MT) mcopy -i internal.img FPON.D32S BADCRC.D32S $(SNAP_D)/snaps/ && \
	  $(SNAP_MT) mcopy -i internal.img fastfp.pat $(SNAP_D)/ && \
	  $(SNAP_MT) mdel -i external.img@@1M ::/disks/TEST.DSK
	stdbuf -oL $(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/snap/b/internal.img:sdsc --fwcfg --sd0 out/snap/b/external.img \
	  --script snap-b.script --no-ce --out out/snap/b
	rm -f out/snap/frames.bin out/snap/b/frames.bin
.PHONY: snap
# snapm (tape motor on, snapm.script): F5 mid-read saves, F6 loads it and the tape goes on; the
# tape-busy message and the disk text when the CPU never reaches a boundary
snapm: $(B)/Vks3_board
	rm -rf out/snapm && mkdir -p out/snapm
	python3 $(ROOT)/tools/helper/mkcards.py out/snapm --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	printf 'tape=1:/TAPES/TEST.CAS|TEST.CAS\n' >> out/snapm/d32next.cfg
	$(SNAP_MT) mcopy -o -i out/snapm/internal.img out/snapm/d32next.cfg $(SNAP_D)/d32next.cfg
	stdbuf -oL $(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/snapm/internal.img:sdsc --fwcfg --sd0 out/snapm/external.img \
	  --script snapm.script --no-ce --out out/snapm
	cd out/snapm && $(SNAP_MT) mcopy -o -i internal.img $(SNAP_D)/snaps/quick/SNAP0002.D32S .
	python3 $(ROOT)/tools/snap/d32s.py out/snapm/SNAP0002.D32S --want tape.motor=1
	rm -f out/snapm/frames.bin
.PHONY: snapm
# M9.2 MMU: mmu.script (menu row MMU -> 512K -> 2 MB, BASIC POKE/PEEK through
# segment 7), settings mmu=2
mmu: $(B)/Vks3_board
	rm -rf out/mmu && mkdir -p out/mmu
	python3 $(ROOT)/tools/helper/mkcards.py out/mmu --roms $(ROOT)/roms
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/mmu/internal.img:sdsc --fwcfg --sd0 out/mmu/external.img \
	  --script mmu.script --out out/mmu
	MTOOLS_SKIP_CHECK=1 mtype -i out/mmu/internal.img ::/machines/dragon/d32next.cfg | grep -q '^mmu=2$$'
	rm -f out/mmu/frames.bin
# M10.2b: the same on DEAD1 = 1 (CPU strobes in clks without ce, so no ce check)
turbo-d1: $(B)/d1/Vks3_board
	rm -rf out/turbo-d1 && mkdir -p out/turbo-d1
	python3 $(ROOT)/tools/helper/mkcards.py out/turbo-d1 --roms $(ROOT)/roms
	$(B)/d1/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/turbo-d1/internal.img:sdsc --fwcfg --sd0 out/turbo-d1/external.img \
	  --script turbo.script --out out/turbo-d1
	rm -f out/turbo-d1/frames.bin

# per-branch subsets (tools/gates.sh table): mmu-short (mmus.script: card
# settings mmu=1, the MMU row to 2 MB, one cold reset, the BASIC check),
# all-short (the default build's video vs golden, keys, buttons, media port,
# helper menu, DAC: no fb, sa, sados builds).  (A turbo-short with turbo.script
# cut to 16x took as long as turbo: the boot, menu and typing dominate.)
.PHONY: mmu-short all-short
mmu-short: $(B)/Vks3_board
	rm -rf out/mmu-short && mkdir -p out/mmu-short
	python3 $(ROOT)/tools/helper/mkcards.py out/mmu-short --roms $(ROOT)/roms
	printf '# D32Next settings\nmmu=1\n' > out/mmu-short/d32next.cfg
	MTOOLS_SKIP_CHECK=1 mcopy -o -i out/mmu-short/internal.img out/mmu-short/d32next.cfg ::/machines/dragon/d32next.cfg
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/mmu-short/internal.img:sdsc --fwcfg --sd0 out/mmu-short/external.img \
	  --script mmus.script --out out/mmu-short
	MTOOLS_SKIP_CHECK=1 mtype -i out/mmu-short/internal.img ::/machines/dragon/d32next.cfg | grep -q '^mmu=2$$'
	rm -f out/mmu-short/frames.bin
all-short: video keys buttons media helper dac

.PHONY: xadc
xadc: $(B)/Vks3_board
	rm -rf out/xadc && mkdir -p out/xadc
	python3 $(ROOT)/tools/helper/mkcards.py out/xadc --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/xadc/internal.img:sdsc --fwcfg --sd0 out/xadc/external.img \
	  --script xadc.script --xadc 3 --out out/xadc > out/xadc/log.txt || { tail -n 40 out/xadc/log.txt; exit 1; }
	grep -E "^xadc:|^helper: stack|RESULT" out/xadc/log.txt
	rm -f out/xadc/frames.bin out/xadc/*.img

dbg: $(B)/Vks3_board
	rm -rf out/dbg && mkdir -p out/dbg
	python3 $(ROOT)/tools/helper/mkcards.py out/dbg --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	printf 'START EQU $$3000\nMSG EQU $$0402\n' > out/dbg/T.SYM
	MTOOLS_SKIP_CHECK=1 mcopy -i out/dbg/external.img@@1M out/dbg/T.SYM ::/T.SYM
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/dbg/internal.img:sdsc --fwcfg --sd0 out/dbg/external.img \
	  --script dbg.script --out out/dbg
	for f in MON.BIN MON.S19 MON.CAS MON.RAW; do MTOOLS_SKIP_CHECK=1 mcopy -n -i out/dbg/external.img@@1M ::/$$f out/dbg/$$f || exit 1; done
	python3 $(ROOT)/tools/helper/dbgfiles.py $(ROM) out/dbg
	for n in help80 edit80; do zcat $(ROOT)/sim/golden/mon/$$n.idx.gz | cmp - out/dbg/$$n.idx || exit 1; done
	echo "dbg: the 80-column help and editor frames equal the golden images (sim/golden/mon)"
	dd if=out/dbg/external.img of=out/dbg/ext_part.img bs=1M skip=1 status=none
	fsck.fat -n out/dbg/ext_part.img > out/dbg/fsck_ext.txt && rm -f out/dbg/ext_part.img out/dbg/frames.bin
	echo "dbg: fsck.fat -n clean on the external card"
# ROADMAP 7: Dragon resets keep the genlock (rstvid.script: red button, F4,
# reset in the debug monitor; rstbas.script: CoCo NTSC and the Dragon FB build;
# --want any: at the Dragon 32 rate the FB drops a frame every ~3 s)
.PHONY: rstvid
rstvid: $(B)/Vks3_board $(B)/coco/Vks3_board $(B)/fb/Vks3_board $(COROM)
	rm -rf out/rstvid && mkdir -p out/rstvid/coco out/rstvid/fb
	python3 $(ROOT)/tools/helper/mkcards.py out/rstvid --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/Vks3_board --rom $(ROM) --frames 100000 --sd1 out/rstvid/internal.img:sdsc --fwcfg --sd0 out/rstvid/external.img \
	  --script rstvid.script --out out/rstvid
	$(B)/coco/Vks3_board --coco --rom $(COROM) --frames 100000 --script rstbas.script --out out/rstvid/coco
	$(B)/fb/Vks3_board --rom $(ROM) --dos $(DOS) --fb --halfs 17582 18519 --want any --frames 100000 --script rstbas.script --out out/rstvid/fb
	rm -rf out/rstvid/frames.bin out/rstvid/*/frames.bin out/rstvid/*.img
dbgfb: $(B)/fb/Vks3_board
	rm -rf out/dbgfb && mkdir -p out/dbgfb
	python3 $(ROOT)/tools/helper/mkcards.py out/dbgfb --roms $(ROOT)/roms --mon $(ROOT)/fw/d32mon.bin
	$(B)/fb/Vks3_board --rom $(ROM) --dos $(DOS) --fb --halfs 17582 18519 --frames 100000 --sd1 out/dbgfb/internal.img:sdsc --fwcfg \
	  --sd0 out/dbgfb/external.img --script dbgfb.script --out out/dbgfb
	rm -f out/dbgfb/frames.bin
