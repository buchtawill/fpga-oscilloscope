/*
 * host_sim.c - host-side test of the hardware-independent modules of oscope_main_app
 * (record, measure, fmt, gfx, font, scope_ui). Builds a synthetic record exactly like the
 * ad9215_capture readout would (header | samples | trailer), runs it through the same code as
 * the target, checks the results and writes the screen as a PPM.
 *
 *   make -C apps/oscope_main_app/test        (host gcc; writes test/out/screen.ppm)
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "app_config.h"
#include "calib.h"
#include "fmt.h"
#include "gfx.h"
#include "measure.h"
#include "record.h"
#include "runmode.h"
#include "scope_ui.h"
#include "zero_stats.h"

#define W 1920
#define H 1080
#define STRIDE (W * 3)

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("ERROR [host_sim::%s] ", __func__); \
	printf(__VA_ARGS__); printf("\n"); } } while (0)

static void wr16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static void wr32(uint8_t *p, uint32_t v) { wr16(p, (uint16_t)v); wr16(p + 2, (uint16_t)(v >> 16)); }
static void wr64(uint8_t *p, uint64_t v) { wr32(p, (uint32_t)v); wr32(p + 4, (uint32_t)(v >> 32)); }

/* Synthetic record: sine f_hz, p2p codes, sampled at fs, rising zero crossing just before
 * sample `pre` (like the level trigger at 0). Returns the packet length. */
static uint32_t make_record(uint8_t *buf, uint16_t seq, double f_hz, double p2p, double fs,
			    uint32_t pre, uint32_t post, double phase_frac)
{
	uint32_t n = pre + post, k, orc = 0;
	int16_t mn = 0x7FFE, mx = (int16_t)0x8000;
	int64_t sum = 0;
	uint8_t *t;

	memset(buf, 0, REC_BYTES(n));
	wr16(buf + REC_HDR_FLAGS, (uint16_t)(0U << REC_FLAG_DECIM_SHIFT));
	wr16(buf + REC_HDR_SEQ, seq);
	wr32(buf + REC_HDR_N_SAMPLES, n);
	wr32(buf + REC_HDR_PRE_LEN, pre);
	wr64(buf + REC_HDR_TIMESTAMP, 123456789ULL);
	wr16(buf + REC_HDR_DECIM, APP_DECIM_FACTOR);
	for (k = 0; k < n; k++) {
		double tt = ((double)k - (double)pre + phase_frac) / fs;
		long v = lround(p2p / 2.0 * sin(2.0 * M_PI * f_hz * tt));
		int ovr = 0;
		if (v > 511) { v = 511; ovr = 1; }
		if (v < -512) { v = -512; ovr = 1; }
		uint16_t w = (uint16_t)(((int16_t)v * 64) | ovr);
		wr16(buf + REC_HDR_BYTES + 2 * k, w);
		int16_t q = (int16_t)(w & 0xFFFE);
		if (q < mn) mn = q;
		if (q > mx) mx = q;
		sum += q;
		orc += (uint32_t)ovr;
	}
	t = buf + REC_HDR_BYTES + 2 * n;
	wr16(t + REC_TRL_MIN, (uint16_t)mn);
	wr16(t + REC_TRL_MAX, (uint16_t)mx);
	wr32(t + REC_TRL_OR_COUNT, orc);
	wr64(t + REC_TRL_SUM, (uint64_t)sum);
	wr32(t + REC_TRL_N_SENT, n);
	wr16(t + REC_TRL_STATUS, (uint16_t)(REC_STAT_COMPLETE | (orc ? REC_STAT_ANY_OR : 0)));
	return REC_BYTES(n);
}

static void write_ppm(const char *path, const uint8_t *fb)
{
	FILE *f = fopen(path, "wb");
	int x, y;

	if (!f) { failures++; perror(path); return; }
	fprintf(f, "P6\n%d %d\n255\n", W, H);
	for (y = 0; y < H; y++)
		for (x = 0; x < W; x++) {
			const uint8_t *p = fb + y * STRIDE + x * 3;
			uint8_t rgb[3] = { p[2], p[1], p[0] };   /* BGR24 -> RGB */
			fwrite(rgb, 1, 3, f);
		}
	fclose(f);
	printf("INFO [host_sim::write_ppm] wrote %s\n", path);
}

static void test_fmt(void)
{
	char b[32];
	fmt_t f;

	fmt_init(&f, b, sizeof(b)); fmt_fixed(&f, 1.9996f, 3, 0);
	CHECK(!strcmp(b, "2.000"), "fmt_fixed 1.9996 -> '%s'", b);
	fmt_init(&f, b, sizeof(b)); fmt_fixed(&f, -0.0004f, 3, 0);
	CHECK(!strcmp(b, "0.000"), "fmt_fixed -0.0004 -> '%s'", b);
	fmt_init(&f, b, sizeof(b)); fmt_fixed(&f, -12.25f, 1, 6);
	CHECK(!strcmp(b, " -12.3") || !strcmp(b, " -12.2"), "fmt_fixed -12.25 -> '%s'", b);
	fmt_init(&f, b, sizeof(b)); fmt_i32(&f, -2147483647 - 1, 0);
	CHECK(!strcmp(b, "-2147483648"), "fmt_i32 min -> '%s'", b);
	fmt_init(&f, b, 4); fmt_str(&f, "abcdef");
	CHECK(!strcmp(b, "abc"), "fmt bounded -> '%s'", b);
}

/* gfx_write_bytes and gfx_put_px2 must produce exactly the bytes of the plain byte versions. */
static void test_gfx_stores(void)
{
	static uint8_t dst[128] __attribute__((aligned(4))), ref[128] __attribute__((aligned(4)));
	uint8_t src[64];
	int al, n, i;

	for (i = 0; i < 64; i++)
		src[i] = (uint8_t)(i * 37 + 11);
	for (al = 0; al < 4; al++)
		for (n = 0; n <= 64; n++) {
			memset(dst, 0xA5, sizeof(dst));
			memset(ref, 0xA5, sizeof(ref));
			gfx_write_bytes(dst + 8 + al, src, n);
			for (i = 0; i < n; i++)
				ref[8 + al + i] = src[i];
			CHECK(!memcmp(dst, ref, sizeof(dst)), "gfx_write_bytes align %d len %d", al, n);
		}
	for (al = 0; al < 4; al++) {
		gfx_color_t c = GFX_RGB(0x12, 0x34, 0x56);
		memset(dst, 0xA5, sizeof(dst));
		memset(ref, 0xA5, sizeof(ref));
		gfx_put_px2(dst + 8 + al, c);
		gfx_put_px(ref + 8 + al, c);
		CHECK(!memcmp(dst, ref, sizeof(dst)), "gfx_put_px2 align %d", al);
	}
}

/* The computed plot background must equal what draw_graticule left in the bg surface. */
static void test_plot_bg(const scope_ui_t *ui, const gfx_surface_t *bg)
{
	int X, Y, bad = 0;

	for (Y = 0; Y < SCOPE_PLOT_H && bad < 1; Y++)
		for (X = 0; X < SCOPE_PLOT_W; X++) {
			int x = SCOPE_PLOT_X + X, y = SCOPE_PLOT_Y + Y;
			const uint8_t *p = gfx_px(bg, x, y);
			gfx_color_t want = GFX_RGB(p[2], p[1], p[0]);
			gfx_color_t got = scope_ui_plot_bg_px(ui, x, y);
			if (got != want) {
				CHECK(0, "plot_bg mismatch at x=%d y=%d (X=%d Y=%d): computed 0x%06X, bg 0x%06X",
				      x, y, X, Y, got, want);
				bad++;
				break;
			}
		}
}

/* calib.h range table: V/code = full scale / 1024, V/div = full scale / 8 divisions,
 * ratios = relay divider (/20, /5, /1) x buffer gain (x1, x2) x AD8132 (1) x 2 Vpp ADC. */
static void test_cal_ranges(void)
{
	static const float att[3] = { 20.0f, 5.0f, 1.0f };
	int i;

	CHECK(CAL_NUM_RANGES == 6, "range count %d", CAL_NUM_RANGES);
	for (i = 0; i < CAL_NUM_RANGES; i++) {
		const cal_range_t *r = &cal_ranges[i];
		float fs = 2.0f * att[i / 2] / (float)r->gain_ctl;

		CHECK(fabsf(r->fs_vpp - fs) < 1e-6f, "range %d fs %f != %f", i, r->fs_vpp, fs);
		CHECK(fabsf(r->volts_per_code * 1024.0f - r->fs_vpp) < 1e-5f, "range %d V/code", i);
		CHECK(fabsf(r->volts_per_div * 8.0f - r->fs_vpp) < 1e-5f, "range %d V/div", i);
		CHECK(r->gain_ctl == 1U || r->gain_ctl == 2U, "range %d gain_ctl %u", i, r->gain_ctl);
		CHECK(r->k1k0 == (i / 2 == 0 ? 0U : i / 2 == 1 ? 1U : 3U), "range %d k1k0 %u", i, r->k1k0);
		if (i)
			CHECK(r->fs_vpp < cal_ranges[i - 1].fs_vpp, "range %d not decreasing", i);
	}
}

/* g_run_mode: the two magic words are valid, anything else is rejected and means self_test. */
static void test_run_mode(void)
{
	static const uint32_t bad[] = { 0U, 1U, 2U, 0x4D4F4402U, 0xFFFFFFFFU };
	size_t i;

	g_run_mode = RUN_MODE_SELF_TEST;
	CHECK(run_mode_valid() && !run_src_adc(), "self_test word");
	g_run_mode = RUN_MODE_REAL;
	CHECK(run_mode_valid() && run_src_adc(), "real word");
	for (i = 0; i < sizeof(bad) / sizeof(bad[0]); i++) {
		g_run_mode = bad[i];
		CHECK(!run_mode_valid() && !run_src_adc(), "bad word 0x%08x must fall back to self_test", bad[i]);
	}
	g_run_mode = RUN_MODE_SELF_TEST;
}

/* zero_stats on synthetic words: known mean / rms / min / max, chunking, merge, formatting. */
static void test_zero_stats(void)
{
	static uint16_t w[20000];
	zero_acc_t a, b, t;
	zero_res_t r;
	char buf[200];
	fmt_t f;
	uint32_t i;
	double sum = 0.0, sq = 0.0, mean, rms;

	/* codes 3 + (-4..+4 repeating); 20000 samples > the 8192 chunk; word = code << 6 | OR bit */
	for (i = 0; i < 20000; i++) {
		int c = 3 + (int)(i % 9U) - 4;
		w[i] = (uint16_t)(((int16_t)c * 64) | (int)(i & 1U));
		sum += c;
		sq += (double)c * c;
	}
	mean = sum / 20000.0;
	rms = sqrt(sq / 20000.0 - mean * mean);
	zero_acc_reset(&a, 0);
	zero_acc_add(&a, w, 20000, NULL);
	zero_acc_result(&a, 2.0f / 1024.0f, &r);
	CHECK(r.n == 20000 && r.min_code == -1 && r.max_code == 7, "n %llu min/max %f/%f",
	      (unsigned long long)r.n, r.min_code, r.max_code);
	CHECK(fabs(r.mean_code - mean) < 1e-4, "mean %f vs %f", r.mean_code, mean);
	CHECK(fabs(r.rms_code - rms) < 1e-3, "rms %f vs %f", r.rms_code, rms);
	CHECK(fabs(r.mean_mv - mean * 2000.0 / 1024.0) < 1e-3, "mean mV %f", r.mean_mv);

	/* worst case: all codes -512 (sumsq 2^18 per sample), 20000 samples */
	for (i = 0; i < 20000; i++)
		w[i] = (uint16_t)((int16_t)-512 * 64);
	zero_acc_reset(&b, 0);
	zero_acc_add(&b, w, 20000, NULL);
	zero_acc_result(&b, 1.0f, &r);
	CHECK(r.mean_code == -512.0f && r.rms_code == 0.0f && r.min_code == -512 && r.max_code == -512,
	      "constant -512: mean %f rms %f", r.mean_code, r.rms_code);
	/* merge: totals add, min / max combine; an empty accumulator is neutral */
	t = a;
	zero_acc_merge(&t, &b);
	CHECK(t.n == 40000 && t.min_code == -512 && t.max_code == 7 && t.sum == a.sum + b.sum, "merge");
	zero_acc_reset(&b, 0);
	zero_acc_merge(&t, &b);
	CHECK(t.n == 40000 && t.min_code == -512, "merge of an empty accumulator");
	zero_acc_result(&b, 1.0f, &r);
	CHECK(r.n == 0 && r.mean_code == 0.0f, "empty result");

	/* formatting: explicit sign, mV per code of range 4 (2/1024 V) */
	for (i = 0; i < 1000; i++)
		w[i] = (uint16_t)((int16_t)(i % 2 ? 7 : 1) * 64);   /* mean 4, min/max 1/7, rms 3 */
	zero_acc_reset(&a, 0);
	{
		static uint32_t hist[ZERO_HIST_BINS];
		zero_acc_add(&a, w, 1000, hist);
		CHECK(hist[1 + 512] == 500 && hist[7 + 512] == 500, "hist");
		zero_acc_result(&a, cal_ranges[4].volts_per_code, &r);
		fmt_init(&f, buf, sizeof(buf));
		zero_fmt_result(&f, &r, 0);
		CHECK(!strcmp(buf, "mean=+4.000 codes (+7.81 mV) rms=3.00 min/max=1/7 n=1000"), "line '%s'", buf);
		fmt_init(&f, buf, sizeof(buf));
		zero_fmt_result(&f, &r, 1);
		/* rms 3 codes = 5.86 mV, pp 6 codes = 11.72 mV, enob = 10 - log2(3 / 0.28868) = 6.64 */
		CHECK(!strcmp(buf, "mean=+4.000 codes (+7.81 mV) rms=3.00 codes (5.86 mV) pp=6 codes (11.72 mV) enob=6.6 nf=-41.6 dBFS min/max=1/7 n=1000"),
		      "full line '%s'", buf);
		fmt_init(&f, buf, sizeof(buf));
		zero_fmt_hist(&f, hist, &a);
		CHECK(!strcmp(buf, "hist 1:500 2:0 3:0 4:0 5:0 6:0 7:500 8:0 other=0"), "hist line '%s'", buf);
	}
	/* ENOB: ideal quantisation noise gives 10, clamp above, rms 1 LSB = 8.2 */
	r.rms_code = 0.0f;
	zero_acc_reset(&a, 0);
	for (i = 0; i < 100; i++)
		w[i] = (uint16_t)((int16_t)5 * 64);
	zero_acc_add(&a, w, 100, NULL);
	zero_acc_result(&a, 1.0f, &r);
	CHECK(r.enob == 10.0f && r.pp_code == 0.0f, "enob of a constant %f", r.enob);

	/* averaged words (frac_bits 5, oscope_adc_zero_avg): value = (int16)word >> 1 in 1/32 codes;
	 * alternating +100 / -50 units (+3.125 / -1.5625 codes) with OR bit noise: mean 25 units = 0.78125
	 * codes, rms 75/32 = 2.34375, pp 4.6875; sub-LSB mean survives, and a 20000-sample full-scale
	 * constant (-16384 units, v^2 = 2^28) must not overflow the sum of squares */
	for (i = 0; i < 20000; i++)
		w[i] = (uint16_t)((((int16_t)(i % 2 ? -50 : 100)) * 2) | (int)((i >> 1) & 1U));
	zero_acc_reset(&a, 5);
	{
		static uint32_t hist[ZERO_HIST_BINS];
		zero_acc_add(&a, w, 20000, hist);
		CHECK(hist[3 + 512] == 10000 && hist[-2 + 512] == 10000, "avg hist floor bins");
	}
	zero_acc_result(&a, 2.0f / 1024.0f, &r);
	CHECK(a.sum == 25 * 20000 && fabs(r.mean_code - 0.78125) < 1e-6, "avg mean %f", r.mean_code);
	CHECK(fabs(r.rms_code - 2.34375) < 1e-4 && fabs(r.pp_code - 4.6875) < 1e-6 &&
	      r.min_code == -1.5625f && r.max_code == 3.125f, "avg rms %f pp %f", r.rms_code, r.pp_code);
	CHECK(fabs(r.mean_mv - 0.78125 * 2000.0 / 1024.0) < 1e-4, "avg mean mV %f", r.mean_mv);
	fmt_init(&f, buf, sizeof(buf));
	zero_fmt_result(&f, &r, 1);
	CHECK(!strcmp(buf, "mean=+0.781 codes (+1.53 mV) rms=2.34 codes (4.58 mV) pp=4.688 codes (9.16 mV) nf=-43.8 dBFS min/max=-1.563/+3.125 n=20000") ||
	      !strcmp(buf, "mean=+0.781 codes (+1.53 mV) rms=2.34 codes (4.58 mV) pp=4.688 codes (9.16 mV) nf=-43.8 dBFS min/max=-1.562/+3.125 n=20000"),
	      "avg line '%s'", buf);
	for (i = 0; i < 20000; i++)
		w[i] = (uint16_t)((int16_t)-16384 * 2);
	zero_acc_reset(&b, 5);
	zero_acc_add(&b, w, 20000, NULL);
	zero_acc_result(&b, 1.0f, &r);
	CHECK(r.mean_code == -512.0f && r.rms_code == 0.0f && b.sumsq == 20000ULL << 28, "avg full scale");
	r.mean_code = -0.0001f;
	fmt_init(&f, buf, sizeof(buf));
	zero_fmt_signed(&f, r.mean_code, 3);
	CHECK(!strcmp(buf, "+0.000"), "signed near zero '%s'", buf);
	fmt_init(&f, buf, sizeof(buf));
	zero_fmt_signed(&f, -1.5f, 2);
	CHECK(!strcmp(buf, "-1.50"), "signed negative '%s'", buf);
}

int main(int argc, char **argv)
{
	static uint8_t fbmem[STRIDE * H], bgmem[STRIDE * H], snap[STRIDE * H];
	static uint8_t recbuf[2][REC_BYTES(APP_RECORD_SAMPLES)];
	static scope_ui_t ui;
	static scope_stats_t st;
	const double fs = APP_SAMPLE_RATE_HZ;
	scope_ui_cfg_t cfg;
	gfx_surface_t fb, bg;
	rec_t r;
	uint32_t bytes0, bytes1, px;
	/* DDS output for APP_TEST_FREQ_HZ (same rounding as capture_phase_inc) */
	double f_dds = floor((double)APP_TEST_FREQ_HZ * 4294967296.0 / APP_F_ADC_HZ + 0.5) *
		       APP_F_ADC_HZ / 4294967296.0;
	const double periods = f_dds * APP_RECORD_SAMPLES / fs;   /* on screen */

	/* argv[2] = run mode (self_test | real), default self_test: the words run_app.tcl writes */
	test_run_mode();
	if (argc > 2 && !strcmp(argv[2], "real"))
		g_run_mode = RUN_MODE_REAL;
	else if (argc > 2 && strcmp(argv[2], "self_test")) {
		printf("ERROR [host_sim::main] unknown mode '%s'\n", argv[2]);
		return 2;
	}
	cfg = (scope_ui_cfg_t){
		.sample_rate_hz = APP_SAMPLE_RATE_HZ, .decim_factor = APP_DECIM_FACTOR,
		.time_per_div_ns = APP_TIME_PER_DIV_NS, .volts_per_div = CAL_VOLTS_PER_DIV,
		.trig_level_code = APP_TRIG_LEVEL_CODES, .trig_auto = APP_TRIG_AUTO,
		.src_freq_hz = APP_TEST_FREQ_HZ, .src_p2p_codes = APP_TEST_P2P_CODES,
		.src_adc = run_src_adc(), .afe_range = APP_AFE_RANGE,
		.afe_label = cal_ranges[APP_AFE_RANGE].label,
		.afe_50ohm = APP_AFE_50OHM, .afe_ac = APP_AFE_AC_COUPLED,
		.trace_thickness = 2,
	};
	printf("INFO [host_sim::main] mode %s, %.6f V/code, %.3f V/div\n",
	       run_src_adc() ? "real" : "self_test", CAL_VOLTS_PER_CODE, CAL_VOLTS_PER_DIV);
	test_fmt();
	test_gfx_stores();
	test_cal_ranges();
	test_zero_stats();

	bytes0 = make_record(recbuf[0], 7, f_dds, APP_TEST_P2P_CODES, fs, APP_PRE_LEN, APP_POST_LEN, 0.3);
	bytes1 = make_record(recbuf[1], 8, f_dds, APP_TEST_P2P_CODES, fs, APP_PRE_LEN, APP_POST_LEN, 0.9);
	CHECK(bytes0 == REC_BYTES(APP_RECORD_SAMPLES), "record bytes %u, expected %u", bytes0,
	      (unsigned)REC_BYTES(APP_RECORD_SAMPLES));

	CHECK(record_parse(recbuf[0], bytes0, &r) == REC_OK, "parse");
	CHECK(record_check_stats(&r) == REC_OK, "trailer stats");
	CHECK(r.hdr.seq == 7 && r.n == APP_RECORD_SAMPLES && r.hdr.pre_len == APP_PRE_LEN, "header fields");
	CHECK(record_parse(recbuf[0], bytes0 - 2, &r) == REC_ERR_LENGTH, "short packet must fail");
	recbuf[1][REC_HDR_BYTES + 100] ^= 0x40;   /* corrupt one sample: stats mismatch */
	record_parse(recbuf[1], bytes1, &r);
	CHECK(record_check_stats(&r) == REC_ERR_STATS, "corrupted sample must fail the stats check");
	recbuf[1][REC_HDR_BYTES + 100] ^= 0x40;

	record_parse(recbuf[0], bytes0, &r);
	measure_record(r.words, r.n, (float)fs, APP_TRIG_HYST_CODES, &st.meas);
	printf("INFO [host_sim::main] vpp %.4f V, f %.3f Hz (dds %.3f), crossings %u, min/max %d/%d, mean %.3f\n",
	       st.meas.vpp_v, st.meas.freq_hz, f_dds, st.meas.n_rising, st.meas.min_code,
	       st.meas.max_code, st.meas.mean_code);
	/* 512-code sine: 2 Vpp with the test-source calibration, 512 x V/code with the ADC range table */
	CHECK(fabsf(st.meas.vpp_v - (float)APP_TEST_P2P_CODES * CAL_VOLTS_PER_CODE) <
	      0.005f * (float)APP_TEST_P2P_CODES * CAL_VOLTS_PER_CODE, "vpp %f", st.meas.vpp_v);
	CHECK(st.meas.freq_valid && fabs(st.meas.freq_hz - f_dds) < 2e-4 * f_dds, "freq %f", st.meas.freq_hz);
	CHECK(fabs((double)st.meas.n_rising - periods) < 1.5, "rising crossings %u (periods %.2f)",
	      st.meas.n_rising, periods);

	gfx_surface_init(&fb, fbmem, W, H, STRIDE);
	gfx_surface_init(&bg, bgmem, W, H, STRIDE);
	scope_ui_init(&ui, &fb, &bg, &cfg);
	scope_ui_draw_background(&ui);
	CHECK(!memcmp(fbmem, bgmem, sizeof(fbmem)), "bg copy");
	test_plot_bg(&ui, &bg);

	/* Draw record 0, snapshot; draw record 1, then 0 again: must equal the snapshot. */
	px = scope_ui_trace_update(&ui, r.words, r.n, r.hdr.pre_len);
	printf("INFO [host_sim::main] first trace: %u px\n", px);
	memcpy(snap, fbmem, sizeof(snap));
	record_parse(recbuf[1], bytes1, &r);
	px = scope_ui_trace_update(&ui, r.words, r.n, r.hdr.pre_len);
	printf("INFO [host_sim::main] trace shifted by 0.6 sample: %u px changed\n", px);
	record_parse(recbuf[0], bytes0, &r);
	px = scope_ui_trace_update(&ui, r.words, r.n, r.hdr.pre_len);
	CHECK(!memcmp(fbmem, snap, sizeof(snap)), "diff update not equal to a fresh draw");
	px = scope_ui_trace_update(&ui, r.words, r.n, r.hdr.pre_len);
	CHECK(px == 0, "same record again must write 0 px (wrote %u)", px);
	/* Erase entirely: screen back to the background. */
	scope_ui_trace_update(&ui, r.words, 0, 0);
	CHECK(!memcmp(fbmem, bgmem, sizeof(fbmem)), "erase did not restore the background");
	scope_ui_trace_update(&ui, r.words, r.n, r.hdr.pre_len);

	st.wfm_per_s = 456.7f;
	st.records = 123456;
	st.last_seq = 7;
	st.hw_min_code = (int16_t)(r.trl.min >> 6);
	st.hw_max_code = (int16_t)(r.trl.max >> 6);
	st.proc_us = 1234;
	st.px_changed = px;
	st.uptime_s = 42;
	scope_ui_panel_update(&ui, &st);
	memcpy(snap, fbmem, sizeof(snap));
	scope_ui_panel_update(&ui, &st);
	CHECK(!memcmp(fbmem, snap, sizeof(snap)), "panel redraw not idempotent");
	write_ppm(argc > 1 ? argv[1] : "out/screen.ppm", fbmem);
	/* zero-level panel section (oscope_adc_zero): 8 rows must fit; write a second image */
	{
		static const char *const zr[SCOPE_ZERO_ROWS] = {
			"Win mean +4.123c +8.05mV", "Win rms  0.81c 1.58mV", "Win pp   5c 9.77mV",
			"Win min/max 2 / 7", "Win ENOB 8.4 bits", "Win n 1234567 5 s",
			"Tot mean +4.100c +8.01mV", "Tot rms 0.80 n 123456789012" };
		int i;
		for (i = 0; i < SCOPE_ZERO_ROWS; i++) {
			st.zero_row[i] = zr[i];
			CHECK(strlen(zr[i]) <= SCOPE_PANEL_COLS, "zero row %d too long", i);
		}
		scope_ui_panel_update(&ui, &st);
		write_ppm("out/screen_zero.ppm", fbmem);
		st.zero_row[0] = NULL;
	}
	/* DAC row appears after the first panel draw (real mode + AWG): rows shift down by one. The
	 * incremental redraw must equal a fresh draw of the same panel. */
	{
		static uint8_t fresh[sizeof(fbmem)];
		st.dac_str = "sine 1.0 kHz 100%";
		scope_ui_panel_update(&ui, &st);
		memcpy(snap, fbmem, sizeof(snap));
		write_ppm("out/screen_dac.ppm", fbmem);
		{   /* fresh: panel area back to the background ... */
			int y;
			for (y = SCOPE_PANEL_Y; y < SCOPE_PANEL_Y + SCOPE_PANEL_H; y++)
				memcpy(&fbmem[y * STRIDE + SCOPE_PANEL_X * (STRIDE / W)],
				       &bgmem[y * STRIDE + SCOPE_PANEL_X * (STRIDE / W)],
				       SCOPE_PANEL_W * (STRIDE / W));
		}
		memset(ui.shadow, 0, sizeof(ui.shadow));   /* ... and every panel cell redrawn */
		scope_ui_panel_update(&ui, &st);
		memcpy(fresh, fbmem, sizeof(fresh));
		CHECK(!memcmp(snap, fresh, sizeof(fresh)), "panel shifted by the DAC row != fresh draw");
		st.dac_str = NULL;
	}

	if (failures)
		printf("ERROR [host_sim::main] %d check(s) failed\n", failures);
	else
		printf("INFO [host_sim::main] all checks passed\n");
	return failures ? 1 : 0;
}
