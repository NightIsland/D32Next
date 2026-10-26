/* Golden model glue for the D32Next VDG unit test.
 *
 * Compiles XRoar 1.12.1 mc6847.c + vdg_pal.c unmodified (headers stubbed in
 * shim/) and drives them tick by tick.  mc6847_update() is called on every
 * tick, which turns XRoar's lazy fetch/render into the real-time behaviour
 * the RTL implements (see docs in rtl/vdg6847.v).
 *
 * GPLv3 (derived from / links XRoar).
 */

#include "top-config.h"
#include <stdlib.h>
#include <string.h>
#include "delegate.h"
#include "events.h"
#include "part.h"
#include "mc6847/mc6847.c"   /* unmodified; included for debug access */
#include "vdg_pal.h"
#include "golden.h"

/* ---- events (same algorithm as XRoar events.c) ---- */

event_ticks event_current_tick = 0;
struct event_list golden_events;

void event_init(struct event *event, struct event_list *list, DELEGATE_T0(void) delegate) {
	*event = (struct event){0};
	event->list = list;
	event->at_tick = event_current_tick;
	event->delegate = delegate;
}

void event_queue(struct event *event) {
	struct event **entry;
	if (event->queued)
		event_dequeue(event);
	event->queued = 1;
	for (entry = &event->list->events; *entry; entry = &((*entry)->next)) {
		if ((int32_t)(event->at_tick - (*entry)->at_tick) < 0) {
			event->next = *entry;
			*entry = event;
			return;
		}
	}
	*entry = event;
	event->next = NULL;
}

void event_dequeue(struct event *event) {
	if (!event->queued)
		return;
	event->queued = 0;
	struct event **entp;
	for (entp = &event->list->events; *entp; entp = &(*entp)->next) {
		if (*entp == event)
			break;
	}
	if (*entp)
		*entp = event->next;
}

void *part_new(size_t psize) {
	return calloc(1, psize);
}

DELEGATE_DEF_FUNC1(void, void, bool, bool, )
DELEGATE_DEF_FUNC3(void, void, uint16_t, uint16, int, int, uint16_t *, uint16p, )

/* ---- machine glue ---- */

extern const struct partdb_entry mc6847_part;
extern const struct partdb_entry mc6847t1_part;

static struct MC6847 *vdg;
static struct vdg_pal vpal;
static int use_pal;
static unsigned cur_mode;
static const uint8_t *ram;
static int fs_rose;

struct golden_state golden;

static void sig_hs(void *sptr, bool level) {
	(void)sptr;
	golden.hs = level;
}

static void sig_fs(void *sptr, bool level) {
	(void)sptr;
	golden.fs = level;
	if (level) {
		fs_rose = 1;
		golden.ctr = golden.ctr_reload;
	}
}

// As dragon.c vdg_fetch_handler, with a linear address counter for the SAM
static void fetch(void *sptr, uint16_t A, int nbytes, uint16_t *dest) {
	(void)sptr; (void)A;
	uint16_t attr = (cur_mode & 0x10) << 6;  // GM0 -> ¬INT/EXT
	golden.nfetch += nbytes;
	while (nbytes-- > 0) {
		uint16_t D = ram[golden.ctr++ & 0xffff] | attr;
		D |= (D & 0xc0) << 2;
		*(dest++) = D;
	}
}

static void render_line(void *sptr, unsigned burst, unsigned npixels, uint8_t const *data) {
	(void)sptr;
	// a padding line is vdg_pal's blank line (after a soft reset in padding a VDG
	// line can be handed over while pal_count != 0)
	golden_line_cb(event_current_tick, burst, npixels, data, fs_rose, use_pal && data == vpal.blank_line);
	fs_rose = 0;
}

void golden_init(int pal, int hs_inhibit, int t1, const uint8_t *ram_image) {
	ram = ram_image;
	use_pal = pal;
	memset(&golden, 0, sizeof(golden));
	golden.hs = golden.fs = 1;
	event_current_tick = 0;
	golden_events.events = NULL;
	const struct partdb_entry *pe = t1 ? &mc6847t1_part : &mc6847_part;
	struct part *p = pe->funcs->allocate();
	pe->funcs->initialise(p, t1 ? "6847T1" : "6847");
	pe->funcs->finish(p);
	vdg = (struct MC6847 *)p;
	vdg->signal_hs = DELEGATE_AS1(void, bool, sig_hs, NULL);
	vdg->signal_fs = DELEGATE_AS1(void, bool, sig_fs, NULL);
	vdg->fetch_data = DELEGATE_AS3(void, uint16, int, uint16p, fetch, NULL);
	vdg->render_line = DELEGATE_AS3(void, unsigned, unsigned, uint8cp, render_line, NULL);
	if (pal) {
		vdg_pal_init(&vpal, vdg);
		vpal.pal_stop_0 = 262;
		vpal.pal_delay_0 = 25;
		vpal.pal_stop_1 = 254;
		vpal.pal_delay_1 = 25;
		vpal.pal_hs_inhibit = hs_inhibit;
	}
	cur_mode = 0;
	mc6847_reset(vdg);
}

// Everything XRoar does at tick t before a CPU cycle ending at t performs a
// PIA write: dispatch events, then (our addition) render/fetch up to now.
void golden_tick(uint32_t t) {
	golden.nfetch = 0;
	while (golden_events.events && golden_events.events->at_tick == t) {
		struct event *e = golden_events.events;
		golden_events.events = e->next;
		e->queued = 0;
		event_current_tick = e->at_tick;
		DELEGATE_CALL(e->delegate);
	}
	event_current_tick = t;
	mc6847_update(vdg);
	golden.padding = use_pal && vpal.pal_count != 0;
	golden.pal_count = use_pal ? vpal.pal_count : 0;
	golden.pal_fall_at = use_pal ? vpal.pal_hs_fall_event.at_tick : 0;
	golden.pal_line = use_pal ? vpal.pal_scanline : 0;
	golden.scanline = ((struct MC6847_private *)vdg)->scanline;
	golden.vpos = t - ((struct MC6847_private *)vdg)->scanline_start;
}

void golden_debug(char *buf, int n) {
	struct MC6847_private *v = (struct MC6847_private *)vdg;
	snprintf(buf, n, "scan=%u beam=%u nbytes=%u vidx=%u vbit=%d vrem=%u lb=%u rb=%u g=%02x rm=%u fg=%u bg=%u cssa=%d cssb=%d row=%u",
		v->scanline, v->beam_pos, v->vram_nbytes, v->vram_index, v->vram_bit, v->vram_remaining,
		v->lborder_remaining, v->rborder_remaining, v->vram_g_data, v->render_mode, v->fg_colour, v->bg_colour,
		v->CSSa, v->CSSb, v->public.row);
}

void golden_vram_state(unsigned *index, unsigned *nbytes, unsigned *remaining) {
	struct MC6847_private *v = (struct MC6847_private *)vdg;
	*index = v->vram_index;
	*nbytes = v->vram_nbytes;
	*remaining = (v->scanline >= VDG_ACTIVE_AREA_START && v->scanline < VDG_ACTIVE_AREA_END) ? v->vram_remaining : 0;
}

void golden_set_mode(unsigned mode) {
	cur_mode = mode;
	mc6847_set_mode(vdg, mode);
}

// XRoar dragon_reset(soft) at the current tick, VDG side: mc6821_reset of
// PIA1 calls the PB postwrite hook -> mc6847_set_mode(0); mc6883_reset presets
// the address counter as at an FS rise; then mc6847_reset().
void golden_soft_reset(void) {
	golden_set_mode(0);
	golden.ctr = golden.ctr_reload;
	mc6847_reset(vdg);
}
