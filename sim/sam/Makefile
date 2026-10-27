# sam6883 unit test: RTL vs XRoar's own mc6883.c.
#   make test           lint + both variants, default length
#   make test TICKS=N   override length (crystal ticks per seed)

D32_REF ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../../../ref)
XROAR  ?= $(D32_REF)/xroar-1.12.1
RTL    := ../../rtl/sam6883.v
TICKS  ?= 30000000
SEEDS  ?= 1 2
CFLAGS_GM := -O2 -I$(XROAR) -I$(XROAR)/src -I$(XROAR)/portalib -I$(CURDIR)
VFLAGS := --cc --exe --build -O2 -Wall --top-module sam6883 -CFLAGS "-O2 -I$(CURDIR)"

.PHONY: test lint clean

test: lint obj783/Vsam6883 obj785/Vsam6883
	@for s in $(SEEDS); do echo "== SN74LS783 seed $$s"; ./obj783/Vsam6883 $(TICKS) $$s || exit 1; done
	@echo "== SN74LS785 seed 1"; ./obj785/Vsam6883 $$(( $(TICKS) / 4 )) 1
	@echo "PASS"

lint:
	verilator --lint-only -Wall $(RTL)
	verilator --lint-only -Wall -GIS_785=1 $(RTL)

gm.o: gm.c gm.h
	$(CC) $(CFLAGS_GM) -c gm.c -o $@

obj783/Vsam6883: $(RTL) tb.cpp gm.o
	verilator $(VFLAGS) --Mdir obj783 $(RTL) tb.cpp $(CURDIR)/gm.o

obj785/Vsam6883: $(RTL) tb.cpp gm.o
	verilator $(VFLAGS) -GIS_785=1 -CFLAGS -DIS_785 --Mdir obj785 $(RTL) tb.cpp $(CURDIR)/gm.o

clean:
	rm -rf obj783 obj785 gm.o
