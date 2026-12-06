/*
 * capture.h - ad9215_capture programming for the self test (test sine, decimation, trigger,
 * record length, continuous mode). Register offsets and fields come from the generated
 * PeakRDL header ad9215_capture_regs.h (copied into src/ at app create time by
 * scripts/vitis_common.py).
 */
#ifndef CAPTURE_H
#define CAPTURE_H

#include <stdint.h>

typedef struct {
	/* sample source (run_src_adc(), MODE=): 1 = ADC passthrough (TEST_CTRL.PATTERN_SELECT = 0, ADC_CTRL / AFE programmed),
	 * 0 = test generator below */
	int      src_adc;
	/* analog front end (ADC source): AFE register fields, see calib.h / analog_front_end.md */
	uint32_t afe_gain;          /* GAIN[1:0]: 1 = x1, 2 = x2 */
	uint32_t afe_k1k0;          /* ATTEN[1:0] = {K1, K0} */
	int      afe_50ohm;         /* K_50OHM: 1 = 50 ohm termination relay closed */
	int      afe_ac_coupled;    /* 1 = AC coupling (K_ACCPL_N = 0) */
	int      lowz_clamp;        /* CTRL.OHSHIT_LOWZ_CLAMP, kept set by capture_start() */
	/* test source (pattern 8-10 generator) */
	uint32_t pattern;
	uint32_t f_adc_hz;
	uint32_t test_freq_hz;
	uint32_t p2p_codes;
	int32_t  offset_codes;
	/* acquisition */
	uint32_t decim_mode;        /* DECIM.DECIM_MODE: 0 sample, 1 average */
	uint32_t avg_log2;          /* DECIM.AVG_COUNT_LOG2 (average mode) */
	uint32_t decim_factor;      /* sample mode (ignored by HW in average mode) */
	uint32_t pre_len, post_len;
	int32_t  trig_level_codes;
	uint32_t trig_hyst_codes;
	uint32_t trig_auto;
	uint32_t auto_timeout;
} capture_cfg_t;

typedef struct {
	uint32_t id;
	uint32_t depth;             /* ring depth, samples */
	uint32_t phase_inc;         /* programmed TEST_PHASE_INC */
} capture_info_t;

int      capture_init(capture_info_t *info);              /* ID check; 0 = ok */
/* Program everything (does not arm). Returns 0, or -1 if the config does not fit. */
int      capture_configure(const capture_cfg_t *cfg, capture_info_t *info);
/*
 * ADC source only, after capture_configure(): wait for STATUS.ADC_READY and the end of the relay
 * settle timer (AFE_SETTLING), then extra_settle_ms more. 0 = ready, -1 = timeout (error logged
 * with STATUS / ERR_STATUS). Call before capture_start().
 */
int      capture_adc_wait_ready(uint32_t timeout_ms, uint32_t extra_settle_ms);
/* TEST_PHASE_INC = round(f_out * 2^32 / f_adc). */
uint32_t capture_phase_inc(uint32_t f_out_hz, uint32_t f_adc_hz);
/* Clear errors / IRQ flags, then CTRL = CONTINUOUS | ARM (or a single ARM). */
void     capture_start(int continuous);
/* Switch the test source pattern (TEST_CTRL.PATTERN_SELECT, live config: immediate). */
void     capture_set_pattern(uint32_t pattern);
/* Leave continuous mode and abort. Returns 1 if a readout is still busy (needs a DMA drain). */
int      capture_stop(void);
int      capture_busy(void);
uint32_t capture_status(void);      /* STATUS */
uint32_t capture_errors(void);      /* ERR_STATUS */
uint32_t capture_rec_count(void);   /* REC_COUNT */
void     capture_print_status(const char *when);

#endif /* CAPTURE_H */
