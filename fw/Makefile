# D32Next helper firmware (rtl/board/helper): RV32IC, picolibc, FatFs R0.16.
#   make          build/fw.elf and helper_fw.hex ($readmemh image, 32-bit words,
#                 read by ks3_board FW_HEX; committed so Vivado needs no compiler),
#                 and d32mon.bin: the CPU debug monitor overlay (M11, mon.h),
#                 linked at SRAM MON_BASE, for machines/<family>/ on the internal
#                 card (sim/board makes the card; not committed)
# FatFs R0.16 (ChaN, BSD-style 1-clause licence: fatfs/LICENSE.txt) is vendored in
# fatfs/ unmodified except ffconf.h (our settings, see its head); without ff.c
# the build uses blockdev_stub.c instead of FatFs.
# Needs: gcc-riscv64-unknown-elf picolibc-riscv64-unknown-elf.  There is no
# rv32ic multilib: our code is rv32ic, libgcc/picolibc come from rv32i.
CROSS  ?= riscv64-unknown-elf-
CC     := $(CROSS)gcc
MEM_KB ?= 40
B      := build
PICO   ?= /usr/lib/picolibc/riscv64-unknown-elf
ARCH   := -march=rv32ic -mabi=ilp32
# -fno-jump-tables -fno-caller-saves: 230 B less text than plain -Os (tidy,
# 15 Nov; the helper BRAM is full: link.ld).  -mstrict-align: picorv32 traps
# on a misaligned access (-mtune=size would emit them).
CFLAGS := $(ARCH) -Os -mstrict-align -fno-jump-tables -fno-caller-saves -flto -msave-restore -std=c11 -Wall -Wextra -ffreestanding -ffunction-sections -fdata-sections \
          -fno-common -I. -I$(B) -Ifatfs -isystem $(PICO)/include
FATFS  := $(wildcard fatfs/ff.c)
SRC    := main.c con.c osd.c sd.c menu.c media.c caswr.c \
          $(if $(FATFS),blockdev_fatfs.c diskio.c fatfs/ff.c fatfs/ffunicode.c,blockdev_stub.c)
OBJ    := $(patsubst %.c,$(B)/%.o,$(SRC)) $(B)/crt0.o
LIBS   := $(PICO)/lib/rv32i/ilp32/libc.a $(shell $(CC) -march=rv32i -mabi=ilp32 -print-libgcc-file-name)

all: helper_fw.hex d32mon.bin

$(B)/%.o: %.c $(wildcard *.h fatfs/*.h) Makefile | $(B)/fatfs
	$(CC) $(CFLAGS) -c $< -o $@
$(B)/crt0.o: crt0.S | $(B)/fatfs
	$(CC) $(ARCH) -c $< -o $@
$(B)/fatfs:
	mkdir -p $@
$(B)/link.ld: link.ld Makefile | $(B)/fatfs
	$(CC) -E -P -x c -DMEM_SIZE=$(MEM_KB)*1024 $< -o $@
$(B)/fw.elf: $(OBJ) $(B)/link.ld
	$(CC) $(ARCH) -Os -flto -msave-restore -nostdlib -nostartfiles -Wl,--gc-sections -Wl,-T,$(B)/link.ld -Wl,-Map,$(B)/fw.map \
	  -Wl,--no-warn-rwx-segments $(OBJ) $(LIBS) -o $@
	$(CROSS)size $@
helper_fw.hex: $(B)/fw.elf
	$(CROSS)objcopy -O binary $< $(B)/fw.bin
	od -An -v -tx4 -w4 $(B)/fw.bin | tr -d ' ' > $@
	@echo "helper_fw.hex: $$(wc -l < $@) words of $(MEM_KB) KiB"

# M11: build id of both images (the resident refuses another overlay): a
# checksum of the sources, rewritten only when it changes
ID := $(shell cat $(sort $(wildcard *.c *.h *.ld)) | cksum | cut -d' ' -f1)
$(shell mkdir -p $(B)/fatfs $(B)/mon; echo '#define BUILD_ID $(ID)u' | cmp -s - $(B)/build_id.h || echo '#define BUILD_ID $(ID)u' > $(B)/build_id.h)
$(B)/main.o: $(B)/build_id.h
MON_SRC := mon.c dbg_hw.c dis6809.c osd.c
MON_OBJ := $(patsubst %.c,$(B)/mon/%.o,$(MON_SRC))
$(B)/mon/%.o: %.c $(wildcard *.h) $(B)/build_id.h Makefile
	$(CC) $(filter-out -flto,$(CFLAGS)) -c $< -o $@
d32mon.bin: $(MON_OBJ) mon.ld
	$(CC) $(ARCH) -Os -msave-restore -nostdlib -nostartfiles -Wl,--gc-sections -Wl,-T,mon.ld -Wl,-Map,$(B)/mon.map \
	  -Wl,--no-warn-rwx-segments $(MON_OBJ) $(LIBS) -o $(B)/d32mon.elf
	$(CROSS)size $(B)/d32mon.elf
	$(CROSS)objcopy -O binary -R .bss $(B)/d32mon.elf $@

clean:
	rm -rf $(B) d32mon.bin
.PHONY: all clean
