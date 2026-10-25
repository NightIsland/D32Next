#ifndef SHIM_SERIALISE_H_
#define SHIM_SERIALISE_H_
#include "top-config.h"
struct ser_handle;
struct ser_struct { uint16_t tag; };
#define SER_ID_STRUCT_TYPE(i,t,s,e) { .tag = (i) }
#define SER_ID_STRUCT_ELEM(i,s,e) { .tag = (i) }
#define SER_ID_STRUCT_UNHANDLED(i) { .tag = (i) }
struct ser_struct_data {
	const struct ser_struct *elems;
	const unsigned num_elems;
	bool (* const read_elem)(void *sptr, struct ser_handle *sh, int tag);
	bool (* const write_elem)(void *sptr, struct ser_handle *sh, int tag);
};
static inline uint16_t ser_read_uint16(struct ser_handle *sh) { (void)sh; return 0; }
static inline void ser_write_tag(struct ser_handle *sh, int tag, size_t l) { (void)sh; (void)tag; (void)l; }
static inline void ser_write_uint16_untagged(struct ser_handle *sh, uint16_t v) { (void)sh; (void)v; }
#endif
