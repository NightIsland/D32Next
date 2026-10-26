# D32Next M1 system test: rtl/dragon_core.v cold boot vs sim/golden/d32_boot
#   make            build + run FRAMES frames + compare with the golden (tracediff)
#   make build      Verilator model only
#   make run        run only (outputs in $(OUT))
#   make lint       verilator -Wall on the whole core
#   make m2         M2: PRINT 1+1 key script on XRoar and the RTL, compared
#   make cputest    6809 instruction-coverage ROMs on XRoar and the RTL, compared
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

# M2: type PRINT 1+1 by key script on XRoar and the RTL, compare everything
M2KEYS := 66:PRINT 1+1\n
m2:
	$(ROOT)/tools/xroar-ref/run.sh --frames 150 --keys '$(M2KEYS)' --out out_m2/xroar > /dev/null 2>&1
	$(MAKE) run FRAMES=150 KEYS='$(M2KEYS)' OUT=out_m2/rtl
	python3 $(ROOT)/tools/tracediff --bus out_m2/xroar/bus.txt out_m2/rtl/bus.txt \
	  --frames out_m2/xroar/frames.bin out_m2/rtl/frames.bin --events out_m2/xroar/events.txt

clean:
	rm -rf $(B) out out_m2 out_cpu

# 6809 instruction coverage vs XRoar (tools/cputest/gen.py): PARTS ROMs, both
# run on XRoar (tools/xroar-ref) and the RTL, bus traces compared.
PARTS ?= 3
SEED  ?= 1
CT    := out_cpu
.PHONY: cputest
cputest: $(B)/Vdragon_core
	@mkdir -p $(CT); fail=0; \
	for p in $$(seq 0 $$(($(PARTS)-1))); do \
	  end=$$(python3 $(ROOT)/tools/cputest/gen.py $(CT)/t$$p.rom --seed $(SEED) --part $$p --parts $(PARTS) | sed 's/.*end loop at .//') || exit 1; \
	  $(ROOT)/tools/xroar-ref/run.sh --rom $(CT)/t$$p.rom --frames 6 --no-frames --no-events --out $(CT)/x$$p > /dev/null 2>&1 || exit 1; \
	  mkdir -p $(CT)/r$$p; $(B)/Vdragon_core --rom $(CT)/t$$p.rom --frames 6 --no-frames --out $(CT)/r$$p > /dev/null; \
	  echo "part $$p: $$(grep -c ' fff8 R' $(CT)/x$$p/bus.txt) IRQs, $$(grep -c ' fff[24a] R' $(CT)/x$$p/bus.txt) SWI vector reads, $$(grep -q " $$end R" $(CT)/x$$p/bus.txt && echo completed || echo 'DID NOT COMPLETE')"; \
	  python3 $(ROOT)/tools/tracediff --bus $(CT)/x$$p/bus.txt $(CT)/r$$p/bus.txt --context 12 || fail=1; \
	done; exit $$fail
