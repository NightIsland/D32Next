# D32Next M3 board-logic tests: rtl/board/ks3_board.v + dragon_core, Verilator.
#   make            all tests below
#   make video      FRAMES frames: loader, 576p timing, genlock, every output
#                   frame vs the input frame it shows, audio model; then the
#                   core's pixel stream (ce = every other clk) vs the XRoar
#                   golden with tracediff
#   make scan       as video with config scanline weight 2 and VGA 15 kHz,
#                   plus a cartridge selected (loader copies page 15)
#   make nocfg      no firmware config block (defaults), pix clock phase 30
#   make keys       PS/2 + membrane -> Dragon matrix, function keys, joysticks
#   make buttons    reset button short / long press
#   make sound      type "PRINT 1+1" and "SOUND 100,5" over PS/2 after boot
#   Every run also checks that each dragon_core flip-flop of the multicycle set
#   (rtl/board/ks3_timing.xdc) changes only on edges ending a ce clk.
#   make ce-mutant  proves that check: the warm-reset CPU strobe without ce
#                   (the glue before the multicycle change) must fail it
ROOT    := $(abspath ../..)
FRAMES  ?= 70
GOLDEN  ?= $(ROOT)/sim/golden/d32_boot
ROM     ?= $(ROOT)/roms/d32.rom
B       := build
RTL     := $(ROOT)/rtl/board/ks3_board.v $(ROOT)/rtl/board/sram_ctl.v \
           $(addprefix $(ROOT)/rtl/,dragon_core.v mc6809i.v sam6883.v vdg6847.v pia6821.v cas_player.v)
VFLAGS  := -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal \
           -CFLAGS "-O2 -march=native -I$(abspath $(B))" $(ROOT)/rtl/lint.vlt public.vlt $(B)/ce_check.vlt \
           -GDB_PERIOD=19\'d255 -GLONG_PRESS=7\'d10

.PHONY: all video scan nocfg keys buttons sound synth depth build lint clean ce-mutant
all: video scan nocfg keys buttons sound

$(B)/ram_init.hex: $(GOLDEN)/ram_init.bin
	mkdir -p $(B)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

# dragon_core flip-flops (yosys proc) and the multicycle exclusions -> ce check
$(B)/ce_check.h: $(RTL) $(ROOT)/rtl/board/ks3_timing.xdc $(ROOT)/tools/board/ce_flops.py
	mkdir -p $(B)
	yosys -q -p 'read_verilog $(filter %dragon_core.v %mc6809i.v %sam6883.v %vdg6847.v %pia6821.v %cas_player.v,$(RTL)); hierarchy -top dragon_core; proc; flatten; write_json $(B)/ce_ff.json'
	python3 $(ROOT)/tools/board/ce_flops.py $(B)/ce_ff.json $(ROOT)/rtl/board/ks3_timing.xdc $(B)

$(B)/Vks3_board: tb.cpp public.vlt $(RTL) $(ROOT)/rtl/lint.vlt $(B)/ram_init.hex $(B)/ce_check.h
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module ks3_board \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/obj $(RTL) $(abspath tb.cpp) -o ../Vks3_board
build: $(B)/Vks3_board

video: $(B)/Vks3_board
	mkdir -p out/video && rm -f out/video/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames $(FRAMES) --out out/video --ppm -1
	python3 $(ROOT)/tools/tracediff --frames $(GOLDEN)/frames.bin.gz out/video/frames.bin \
	  --events $(GOLDEN)/events.txt.gz

scan: $(B)/Vks3_board
	mkdir -p out/scan && rm -f out/scan/*.ppm
	python3 $(ROOT)/tools/cart/mkcart.py exec out/scan/cart.rom
	$(B)/Vks3_board --rom $(ROM) --cart out/scan/cart.rom --frames 6 --scan 2 --sd 0 --out out/scan --ppm 4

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
ce-mutant: $(B)/ce_check.h $(B)/ram_init.hex
	mkdir -p $(B)/mutant out/mutant
	sed 's/(ce \& (~started | warm_d))/(ce \& ~started) | warm_d/' $(ROOT)/rtl/dragon_core.v > $(B)/mutant/dragon_core.v
	! cmp -s $(ROOT)/rtl/dragon_core.v $(B)/mutant/dragon_core.v
	verilator --cc --exe --build -j 2 $(VFLAGS) --top-module ks3_board \
	  -GRAM_INIT='"$(abspath $(B)/ram_init.hex)"' -Mdir $(B)/mutant/obj \
	  $(filter-out %dragon_core.v,$(RTL)) $(abspath $(B)/mutant/dragon_core.v) $(abspath tb.cpp) -o ../Vks3_board
	if $(B)/mutant/Vks3_board --rom $(ROM) --test buttons --out out/mutant; then \
	  echo "ce-mutant: the check did NOT catch the violation"; exit 1; \
	else echo "ce-mutant: violation caught (expected)"; fi

lint:
	verilator --lint-only -Wall $(ROOT)/rtl/lint.vlt $(RTL) --top-module ks3_board

clean:
	rm -rf $(B) out

# end to end: type SOUND 100,5 over PS/2 at frame 66 (after OK) and check
# the frames and the mixer while the DAC plays; the last frame shows the line
sound: $(B)/Vks3_board
	mkdir -p out/sound && rm -f out/sound/*.ppm
	$(B)/Vks3_board --rom $(ROM) --frames 230 --type 66 'PRINT 1+1|SOUND 100,5|' --out out/sound --ppm -1

# dragon_core logic depth per register endpoint (yosys, tools/board/logic_depth.py):
# a proxy for the c1_sys (35.2 ns) timing paths, ~30 LUT levels max
depth:
	mkdir -p $(B)
	yosys -q -l $(B)/depth.log depth.ys
	python3 $(ROOT)/tools/board/logic_depth.py $(B)/core_depth.json dragon_core --top 30

# yosys + GHDL plugin: synth_xilinx -family xc7 of ks3_top (resource estimate,
# synthesis-only errors).  Needs: apt-get install yosys yosys-plugin-ghdl ghdl-gcc
synth:
	mkdir -p $(B)
	yosys -m ghdl -q -l $(B)/synth.log synth.ys
	cat $(B)/synth_stat.txt
