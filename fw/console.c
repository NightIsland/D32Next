#include "console.h"
#include "hw.h"

void con_putc(char c) { HW_CON = (uint8_t)c; }
void con_puts(const char *s) { while (*s) con_putc(*s++); }
void con_dec(uint32_t v)
{
    char b[11], *p = b + 10;
    *p = 0;
    do { *--p = '0' + v % 10; v /= 10; } while (v);
    con_puts(p);
}
void con_hex(uint32_t v, int digits)
{
    while (digits--) con_putc("0123456789abcdef"[(v >> (4 * digits)) & 15]);
}
