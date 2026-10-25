#ifndef SHIM_EVENTS_H_
#define SHIM_EVENTS_H_
/* Same semantics as XRoar events.h/events.c (stable insertion order). */
#include "top-config.h"
#include "delegate.h"
typedef uint32_t event_ticks;
#define EVENT_TICKS_14M31818(t) (t)
extern event_ticks event_current_tick;
struct event_list { struct event *events; };
struct event {
	event_ticks at_tick;
	DELEGATE_T0(void) delegate;
	bool queued;
	bool autofree;
	struct event_list *list;
	struct event *next;
};
void event_init(struct event *event, struct event_list *, DELEGATE_T0(void));
void event_queue(struct event *event);
void event_dequeue(struct event *event);
#define event_set_abs(ev,abst) do { (ev)->at_tick = (abst); } while (0)
#define event_queue_dt(ev,dt) do { (ev)->at_tick = event_current_tick + (dt); event_queue(ev); } while (0)
#endif
