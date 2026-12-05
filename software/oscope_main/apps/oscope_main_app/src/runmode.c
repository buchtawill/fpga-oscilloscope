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
#elif APP_ADC_ZERO
	return 1;   /* forced REAL: g_run_mode is ignored (main logs it) */
#else
	return g_run_mode == RUN_MODE_REAL;
#endif
}
