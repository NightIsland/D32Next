#ifndef GOLDEN_H
#define GOLDEN_H
#ifdef __cplusplus
extern "C" {
#endif

struct g_in {
	int reset, access, rnw, rs, din;
	int pa_in_sink, pb_in_source, pb_in_sink;
	int ca1, cb1, ca2_in_sink, cb2_in_source, cb2_in_sink;
};

struct g_out {
	int irqa, irqb, dout;  // pre-access irq; dout = -1 unless a read
	int pa_out_sink, pb_out_source, pb_out_sink;
	int ca2_out_sink, cb2_out_source, cb2_out_sink;
	int ddra, ora, cra, ddrb, orb, crb;
	int irqa_post, irqb_post;
	int pa_pre, pb_pre, pa_post, pb_post, ca_post, cb_post;
};

struct g_cov {
	unsigned long irq_delay, strobe, restore, cx1_restore, flag_reads, irq_ticks;
};
extern struct g_cov g_cov;

void g_init(void);
void g_tick(const struct g_in *in, struct g_out *o);

#ifdef __cplusplus
}
#endif
#endif
