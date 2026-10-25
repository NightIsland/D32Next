#ifndef SHIM_PART_H_
#define SHIM_PART_H_
#include "top-config.h"
struct ser_struct_data;
struct part { int dummy; };
struct partdb_entry_funcs {
	const struct ser_struct_data *ser_struct_data;
	struct part *(* const allocate)(void);
	void (* const initialise)(struct part *p, void *options);
	bool (* const finish)(struct part *part);
	void (* const free)(struct part *part);
	bool (* const is_a)(struct part *p, const char *name);
};
struct partdb_entry {
	const char *name;
	const char *description;
	const struct partdb_entry_funcs *funcs;
};
void *part_new(size_t psize);
#endif
