# D32Next VDG unit test: rtl/vdg6847.v vs XRoar mc6847.c + vdg_pal.c
#   make test          lint + all configurations
#   make lint
#   FRAMES=n SEED=s    run length / stimulus seed
#   (the last four runs add machine soft resets: soft_reset vs mc6847_reset())

D32_REF ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../../../ref)
XROAR  ?= $(D32_REF)/xroar-1.12.1
FRAMES ?= 120
SEED   ?= 1
RTL    := ../../rtl/vdg6847.v
B      := build
GEN    := $(B)/gen
CFLAGS := -O2 -std=gnu11 -Wall -Wno-unused-function -I$(GEN) -I.

XSRC := $(XROAR)/src
GOLDEN_SRCS := $(GEN)/mc6847/font-6847.c $(GEN)/mc6847/font-6847t1.c $(GEN)/vdg_pal.c

.PHONY: test lint clean
test: lint $(B)/tb_t0 $(B)/tb_t1
	$(B)/tb_t0 --pal 1 --inhibit 0 --frames $(FRAMES) --seed $(SEED)
	$(B)/tb_t0 --pal 1 --inhibit 1 --frames $(FRAMES) --seed $$(($(SEED)+1))
	$(B)/tb_t0 --pal 0 --inhibit 0 --frames $(FRAMES) --seed $$(($(SEED)+2))
	$(B)/tb_t1 --pal 1 --inhibit 0 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+3))
	$(B)/tb_t1 --pal 0 --inhibit 0 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+4))
	$(B)/tb_t0 --pal 1 --inhibit 0 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+5)) --ce-gaps 3
	$(B)/tb_t1 --pal 1 --inhibit 1 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+6)) --ce-gaps 2
	$(B)/tb_t0 --pal 1 --inhibit 0 --frames $(FRAMES) --seed $$(($(SEED)+7)) --soft-resets 300
	$(B)/tb_t0 --pal 1 --inhibit 1 --frames $$(($(FRAMES)/2)) --seed $$(($(SEED)+8)) --soft-resets 300 --ce-gaps 2
	$(B)/tb_t0 --pal 0 --inhibit 0 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+9)) --soft-resets 300
	$(B)/tb_t1 --pal 1 --inhibit 0 --frames $$(($(FRAMES)/4)) --seed $$(($(SEED)+10)) --soft-resets 300
	@echo "vdg: ALL PASS"

lint:
	verilator --lint-only -Wall $(RTL)
	verilator --lint-only -Wall -GT1=1 $(RTL)

# Unmodified XRoar sources + shim headers, laid out so that every quoted
# #include resolves to a shim before any real XRoar header.
$(GEN)/.stamp: $(wildcard shim/*.h)
	mkdir -p $(GEN)/mc6847
	cp $(XSRC)/mc6847/mc6847.c $(XSRC)/mc6847/mc6847.h $(XSRC)/mc6847/font-6847.c \
	   $(XSRC)/mc6847/font-6847.h $(XSRC)/mc6847/font-6847t1.c $(XSRC)/mc6847/font-6847t1.h $(GEN)/mc6847/
	cp $(XSRC)/vdg_pal.c $(XSRC)/vdg_pal.h $(XROAR)/portalib/delegate.h $(XROAR)/portalib/array.h $(GEN)/
	cp shim/*.h $(GEN)/
	touch $@

$(B)/golden.a: $(GEN)/.stamp golden.c golden.h
	rm -f $(B)/*.o $@
	for f in $(GOLDEN_SRCS) golden.c; do gcc $(CFLAGS) -c $$f -o $(B)/$$(basename $$f .c).o || exit 1; done
	ar rcs $@ $(B)/*.o

$(B)/tb_t%: $(RTL) tb.cpp $(B)/golden.a
	rm -f $(B)/obj_t$*/tb    # relink: Verilator does not track golden.a
	verilator --cc --exe --build -O3 -j 4 --prefix Vvdg --top-module vdg6847 -GT1=$* \
	  -Mdir $(B)/obj_t$* -CFLAGS "-O2 -DT1=$* -I$(CURDIR)" \
	  --public-flat-rw -LDFLAGS "$(abspath $(B))/golden.a" $(abspath $(RTL)) $(CURDIR)/tb.cpp -o tb
	cp $(B)/obj_t$*/tb $@

clean:
	rm -rf $(B)
