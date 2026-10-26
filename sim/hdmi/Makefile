# D32Next sim/hdmi: rtl/board/hdmi_tx.v against the sink model in tb.cpp
#   make         build + run FRAMES frames (default 3)
#   make lint    verilator -Wall
ROOT   := $(abspath ../..)
FRAMES ?= 3
B      := build
RTL    := $(ROOT)/rtl/board/hdmi_tx.v

.PHONY: all lint clean
all: $(B)/Vhdmi_tx
	$(B)/Vhdmi_tx --frames $(FRAMES)

$(B)/Vhdmi_tx: tb.cpp $(RTL)
	mkdir -p $(B)/obj
	verilator --cc --exe --build -j 2 -O3 -Wall -Wno-fatal --top-module hdmi_tx \
	  -Mdir $(B)/obj $(RTL) $(abspath tb.cpp) -o ../Vhdmi_tx > /dev/null

lint:
	verilator --lint-only -Wall --top-module hdmi_tx $(RTL)

clean:
	rm -rf $(B)
