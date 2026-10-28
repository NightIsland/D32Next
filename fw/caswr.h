// caswr.h - .CAS tape writer (D32Next M5f), port of XRoar 1.12.1 tape_cas.c
// writing side.  Shared by the helper firmware (fw/media.c) and the
// sim/system testbench (sim/system/tb.cpp), which feed it the pulse records
// of dragon_core's tape recorder.  See caswr.c.
#pragma once
#include <stdint.h>

// dragon_core recorder record (one 32-bit word): [31:30] kind, [29] M: with a
// final pulse, [23:0] ticks.  Kinds: P = pulse_out(ticks), S = commit_data +
// add_silence(ticks) (cas_sample_out's silence loop), M = cas_motor_off (with
// [29]: pulse_out(ticks) first, from its "flush last pulse" sample).
#define CW_P 0u
#define CW_S 1u
#define CW_M 2u

struct cw_cue {             // tape_cas.c cue_entry, the fields the writer needs
    int32_t type;           // 0 silence, 2 raw section (enum cue_entry_type)
    int32_t nsamples;
    int32_t offset, size;   // raw section: file offset, bytes
    int32_t bit0_cw, bit1_cw;
};

// The file image and work areas, set before cw_open (the firmware points
// them into SRAM).
extern uint8_t *cw_img;         // file contents
extern uint32_t cw_cap;         // image capacity (bytes)
extern uint32_t cw_len;         // file length
extern uint32_t cw_lo;          // lowest offset changed since cw_lo was last set to cw_len
extern int      cw_err;         // 1 = image or cue list full (data lost)
extern struct cw_cue *cw_cues;  // cue list storage
extern int      cw_maxcue;
extern int32_t *cw_pbuf;        // 400 ints: pulse buffer
extern int32_t *cw_pcopy;       // 400 ints: sort copy (int_split)

// tape_open_writing of an existing file (new = 0: cw_img holds cw_len bytes)
// or a new one (new = 1, cw_len 0): do_tape_cas_open for writing.
void cw_open(int new_file);
void cw_rec(uint32_t r);        // one recorder record

// M5g playback: tape_cas.c read_cue_data on a .CAS image (img, len bytes) for
// reading, as the CUE table cas_player.v follows, written to tab (cap bytes).
// Returns its length, 0 if the file has no (valid) CUE data (XRoar plays it
// as one raw section: no table), -1 if the table does not fit.  The
// recorder's state is kept.
int cw_table(uint8_t *img, uint32_t len, uint8_t *tab, uint32_t cap);
