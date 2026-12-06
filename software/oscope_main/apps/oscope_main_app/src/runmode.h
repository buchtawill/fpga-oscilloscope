/*
 * runmode.h - run-time sample source: 'make run APP=oscope_main_app MODE=<self_test|real>'.
 * g_run_mode lives in initialised .data; scripts/run_app.tcl overwrites it over JTAG after the
 * ELF download and before the CPU runs. The word carries a magic so that stray data is rejected.
 *   self_test: ad9215_capture internal test source (sine/square/triangle cycle, 512 codes = 2 Vpp)
 *   real:      ADC passthrough (TEST_CTRL.PATTERN_SELECT 0), AFE range APP_AFE_RANGE, per-range calib
 * APP_ADC_ZERO (oscope_adc_zero_avg, oscope_adc_noise): always real, g_run_mode ignored.
 * Anything else falls back to self_test (run_mode_valid() = 0: main logs a WARN).
 */
#ifndef RUNMODE_H
#define RUNMODE_H

#include <stdint.h>
#include "app_config.h"

#define RUN_MODE_MAGIC      0x4D4F4400U   /* "MOD\0" | mode */
#define RUN_MODE_SELF_TEST  (RUN_MODE_MAGIC | 0U)
#define RUN_MODE_REAL       (RUN_MODE_MAGIC | 1U)

extern volatile uint32_t g_run_mode;

int run_mode_valid(void);   /* 1 = g_run_mode is one of the two known words */
int run_src_adc(void);      /* 1 = real (ADC); always 0 in the draw-only variants (no capture) */

#endif /* RUNMODE_H */
