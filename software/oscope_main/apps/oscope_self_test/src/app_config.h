/*
 * app_config.h - every tunable of oscope_self_test in one place (no hardware addresses:
 * those are in ddr_map.h / xparameters.h). Pure constants, no Xilinx headers.
 */
#ifndef APP_CONFIG_H
#define APP_CONFIG_H

/* Build variant: APP_DRAW_ONLY=1 (make run APP=oscope_self_test_draw_only) skips ad9215_capture
 * and the DMA entirely and feeds the drawing path synthetic sine records, to isolate whether the
 * CPU's framebuffer traffic alone breaks the video (vid_out lock). Set via the build options. */
#ifndef APP_DRAW_ONLY
#define APP_DRAW_ONLY 0
#endif
/* APP_NO_DRAW=1 (make run APP=oscope_self_test_no_draw): full capture -> DMA -> DDR -> stats path,
 * but zero CPU framebuffer writes after the initial static screen (VDMA still scans it out):
 * shows whether capture/DMA traffic alone disturbs the video. */
#ifndef APP_NO_DRAW
#define APP_NO_DRAW 0
#endif
#if APP_NO_DRAW && APP_DRAW_ONLY
#error "APP_NO_DRAW and APP_DRAW_ONLY are mutually exclusive"
#endif
/* APP_DDR_STRESS=1 (make run APP=oscope_self_test_ddr_stress): stress.c replaces the app after
 * boot: a grey framebuffer scanned out while the CPU runs one DDR access pattern per phase
 * (bank / stride / read vs write), logging which one makes vid_out lose lock. */
#ifndef APP_DDR_STRESS
#define APP_DDR_STRESS 0
#endif
#if APP_DDR_STRESS && (APP_DRAW_ONLY || APP_NO_DRAW)
#error "APP_DDR_STRESS excludes APP_DRAW_ONLY and APP_NO_DRAW"
#endif
#if APP_DDR_STRESS
#define APP_NAME               "oscope_self_test_ddr_stress"
#elif APP_DRAW_ONLY
#define APP_NAME               "oscope_self_test_draw_only"
#elif APP_NO_DRAW
#define APP_NAME               "oscope_self_test_no_draw"
#else
#define APP_NAME               "oscope_self_test"
#endif
/* Draw-only diagnostics (variants oscope_self_test_draw_slow_{probe,nofb,lmb}):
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

/* ---- clocks ---- */
#define APP_F_ADC_HZ           50000000U  /* clk_wiz_adc CLKOUT1 (system_bd.tcl), nominal */

/* ---- ad9215_capture test source (pattern 10 = table sine) ---- */
#define APP_TEST_PATTERN       10U
#define APP_TEST_FREQ_HZ       10000U     /* -> TEST_PHASE_INC = round(f * 2^32 / f_adc) */
#define APP_TEST_P2P_CODES     512U       /* "2 Vpp" through CAL_VOLTS_PER_CODE */
#define APP_TEST_OFFSET_CODES  0          /* signed */
/* Pattern cycle (full app): sine (10) -> square 50 % (8) -> triangle (9), APP_PATTERN_PERIOD_MS each.
 * TEST_CTRL is live config: the switch takes effect immediately, mid-record (one mixed record). */
#ifndef APP_PATTERN_CYCLE
#define APP_PATTERN_CYCLE      1U
#endif
#define APP_PATTERN_PERIOD_MS  2000U

/* ---- acquisition ---- */
#define APP_DECIM_FACTOR       40U        /* sample mode: 50 MS/s / 40 = 1.25 MS/s */
#define APP_SAMPLE_RATE_HZ     (APP_F_ADC_HZ / APP_DECIM_FACTOR)
#define APP_PRE_LEN            625U       /* trigger sample index (screen centre) */
#define APP_POST_LEN           625U       /* includes the trigger sample */
#define APP_RECORD_SAMPLES     (APP_PRE_LEN + APP_POST_LEN)
#define APP_TRIG_LEVEL_CODES   0          /* signed, 0 = mid-scale */
#define APP_TRIG_HYST_CODES    8U
#define APP_TRIG_AUTO          1U         /* force a trigger after APP_AUTO_TIMEOUT samples */
#define APP_AUTO_TIMEOUT       12500U     /* samples: 10 ms at 1.25 MS/s */

/* ---- display scales ---- */
#define APP_TIME_PER_DIV_NS    100000U    /* 100 us/div */
#define APP_VOLTS_PER_DIV      1.0f
#define APP_DIVS_X             10U
#define APP_DIVS_Y             8U
#define APP_MINOR_PER_DIV      5U

/* ---- loop timing ---- */
#define APP_RECORD_TIMEOUT_US  50000U     /* DMA completion timeout per record */
#define APP_PANEL_PERIOD_MS    250U       /* stats panel refresh */
#define APP_REPORT_PERIOD_MS   2000U      /* UART report line */
#define APP_RATE_WINDOW_MS     1000U      /* wfm/s averaging window */

#endif /* APP_CONFIG_H */
