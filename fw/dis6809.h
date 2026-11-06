// dis6809.h - MC6809 disassembler (M11; dis6809.c)
#pragma once
#include <stdint.h>
#define DIS_CALL 0x100    // JSR, BSR, LBSR, SWI/SWI2/SWI3: "next" steps over it
#define DIS_MAX  24       // longest text incl. NUL
// Disassemble the instruction at pc from bytes b (at least 5): text (mnemonic
// padded to 6, then the operand) to out (may be NULL); returns the length in
// bytes | DIS_CALL.
int dis6809(uint16_t pc, const uint8_t *b, char *out);
