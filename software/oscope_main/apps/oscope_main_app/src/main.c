/*
 * oscope_main_app - full-datapath self test with an oscilloscope screen.
 *
 *   ad9215_capture test sine -> decimation -> trigger -> ring -> AXIS record
 *   -> axi_dma_adc S2MM -> DDR (ping-pong record buffers) -> MicroBlaze (parse, check,
 *   measure, draw) -> framebuffer -> VDMA -> 1080p60 VGA
 *
 * Architecture, register settings, DDR map, timing budget: agents/sw/oscope_main_app.md.
 * Variants APP_ADC_ZERO (oscope_adc_zero_avg, oscope_adc_noise): same app, forced real mode, AFE range 4, no DAC, plus
 * zero-level statistics over every sample (zero_stats.[ch]).
 * Print format: INFO/WARN/ERROR [oscope_main_app::function] message.
 */
#include <string.h>
#include "xil_io.h"
#include "xil_cache.h"
#include "sleep.h"
#include "app_config.h"
#include "runmode.h"
#include "calib.h"
#include "ddr_map.h"
#include "log.h"
#include "systime.h"
#include "fmt.h"
#include "gfx.h"
#include "video.h"
#include "capture.h"
#include "adc_dma.h"
#include "record.h"
#include "measure.h"
#include "scope_ui.h"
#include "stress.h"
#include "zero_stats.h"
#if APP_DAC_SEQ
#include "dac_seq.h"
#endif

/* 7-segment codes (reg0[15:0], bits 15:12 leftmost). Boot code is the first statement. */
#define SEG_BOOT       0x05C0U   /* booted */
#define SEG_RUN_OK     0x05C1U   /* loop running, last record ok */
#define SEG_RUN_ERR    0x05CEU   /* loop running, last record had an error */
#define SEG_FAIL_VDMA  0xFA11U   /* VDMA start failed (as color_bars) */
#define SEG_FAIL_CAP   0xFA12U   /* capture / DMA init failed */

#define LOG_FIRST_ERRORS 10U     /* then only every 1000th error is logged */

static scope_ui_t    ui;         /* ~10 KB of span tables: static, not on the stack */
static scope_stats_t stats;
#if !APP_DRAW_ONLY   /* capture/DMA path: not built in the draw-only variant */
static capture_info_t cap_info;
static const uintptr_t rec_buf[2] = { DDR_REC_BASE_A, DDR_REC_BASE_B };
#endif

#if APP_ADC_ZERO
/* Window / cumulative accumulators: updated every record, so in the LMB BRAM (no DDR traffic). */
static zero_acc_t zacc_win SCOPE_HOT_DATA;
static zero_acc_t zacc_tot SCOPE_HOT_DATA;
static uint32_t zhist[ZERO_HIST_BINS] SCOPE_HOT_DATA;   /* window histogram, 4 KB of LMB */
static char zero_txt[SCOPE_ZERO_ROWS][SCOPE_PANEL_COLS + 1];   /* panel rows */
#endif

#if APP_LOCK_PROBE
/*
 * Lock probe: scope_ui_probe hook (and direct calls below) polls the vid_out lock bit, one AXI-lite
 * read per call (~1 per trace column, ~1250 per record: that is the instrumentation cost). The
 * position word (stage << 16 | col) is the previous poll point, so a loss is bracketed
 * "between poll A and poll B". The first locked->unlocked transition per record is captured and
 * logged after the record (UART inside the record would perturb it). Position word is
 * SCOPE_HOT_DATA: in the LMB variant it adds no DDR store per column.
 */
static volatile uint32_t probe_pos SCOPE_HOT_DATA;
static int      probe_prev_locked = -1;
static int      probe_logged, probe_pending;
static uint32_t probe_rec, probe_from, probe_to;
static uint64_t probe_t_rec, probe_t_loss;
static const char *const probe_stage_name[SCOPE_STAGE_COUNT] = {
	"synth", "measure", "raster", "column", "panel", "idle",
};

static void lock_probe(uint32_t stage, uint32_t col)
{
	uint32_t prev = probe_pos;
	int locked;

	probe_pos = (stage << 16) | col;
	if (stage == SCOPE_STAGE_SYNTH) {     /* start of a record */
		probe_logged = 0;
		probe_rec = stats.records + 1U;
		probe_t_rec = systime_now();
	}
	locked = video_is_locked();
	if (locked != probe_prev_locked) {
		if (probe_prev_locked == 1 && !probe_logged) {
			probe_logged = probe_pending = 1;
			probe_from = prev;
			probe_to = probe_pos;
			probe_t_loss = systime_now();
		}
		probe_prev_locked = locked;
	}
}

static void probe_flush(void)
{
	if (!probe_pending)
		return;
	probe_pending = 0;
	WARN("record %u: lock lost between %s[%u] and %s[%u], %u us after record start",
	     probe_rec, probe_stage_name[(probe_from >> 16) % SCOPE_STAGE_COUNT], probe_from & 0xFFFFU,
	     probe_stage_name[(probe_to >> 16) % SCOPE_STAGE_COUNT], probe_to & 0xFFFFU,
	     systime_ticks_to_us(probe_t_loss - probe_t_rec));
}
#endif

static void seg(uint32_t code)
{
	Xil_Out32(HW_SEVEN_SEG_BASE, code);
}

static void halt(uint32_t code, const char *why)
{
	ERROR("%s: halting (7-seg %04x)", why, code);
	seg(code);
	for (;;)
		;
}

#if !APP_DRAW_ONLY
static int log_this_error(uint32_t count)
{
	return count <= LOG_FIRST_ERRORS || count % 1000U == 0;
}
#endif

#if !APP_DRAW_ONLY   /* capture/DMA path: not built in the draw-only variant */
/* Wait for the armed S2MM transfer: 0 done, -1 error / timeout. */
static int dma_wait(uint32_t timeout_us)
{
	uint64_t t0 = systime_now(), lim = systime_us_to_ticks(timeout_us);
	adc_dma_state_t st;

	while ((st = adc_dma_poll()) == ADC_DMA_BUSY)
		if (systime_now() - t0 > lim)
			return -1;
	return st == ADC_DMA_DONE ? 0 : -1;
}

/*
 * Bring the capture to idle: leave continuous mode, abort, and if a readout is stuck on
 * TREADY (e.g. a previous run left continuous mode on) drain it into buffer A.
 */
static int capture_quiesce(void)
{
	int tries;

	for (tries = 0; tries < 3; tries++) {
		if (!capture_stop())
			return 0;
		WARN("capture still busy after ABORT (readout waiting for DMA): draining");
		if (adc_dma_reset() != 0 || adc_dma_arm(rec_buf[0], DDR_REC_BUF_BYTES) != 0)
			return -1;
		if (dma_wait(APP_RECORD_TIMEOUT_US) == 0)
			INFO("drained %u bytes", adc_dma_bytes());
	}
	capture_print_status("quiesce failed");
	return -1;
}

/* (Re)start continuous acquisition into buffer `cur`. */
static int acquisition_start(uint32_t cur)
{
	if (adc_dma_reset() != 0 || adc_dma_arm(rec_buf[cur], DDR_REC_BUF_BYTES) != 0)
		return -1;
	capture_start(1);
	return 0;
}

static void acquisition_recover(uint32_t cur, const char *why)
{
	WARN("%s: DMA SR=0x%08x, restarting acquisition", why, adc_dma_status());
	capture_print_status(why);
	if (capture_quiesce() != 0 || acquisition_start(cur) != 0)
		halt(SEG_FAIL_CAP, "acquisition restart failed");
}

#endif

#if APP_ADC_ZERO
#if APP_ZERO_AVG
#define ZERO_FRAC   5          /* averaged words: 1/32-code units */
#define ZERO_TAG    "zero(avg1024): "
#define ZERO_TITLE  "ZERO LEVEL (AVG 1024)"
#define ZERO_DEC    3          /* decimals for pp / min / max (codes) */
#else
#define ZERO_FRAC   0
#define ZERO_TAG    "noise: "
#define ZERO_TITLE  "NOISE FLOOR"
#define ZERO_DEC    0
#endif
static fmt_t zero_row(int i)
{
	fmt_t f;

	fmt_init(&f, zero_txt[i], sizeof(zero_txt[i]));
	return f;
}

/* End of a window: one UART line, panel rows, merge into the total, restart the window. */
static void zero_window_end(uint32_t win_ms)
{
	char buf[400];
	fmt_t f = zero_row(0);
	zero_res_t w, tot;
	const float vpc = CAL_VOLTS_PER_CODE;
	int i;

	const float zoff = APP_ZERO_APPLY_CAL ? cal_zero_offset_codes[APP_AFE_RANGE] : 0.0f;
	float raw_tot_mean;

	zero_acc_merge(&zacc_tot, &zacc_win);
	zero_acc_result(&zacc_win, vpc, &w);
	zero_acc_result(&zacc_tot, vpc, &tot);
	/* Zero calibration (calib.h cal_zero_offset_codes): subtract the measured offset of this range from
	 * mean/min/max (rms/pp unchanged). The histogram stays raw. Validation: a shorted input should now
	 * read ~0. */
	raw_tot_mean = tot.mean_code;
	w.mean_code -= zoff;   w.min_code -= zoff;   w.max_code -= zoff;
	tot.mean_code -= zoff; tot.min_code -= zoff; tot.max_code -= zoff;
	w.mean_mv = w.mean_code * vpc * 1000.0f;
	tot.mean_mv = tot.mean_code * vpc * 1000.0f;
	if (w.n == 0) {
		WARN("zero: window of %u ms has no samples (err len=%u chk=%u dma=%u tmo=%u)", win_ms,
		     stats.err_len, stats.err_stats, stats.err_dma, stats.err_timeout);
	} else {
		fmt_init(&f, buf, sizeof(buf));
		fmt_str(&f, ZERO_TAG "win ");
		zero_fmt_result(&f, &w, 1);
		fmt_str(&f, " | total ");
		zero_fmt_result(&f, &tot, 0);
		INFO("%s", fmt_cstr(&f));
		fmt_init(&f, buf, sizeof(buf));
		zero_fmt_hist(&f, zhist, &zacc_win);
		INFO("%s", fmt_cstr(&f));
		if (APP_ZERO_APPLY_CAL) {
			fmt_init(&f, buf, sizeof(buf));
			fmt_str(&f, ZERO_TAG "zero cal applied: range ");
			fmt_i32(&f, APP_AFE_RANGE, 0);
			fmt_str(&f, " offset ");
			zero_fmt_signed(&f, zoff, 3);
			fmt_str(&f, " codes subtracted (hist is raw); raw total mean ");
			zero_fmt_signed(&f, raw_tot_mean, 3);
			INFO("%s", fmt_cstr(&f));
		}
#if APP_ZERO_AVG
		INFO("zero(avg1024): rms/pp/min/max are of the 1024-averaged samples (48.83 kS/s), not the raw noise floor");
#endif
	}
	f = zero_row(0); fmt_str(&f, "Win mean "); zero_fmt_signed(&f, w.mean_code, 3);
	fmt_str(&f, "c "); zero_fmt_signed(&f, w.mean_mv, 2); fmt_str(&f, "mV");
	f = zero_row(1); fmt_str(&f, "Win rms  "); fmt_fixed(&f, w.rms_code, 2, 0); fmt_str(&f, "c ");
	fmt_fixed(&f, w.rms_mv, 2, 0); fmt_str(&f, "mV");
	f = zero_row(2); fmt_str(&f, "Win pp   "); fmt_fixed(&f, w.pp_code, ZERO_DEC, 0); fmt_str(&f, "c ");
	fmt_fixed(&f, w.pp_mv, 2, 0); fmt_str(&f, "mV");
#if APP_ZERO_AVG
	f = zero_row(3); fmt_str(&f, "Win min "); zero_fmt_signed(&f, w.min_code, 3); fmt_str(&f, " max ");
	zero_fmt_signed(&f, w.max_code, 3);
	f = zero_row(4); fmt_str(&f, "(avg of 1024) nf "); zero_fmt_signed(&f, w.nf_dbfs, 1); fmt_str(&f, " dBFS");
#else
	f = zero_row(3); fmt_str(&f, "Win min/max "); fmt_i32(&f, (int32_t)w.min_code, 0); fmt_str(&f, " / ");
	fmt_i32(&f, (int32_t)w.max_code, 0);
	f = zero_row(4); fmt_str(&f, "ENOB "); fmt_fixed(&f, w.enob, 1, 0); fmt_str(&f, " nf "); zero_fmt_signed(&f, w.nf_dbfs, 1);
	fmt_str(&f, " dBFS");
#endif
	f = zero_row(5); fmt_str(&f, "Win n "); fmt_u64(&f, w.n, 0); fmt_str(&f, " "); fmt_u32(&f, win_ms / 1000U, 0);
	fmt_str(&f, " s");
	f = zero_row(6); fmt_str(&f, "Tot mean "); zero_fmt_signed(&f, tot.mean_code, 3);
	fmt_str(&f, "c "); zero_fmt_signed(&f, tot.mean_mv, 2); fmt_str(&f, "mV");
	f = zero_row(7); fmt_str(&f, "Tot rms "); fmt_fixed(&f, tot.rms_code, 2, 0); fmt_str(&f, " n "); fmt_u64(&f, tot.n, 0);
	for (i = 0; i < SCOPE_ZERO_ROWS; i++)
		stats.zero_row[i] = zero_txt[i];
	zero_acc_reset(&zacc_win, ZERO_FRAC);
	memset(zhist, 0, sizeof(zhist));
}
#endif

static void report(void)
{
	char buf[240];
	fmt_t f;
	const measure_t *m = &stats.meas;
	uint32_t lost, regained;

	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, run_src_adc() ? "src=ADC" : "src=TEST");
	fmt_str(&f, " rec=");
	fmt_u32(&f, stats.records, 0);
	fmt_str(&f, " wfm/s=");
	fmt_fixed(&f, stats.wfm_per_s, 1, 0);
	fmt_str(&f, " vpp=");
	fmt_fixed(&f, m->vpp_v, 3, 0);
	fmt_str(&f, "V f=");
	if (m->freq_valid)
		fmt_fixed(&f, m->freq_hz, 1, 0);
	else
		fmt_str(&f, "---");
	fmt_str(&f, "Hz mean=");
	fmt_fixed(&f, m->mean_v, 3, 0);
	fmt_str(&f, "V min/max=");
	fmt_i32(&f, m->min_code, 0);
	fmt_char(&f, '/');
	fmt_i32(&f, m->max_code, 0);
	fmt_str(&f, " cpu=");
	fmt_u32(&f, stats.proc_us, 0);
	fmt_str(&f, "us px=");
	fmt_u32(&f, stats.px_changed, 0);
	fmt_str(&f, " err seq=");
	fmt_u32(&f, stats.err_seq, 0);
	fmt_str(&f, " len=");
	fmt_u32(&f, stats.err_len, 0);
	fmt_str(&f, " chk=");
	fmt_u32(&f, stats.err_stats, 0);
	fmt_str(&f, " dma=");
	fmt_u32(&f, stats.err_dma, 0);
	fmt_str(&f, " tmo=");
	fmt_u32(&f, stats.err_timeout, 0);
	fmt_str(&f, " auto=");
	fmt_u32(&f, stats.auto_trig, 0);
	video_lock_counts(&lost, &regained);
	fmt_str(&f, " vlock lost=");
	fmt_u32(&f, lost, 0);
	fmt_str(&f, " regained=");
	fmt_u32(&f, regained, 0);
#if APP_DAC_SEQ
	if (run_src_adc()) {
		char dbuf[40];
		dac_seq_text(dbuf, sizeof(dbuf), 1);
		fmt_str(&f, " dac=");
		fmt_str(&f, dbuf);
	}
#endif
	INFO("%s", fmt_cstr(&f));
}

#if !APP_DRAW_ONLY   /* capture/DMA path: not built in the draw-only variant */
/* Parse, check, measure and draw the record in buffer `cur`. Returns 1 if it was clean. */
static int process_record(uint32_t cur, uint32_t bytes, uint16_t *last_seq, int *have_seq)
{
	static rec_t rec;
	rec_status_t rs;
	int ok = 1, data_ok = 1;

	Xil_DCacheInvalidateRange((UINTPTR)rec_buf[cur], (bytes + 63U) & ~63U);
	rs = record_parse((const uint8_t *)rec_buf[cur], bytes, &rec);
	stats.records++;
	if (rs != REC_OK) {
		stats.err_len++;
		if (log_this_error(stats.err_len))
			WARN("record %u: %s (%u bytes, n_sent %u, n_req %u, status 0x%04x)",
			     stats.records, record_status_str(rs), bytes, rec.trl.n_sent,
			     rec.hdr.n_requested, rec.trl.status);
		*have_seq = 0;
		return 0;
	}
	if (record_check_stats(&rec) != REC_OK) {
		stats.err_stats++;
		ok = data_ok = 0;
		if (log_this_error(stats.err_stats))
			WARN("record seq %u: trailer min/max %d/%d sum mismatch vs samples",
			     rec.hdr.seq, rec.trl.min, rec.trl.max);
	}
	if (*have_seq && rec.hdr.seq != (uint16_t)(*last_seq + 1U)) {
		stats.err_seq++;
		ok = 0;
		if (log_this_error(stats.err_seq))
			WARN("seq %u after %u", rec.hdr.seq, *last_seq);
	}
	*last_seq = rec.hdr.seq;
	*have_seq = 1;
	stats.last_seq = rec.hdr.seq;
	if (rec.hdr.flags & (REC_FLAG_AUTO | REC_FLAG_FORCED))
		stats.auto_trig++;

	measure_record(rec.words, rec.n, (float)APP_SAMPLE_RATE_HZ, (int)APP_TRIG_HYST_CODES,
		       &stats.meas);
#if APP_ADC_ZERO
	if (data_ok)   /* one more pass over the (now cached) words: integer sums only */
		zero_acc_add(&zacc_win, rec.words, rec.n, zhist);
#endif
	(void)data_ok;
	stats.hw_min_code = (int16_t)(rec.trl.min >> 6);
	stats.hw_max_code = (int16_t)(rec.trl.max >> 6);
#if APP_NO_DRAW   /* zero CPU framebuffer writes after init */
	stats.px_changed = 0;
#else
	stats.px_changed = scope_ui_trace_update(&ui, rec.words, rec.n,
						 rec.hdr.pre_len < rec.n ? rec.hdr.pre_len : rec.n / 2U);
#endif
	return ok;
}

#endif

#if APP_DRAW_ONLY
/* One period (125 samples = 10 kHz at 1.25 MS/s) of round(256*sin), i.e. P2P 512 codes:
 * the same signal the capture would produce. Sample word = code << 6, bit 0 (OR) = 0. */
static const int16_t synth_period[125] = {
	0,13,26,38,51,64,76,88,100,112,123,134,145,156,166,175,184,193,201,209,216,223,229,234,239,
	243,247,250,253,254,255,256,256,255,254,251,249,245,241,237,232,226,220,213,205,197,189,180,
	170,161,150,140,129,118,106,94,82,70,57,45,32,19,6,-6,-19,-32,-45,-57,-70,-82,-94,-106,-118,
	-129,-140,-150,-161,-170,-180,-189,-197,-205,-213,-220,-226,-232,-237,-241,-245,-249,-251,
	-254,-255,-256,-256,-255,-254,-253,-250,-247,-243,-239,-234,-229,-223,-216,-209,-201,-193,
	-184,-175,-166,-156,-145,-134,-123,-112,-100,-88,-76,-64,-51,-38,-26,-13,
};

/* Same work per record as process_record() minus parse/checks: measure + incremental draw. */
static void synth_record(uint32_t phase)
{
	static uint16_t words[APP_RECORD_SAMPLES] SCOPE_HOT_DATA;
	uint32_t i;

	SCOPE_PROBE(SCOPE_STAGE_SYNTH, 0);
	for (i = 0; i < APP_RECORD_SAMPLES; i++) {
		int16_t code = synth_period[(i + phase) % 125U];   /* -256..256: fits 10-bit signed */
		words[i] = (uint16_t)((uint16_t)code << 6);          /* unsigned shift: no UB */
	}
	stats.records++;
	stats.last_seq = (uint16_t)stats.records;
	SCOPE_PROBE(SCOPE_STAGE_MEASURE, 0);
	measure_record(words, APP_RECORD_SAMPLES, (float)APP_SAMPLE_RATE_HZ, (int)APP_TRIG_HYST_CODES,
		       &stats.meas);
	stats.px_changed = scope_ui_trace_update(&ui, words, APP_RECORD_SAMPLES, APP_PRE_LEN);
	video_lock_poll(stats.records);
#if APP_LOCK_PROBE
	probe_flush();
#endif
}
#endif

int main(void)
{
	const int src_adc = run_src_adc();   /* g_run_mode, patched by run_app.tcl (MODE=) */
	/* HW trigger compares raw codes: shift the level by the zero cal so it sits at the shown level. */
	const float zc = CAL_ZERO_CODES;
	const int32_t trig_raw = APP_TRIG_LEVEL_CODES + (int32_t)(zc + (zc >= 0.0f ? 0.5f : -0.5f));
	const capture_cfg_t cap_cfg = {
		.src_adc = src_adc,
		.afe_gain = cal_ranges[APP_AFE_RANGE].gain_ctl,
		.afe_k1k0 = cal_ranges[APP_AFE_RANGE].k1k0,
		.afe_50ohm = APP_AFE_50OHM,
		.afe_ac_coupled = APP_AFE_AC_COUPLED,
		.lowz_clamp = APP_AFE_LOWZ_CLAMP,
		.pattern = APP_TEST_PATTERN,
		.f_adc_hz = APP_F_ADC_HZ,
		.test_freq_hz = APP_TEST_FREQ_HZ,
		.p2p_codes = APP_TEST_P2P_CODES,
		.offset_codes = APP_TEST_OFFSET_CODES,
		.decim_mode = APP_DECIM_MODE,
		.avg_log2 = APP_AVG_LOG2,
		.decim_factor = APP_DECIM_FACTOR,
		.pre_len = APP_PRE_LEN,
		.post_len = APP_POST_LEN,
		.trig_level_codes = trig_raw,
		.trig_hyst_codes = APP_TRIG_HYST_CODES,
		.trig_auto = APP_TRIG_AUTO,
		.auto_timeout = APP_AUTO_TIMEOUT,
	};
	const scope_ui_cfg_t ui_cfg = {
		.sample_rate_hz = APP_SAMPLE_RATE_HZ,
		.decim_factor = APP_DECIM_FACTOR,
		.time_per_div_ns = APP_TIME_PER_DIV_NS,
		.volts_per_div = CAL_VOLTS_PER_DIV,
		.trig_level_code = trig_raw,
		.src_adc = src_adc,
		.afe_range = APP_AFE_RANGE,
		.afe_label = cal_ranges[APP_AFE_RANGE].label,
		.afe_50ohm = APP_AFE_50OHM,
		.afe_ac = APP_AFE_AC_COUPLED,
		.trig_auto = APP_TRIG_AUTO,
		.src_freq_hz = (float)APP_TEST_FREQ_HZ,
		.src_p2p_codes = APP_TEST_P2P_CODES,
		.trace_thickness = 2,
	};
	gfx_surface_t fb, bg;
	uint64_t t, t_panel, t_report, t_win, t_armed, t_start;
	uint64_t tk_panel, tk_report, tk_win, tk_timeout;
#if APP_ADC_ZERO
	uint64_t tk_zero, t_zero;
#endif
#if !APP_DRAW_ONLY
	static const struct { uint32_t pattern; const char *name; } pat_cycle[] = {
		{ 10U, "sine" }, { 8U, "square" }, { 9U, "triangle" },
	};
	uint64_t tk_pattern, t_pattern;
	uint32_t pat_idx = 0;
#endif
#if APP_DAC_SEQ
	char dac_txt[40];
#endif
	uint32_t cur = 0, win_records = 0, seg_now = 0;
	uint16_t last_seq = 0;
	int have_seq = 0;

	seg(SEG_BOOT);   /* first: boot proof without UART */
#if APP_HOT_IN_LMB
	{   /* crt0 only zeroes .bss: clear the LMB section (.bss.lmb, lscript.ld) before first use */
		extern char __lmb_bss_start[], __lmb_bss_end[];
		memset(__lmb_bss_start, 0, (size_t)(__lmb_bss_end - __lmb_bss_start));
	}
#endif
	INFO("full-datapath self test starting (7-seg %04x), CPU %u Hz", SEG_BOOT, (u32)HW_CPU_HZ);
#if APP_ADC_ZERO
	INFO(APP_NAME ": run mode forced REAL (g_run_mode 0x%08x ignored), AFE range %d (%s), DAC untouched, "
	     "window %u ms", (u32)g_run_mode, APP_AFE_RANGE, CAL_RANGE->label, (u32)APP_ZERO_WINDOW_MS);
	zero_acc_reset(&zacc_win, ZERO_FRAC);
	zero_acc_reset(&zacc_tot, ZERO_FRAC);
	stats.zero_title = ZERO_TITLE;
	memset(zhist, 0, sizeof(zhist));   /* (LMB section is already zeroed above: explicit for clarity) */
	{   /* panel placeholder until the first window ends */
		fmt_t zf = zero_row(0);
		fmt_str(&zf, "collecting ");
		fmt_u32(&zf, APP_ZERO_WINDOW_MS / 1000U, 0);
		fmt_str(&zf, " s window...");
		stats.zero_row[0] = zero_txt[0];
	}
#else
	if (!run_mode_valid())
		WARN("unknown run mode word 0x%08x, using self_test", (u32)g_run_mode);
#endif
	INFO("run mode %s (g_run_mode 0x%08x)", src_adc ? "real (ADC)" : "self_test (test source)",
	     (u32)g_run_mode);
	systime_init();
#if APP_DDR_STRESS
	stress_run();   /* never returns: own framebuffer, own video start */
#endif

	/* Screen: background (graticule) + empty panel, then start scan-out. */
	video_surfaces(&fb, &bg);
	scope_ui_init(&ui, &fb, &bg, &ui_cfg);
	t = systime_now();
	scope_ui_draw_background(&ui);
	scope_ui_panel_update(&ui, &stats);
	video_flush_fb();
	INFO("background + panel drawn in %u ms (fb 0x%08x, bg copy 0x%08x)",
	     systime_ticks_to_ms(systime_now() - t), (u32)DDR_FB_BASE, (u32)DDR_BG_BASE);
	if (video_start() != 0)
		halt(SEG_FAIL_VDMA, "VDMA start failed");
	usleep(100000);
	video_lock_poll(0);   /* first read defines the watchdog's initial state */
	video_print_status("after VDMA start");

#if APP_DRAW_ONLY
	INFO("diagnostics: lock_probe=%u no_fb_writes=%u hot_in_lmb=%u", APP_LOCK_PROBE,
	     APP_NO_FB_WRITES, APP_HOT_IN_LMB);
	INFO("DRAW-ONLY variant: no ad9215_capture / DMA; synthetic sine records at %u/s, phase step %u",
	     APP_DRAW_ONLY_RATE_HZ, APP_DRAW_ONLY_PHASE_STEP);
	(void)cap_cfg; (void)cur; (void)last_seq; (void)have_seq;
#else
#if APP_NO_DRAW
	INFO("NO-DRAW variant: capture -> DDR -> stats only, static screen (no CPU framebuffer writes)");
#endif
	/* Capture + DMA. */
	if (capture_init(&cap_info) != 0)
		halt(SEG_FAIL_CAP, "ad9215_capture not found");
	if (adc_dma_init() != 0)
		halt(SEG_FAIL_CAP, "axi_dma_adc init failed");
	if (capture_quiesce() != 0)
		halt(SEG_FAIL_CAP, "capture did not stop");
	if (capture_configure(&cap_cfg, &cap_info) != 0)
		halt(SEG_FAIL_CAP, "capture config rejected");
	if (src_adc) {
		/* ADC wake + relay settle before ARM (ARM would also wait in hardware: this gives a message). */
		if (capture_adc_wait_ready(APP_ADC_READY_TIMEOUT_MS, APP_AFE_EXTRA_SETTLE_MS) != 0)
			halt(SEG_FAIL_CAP, "ADC / AFE not ready");
		INFO("sample source ADC, range %d (%s full scale = %u mV pp, %u uV/code, uncalibrated), %s, %s",
		     APP_AFE_RANGE, CAL_RANGE->label, (u32)(CAL_RANGE->fs_vpp * 1000.0f + 0.5f),
		     (u32)(CAL_RANGE->volts_per_code * 1e6f + 0.5f), APP_AFE_50OHM ? "50R" : "1M",
		     APP_AFE_AC_COUPLED ? "AC" : "DC");
	} else {
		INFO("sample source: test generator");
	}
	if (acquisition_start(cur) != 0)
		halt(SEG_FAIL_CAP, "DMA arm failed");
#if APP_DAC_SEQ
	if (src_adc)
		(void)dac_seq_init();   /* -1: WARN logged, the scope runs without DAC output */
#endif
	INFO("continuous acquisition started: %u-sample records (%u bytes), buffers 0x%08x / 0x%08x",
	     APP_RECORD_SAMPLES, REC_BYTES(APP_RECORD_SAMPLES), (u32)rec_buf[0], (u32)rec_buf[1]);
#endif

#if APP_LOCK_PROBE
	scope_ui_probe = lock_probe;
#endif
	tk_panel = systime_us_to_ticks(APP_PANEL_PERIOD_MS * 1000U);
	tk_report = systime_us_to_ticks(APP_REPORT_PERIOD_MS * 1000U);
	tk_win = systime_us_to_ticks(APP_RATE_WINDOW_MS * 1000U);
	tk_timeout = systime_us_to_ticks(APP_RECORD_TIMEOUT_US);
	t_start = t_panel = t_report = t_win = t_armed = systime_now();
#if APP_ADC_ZERO
	tk_zero = systime_us_to_ticks(APP_ZERO_WINDOW_MS * 1000U);
	t_zero = t_start;
#endif
#if !APP_DRAW_ONLY
	tk_pattern = systime_us_to_ticks(APP_PATTERN_PERIOD_MS * 1000U);
	t_pattern = t_start;
	stats.src_name = src_adc ? "ADC" : pat_cycle[0].name;   /* APP_TEST_PATTERN (sine) set by capture_configure */
#endif

	for (;;) {
#if APP_DRAW_ONLY
		static uint32_t phase;
		static uint64_t t_next;
		uint64_t tk_rec = APP_DRAW_ONLY_RATE_HZ ?
			systime_us_to_ticks(1000000U / APP_DRAW_ONLY_RATE_HZ) : 0;

		t = systime_now();
		if (t >= t_next) {
			t_next = t + tk_rec;
			synth_record(phase);
			phase = (phase + APP_DRAW_ONLY_PHASE_STEP) % 125U;
			win_records++;
			stats.proc_us = systime_ticks_to_us(systime_now() - t);
			if (seg_now != SEG_RUN_OK)
				seg(seg_now = SEG_RUN_OK);
		}
		(void)t_armed; (void)tk_timeout;
#else
		adc_dma_state_t st = adc_dma_poll();

		t = systime_now();
		if (st == ADC_DMA_DONE) {
			uint32_t bytes = adc_dma_bytes();
			uint32_t done = cur;
			int ok;

			/* Re-arm first: the next record streams in while this one is drawn. */
			cur ^= 1U;
			if (adc_dma_arm(rec_buf[cur], DDR_REC_BUF_BYTES) != 0) {
				stats.err_dma++;
				acquisition_recover(cur, "re-arm failed");
				have_seq = 0;
				t_armed = systime_now();
				continue;
			}
			t_armed = t;
			ok = process_record(done, bytes, &last_seq, &have_seq);
			win_records++;
			stats.proc_us = systime_ticks_to_us(systime_now() - t);
			if (seg_now != (ok ? SEG_RUN_OK : SEG_RUN_ERR)) {
				seg_now = ok ? SEG_RUN_OK : SEG_RUN_ERR;
				seg(seg_now);
			}
		} else if (st == ADC_DMA_ERROR) {
			stats.err_dma++;
			if (log_this_error(stats.err_dma))
				acquisition_recover(cur, "DMA error");
			else if (capture_quiesce() != 0 || acquisition_start(cur) != 0)
				halt(SEG_FAIL_CAP, "acquisition restart failed");
			have_seq = 0;
			seg(seg_now = SEG_RUN_ERR);
			t_armed = systime_now();
		} else if (t - t_armed > tk_timeout) {
			stats.err_timeout++;
			if (log_this_error(stats.err_timeout))
				acquisition_recover(cur, "record timeout");
			else if (capture_quiesce() != 0 || acquisition_start(cur) != 0)
				halt(SEG_FAIL_CAP, "acquisition restart failed");
			have_seq = 0;
			seg(seg_now = SEG_RUN_ERR);
			t_armed = systime_now();
		}
#endif

#if APP_DAC_SEQ
		if (src_adc)
			dac_seq_poll(systime_now());
#endif
#if APP_LOCK_PROBE
		SCOPE_PROBE(SCOPE_STAGE_IDLE, 0);
		probe_flush();
#endif
		video_lock_poll(stats.records);

		/* Housekeeping: pattern cycle, rate window, panel, UART report. */
		t = systime_now();
#if !APP_DRAW_ONLY
		if (!src_adc && APP_PATTERN_CYCLE && t - t_pattern >= tk_pattern) {
			pat_idx = (pat_idx + 1U) % (sizeof(pat_cycle) / sizeof(pat_cycle[0]));
			capture_set_pattern(pat_cycle[pat_idx].pattern);
			stats.src_name = pat_cycle[pat_idx].name;
			INFO("test source -> %s (pattern %u)", pat_cycle[pat_idx].name, pat_cycle[pat_idx].pattern);
			t_pattern = t;
		}
#endif
#if APP_ADC_ZERO
		if (t - t_zero >= tk_zero) {
			zero_window_end(systime_ticks_to_ms(t - t_zero));
			t_zero = t;
		}
#endif
		if (t - t_win >= tk_win) {
			stats.wfm_per_s = (float)win_records * (float)systime_hz() / (float)(t - t_win);
			win_records = 0;
			t_win = t;
		}
		if (t - t_panel >= tk_panel) {
			stats.uptime_s = systime_ticks_to_ms(t - t_start) / 1000U;
#if APP_DAC_SEQ
			if (src_adc) {
				dac_seq_text(dac_txt, sizeof(dac_txt), 0);
				stats.dac_str = dac_txt;
			}
#endif
#if !APP_NO_DRAW && !APP_NO_FB_WRITES
			scope_ui_panel_update(&ui, &stats);
#endif
			t_panel = t;
		}
		if (t - t_report >= tk_report) {
			report();
#if APP_VIDEO_DEBUG
			video_print_status("periodic");   /* ~20 ms sample: vid_out lock under load */
#endif
			t_report = systime_now();
		}
	}
	return 0;
}
