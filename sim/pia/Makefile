# PIA unit test: rtl/pia6821.v in lockstep with XRoar's mc6821.c (+ patch 0010).
D32_REF ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../../../ref)
XROAR ?= $(D32_REF)/xroar-1.12.1
TICKS ?= 20000000
SEEDS ?= 1 2 3 4 5
RTL   := ../../rtl/pia6821.v
OBJ   := obj_dir
XINC  := -I$(XROAR) -I$(XROAR)/src -I$(XROAR)/portalib -I.

.PHONY: test lint clean

test: lint $(OBJ)/Vpia6821
	@set -e; for s in $(SEEDS); do $(OBJ)/Vpia6821 $(TICKS) $$s; done

lint:
	verilator --lint-only -Wall --top-module pia6821 $(RTL)

# mc6821.c with the reference's PIA patch 0010 (piafix: delayed IRQ follows flag & enable)
P10   := ../../tools/xroar-ref/0010-xref-pia-delayed-irq.patch
$(OBJ)/golden.a: golden.c golden.h $(XROAR)/src/mc6821.c $(XROAR)/src/events.c $(P10)
	mkdir -p $(OBJ)
	cp $(XROAR)/src/mc6821.c $(OBJ)/mc6821.c && patch -s --no-backup-if-mismatch $(OBJ)/mc6821.c < $(P10)
	cc -O2 -c $(XINC) golden.c -o $(OBJ)/golden.o
	cc -O2 -c $(XINC) -I$(XROAR)/src $(OBJ)/mc6821.c -o $(OBJ)/x_mc6821.o
	cc -O2 -c $(XINC) $(XROAR)/src/events.c -o $(OBJ)/x_events.o
	ar rcs $@ $(OBJ)/golden.o $(OBJ)/x_mc6821.o $(OBJ)/x_events.o

$(OBJ)/Vpia6821: $(RTL) tb.cpp $(OBJ)/golden.a
	verilator --cc --exe --build -O3 -Wall --public-flat-rw --top-module pia6821 \
	  -CFLAGS "-O2 -I$(CURDIR)" -LDFLAGS "$(CURDIR)/$(OBJ)/golden.a" \
	  $(RTL) tb.cpp -o Vpia6821 >/dev/null

clean:
	rm -rf $(OBJ)
