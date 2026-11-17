// dis6809.h - MC6809 disassembler and line assembler (M11; dis6809.c)
#pragma once
#include <stdint.h>
#define DIS_CALL 0x100    // JSR, BSR, LBSR, SWI/SWI2/SWI3: "next" steps over it
#define DIS_MAX  24       // longest text incl. NUL
// Disassemble the instruction at pc from bytes b (at least 5): text (mnemonic
// padded to 6, then the operand) to out (may be NULL); returns the length in
// bytes | DIS_CALL.
int dis6809(uint16_t pc, const uint8_t *b, char *out);

// Assemble one line (asm6809 / lwasm syntax, as dis6809 prints it; also fcb,
// fdb, fcc; ';' starts a comment) for address pc into out (ASM_MAX bytes).
// Numbers: decimal, $hex, %bin, 'c, * (pc), symbols through sym (may be
// NULL; returns 0 if unknown).  Returns the byte count (0: an empty line), or
// -1 with *err set.
#define ASM_MAX 48
int asm6809(uint16_t pc, const char *src, uint8_t *out, int (*sym)(const char *s, int n, uint32_t *v), const char **err);
