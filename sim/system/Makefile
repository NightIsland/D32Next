# D32Next M1 system test: rtl/dragon_core.v cold boot vs sim/golden/d32_boot
#   make            build + run FRAMES frames + compare with the golden (tracediff)
#   make build      Verilator model only
#   make run        run only (outputs in $(OUT))
#   make lint       verilator -Wall on the whole core
#   make m2         PRINT 1+1 key script on the RTL (compare with XRoar: see README in docs)
#   FRAMES=n KEYS='F:TEXT' OUT=dir
ROOT    := $(abspath ../..)
FRAMES  ?= 70
OUT     ?= out
GOLDEN  ?= $(ROOT)/sim/golden/d32_boot
ROM     ?= $(ROOT)/roms/d32.rom
KEYS    ?=
B       := build
RTL     := $(addprefix $(ROOT)/rtl/,dragon_core.v mc6809i.v sam6883.v vdg6847.v pia6821.v)
VFLAGS  := -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal \
           -CFLAGS "-O2 -march=native" $(ROOT)/rtl/lint.vlt

.PHONY: all build run cmp lint clean m2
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
	$(B)/Vdragon_core --rom $(ROM) --frames $(FRAMES) --out $(OUT) --events $(if $(KEYS),--keys '$(KEYS)')
	python3 $(ROOT)/tools/xroar-ref/frame2ppm.py $(OUT)/frames.bin $(OUT)/last --last --crop --ydouble > /dev/null
	mv $(OUT)/last_f*.ppm $(OUT)/last_frame.ppm

cmp: run
	python3 $(ROOT)/tools/tracediff --bus $(GOLDEN)/bus.txt.gz $(OUT)/bus.txt \
	  --frames $(GOLDEN)/frames.bin.gz $(OUT)/frames.bin --events $(GOLDEN)/events.txt.gz

lint:
	verilator --lint-only -Wall --top-module dragon_core $(ROOT)/rtl/lint.vlt $(RTL)

m2:
	$(MAKE) run FRAMES=150 KEYS='66:PRINT 1+1\n' OUT=out_m2

clean:
	rm -rf $(B) out out_m2
