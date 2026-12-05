/*
 * stress.h - APP_DDR_STRESS variant: CPU DDR access patterns vs 1080p scan-out, one pattern per
 * phase, to find which one makes vid_out lose lock. See agents/sw/oscope_self_test.md.
 */
#ifndef STRESS_H
#define STRESS_H

#include "app_config.h"

#if APP_DDR_STRESS
/* Runs the phase cycle forever; never returns. Call after systime_init(). */
void stress_run(void) __attribute__((noreturn));
#endif

#endif /* STRESS_H */
