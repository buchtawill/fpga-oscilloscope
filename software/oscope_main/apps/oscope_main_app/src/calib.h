/*
 * calib.h - codes-to-volts conversion and the analog-front-end range table. THE ONLY place that
 * maps ADC codes to volts and AFE range index to relay / gain settings.
 *
 * Real mode (ADC source): DERIVED FROM THE SCHEMATIC, UNCALIBRATED (agents/pcb/analog_front_end.md, derived
 * 2026-12-05). BNC -> relay divider (/20, /5, /1) -> ADA4899 buffer (x1 or x2) -> AD8132 (gain 1)
 * -> AD9215 (2 Vpp differential full scale, 1024 codes). Not yet measured on hardware: VREF error
 * (+-35 mV on 1 V), resistor tolerance (~1 %), ADA4899 bias current / offset and an unconnected
 * SENSE pin (R3/R4 not fitted) are NOT included; the volts are good to a few percent at best.
 *
 * Test source (MODE=self_test): user decision (2026-11-30), 512 codes peak-to-peak represent 2 Vpp, 1 V = 256 codes.
 */
#ifndef CALIB_H
#define CALIB_H

#include <stdint.h>
#include "app_config.h"
#include "runmode.h"

typedef struct {
	uint8_t     gain_ctl;        /* AFE.GAIN: 1 = x1 buffer (IC601), 2 = x2 buffer (IC602); 0/3 = none */
	uint8_t     k1k0;            /* AFE.ATTEN: bit1 = K1, bit0 = K0 */
	float       fs_vpp;          /* full-scale input at the BNC, 1 Mohm, V peak-to-peak (1024 codes) */
	float       volts_per_code;  /* fs_vpp / 1024 */
	float       volts_per_div;   /* fs_vpp / 8 divisions: the whole ADC range fills the screen */
	const char *label;           /* +- full scale, ASCII (font has no U+00B1) */
} cal_range_t;

/* Index 0 = least sensitive. k1k0 = 00 and 10 both give /20 (K0 de-energised picks the /20 tap). */
static const cal_range_t cal_ranges[] = {
	{ 1U, 0x0U, 40.0f, 40.0f / 1024.0f, 5.0f,   "+-20 V"  },   /* /20, x1 */
	{ 2U, 0x0U, 20.0f, 20.0f / 1024.0f, 2.5f,   "+-10 V"  },   /* /20, x2 */
	{ 1U, 0x1U, 10.0f, 10.0f / 1024.0f, 1.25f,  "+-5 V"   },   /* /5,  x1 */
	{ 2U, 0x1U,  5.0f,  5.0f / 1024.0f, 0.625f, "+-2.5 V" },   /* /5,  x2 */
	{ 1U, 0x3U,  2.0f,  2.0f / 1024.0f, 0.25f,  "+-1 V"   },   /* /1,  x1 */
	{ 2U, 0x3U,  1.0f,  1.0f / 1024.0f, 0.125f, "+-0.5 V" },   /* /1,  x2 */
};
#define CAL_NUM_RANGES  ((int)(sizeof(cal_ranges) / sizeof(cal_ranges[0])))

/*
 * Measured zero offset per range, in ADC codes (input shorted at the BNC, raw reading = offset).
 * Measured with oscope_adc_zero_avg (hardware average of 1024 samples, total mean over the run).
 * NaN-free convention: 0.0f = NOT MEASURED YET. Not applied anywhere yet (record only); a correction
 * would subtract it from every sample before measure/draw. The calibration apps report raw values.
 *   range 4 (/1 x1, 2 Vpp):  -6.981 codes = -13.6 mV at the BNC  (2026-12-05 23:20 UTC, user, rev A board)
 *   range 2 (/5 x1, 10 Vpp): +30.329 codes = +296 mV at the BNC  (2026-12-05 23:45 UTC, user; IN USE)
 *                            earlier run +30.404 codes (23:35 UTC): repeatability ~0.08 code (~0.7 mV)
 *   Interpretation (unverified): at the ADA4899 input, range 4 = -13.6 mV (chain offset, ~0 ohm source),
 *   range 2 = +59.4 mV; the difference (+73 mV) over the /5 tap's 160 kohm source resistance suggests
 *   ~0.46 uA of ADA4899 input bias current (known errata: bias current vs attenuator impedance).
 *   Prediction for the /20 tap (47.5 kohm): about +8 mV at the amp = ~+4 codes on range 0.
 */
static const float cal_zero_offset_codes[] = {
	0.0f,      /* 0: /20 x1  not measured */
	0.0f,      /* 1: /20 x2  not measured */
	30.329f,   /* 2: /5  x1  measured 2026-12-05 23:45 UTC (1.25 V/div) */
	0.0f,      /* 3: /5  x2  not measured */
	-6.981f,   /* 4: /1  x1  measured 2026-12-05 23:20 UTC */
	0.0f,      /* 5: /1  x2  not measured */
};

#if APP_AFE_RANGE < 0 || APP_AFE_RANGE > 5
#error "APP_AFE_RANGE must be 0..5 (calib.h cal_ranges)"
#endif

/* Real mode (run_src_adc(), runmode.h): per-range table; self_test mode: 512 codes = 2 Vpp, 1 V/div. */
#define CAL_RANGE           (&cal_ranges[APP_AFE_RANGE])
#define CAL_TEST_VOLTS_PER_CODE  (2.0f / 512.0f)
/* Volts per 10-bit ADC code (code = sample word >> 6, offset binary - 512). */
#define CAL_VOLTS_PER_CODE  (run_src_adc() ? cal_ranges[APP_AFE_RANGE].volts_per_code : CAL_TEST_VOLTS_PER_CODE)
/* Zero offset (ADC codes) of this range, subtracted from everything shown in volts (trace, measurements,
 * trigger level text). Real mode only; APP_ZERO_APPLY_CAL=0 disables it. The HW trigger compares raw
 * codes, so main.c programs APP_TRIG_LEVEL_CODES + round(CAL_ZERO_CODES). */
#define CAL_ZERO_CODES      ((APP_ZERO_APPLY_CAL && run_src_adc()) ? cal_zero_offset_codes[APP_AFE_RANGE] : 0.0f)
#define CAL_VOLTS_PER_DIV   (run_src_adc() ? cal_ranges[APP_AFE_RANGE].volts_per_div : APP_VOLTS_PER_DIV)

#endif /* CALIB_H */
