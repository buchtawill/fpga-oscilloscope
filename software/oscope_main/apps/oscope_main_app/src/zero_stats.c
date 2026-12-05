/* zero_stats.c - zero-level accumulator (see zero_stats.h). */
#include "zero_stats.h"
#include "record.h"

void zero_acc_reset(zero_acc_t *a, int frac_bits)
{
	a->frac_bits = frac_bits;
	a->sum = 0;
	a->sumsq = 0;
	a->n = 0;
	a->min_code = 32767;
	a->max_code = -32768;
}

void zero_acc_add(zero_acc_t *a, const uint16_t *words, uint32_t n, uint32_t *hist)
{
	/* frac 0: |code| <= 512 (2^18 squared): a chunk of <= 8192 samples keeps the 32-bit sum / sumsq exact.
	 * frac 5: |v| <= 16384: the 32-bit sum is exact for 8192 samples, v^2 is accumulated in 64 bit. */
	const int frac = a->frac_bits, shift = 6 - frac;

	while (n) {
		uint32_t len = n > 8192U ? 8192U : n, i;
		int32_t s = 0, mn = a->min_code, mx = a->max_code;
		uint32_t sq = 0;
		uint64_t sq64 = 0;

		for (i = 0; i < len; i++) {
			int32_t c = (int32_t)((int16_t)words[i] >> shift);
			s += c;
			if (frac)
				sq64 += (uint64_t)(uint32_t)(c * c);
			else
				sq += (uint32_t)(c * c);
			if (c < mn) mn = c;
			if (c > mx) mx = c;
			if (hist)
				hist[(c >> frac) + 512]++;
		}
		a->sum += s;
		a->sumsq += sq + sq64;
		a->n += len;
		a->min_code = (int16_t)mn;
		a->max_code = (int16_t)mx;
		words += len;
		n -= len;
	}
}

void zero_acc_merge(zero_acc_t *dst, const zero_acc_t *src)
{
	if (src->n == 0)
		return;
	dst->sum += src->sum;
	dst->sumsq += src->sumsq;
	dst->n += src->n;
	if (src->min_code < dst->min_code) dst->min_code = src->min_code;
	if (src->max_code > dst->max_code) dst->max_code = src->max_code;
}

/* Newton iteration, x >= 0 */
static double sqrt_d(double x)
{
	double g = x, prev;
	int i;

	if (x <= 0.0)
		return 0.0;
	if (g < 1.0)
		g = 1.0;
	for (i = 0; i < 60; i++) {
		prev = g;
		g = 0.5 * (g + x / g);
		if (g == prev)
			break;
	}
	return g;
}

/* log2(x), x > 0: exponent by scaling, mantissa via ln(m) = 2 atanh((m-1)/(m+1)) */
static double log2_d(double x)
{
	double m = x, e = 0.0, z, z2, term, sum = 0.0;
	int k;

	while (m >= 2.0) { m *= 0.5; e += 1.0; }
	while (m < 1.0)  { m *= 2.0; e -= 1.0; }
	z = (m - 1.0) / (m + 1.0);
	z2 = z * z;
	term = z;
	for (k = 0; k < 10; k++) {
		sum += term / (2 * k + 1);
		term *= z2;
	}
	return e + 2.0 * sum / 0.6931471805599453;
}

void zero_acc_result(const zero_acc_t *a, float volts_per_code, zero_res_t *r)
{
	r->n = a->n;
	if (a->n == 0) {
		r->mean_code = r->mean_mv = r->rms_code = r->rms_mv = r->pp_code = r->pp_mv = 0.0f;
		r->enob = 10.0f;
		r->nf_dbfs = -999.0f;
		r->min_code = r->max_code = 0.0f;
		r->frac_bits = a->frac_bits;
		return;
	}
	{
		const double u = (double)(1 << a->frac_bits);   /* raw units per code */
		double mean = (double)a->sum / (double)a->n;    /* raw units */
		double var = (double)a->sumsq / (double)a->n - mean * mean;
		double rms = sqrt_d(var) / u, mv = (double)volts_per_code * 1000.0, en;

		mean /= u;

		r->mean_code = (float)mean;
		r->mean_mv = (float)(mean * (double)volts_per_code * 1000.0);
		r->rms_code = (float)rms;
		r->rms_mv = (float)(rms * mv);
		r->pp_code = (float)(a->max_code - a->min_code) / (float)u;
		r->pp_mv = (float)(r->pp_code * mv);
		/* ideal quantisation noise 1/sqrt(12) = 0.28868 LSB rms */
		en = rms > 0.28868 ? 10.0 - log2_d(rms / 0.28868) : 10.0;
		r->enob = (float)en;
		/* 20 log10(x) = 6.0206 log2(x); full-scale sine rms = 512 / sqrt(2) codes */
		r->nf_dbfs = rms > 0.0 ? (float)(6.020599913 * log2_d(rms / 362.038672)) : -999.0f;
	}
	r->min_code = (float)a->min_code / (float)(1 << a->frac_bits);
	r->max_code = (float)a->max_code / (float)(1 << a->frac_bits);
	r->frac_bits = a->frac_bits;
}

void zero_fmt_signed(fmt_t *f, float v, int decimals)
{
	static const float half[] = { 0.5f, 0.05f, 0.005f, 0.0005f, 0.00005f, 0.000005f, 0.0000005f };

	if (decimals < 0) decimals = 0;
	if (decimals > 6) decimals = 6;
	if (v > -half[decimals])   /* rounds to +0.000 (fmt_fixed prints no sign for zero) */
		fmt_char(f, '+');
	fmt_fixed(f, v, decimals, 0);
}

void zero_fmt_result(fmt_t *f, const zero_res_t *r, int full)
{
	fmt_str(f, "mean=");
	zero_fmt_signed(f, r->mean_code, 3);
	fmt_str(f, " codes (");
	zero_fmt_signed(f, r->mean_mv, 2);
	fmt_str(f, " mV) rms=");
	fmt_fixed(f, r->rms_code, 2, 0);
	if (full) {
		fmt_str(f, " codes (");
		fmt_fixed(f, r->rms_mv, 2, 0);
		fmt_str(f, " mV) pp=");
		fmt_fixed(f, r->pp_code, r->frac_bits ? 3 : 0, 0);
		fmt_str(f, " codes (");
		fmt_fixed(f, r->pp_mv, 2, 0);
		fmt_str(f, r->frac_bits ? " mV)" : " mV) enob=");
		if (!r->frac_bits)
			fmt_fixed(f, r->enob, 1, 0);
		fmt_str(f, " nf=");
		zero_fmt_signed(f, r->nf_dbfs, 1);
		fmt_str(f, " dBFS");
	}
	fmt_str(f, " min/max=");
	if (r->frac_bits) {
		zero_fmt_signed(f, r->min_code, 3);
		fmt_char(f, '/');
		zero_fmt_signed(f, r->max_code, 3);
	} else {
		fmt_i32(f, (int32_t)r->min_code, 0);
		fmt_char(f, '/');
		fmt_i32(f, (int32_t)r->max_code, 0);
	}
	fmt_str(f, " n=");
	fmt_u64(f, r->n, 0);
}

void zero_fmt_hist(fmt_t *f, const uint32_t *hist, const zero_acc_t *a)
{
	int64_t m;
	int c, c0, c1;
	uint64_t in = 0;

	if (a->n == 0)
		return;
	{   /* round(mean in codes); den = n * 2^frac raw units */
		int64_t den = (int64_t)a->n << a->frac_bits;
		m = a->sum >= 0 ? (2 * a->sum + den) / (2 * den) : -((-2 * a->sum + den) / (2 * den));
	}
	c0 = (int)m - 3;
	c1 = (int)m + 4;
	fmt_str(f, "hist");
	for (c = c0; c <= c1; c++) {
		uint32_t n = (c >= -512 && c <= 511) ? hist[c + 512] : 0U;
		fmt_char(f, ' ');
		fmt_i32(f, c, 0);
		fmt_char(f, ':');
		fmt_u32(f, n, 0);
		in += n;
	}
	fmt_str(f, " other=");
	fmt_u64(f, a->n - in, 0);
}
