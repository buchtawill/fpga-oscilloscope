/*
 * zero_stats.h - zero-level statistics over every sample of many records (oscope_adc_zero,
 * APP_ADC_ZERO): sum, sum of squares, count, min / max in integer ADC codes. Pure C (host-testable).
 * One pass over the record words, integer only, no float in the loop; the floating point result
 * (mean / rms / mV) is computed once per window.
 */
#ifndef ZERO_STATS_H
#define ZERO_STATS_H

#include <stdint.h>
#include "fmt.h"

typedef struct {
	int64_t  sum;       /* codes */
	uint64_t sumsq;     /* codes^2 */
	uint64_t n;
	int16_t  min_code, max_code;   /* only valid when n > 0 (units of 2^-frac_bits code) */
	int      frac_bits;    /* 0: raw samples in integer codes; 5: hardware-averaged words, 1/32-code units */
} zero_acc_t;

#define ZERO_HIST_BINS 1024          /* one bin per 10-bit code, bin = code + 512 */

typedef struct {
	float    mean_code, mean_mv;
	float    rms_code, rms_mv;       /* rms = standard deviation about the mean */
	float    pp_code, pp_mv;         /* max - min (codes, fractional when frac_bits > 0) */
	float    enob;                   /* 10 - log2(rms / (1/sqrt(12))), 0.289 LSB = ideal 10 bit; clamped to 10 */
	float    nf_dbfs;                /* noise floor: 20 log10(rms / full-scale sine rms), FS sine rms = 512/sqrt(2)
	                                    = 362.04 codes (ideal 10-bit quantisation: -61.96 dBFS); -999 if rms = 0 */
	float    min_code, max_code;     /* codes */
	int      frac_bits;
	uint64_t n;
} zero_res_t;

/* frac_bits 0: value = (int16)word >> 6 = integer code (raw samples). frac_bits 5: value =
 * (int16)word >> 1 = 1/32-code units (hardware-averaged words carry 5 fraction bits, ad9215_decim.sv).
 * All sums stay integer; result converts to codes. */
void zero_acc_reset(zero_acc_t *a, int frac_bits);
/* Add n sample words (bit 0 = overrange flag ignored). hist (may be NULL): ZERO_HIST_BINS counters,
 * hist[floor(value in codes) + 512]++ per sample. */
void zero_acc_add(zero_acc_t *a, const uint16_t *words, uint32_t n, uint32_t *hist);
void zero_acc_merge(zero_acc_t *dst, const zero_acc_t *src);
void zero_acc_result(const zero_acc_t *a, float volts_per_code, zero_res_t *r);

/* "+4.123" style (explicit sign), `decimals` 0..6. */
void zero_fmt_signed(fmt_t *f, float v, int decimals);
/* (frac_bits > 0: pp and min/max print with 3 decimals, no enob: rms is of averaged samples)
 * full: "mean=+4.123 codes (+8.05 mV) rms=0.81 codes (1.58 mV) pp=5 codes (9.77 mV) enob=8.4 min/max=2/7 n=1234567"
 * brief (cumulative): "mean=+4.123 codes (+8.05 mV) rms=0.81 min/max=2/7 n=1234567" */
void zero_fmt_result(fmt_t *f, const zero_res_t *r, int full);
/* "hist 2:10 3:2000 ..." the 8 codes round(mean)-3 .. round(mean)+4 (counts), then the % of samples outside */
void zero_fmt_hist(fmt_t *f, const uint32_t *hist, const zero_acc_t *a);

#endif /* ZERO_STATS_H */
