# M5a agent progress (helper SoC, SD SPI, OSD, firmware) — branch `m5a`

Spec: docs/MEDIA.md (M5a). Updated 2026-10-27.

## Done
- Toolchain installed (gcc-riscv64-unknown-elf 13.2, picolibc 1.8.6, mtools, dosfstools).
  No rv32ic multilib: firmware compiles -march=rv32ic, links rv32i libgcc/picolibc.
- rtl/board/helper/picorv32.v from PyPI pythondata-cpu-picorv32 1.0.post218 (ISC, unmodified).

## In progress
- helper SoC RTL, OSD compositor, firmware, SD model.

## FatFs
- 27 Oct 13:05: not yet in Mac Resources/ (checked).

## Next steps / how to test
- (tbd)
