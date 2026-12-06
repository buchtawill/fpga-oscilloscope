/*
 * scope_ui.h - oscilloscope screen: layout, graticule, trace (per-column diff update against a
 * background copy, no double buffering) and the stats panel. Pure C on gfx (host-testable).
 */
#ifndef SCOPE_UI_H
#define SCOPE_UI_H

#include <stdint.h>
#include "gfx.h"
#include "measure.h"
#include "app_config.h"

/*
 * Hot per-record data (span tables, flag tables, synth buffer): SCOPE_HOT_DATA puts a static in
 * the LMB BRAM (section .bss.lmb, zeroed by main) when APP_HOT_IN_LMB, else it is plain .bss (DDR).
 * Empty on the host.
 */
#if APP_HOT_IN_LMB
#define SCOPE_HOT_DATA __attribute__((section(".bss.lmb"), aligned(4)))
#else
#define SCOPE_HOT_DATA
#endif

/*
 * Lock probe (APP_LOCK_PROBE): scope_ui_probe, set by main (NULL on the host), is called at the start
 * of each stage and after every trace column (col = column just finished; panel: rows finished).
 * Each call costs one AXI-lite read in main's hook. SCOPE_PROBE is empty without APP_LOCK_PROBE.
 */
enum { SCOPE_STAGE_SYNTH, SCOPE_STAGE_MEASURE, SCOPE_STAGE_RASTER, SCOPE_STAGE_COLUMN,
       SCOPE_STAGE_PANEL, SCOPE_STAGE_IDLE, SCOPE_STAGE_COUNT };
#if APP_LOCK_PROBE
extern void (*scope_ui_probe)(uint32_t stage, uint32_t col);
#define SCOPE_PROBE(stage, col) \
	do { if (scope_ui_probe) scope_ui_probe((uint32_t)(stage), (uint32_t)(col)); } while (0)
#else
#define SCOPE_PROBE(stage, col) ((void)0)
#endif

/* ---- layout (1920 x 1080) ---- */
#define SCOPE_DIV_PX       125
#define SCOPE_PLOT_X       40                                  /* left frame line */
#define SCOPE_PLOT_Y       40                                  /* top frame line */
#define SCOPE_PLOT_W       ((int)APP_DIVS_X * SCOPE_DIV_PX + 1) /* 1251: both frame lines inside */
#define SCOPE_PLOT_H       ((int)APP_DIVS_Y * SCOPE_DIV_PX + 1) /* 1001 */
#define SCOPE_PANEL_X      1330
#define SCOPE_PANEL_Y      40
#define SCOPE_PANEL_W      570
#define SCOPE_PANEL_H      1001
#define SCOPE_TEXT_SCALE   2
#define SCOPE_PANEL_PAD    12
#define SCOPE_ROW_PITCH    (GFX_FONT_H * SCOPE_TEXT_SCALE + 4)   /* 30 px */
#define SCOPE_PANEL_COLS   ((SCOPE_PANEL_W - 2 * SCOPE_PANEL_PAD) / (GFX_FONT_W * SCOPE_TEXT_SCALE))
#define SCOPE_PANEL_ROWS   ((SCOPE_PANEL_H - 2 * SCOPE_PANEL_PAD) / SCOPE_ROW_PITCH)

/* ---- colours ---- */
#define SCOPE_COL_BG       GFX_RGB(0, 0, 0)
#define SCOPE_COL_GRID     GFX_RGB(90, 90, 90)
#define SCOPE_COL_AXIS     GFX_RGB(120, 120, 120)
#define SCOPE_COL_FRAME    GFX_RGB(160, 160, 160)
#define SCOPE_COL_TRACE    GFX_RGB(255, 0, 0)
#define SCOPE_COL_TRIG     GFX_RGB(255, 160, 0)
#define SCOPE_COL_PANEL    GFX_RGB(14, 18, 26)
#define SCOPE_COL_PBORDER  GFX_RGB(70, 80, 100)
#define SCOPE_COL_HEAD     GFX_RGB(0, 220, 220)
#define SCOPE_COL_TEXT     GFX_RGB(230, 230, 230)
#define SCOPE_COL_DIM      GFX_RGB(140, 140, 150)
#define SCOPE_COL_ERR      GFX_RGB(255, 60, 60)
#define SCOPE_COL_OK       GFX_RGB(80, 230, 80)

/* What the screen shows (scales + labels); filled by main from app_config. */
typedef struct {
	uint32_t sample_rate_hz;     /* after decimation */
	uint32_t decim_factor;
	uint32_t time_per_div_ns;
	float    volts_per_div;
	int      trig_level_code;
	int      trig_auto;
	int      src_adc;            /* 1: ADC input (range line), 0: test source (freq / P2P lines) */
	unsigned afe_range;          /* ADC source: range index, label ("+-20 V") and relay settings */
	const char *afe_label;
	int      afe_50ohm, afe_ac;
	float    src_freq_hz;        /* test source setting (label only) */
	uint32_t src_p2p_codes;
	int      trace_thickness;    /* 1 or 2 */
} scope_ui_cfg_t;

/* Zero-level section (oscope_adc_zero_avg / oscope_adc_noise): rows of text replacing MEASUREMENTS; row[0] NULL = off. */
#define SCOPE_ZERO_ROWS 8

/* Numbers for the stats panel; filled by main per update. */
typedef struct {
	float     wfm_per_s;
	uint32_t  records;
	uint16_t  last_seq;
	measure_t meas;
	int16_t   hw_min_code, hw_max_code;     /* record trailer (hardware) */
	uint32_t  err_seq, err_len, err_stats, err_dma, err_timeout;
	uint32_t  auto_trig;
	uint32_t  proc_us;                      /* CPU time per record (last) */
	uint32_t  px_changed;                   /* trace pixels written (last record) */
	uint32_t  uptime_s;
	const char *src_name;                   /* test source shown on the panel (NULL: "sine") */
	const char *dac_str;                    /* "DAC" settings line (NULL: no line) */
	const char *zero_title;                 /* header of that section (NULL: "ZERO LEVEL") */
	const char *zero_row[SCOPE_ZERO_ROWS];  /* zero-level section instead of MEASUREMENTS (NULL: off) */
} scope_stats_t;

typedef struct {
	gfx_surface_t  fb, bg;
	scope_ui_cfg_t cfg;
	int32_t px_per_sample_q16, px_per_code_q16;
	int32_t zero_q16;                 /* CAL_ZERO_CODES * px_per_code_q16 */
	int     cx, cy;                         /* centre (trigger column, 0 V row) */
	/* Span tables (ping-pong; storage: static SCOPE_HOT_DATA arrays in scope_ui.c, so one
	 * scope_ui_t per program). */
	int16_t *old_lo, *old_hi, *new_lo, *new_hi;
	/* Graticule flags per plot column / row (PF_* in scope_ui.c): the plot background is
	 * computed from these instead of being read back from the bg copy in DDR. Same storage. */
	uint8_t *col_flags, *row_flags;
	char    shadow[SCOPE_PANEL_ROWS][SCOPE_PANEL_COLS];
	gfx_color_t shadow_fg[SCOPE_PANEL_ROWS];
} scope_ui_t;

/* fb = what the VDMA shows, bg = background copy (same geometry). */
void scope_ui_init(scope_ui_t *ui, const gfx_surface_t *fb, const gfx_surface_t *bg,
		   const scope_ui_cfg_t *cfg);
/* Clear the screen, draw graticule, markers, labels, empty panel; copy fb to bg. */
void scope_ui_draw_background(scope_ui_t *ui);
/*
 * Replace the trace with n words (trigger sample at trig_index, drawn at the centre column).
 * Only pixels that change are written. Returns the number of pixels written.
 */
uint32_t scope_ui_trace_update(scope_ui_t *ui, const uint16_t *words, uint32_t n,
			       uint32_t trig_index);
/* Test hook: the plot background colour at absolute screen (x, y) inside the plot rectangle. */
gfx_color_t scope_ui_plot_bg_px(const scope_ui_t *ui, int x, int y);
/* Redraw the panel text; only changed character cells are written. */
void scope_ui_panel_update(scope_ui_t *ui, const scope_stats_t *st);

#endif /* SCOPE_UI_H */
