/*
 * host_sim.c - host-side test of the hardware-independent modules of oscope_self_test
 * (record, measure, fmt, gfx, font, scope_ui). Builds a synthetic record exactly like the
 * ad9215_capture readout would (header | samples | trailer), runs it through the same code as
 * the target, checks the results and writes the screen as a PPM.
 *
 *   make -C apps/oscope_self_test/test        (host gcc; writes test/out/screen.ppm)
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
#include "scope_ui.h"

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

int main(void)
{
	static uint8_t fbmem[STRIDE * H], bgmem[STRIDE * H], snap[STRIDE * H];
	static uint8_t recbuf[2][REC_BYTES(APP_RECORD_SAMPLES)];
	static scope_ui_t ui;
	static scope_stats_t st;
	const double fs = APP_SAMPLE_RATE_HZ;
	scope_ui_cfg_t cfg = {
		.sample_rate_hz = APP_SAMPLE_RATE_HZ, .decim_factor = APP_DECIM_FACTOR,
		.time_per_div_ns = APP_TIME_PER_DIV_NS, .volts_per_div = APP_VOLTS_PER_DIV,
		.trig_level_code = APP_TRIG_LEVEL_CODES, .trig_auto = APP_TRIG_AUTO,
		.src_freq_hz = APP_TEST_FREQ_HZ, .src_p2p_codes = APP_TEST_P2P_CODES,
		.trace_thickness = 2,
	};
	gfx_surface_t fb, bg;
	rec_t r;
	uint32_t bytes0, bytes1, px;
	double f_dds = 858993.0 * APP_F_ADC_HZ / 4294967296.0;

	test_fmt();
	test_gfx_stores();

	bytes0 = make_record(recbuf[0], 7, f_dds, APP_TEST_P2P_CODES, fs, APP_PRE_LEN, APP_POST_LEN, 0.3);
	bytes1 = make_record(recbuf[1], 8, f_dds, APP_TEST_P2P_CODES, fs, APP_PRE_LEN, APP_POST_LEN, 0.9);
	CHECK(bytes0 == 2556, "record bytes %u, expected 2556", bytes0);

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
	CHECK(fabsf(st.meas.vpp_v - 2.0f) < 0.01f, "vpp %f", st.meas.vpp_v);
	CHECK(st.meas.freq_valid && fabs(st.meas.freq_hz - f_dds) < 2.0, "freq %f", st.meas.freq_hz);
	CHECK(st.meas.n_rising == 9 || st.meas.n_rising == 10, "rising crossings %u", st.meas.n_rising);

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
	write_ppm("out/screen.ppm", fbmem);

	if (failures)
		printf("ERROR [host_sim::main] %d check(s) failed\n", failures);
	else
		printf("INFO [host_sim::main] all checks passed\n");
	return failures ? 1 : 0;
}
