/*
 * app_config.h - every tunable of oscope_main_app in one place (no hardware addresses:
 * those are in ddr_map.h / xparameters.h). Pure constants, no Xilinx headers.
 */
#ifndef APP_CONFIG_H
#define APP_CONFIG_H

#include <stdint.h>

/* Build variant: APP_DRAW_ONLY=1 (make run APP=oscope_main_app_draw_only) skips ad9215_capture
 * and the DMA entirely and feeds the drawing path synthetic sine records, to isolate whether the
 * CPU's framebuffer traffic alone breaks the video (vid_out lock). Set via the build options. */
#ifndef APP_DRAW_ONLY
#define APP_DRAW_ONLY 0
#endif
/* APP_NO_DRAW=1 (make run APP=oscope_main_app_no_draw): full capture -> DMA -> DDR -> stats path,
 * but zero CPU framebuffer writes after the initial static screen (VDMA still scans it out):
 * shows whether capture/DMA traffic alone disturbs the video. */
#ifndef APP_NO_DRAW
#define APP_NO_DRAW 0
#endif
#if APP_NO_DRAW && APP_DRAW_ONLY
#error "APP_NO_DRAW and APP_DRAW_ONLY are mutually exclusive"
#endif
/* APP_DDR_STRESS=1 (make run APP=oscope_main_app_ddr_stress): stress.c replaces the app after
 * boot: a grey framebuffer scanned out while the CPU runs one DDR access pattern per phase
 * (bank / stride / read vs write), logging which one makes vid_out lose lock. */
#ifndef APP_DDR_STRESS
#define APP_DDR_STRESS 0
#endif
#if APP_DDR_STRESS && (APP_DRAW_ONLY || APP_NO_DRAW)
#error "APP_DDR_STRESS excludes APP_DRAW_ONLY and APP_NO_DRAW"
#endif
/* APP_ADC_ZERO=1: calibration variants (grounded input; forced REAL mode, AFE range from the variant
 * (APP_AFE_RANGE=4), no DAC sequencer, no test pattern cycle). Every sample of every record goes into a
 * window accumulator (zero_stats.[ch]); one UART line + panel rows per APP_ZERO_WINDOW_MS, plus a cumulative
 * total since start. Exactly one of the two flavours:
 *  APP_ZERO_AVG=1   (make run APP=oscope_adc_zero_avg)  zero level with hardware averaging 2^10 (48.83 kS/s,
 *                   statistics in 1/32-code units)
 *  APP_ZERO_NOISE=1 (make run APP=oscope_adc_noise)     noise floor, raw samples at 50 MS/s, integer codes */
#ifndef APP_ADC_ZERO
#define APP_ADC_ZERO 0
#endif
#ifndef APP_ZERO_AVG
#define APP_ZERO_AVG 0
#endif
#ifndef APP_ZERO_NOISE
#define APP_ZERO_NOISE 0
#endif
#if APP_ADC_ZERO && (APP_DRAW_ONLY || APP_NO_DRAW || APP_DDR_STRESS)
#error "APP_ADC_ZERO excludes APP_DRAW_ONLY, APP_NO_DRAW and APP_DDR_STRESS"
#endif
#if APP_ADC_ZERO && (APP_ZERO_AVG + APP_ZERO_NOISE != 1)
#error "APP_ADC_ZERO needs exactly one of APP_ZERO_AVG / APP_ZERO_NOISE"
#endif
#if !APP_ADC_ZERO && (APP_ZERO_AVG || APP_ZERO_NOISE)
#error "APP_ZERO_AVG / APP_ZERO_NOISE need APP_ADC_ZERO=1"
#endif
#ifndef APP_ZERO_WINDOW_MS
#define APP_ZERO_WINDOW_MS     5000U      /* averaging window of one "zero:" report */
#endif
#if APP_DDR_STRESS
#define APP_NAME               "oscope_main_app_ddr_stress"
#elif APP_DRAW_ONLY
#define APP_NAME               "oscope_main_app_draw_only"
#elif APP_NO_DRAW
#define APP_NAME               "oscope_main_app_no_draw"
#elif APP_ZERO_AVG
#define APP_NAME               "oscope_adc_zero_avg"
#elif APP_ZERO_NOISE
#define APP_NAME               "oscope_adc_noise"
#else
#define APP_NAME               "oscope_main_app"
#endif
/* Draw-only diagnostics (variants oscope_main_app_draw_slow_{probe,nofb,lmb}):
 *  APP_LOCK_PROBE=1    poll vid_out lock (one axi_gpio_vid read) at every stage and after EVERY trace
 *                      column of a record and log where in the record the lock is first lost.
 *                      Instrumentation only; costs ~1 AXI-lite read per column.
 *  APP_NO_FB_WRITES=1  the per-record trace erase/paint (GFX_TRACE_PX2) computes address + colour
 *                      but does not store (no store instruction in that code at all); the initial
 *                      draw is unchanged; no panel updates in the loop.
 *  APP_HOT_IN_LMB=1    per-record hot data (span tables, flag tables, synth buffer, probe word) in
 *                      the 64 KB LMB BRAM (section .bss.lmb, added to lscript.ld by vitis_common.py).
 *                      Default ON for the full app: with these tables in DDR the CPU's load/store mix
 *                      in rasterize() starves the VDMA (HW-proven 2026-12-05, draw_slow_lmb vs _probe).
 *                      Draw-only diagnostic variants keep their explicit setting (default OFF). */
#ifndef APP_LOCK_PROBE
#define APP_LOCK_PROBE 0
#endif
#ifndef APP_NO_FB_WRITES
#define APP_NO_FB_WRITES 0
#endif
#ifndef APP_HOT_IN_LMB
#if APP_DRAW_ONLY || APP_DDR_STRESS
#define APP_HOT_IN_LMB 0
#else
#define APP_HOT_IN_LMB 1
#endif
#endif
#ifndef APP_DRAW_ONLY_RATE_HZ  /* variants override it (e.g. draw_slow: 2U) */
#define APP_DRAW_ONLY_RATE_HZ    100U  /* synthetic records/s (0 = as fast as drawing allows) */
#endif
#define APP_DRAW_ONLY_PHASE_STEP 3U    /* samples the synthetic sine moves per record: keeps the
                                          incremental erase/draw busy like a drifting trace */

/* ---- sample source ----
 * Chosen at run time (runmode.h, 'make run APP=oscope_main_app MODE=<self_test|real>', default
 * self_test). real: TEST_CTRL.PATTERN_SELECT = 0, the AD9215 / analog front end is the source; ADC
 * bring-up + AFE range below apply, volts come from the per-range table in calib.h. self_test: the
 * built-in test generator (pattern cycle, "2 Vpp" = 512 codes, 1 V/div). The draw-only variants
 * have no capture at all and always use the synthetic self_test picture. */

/* ---- analog front end (ADC source only; ranges and V/code: calib.h, derivation:
 * agents/pcb/analog_front_end.md). APP_AFE_RANGE 0 = least sensitive (+-20 V full scale). ---- */
#ifndef APP_AFE_RANGE
#if APP_ADC_ZERO
#define APP_AFE_RANGE          4   /* 2 Vpp full scale (/1 x1), 1 Mohm, DC: see variants.txt */
#else
#define APP_AFE_RANGE          2   /* 10 Vpp full scale (/5 x1), 1.25 V/div */
#endif
#endif
#ifndef APP_AFE_50OHM          /* 1 = 50 ohm termination relay closed (max ~2.5 Vrms, see doc) */
#define APP_AFE_50OHM          0
#endif
#ifndef APP_AFE_AC_COUPLED     /* 1 = AC coupling (K_ACCPL_N = 0) */
#define APP_AFE_AC_COUPLED     0
#endif
#ifndef APP_AFE_LOWZ_CLAMP     /* CTRL.OHSHIT_LOWZ_CLAMP: HW closes the 50 ohm relay on sustained OR */
#define APP_AFE_LOWZ_CLAMP     0
#endif
#define APP_ADC_READY_TIMEOUT_MS 100U   /* ADC wake (8 ms) + relay settle (5.7 ms) must finish by then */
#define APP_AFE_EXTRA_SETTLE_MS  10U    /* margin on top of SETTLE_CYCLES (reed / signal relay bounce) */

/* ---- DAC (AOUT) sequencer, real mode only (dac_seq.[ch]): the dac_awg_demo schedule plays on AOUT
 * while the scope captures AIN (loop AOUT to AIN with a cable). Not built into the draw-only /
 * stress variants. ---- */
#if APP_DRAW_ONLY || APP_DDR_STRESS || APP_ADC_ZERO   /* adc_zero never touches the DAC */
#define APP_DAC_SEQ            0
#else
#define APP_DAC_SEQ            1
#endif

/* ---- clocks ---- */
#define APP_F_ADC_HZ           50000000U  /* clk_wiz_adc CLKOUT1 (system_bd.tcl), nominal */

/* ---- ad9215_capture test source (pattern 10 = table sine) ---- */
#define APP_TEST_PATTERN       10U
#if APP_DRAW_ONLY   /* draw-only diagnostics keep the original 10 kHz / 100 us/div picture */
#define APP_TEST_FREQ_HZ       10000U     /* -> TEST_PHASE_INC = round(f * 2^32 / f_adc) */
#else
#define APP_TEST_FREQ_HZ       1000U      /* 1 kHz: 5 periods on the 5 ms screen (500 us/div) */
#endif
#define APP_TEST_P2P_CODES     512U       /* "2 Vpp" through CAL_VOLTS_PER_CODE */
#define APP_TEST_OFFSET_CODES  0          /* signed */
/* Pattern cycle (full app): sine (10) -> square 50 % (8) -> triangle (9), APP_PATTERN_PERIOD_MS each.
 * TEST_CTRL is live config: the switch takes effect immediately, mid-record (one mixed record). */
#ifndef APP_PATTERN_CYCLE
#if APP_ADC_ZERO
#define APP_PATTERN_CYCLE      0U         /* forced real mode: no test source anyway */
#else
#define APP_PATTERN_CYCLE      1U         /* self_test mode only */
#endif
#endif
#define APP_PATTERN_PERIOD_MS  2000U

/* Video debug prints: 1 = periodic 3-line vid_out status (20 ms GPIO sample) every report period.
 * Default 0 for normal builds; diagnostic variants (draw-only, stress) turn it on. Lock-loss
 * WARN lines from video_lock_poll stay on in every build (rare, and the key symptom). */
/* ADC output format decode (ADC_CTRL.OFFSET_BIN): 0 = two's complement, 1 = offset binary.
 * HW-verified 2026-12-05: the board's AD9215 outputs TWO'S COMPLEMENT (decoding it as offset binary
 * read a steady ~-507 codes with no input); the schematic's MODE strap reading was wrong. */
#ifndef APP_ADC_OFFSET_BIN
#define APP_ADC_OFFSET_BIN 0
#endif

/* Zero cal (real mode): subtract calib.h cal_zero_offset_codes[range] from the trace, the measured volts
 * and the trigger level (main app), and from the reported mean/min/max (calibration apps: shorted input
 * -> ~0). 0 = raw values (to re-measure). */
#ifndef APP_ZERO_APPLY_CAL
#define APP_ZERO_APPLY_CAL 1
#endif

#ifndef APP_VIDEO_DEBUG
#if APP_DRAW_ONLY || APP_DDR_STRESS || APP_NO_DRAW
#define APP_VIDEO_DEBUG 1
#else
#define APP_VIDEO_DEBUG 0
#endif
#endif

/* ---- acquisition ---- */
/* Decimator (ad9215_capture DECIM): mode 0 = sample (last sample of every DECIM_FACTOR), 1 = average of
 * 2^APP_AVG_LOG2 samples (DECIM_FACTOR ignored by HW; kept = 2^log2 so the rate / label math is uniform). */
#define APP_DECIM_MODE_SAMPLE  0U
#define APP_DECIM_MODE_AVG     1U
#define APP_AVG_LOG2           0U         /* only used in average mode */
#if APP_DRAW_ONLY   /* original timebase: 1.25 MS/s, 100 us/div, 1250 samples */
#define APP_DECIM_MODE         APP_DECIM_MODE_SAMPLE
#define APP_DECIM_FACTOR       40U        /* sample mode: 50 MS/s / 40 = 1.25 MS/s */
#define APP_PRE_LEN            625U       /* trigger sample index (screen centre) */
#define APP_POST_LEN           625U       /* includes the trigger sample */
#define APP_AUTO_TIMEOUT       12500U     /* samples: 10 ms at 1.25 MS/s */
#define APP_TIME_PER_DIV_NS    100000U    /* 100 us/div */
#elif APP_ZERO_AVG  /* 50 MS/s / 1024 = 48.828 kS/s; 1250 samples = 25.6 ms = 2.56 ms/div (not 1-2-5, label "2560 us/div") */
#undef  APP_AVG_LOG2
#define APP_AVG_LOG2           10U
#define APP_DECIM_MODE         APP_DECIM_MODE_AVG
#define APP_DECIM_FACTOR       (1U << APP_AVG_LOG2)
#define APP_PRE_LEN            625U
#define APP_POST_LEN           625U
#define APP_AUTO_TIMEOUT       49U        /* samples: ~1 ms at 48.83 kS/s; the trigger is irrelevant here */
#define APP_TIME_PER_DIV_NS    2560000U
#elif APP_ZERO_NOISE   /* raw 50 MS/s, 1250 samples = 25 us = 2.5 us/div */
#define APP_DECIM_MODE         APP_DECIM_MODE_SAMPLE
#define APP_DECIM_FACTOR       1U
#define APP_PRE_LEN            625U
#define APP_POST_LEN           625U
#define APP_AUTO_TIMEOUT       50000U     /* samples: 1 ms at 50 MS/s */
#define APP_TIME_PER_DIV_NS    2500U
#else               /* 500 us/div, 5 ms screen: 250 kS/s, 1250 samples = 1 px/sample (AOUT -> AIN, 100 Hz-10 kHz) */
#define APP_DECIM_MODE         APP_DECIM_MODE_SAMPLE
#define APP_DECIM_FACTOR       200U       /* sample mode: 50 MS/s / 200 = 250 kS/s */
#define APP_PRE_LEN            625U       /* trigger sample index (screen centre) */
#define APP_POST_LEN           625U       /* includes the trigger sample */
#define APP_AUTO_TIMEOUT       12500U     /* samples: 50 ms at 250 kS/s (> one 100 Hz period) */
#define APP_TIME_PER_DIV_NS    500000U    /* 500 us/div */
#endif
#define APP_SAMPLE_RATE_HZ     (APP_F_ADC_HZ / APP_DECIM_FACTOR)
#define APP_RECORD_SAMPLES     (APP_PRE_LEN + APP_POST_LEN)
#define APP_TRIG_LEVEL_CODES   0          /* signed, 0 = mid-scale */
#define APP_TRIG_HYST_CODES    8U
#define APP_TRIG_AUTO          1U         /* force a trigger after APP_AUTO_TIMEOUT samples */

/* ---- display scales ---- */
#define APP_VOLTS_PER_DIV      1.0f       /* test source; ADC source: per range, CAL_VOLTS_PER_DIV */
#define APP_DIVS_X             10U
#define APP_DIVS_Y             8U
#define APP_MINOR_PER_DIV      5U

/* ---- loop timing ---- */
/* DMA completion timeout per record: must exceed the worst-case record time = pre-fill + auto-trigger
 * wait + post, else every untriggered (auto) record times out (HW 2026-12-05: oscope_adc_zero, grounded
 * input, 50 ms auto vs 50 ms timeout -> constant timeouts). Derived: 2x worst case + 20 ms margin. */
#define APP_RECORD_TIMEOUT_US  ((uint32_t)(2ULL * (APP_PRE_LEN + APP_AUTO_TIMEOUT + APP_POST_LEN) * \
				 1000000ULL / APP_SAMPLE_RATE_HZ) + 20000U)
#define APP_PANEL_PERIOD_MS    250U       /* stats panel refresh */
#define APP_REPORT_PERIOD_MS   2000U      /* UART report line */
#define APP_RATE_WINDOW_MS     1000U      /* wfm/s averaging window */

#endif /* APP_CONFIG_H */
