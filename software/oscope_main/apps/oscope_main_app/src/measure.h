/*
 * measure.h - waveform measurements on one record's sample words. Pure C (host-testable).
 * Volts come only from CAL_VOLTS_PER_CODE (calib.h).
 */
#ifndef MEASURE_H
#define MEASURE_H

#include <stdint.h>

typedef struct {
	uint32_t n;            /* samples measured */
	int16_t  min_code;     /* 10-bit codes */
	int16_t  max_code;
	float    mean_code;
	float    vmin_v, vmax_v, vpp_v, mean_v;
	uint32_t n_rising;     /* rising crossings of the mid level found */
	int      freq_valid;   /* >= 2 rising crossings */
	float    period_s;
	float    freq_hz;
} measure_t;

/*
 * Measure n words sampled at sample_rate_hz. Frequency: rising crossings of the mid level
 * (min + max) / 2 with hysteresis `hyst_codes` (re-arm below mid - hyst), each crossing
 * interpolated linearly between samples; period = (last - first) / (crossings - 1).
 */
void measure_record(const uint16_t *words, uint32_t n, float sample_rate_hz, int hyst_codes,
		    measure_t *m);

#endif /* MEASURE_H */
