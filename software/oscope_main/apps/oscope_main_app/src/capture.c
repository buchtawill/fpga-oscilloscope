/*
 * capture.c - ad9215_capture register programming (see capture.h).
 * Access: Xil_In32/Out32 at base + offsetof(ad9215_capture_regs_t, REG). The generated struct
 * is __packed__, so it is only used for offsets, never dereferenced (GCC would emit byte
 * accesses on RV32).
 */
#include <stddef.h>
#include "capture.h"
#include "app_config.h"
#include "ad9215_capture_regs.h"   /* GENERATED (PeakRDL), copied in by vitis_common.py */
#include "ddr_map.h"
#include "log.h"
#include "systime.h"
#include "xil_io.h"

#define REG(name)        (HW_CAPTURE_BASE + offsetof(ad9215_capture_regs_t, name))
#define FLD(reg, f, v)   ((((uint32_t)(v)) << AD9215_CAPTURE_REGS__##reg##__##f##_bp) & \
			  AD9215_CAPTURE_REGS__##reg##__##f##_bm)
#define GET(reg, f, x)   (((uint32_t)(x) & AD9215_CAPTURE_REGS__##reg##__##f##_bm) >> \
			  AD9215_CAPTURE_REGS__##reg##__##f##_bp)
#define BM(reg, f)       AD9215_CAPTURE_REGS__##reg##__##f##_bm

#define CODE_TO_Q15(c)   ((int32_t)(c) * 64)   /* 10-bit code sits in word bits [15:6] */
#define TRIG_SRC_LEVEL    0U
#define TRIG_SLOPE_RISE   0U
#define STOP_POLLS        100000U
#define PATTERN_ADC       0U    /* TEST_CTRL.PATTERN_SELECT: ADC passthrough */

static uint32_t ctrl_keep;      /* CTRL bits that stay set (OHSHIT_LOWZ_CLAMP) */

uint32_t capture_phase_inc(uint32_t f_out_hz, uint32_t f_adc_hz)
{
	return (uint32_t)((((uint64_t)f_out_hz << 32) + f_adc_hz / 2U) / f_adc_hz);
}

int capture_init(capture_info_t *info)
{
	uint32_t id = Xil_In32(REG(ID));
	uint32_t params = Xil_In32(REG(PARAMS));

	info->id = id;
	info->depth = 1U << GET(PARAMS, DEPTH_LOG2, params);
	info->phase_inc = 0;
	if (id != AD9215_CAPTURE_REGS__ID__ID_reset) {
		ERROR("ad9215_capture at 0x%08x: ID 0x%08x, expected 0x%08x",
		      (u32)HW_CAPTURE_BASE, id, (u32)AD9215_CAPTURE_REGS__ID__ID_reset);
		return -1;
	}
	INFO("ad9215_capture at 0x%08x: ID 0x%08x, ring depth %u samples, %u records so far",
	     (u32)HW_CAPTURE_BASE, id, info->depth, Xil_In32(REG(REC_COUNT)));
	return 0;
}

int capture_configure(const capture_cfg_t *c, capture_info_t *info)
{
	uint32_t inc;

	if (c->pre_len + c->post_len > info->depth || c->post_len == 0) {
		ERROR("record %u + %u samples does not fit the %u-sample ring",
		      c->pre_len, c->post_len, info->depth);
		return -1;
	}

	if (c->src_adc) {
		/* ADC bring-up: PDWN released (clears the wake timer start), offset-binary strap as built.
		 * The ADC clock (ODDR, B4) runs from reset; there is no output enable. */
		Xil_Out32(REG(ADC_CTRL), FLD(ADC_CTRL, PDWN, 0) | FLD(ADC_CTRL, OFFSET_BIN, APP_ADC_OFFSET_BIN));
		/* AFE: any write restarts the relay settle timer (STATUS.AFE_SETTLING). Not while armed:
		 * capture_quiesce() ran before. */
		Xil_Out32(REG(AFE), FLD(AFE, GAIN, c->afe_gain) | FLD(AFE, ATTEN, c->afe_k1k0) |
				    FLD(AFE, K_50OHM, c->afe_50ohm ? 1U : 0U) |
				    FLD(AFE, K_ACCPL_N, c->afe_ac_coupled ? 0U : 1U));
		ctrl_keep = c->lowz_clamp ? BM(CTRL, OHSHIT_LOWZ_CLAMP) : 0U;
		Xil_Out32(REG(TEST_CTRL), FLD(TEST_CTRL, PATTERN_SELECT, PATTERN_ADC));
		INFO("source: ADC (TEST_CTRL.PATTERN_SELECT 0), AFE gain %u k1k0 0x%x 50ohm %d %s coupling, "
		     "low-Z clamp %d", c->afe_gain, c->afe_k1k0, c->afe_50ohm ? 1 : 0,
		     c->afe_ac_coupled ? "AC" : "DC", c->lowz_clamp ? 1 : 0);
	} else {
		/* Test source (live config, takes effect immediately). */
		inc = capture_phase_inc(c->test_freq_hz, c->f_adc_hz);
		info->phase_inc = inc;
		Xil_Out32(REG(TEST_PHASE_INC), FLD(TEST_PHASE_INC, PHASE_INCREMENT, inc));
		Xil_Out32(REG(TEST_P2P), FLD(TEST_P2P, PEAK_TO_PEAK_CODES, c->p2p_codes));
		Xil_Out32(REG(TEST_DC), FLD(TEST_DC, OFFSET_CODES, (uint32_t)c->offset_codes));
		Xil_Out32(REG(TEST_CTRL), FLD(TEST_CTRL, PATTERN_SELECT, c->pattern));
		INFO("source: test generator, pattern %u, phase_inc %u (f = inc x %u / 2^32), P2P %u codes, "
		     "offset %d", c->pattern, inc, c->f_adc_hz, c->p2p_codes, (int)c->offset_codes);
	}

	/* Acquisition (snapshotted at ARM). */
	Xil_Out32(REG(DECIM), FLD(DECIM, DECIM_MODE, c->decim_mode) |
			      FLD(DECIM, AVG_COUNT_LOG2, c->avg_log2) |
			      FLD(DECIM, DECIM_FACTOR, c->decim_factor));
	Xil_Out32(REG(TRIG_CFG), FLD(TRIG_CFG, SOURCE, TRIG_SRC_LEVEL) |
				 FLD(TRIG_CFG, SLOPE, TRIG_SLOPE_RISE) |
				 FLD(TRIG_CFG, AUTO, c->trig_auto ? 1U : 0U));
	Xil_Out32(REG(TRIG_LEVEL), FLD(TRIG_LEVEL, LEVEL_Q15, (uint32_t)CODE_TO_Q15(c->trig_level_codes)) |
				   FLD(TRIG_LEVEL, HYSTERESIS_Q15, (uint32_t)CODE_TO_Q15(c->trig_hyst_codes)));
	Xil_Out32(REG(PRE_LEN), FLD(PRE_LEN, NUM_SAMPLES, c->pre_len));
	Xil_Out32(REG(POST_LEN), FLD(POST_LEN, NUM_SAMPLES, c->post_len));
	Xil_Out32(REG(HOLDOFF), FLD(HOLDOFF, NUM_SAMPLES, 0));
	Xil_Out32(REG(AUTO_TIMEOUT), FLD(AUTO_TIMEOUT, NUM_SAMPLES, c->auto_timeout));
	Xil_Out32(REG(IRQ_ENABLE), 0);   /* polled */

	INFO("acquisition: decim %s /%u -> %u S/s, pre %u + post %u samples, trigger level "
	     "rising %d codes hyst %u, auto %u (timeout %u samples)",
	     c->decim_mode ? "average" : "sample", c->decim_factor, c->f_adc_hz / c->decim_factor, c->pre_len, c->post_len,
	     (int)c->trig_level_codes, c->trig_hyst_codes, c->trig_auto, c->auto_timeout);
	return 0;
}

void capture_start(int continuous)
{
	Xil_Out32(REG(ERR_STATUS), 0xFFFFFFFFU);    /* W1C sticky errors */
	Xil_Out32(REG(IRQ_STATUS), 0xFFFFFFFFU);    /* W1C flags */
	uint32_t ctrl = ctrl_keep | (continuous ? BM(CTRL, CONTINUOUS) : 0U);

	Xil_Out32(REG(CTRL), ctrl);
	Xil_Out32(REG(CTRL), ctrl | BM(CTRL, ARM));
}

int capture_adc_wait_ready(uint32_t timeout_ms, uint32_t extra_settle_ms)
{
	uint64_t t0 = systime_now(), lim = systime_us_to_ticks(timeout_ms * 1000U);
	uint32_t s;

	for (;;) {
		s = capture_status();
		if ((s & BM(STATUS, ADC_READY)) && !(s & BM(STATUS, AFE_SETTLING)))
			break;
		if (systime_now() - t0 > lim) {
			ERROR("ADC not ready after %u ms: STATUS=0x%02x (adc_ready %u afe_settling %u), "
			      "ERR=0x%02x. Check ADC_CTRL.PDWN / WAKE_CYCLES / SETTLE_CYCLES and the "
			      "ADC (PDWN A4 has a pull-up).", timeout_ms, s, GET(STATUS, ADC_READY, s),
			      GET(STATUS, AFE_SETTLING, s), capture_errors());
			return -1;
		}
	}
	INFO("ADC ready + AFE settled after %u us (+%u ms margin)",
	     systime_ticks_to_us(systime_now() - t0), extra_settle_ms);
	t0 = systime_now();
	lim = systime_us_to_ticks(extra_settle_ms * 1000U);
	while (systime_now() - t0 < lim)
		;
	return 0;
}

void capture_set_pattern(uint32_t pattern)
{
	Xil_Out32(REG(TEST_CTRL), FLD(TEST_CTRL, PATTERN_SELECT, pattern));
}

int capture_busy(void)
{
	return (Xil_In32(REG(STATUS)) & BM(STATUS, BUSY)) ? 1 : 0;
}

int capture_stop(void)
{
	uint32_t i;

	Xil_Out32(REG(CTRL), 0);                    /* CONTINUOUS off */
	Xil_Out32(REG(CTRL), BM(CTRL, ABORT));
	for (i = 0; i < STOP_POLLS; i++)
		if (!capture_busy())
			return 0;
	return 1;
}

uint32_t capture_status(void)   { return Xil_In32(REG(STATUS)); }
uint32_t capture_errors(void)   { return Xil_In32(REG(ERR_STATUS)); }
uint32_t capture_rec_count(void) { return Xil_In32(REG(REC_COUNT)); }

void capture_print_status(const char *when)
{
	uint32_t s = capture_status();

	INFO("[%s] STATUS=0x%02x (acq_state %u adc_ready %u afe_settling %u arm_pending %u busy %u) "
	     "ERR=0x%02x IRQ=0x%02x REC_COUNT=%u",
	     when, s, GET(STATUS, ACQ_STATE, s), GET(STATUS, ADC_READY, s),
	     GET(STATUS, AFE_SETTLING, s), GET(STATUS, ARM_PENDING, s), GET(STATUS, BUSY, s),
	     capture_errors(), Xil_In32(REG(IRQ_STATUS)), capture_rec_count());
}
