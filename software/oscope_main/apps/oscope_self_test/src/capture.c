/*
 * capture.c - ad9215_capture register programming (see capture.h).
 * Access: Xil_In32/Out32 at base + offsetof(ad9215_capture_regs_t, REG). The generated struct
 * is __packed__, so it is only used for offsets, never dereferenced (GCC would emit byte
 * accesses on RV32).
 */
#include <stddef.h>
#include "capture.h"
#include "ad9215_capture_regs.h"   /* GENERATED (PeakRDL), copied in by vitis_common.py */
#include "ddr_map.h"
#include "log.h"
#include "xil_io.h"

#define REG(name)        (HW_CAPTURE_BASE + offsetof(ad9215_capture_regs_t, name))
#define FLD(reg, f, v)   ((((uint32_t)(v)) << AD9215_CAPTURE_REGS__##reg##__##f##_bp) & \
			  AD9215_CAPTURE_REGS__##reg##__##f##_bm)
#define GET(reg, f, x)   (((uint32_t)(x) & AD9215_CAPTURE_REGS__##reg##__##f##_bm) >> \
			  AD9215_CAPTURE_REGS__##reg##__##f##_bp)
#define BM(reg, f)       AD9215_CAPTURE_REGS__##reg##__##f##_bm

#define CODE_TO_Q15(c)   ((int32_t)(c) * 64)   /* 10-bit code sits in word bits [15:6] */
#define DECIM_MODE_SAMPLE 0U
#define TRIG_SRC_LEVEL    0U
#define TRIG_SLOPE_RISE   0U
#define STOP_POLLS        100000U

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

	/* Test source (live config, takes effect immediately). */
	inc = capture_phase_inc(c->test_freq_hz, c->f_adc_hz);
	info->phase_inc = inc;
	Xil_Out32(REG(TEST_PHASE_INC), FLD(TEST_PHASE_INC, PHASE_INCREMENT, inc));
	Xil_Out32(REG(TEST_P2P), FLD(TEST_P2P, PEAK_TO_PEAK_CODES, c->p2p_codes));
	Xil_Out32(REG(TEST_DC), FLD(TEST_DC, OFFSET_CODES, (uint32_t)c->offset_codes));
	Xil_Out32(REG(TEST_CTRL), FLD(TEST_CTRL, PATTERN_SELECT, c->pattern));

	/* Acquisition (snapshotted at ARM). */
	Xil_Out32(REG(DECIM), FLD(DECIM, DECIM_MODE, DECIM_MODE_SAMPLE) |
			      FLD(DECIM, AVG_COUNT_LOG2, 0) |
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

	INFO("test source: pattern %u, phase_inc %u (f = inc x %u / 2^32), P2P %u codes, offset %d",
	     c->pattern, inc, c->f_adc_hz, c->p2p_codes, (int)c->offset_codes);
	INFO("acquisition: decim sample /%u -> %u S/s, pre %u + post %u samples, trigger level "
	     "rising %d codes hyst %u, auto %u (timeout %u samples)",
	     c->decim_factor, c->f_adc_hz / c->decim_factor, c->pre_len, c->post_len,
	     (int)c->trig_level_codes, c->trig_hyst_codes, c->trig_auto, c->auto_timeout);
	return 0;
}

void capture_start(int continuous)
{
	Xil_Out32(REG(ERR_STATUS), 0xFFFFFFFFU);    /* W1C sticky errors */
	Xil_Out32(REG(IRQ_STATUS), 0xFFFFFFFFU);    /* W1C flags */
	Xil_Out32(REG(CTRL), (continuous ? BM(CTRL, CONTINUOUS) : 0U));
	Xil_Out32(REG(CTRL), (continuous ? BM(CTRL, CONTINUOUS) : 0U) | BM(CTRL, ARM));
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
