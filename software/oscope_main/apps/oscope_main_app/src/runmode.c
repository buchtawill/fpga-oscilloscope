/* runmode.c - run-time sample-source selection (see runmode.h). */
#include "runmode.h"

volatile uint32_t g_run_mode = RUN_MODE_SELF_TEST;   /* .data: patched by run_app.tcl before 'con' */

int run_mode_valid(void)
{
	return g_run_mode == RUN_MODE_SELF_TEST || g_run_mode == RUN_MODE_REAL;
}

int run_src_adc(void)
{
#if APP_DRAW_ONLY
	return 0;
#else
	return g_run_mode == RUN_MODE_REAL;
#endif
}
