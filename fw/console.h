// console.h - debug console (helper CON register; sim/board prints it)
#pragma once
#include <stdint.h>
void con_putc(char c);
void con_puts(const char *s);
void con_dec(uint32_t v);
void con_hex(uint32_t v, int digits);
