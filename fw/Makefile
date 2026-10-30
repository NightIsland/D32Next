# D32Next helper firmware (rtl/board/helper): RV32IC, picolibc, FatFs R0.16.
#   make          build/fw.elf and helper_fw.hex ($readmemh image, 32-bit words,
#                 read by ks3_board FW_HEX; committed so Vivado needs no compiler)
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
CFLAGS := $(ARCH) -Os -flto -msave-restore -std=c11 -Wall -Wextra -ffreestanding -ffunction-sections -fdata-sections \
          -fno-common -I. -Ifatfs -isystem $(PICO)/include
FATFS  := $(wildcard fatfs/ff.c)
SRC    := main.c con.c osd.c sd.c menu.c media.c caswr.c \
          $(if $(FATFS),blockdev_fatfs.c diskio.c fatfs/ff.c fatfs/ffunicode.c,blockdev_stub.c)
OBJ    := $(patsubst %.c,$(B)/%.o,$(SRC)) $(B)/crt0.o
LIBS   := $(PICO)/lib/rv32i/ilp32/libc.a $(shell $(CC) -march=rv32i -mabi=ilp32 -print-libgcc-file-name)

all: helper_fw.hex

$(B)/%.o: %.c $(wildcard *.h fatfs/*.h) | $(B)/fatfs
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

clean:
	rm -rf $(B)
.PHONY: all clean
