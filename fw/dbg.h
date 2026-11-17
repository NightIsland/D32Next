// dbg.h - D32Next CPU debug interface (M11; docs/investigations/debug-monitor.md
// section 2).  struct dbg_ops is everything the monitor (mon.c) needs from a
// target: dbg_hw.c implements it on the helper over the dragon_core debug
// registers (map: dragon_core.v header, "DEBUG"); phase 3 puts the D32DBG
// protocol (helper server <-> Pi client) under the same interface.
#pragma once
#include <stdint.h>

struct dbg_regs { uint16_t d, x, y, u, s, pc; uint8_t dp, cc; };
enum { DBG_GO, DBG_STEP, DBG_UNTIL, DBG_OVER, DBG_FINISH, DBG_TICK };      // dbg_ops.go
enum { WHY_NONE, WHY_BRK, WHY_BP, WHY_STEP, WHY_TBP, WHY_FIN, WHY_WP, WHY_TICK, WHY_MID };
struct dbg_stat {
    uint8_t stopped, at_bnd, why, bp;      // at_bnd: stopped at an instruction boundary (registers writable)
    uint64_t tick;                         // ticks since the cold reset (XRoar's trace tick at a stop)
    uint32_t cyc;                          // CPU cycles since the last go
    uint32_t whit;                         // first watchpoint hit since the last stop: [15:0] address,
    uint16_t wpc;                          //   [23:16] data, [24] read, [26:25] watchpoint; wpc: its PC
};
#define HIST_PC(e)  ((e) & 0xffff)         // dbg_ops.hist entries (dragon_core HDATA)
#define HIST_VEC(e) ((e) >> 16 & 7)        // vector fetched before this boundary: 3 FIRQ, 4 IRQ, 6 NMI, ...
#define HIST_CYC(e) ((e) >> 19)            // CPU cycles since the previous entry (8191: more)
enum { IO_PIA0A, IO_PIA0B, IO_PIA1A, IO_PIA1B, IO_SAM, IO_FDC, IO_FDCCR, IO_MACH };   // dbg_ops.io
#define MACH_D64   (1u << 16)              // IO_MACH bits (with [15:8] ACIA control, [7:0] command)
#define MACH_COCO  (1u << 17)
#define MACH_CART  (1u << 18)
#define MACH_DOS   (1u << 19)
#define MACH_ROM1  (1u << 20)              // D64: ROM 1 (IC18) selected
#define MACH_XROM  (1u << 21)              // ROMs in SRAM (else in BRAM: not readable)

struct dbg_ops {
    int  (*present)(void);                 // the core has the debug unit
    void (*brk)(void);                     // stop at the next boundary
    // resume: DBG_GO; DBG_STEP n; DBG_UNTIL addr; DBG_OVER addr (S >= arg2);
    // DBG_FINISH (S > arg); DBG_TICK (stop at tick arg | arg2 << 32)
    void (*go)(int how, uint32_t arg, uint32_t arg2);
    void (*status)(struct dbg_stat *st);
    void (*get)(struct dbg_regs *r);
    int  (*set)(const struct dbg_regs *r); // writes the registers that differ; -1: not at a boundary
    int  (*peek)(uint16_t a);              // CPU view, no side effects: byte, or -1 (no device)
    int  (*poke)(uint16_t a, uint8_t v);   // RAM, or ROM/cartridge in SRAM (a live patch); -1: not writable
    void (*bp)(int i, int on, uint16_t a); // breakpoint i = 0..7
    uint32_t (*io)(int i);                 // IO_*: side-effect-free I/O state (dragon_core shadows)
    void (*wp)(int i, int rw, uint16_t lo, uint16_t hi);   // watchpoint i = 0..3: rw [0] reads, [1] writes (0: off)
    int  (*hist)(uint32_t *e, int max);    // the last <= max trace entries, oldest first (while stopped)
};
extern const struct dbg_ops dbg_hw;

// dbg_hw: where the ROMs live in SRAM (byte addresses; set by the caller)
struct dbg_map { uint32_t rom0, rom1, cart; uint8_t cart8k; };
extern struct dbg_map dbg_map;
// RAM index of CPU address a ({col[7] & 64K, col[6:0], row}, as dragon_core
// port A) for a RAM cycle in SAM state cr, or -1 if not RAM bank 0
int dbg_ramidx(uint16_t a, uint16_t cr, int r64);
