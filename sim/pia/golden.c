// Golden model: XRoar's own mc6821.c + events.c, stepped one crystal tick at
// a time in the same order as rtl/pia6821.v (pins, queued events, access).

#include "top-config.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "delegate.h"
#include "debug.h"
#include "events.h"
#include "mc6821.h"
#include "part.h"
#include "xroar.h"
#include "golden.h"

// --- minimal shim for symbols mc6821.c / events.c pull in ---
struct xroar xroar;
const struct debug_feature_type debug_feature_type_uint8;
void *xmalloc(size_t s) { void *p = malloc(s); if (!p) abort(); return p; }
void *part_new(size_t s) { void *p = calloc(1, s); if (!p) abort(); return p; }

extern const struct partdb_entry mc6821_part;

static struct MC6821 *pia;
static struct g_in prev;
static int n_dpost[2], n_cpost[2], n_pre[2];

static void dpost_a(void *s) { (void)s; n_dpost[0]++; }
static void dpost_b(void *s) { (void)s; n_dpost[1]++; }
static void cpost_a(void *s) { (void)s; n_cpost[0]++; }
static void cpost_b(void *s) { (void)s; n_cpost[1]++; }
static void pre_a(void *s) { (void)s; n_pre[0]++; }
static void pre_b(void *s) { (void)s; n_pre[1]++; }

struct g_cov g_cov;

void g_init(void) {
	xroar.machine_events = event_list_new();
	pia = (struct MC6821 *)mc6821_part.funcs->allocate();
	pia->a.data_postwrite = DELEGATE_AS0(void, dpost_a, NULL);
	pia->b.data_postwrite = DELEGATE_AS0(void, dpost_b, NULL);
	pia->a.control_postwrite = DELEGATE_AS0(void, cpost_a, NULL);
	pia->b.control_postwrite = DELEGATE_AS0(void, cpost_b, NULL);
	mc6821_reset(pia);  // as XRoar's machine start (dragon_reset)
	pia->a.data_preread = DELEGATE_AS0(void, pre_a, NULL);
	pia->b.data_preread = DELEGATE_AS0(void, pre_b, NULL);
	// previous pin levels as the RTL's power-on values
	memset(&prev, 0, sizeof(prev));
	prev.ca2_in_sink = 1;
	prev.cb2_in_source = 0;
	prev.cb2_in_sink = 1;
	memset(&g_cov, 0, sizeof(g_cov));
}

void g_tick(const struct g_in *in, struct g_out *o) {
	memset(n_dpost, 0, sizeof(n_dpost));
	memset(n_cpost, 0, sizeof(n_cpost));
	memset(n_pre, 0, sizeof(n_pre));
	event_current_tick++;

	// 1. pin events
	pia->a.in_sink = in->pa_in_sink;
	pia->b.in_source = in->pb_in_source;
	pia->b.in_sink = in->pb_in_sink;
	bool ca2o = pia->a.cx2_out_sink, cb2o = pia->b.cx2_out_sink;
	if (in->ca1 != prev.ca1) mc6821_set_cx1(&pia->a, in->ca1);
	if (in->cb1 != prev.cb1) mc6821_set_cx1(&pia->b, in->cb1);
	if (!ca2o && pia->a.cx2_out_sink) g_cov.cx1_restore++;
	if (!cb2o && pia->b.cx2_out_sink) g_cov.cx1_restore++;
	pia->a.cx2_in_sink = in->ca2_in_sink;
	if (in->ca2_in_sink != prev.ca2_in_sink) mc6821_update_ca2_state(pia);
	pia->b.cx2_in_source = in->cb2_in_source;
	pia->b.cx2_in_sink = in->cb2_in_sink;
	if (in->cb2_in_source != prev.cb2_in_source || in->cb2_in_sink != prev.cb2_in_sink)
		mc6821_update_cb2_state(pia);
	prev = *in;

	// 2. queued events due now
	bool ia = pia->a.irq, ib = pia->b.irq;
	ca2o = pia->a.cx2_out_sink; cb2o = pia->b.cx2_out_sink;
	event_run_queue(xroar.machine_events, 0);
	if ((!ia && pia->a.irq) || (!ib && pia->b.irq)) g_cov.irq_delay++;
	if ((ca2o && !pia->a.cx2_out_sink) || (cb2o && !pia->b.cx2_out_sink)) g_cov.strobe++;
	if ((!ca2o && pia->a.cx2_out_sink) || (!cb2o && pia->b.cx2_out_sink)) g_cov.restore++;
	o->irqa = pia->a.irq;
	o->irqb = pia->b.irq;
	if (o->irqa || o->irqb) g_cov.irq_ticks++;

	// 3. reset / access
	o->dout = -1;
	if (in->reset) {
		mc6821_reset(pia);
	} else if (in->access) {
		if (in->rnw) {
			o->dout = mc6821_read(pia, in->rs);
			if ((in->rs & 1) && (o->dout & 0xc0)) g_cov.flag_reads++;
		} else {
			mc6821_write(pia, in->rs, in->din);
		}
	}

	o->pa_out_sink = pia->a.out_sink;
	o->pb_out_source = pia->b.out_source;
	o->pb_out_sink = pia->b.out_sink;
	o->ca2_out_sink = pia->a.cx2_out_sink;
	o->cb2_out_source = pia->b.cx2_out_source;
	o->cb2_out_sink = pia->b.cx2_out_sink;
	o->ddra = pia->a.direction_register;
	o->ora = pia->a.output_register;
	o->cra = pia->a.control_register | pia->a.irq1_received | pia->a.irq2_received;
	o->ddrb = pia->b.direction_register;
	o->orb = pia->b.output_register;
	o->crb = pia->b.control_register | pia->b.irq1_received | pia->b.irq2_received;
	o->irqa_post = pia->a.irq;
	o->irqb_post = pia->b.irq;
	o->pa_pre = n_pre[0] != 0;
	o->pb_pre = n_pre[1] != 0;
	o->pa_post = n_dpost[0] != 0;
	o->pb_post = n_dpost[1] != 0;
	o->ca_post = n_cpost[0] != 0;
	o->cb_post = n_cpost[1] != 0;
}
