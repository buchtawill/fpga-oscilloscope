/*
 * measure.c - Vpp / mean / frequency from sample words (see measure.h).
 */
#include "measure.h"
#include "record.h"
#include "calib.h"

void measure_record(const uint16_t *words, uint32_t n, float sample_rate_hz, int hyst_codes,
		    measure_t *m)
{
	int32_t mn = 32767, mx = -32768, sum = 0;
	uint32_t i;

	m->n = n;
	m->n_rising = 0;
	m->freq_valid = 0;
	m->period_s = 0.0f;
	m->freq_hz = 0.0f;
	if (n == 0) {
		m->min_code = m->max_code = 0;
		m->mean_code = 0.0f;
		m->vmin_v = m->vmax_v = m->vpp_v = m->mean_v = 0.0f;
		return;
	}

	for (i = 0; i < n; i++) {
		int32_t c = rec_word_code(words[i]);
		if (c < mn) mn = c;
		if (c > mx) mx = c;
		sum += c;               /* |sum| <= 512 * 32768: fits int32 */
	}
	m->min_code = (int16_t)mn;
	m->max_code = (int16_t)mx;
	m->mean_code = (float)sum / (float)n;
	/* Volts are zero-corrected (CAL_ZERO_CODES); the *_code fields stay raw ADC codes. */
	m->vmin_v = ((float)mn - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE;
	m->vmax_v = ((float)mx - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE;
	m->vpp_v = (float)(mx - mn) * CAL_VOLTS_PER_CODE;
	m->mean_v = (m->mean_code - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE;

	/* Rising crossings of the mid level, with hysteresis. Doubled integer levels avoid a
	 * float compare per sample: 2c vs (mn + mx). */
	{
		const int32_t lvl2 = mn + mx;
		const int32_t rearm2 = lvl2 - 2 * hyst_codes;
		const float lvl = 0.5f * (float)lvl2;
		int armed = 0;
		float first = 0.0f, last = 0.0f;

		if (mx - mn <= 2 * hyst_codes)
			return;             /* flat signal: no frequency */
		for (i = 0; i < n; i++) {
			int32_t c2 = 2 * (int32_t)rec_word_code(words[i]);
			if (c2 < rearm2) {
				armed = 1;
			} else if (armed && c2 >= lvl2 && i > 0) {
				float c0 = (float)rec_word_code(words[i - 1]);
				float c1 = (float)rec_word_code(words[i]);
				float t = (float)(i - 1) + (c1 != c0 ? (lvl - c0) / (c1 - c0) : 1.0f);
				if (m->n_rising == 0)
					first = t;
				last = t;
				m->n_rising++;
				armed = 0;
			}
		}
		if (m->n_rising >= 2 && sample_rate_hz > 0.0f) {
			float period_samples = (last - first) / (float)(m->n_rising - 1);
			m->freq_valid = 1;
			m->period_s = period_samples / sample_rate_hz;
			m->freq_hz = sample_rate_hz / period_samples;
		}
	}
}
