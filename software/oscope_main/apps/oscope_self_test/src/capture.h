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
	/* test source (pattern 8-10 generator) */
	uint32_t pattern;
	uint32_t f_adc_hz;
	uint32_t test_freq_hz;
	uint32_t p2p_codes;
	int32_t  offset_codes;
	/* acquisition */
	uint32_t decim_factor;      /* sample mode */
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
