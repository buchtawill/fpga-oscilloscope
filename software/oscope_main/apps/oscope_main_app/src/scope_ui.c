/*
 * scope_ui.c - oscilloscope screen (see scope_ui.h and agents/sw/oscope_main_app.md).
 */
#include <string.h>
#include "scope_ui.h"
#include "calib.h"
#include "fmt.h"
#include "record.h"

#define SPAN_EMPTY_LO  INT16_MAX
#define SPAN_EMPTY_HI  INT16_MIN

/* Storage of the hot tables (one instance; see SCOPE_HOT_DATA): spans a lo/hi, b lo/hi. */
static int16_t hot_span[4][SCOPE_PLOT_W] SCOPE_HOT_DATA;
static uint8_t hot_col_flags[SCOPE_PLOT_W] SCOPE_HOT_DATA;
static uint8_t hot_row_flags[SCOPE_PLOT_H] SCOPE_HOT_DATA;

#if APP_LOCK_PROBE
void (*scope_ui_probe)(uint32_t stage, uint32_t col);
#endif

static inline int imin(int a, int b) { return a < b ? a : b; }
static inline int imax(int a, int b) { return a > b ? a : b; }

/* Per-column / per-row graticule flags, relative to the plot origin. */
#define PF_EDGE  0x01   /* v == 0 or v == L-1 (frame line) */
#define PF_M2    0x02   /* v % 2 == 0 */
#define PF_M5    0x04
#define PF_M25   0x08   /* minor tick position */
#define PF_M125  0x10   /* major division */

static void make_flags(uint8_t *f, int len)
{
	int v;

	for (v = 0; v < len; v++) {   /* init only: division is fine here */
		uint8_t b = 0;
		if (v == 0 || v == len - 1) b |= PF_EDGE;
		if (v % 2 == 0)   b |= PF_M2;
		if (v % 5 == 0)   b |= PF_M5;
		if (v % 25 == 0)  b |= PF_M25;
		if (v % 125 == 0) b |= PF_M125;
		f[v] = b;
	}
}

/* ------------------------------------------------------------------ setup */

void scope_ui_init(scope_ui_t *ui, const gfx_surface_t *fb, const gfx_surface_t *bg,
		   const scope_ui_cfg_t *cfg)
{
	float samples_per_screen, pps, ppc;
	int i;

	ui->fb = *fb;
	ui->bg = *bg;
	ui->cfg = *cfg;
	ui->cx = SCOPE_PLOT_X + (SCOPE_PLOT_W - 1) / 2;
	ui->cy = SCOPE_PLOT_Y + (SCOPE_PLOT_H - 1) / 2;

	/* x: one screen = DIVS_X * time/div; y: px per code = (px/div) / (V/div) * (V/code). */
	samples_per_screen = (float)APP_DIVS_X * (float)cfg->time_per_div_ns * 1e-9f *
			     (float)cfg->sample_rate_hz;
	pps = samples_per_screen > 0.0f ? (float)(SCOPE_PLOT_W - 1) / samples_per_screen : 1.0f;
	ppc = (float)SCOPE_DIV_PX / cfg->volts_per_div * CAL_VOLTS_PER_CODE;
	ui->px_per_sample_q16 = (int32_t)(pps * 65536.0f + 0.5f);
	ui->px_per_code_q16 = (int32_t)(ppc * 65536.0f + 0.5f);
	ui->zero_q16 = (int32_t)(CAL_ZERO_CODES * (float)ui->px_per_code_q16);   /* zero cal, raw codes -> px */

	ui->col_flags = hot_col_flags;
	ui->row_flags = hot_row_flags;
	make_flags(ui->col_flags, SCOPE_PLOT_W);
	make_flags(ui->row_flags, SCOPE_PLOT_H);

	ui->old_lo = hot_span[0];
	ui->old_hi = hot_span[1];
	ui->new_lo = hot_span[2];
	ui->new_hi = hot_span[3];
	for (i = 0; i < SCOPE_PLOT_W; i++) {
		ui->old_lo[i] = SPAN_EMPTY_LO;
		ui->old_hi[i] = SPAN_EMPTY_HI;
	}
	memset(ui->shadow, ' ', sizeof(ui->shadow));
	for (i = 0; i < SCOPE_PANEL_ROWS; i++)
		ui->shadow_fg[i] = SCOPE_COL_TEXT;
}

/* ------------------------------------------------------------- background */

static int code_to_y(const scope_ui_t *ui, int code)
{
	int32_t dy = (int32_t)code * ui->px_per_code_q16 - ui->zero_q16;   /* |code| <= 2^15, q16 < 2^17 */
	return ui->cy - (int)((dy + (dy >= 0 ? 32768 : -32768)) / 65536);
}

/* Dotted line: one dot every `step` px. */
static void dotted_hline(const gfx_surface_t *s, int x0, int x1, int y, int step, gfx_color_t c)
{
	int x;
	for (x = x0; x <= x1; x += step)
		gfx_pixel(s, x, y, c);
}

static void dotted_vline(const gfx_surface_t *s, int x, int y0, int y1, int step, gfx_color_t c)
{
	int y;
	for (y = y0; y <= y1; y += step)
		gfx_pixel(s, x, y, c);
}

static void draw_graticule(const scope_ui_t *ui)
{
	const gfx_surface_t *s = &ui->fb;
	const int x0 = SCOPE_PLOT_X, y0 = SCOPE_PLOT_Y;
	const int x1 = x0 + SCOPE_PLOT_W - 1, y1 = y0 + SCOPE_PLOT_H - 1;
	const int minor = SCOPE_DIV_PX / (int)APP_MINOR_PER_DIV;   /* 25 px */
	int i, p;

	/* Major grid: dotted lines every division (dot every 5 px). */
	for (i = 1; i < (int)APP_DIVS_X; i++)
		dotted_vline(s, x0 + i * SCOPE_DIV_PX, y0, y1, 5, SCOPE_COL_GRID);
	for (i = 1; i < (int)APP_DIVS_Y; i++)
		dotted_hline(s, x0, x1, y0 + i * SCOPE_DIV_PX, 5, SCOPE_COL_GRID);

	/* Centre axes: denser dots + minor ticks (5 per division). */
	dotted_vline(s, ui->cx, y0, y1, 2, SCOPE_COL_AXIS);
	dotted_hline(s, x0, x1, ui->cy, 2, SCOPE_COL_AXIS);
	for (p = x0; p <= x1; p += minor) {
		int len = ((p - x0) % SCOPE_DIV_PX == 0) ? 7 : 4;
		gfx_vline(s, p, ui->cy - len, ui->cy + len, SCOPE_COL_AXIS);
	}
	for (p = y0; p <= y1; p += minor) {
		int len = ((p - y0) % SCOPE_DIV_PX == 0) ? 7 : 4;
		gfx_hline(s, ui->cx - len, ui->cx + len, p, SCOPE_COL_AXIS);
	}

	/* Frame with inward ticks (minor 6 px, major 12 px). */
	gfx_rect(s, x0, y0, SCOPE_PLOT_W, SCOPE_PLOT_H, SCOPE_COL_FRAME);
	gfx_rect(s, x0 - 1, y0 - 1, SCOPE_PLOT_W + 2, SCOPE_PLOT_H + 2, SCOPE_COL_FRAME);
	for (p = x0 + minor; p < x1; p += minor) {
		int len = ((p - x0) % SCOPE_DIV_PX == 0) ? 12 : 6;
		gfx_vline(s, p, y0, y0 + len, SCOPE_COL_FRAME);
		gfx_vline(s, p, y1 - len, y1, SCOPE_COL_FRAME);
	}
	for (p = y0 + minor; p < y1; p += minor) {
		int len = ((p - y0) % SCOPE_DIV_PX == 0) ? 12 : 6;
		gfx_hline(s, x0, x0 + len, p, SCOPE_COL_FRAME);
		gfx_hline(s, x1 - len, x1, p, SCOPE_COL_FRAME);
	}
}

/*
 * What draw_graticule() leaves at plot-relative (X, Y); later draws win: frame > axes > grid >
 * background. Must stay in sync with draw_graticule() (host_sim checks every pixel). Only table
 * lookups and compares, no division.
 */
static inline gfx_color_t plot_color(const scope_ui_t *ui, int X, int Y)
{
	const unsigned cf = ui->col_flags[X], rf = ui->row_flags[Y];
	const int cX = ui->cx - SCOPE_PLOT_X, cY = ui->cy - SCOPE_PLOT_Y;
	const int dx = X > cX ? X - cX : cX - X, dy = Y > cY ? Y - cY : cY - Y;

	/* Frame: the border lines and the inward ticks (12 px major, 6 px minor). */
	if ((cf | rf) & PF_EDGE)
		return SCOPE_COL_FRAME;
	if (cf & PF_M25) {
		int lf = (cf & PF_M125) ? 12 : 6;
		if (Y <= lf || Y >= SCOPE_PLOT_H - 1 - lf)
			return SCOPE_COL_FRAME;
	}
	if (rf & PF_M25) {
		int lf = (rf & PF_M125) ? 12 : 6;
		if (X <= lf || X >= SCOPE_PLOT_W - 1 - lf)
			return SCOPE_COL_FRAME;
	}
	/* Centre axes: dots every 2 px plus ticks (7 px major, 4 px minor). */
	if ((X == cX && (rf & PF_M2)) || (Y == cY && (cf & PF_M2)) ||
	    ((cf & PF_M25) && dy <= ((cf & PF_M125) ? 7 : 4)) ||
	    ((rf & PF_M25) && dx <= ((rf & PF_M125) ? 7 : 4)))
		return SCOPE_COL_AXIS;
	/* Major grid: dots every 5 px on the division lines. */
	if (((cf & PF_M125) && (rf & PF_M5)) || ((rf & PF_M125) && (cf & PF_M5)))
		return SCOPE_COL_GRID;
	return SCOPE_COL_BG;
}

gfx_color_t scope_ui_plot_bg_px(const scope_ui_t *ui, int x, int y)
{
	return plot_color(ui, x - SCOPE_PLOT_X, y - SCOPE_PLOT_Y);
}

/* Markers outside the plot (the trace never touches them). */
static void draw_markers(const scope_ui_t *ui)
{
	const gfx_surface_t *s = &ui->fb;
	const int x1 = SCOPE_PLOT_X + SCOPE_PLOT_W - 1;
	const int ty = code_to_y(ui, ui->cfg.trig_level_code);
	int i;

	/* Trigger position: down-pointing triangle above the frame at the trigger column. */
	for (i = 0; i < 9; i++)
		gfx_hline(s, ui->cx - (8 - i), ui->cx + (8 - i), SCOPE_PLOT_Y - 20 + i, SCOPE_COL_TRIG);
	/* Trigger level: left-pointing triangle right of the frame. */
	for (i = 0; i < 9; i++)
		gfx_vline(s, x1 + 4 + i, ty - i, ty + i, SCOPE_COL_TRIG);
	/* Channel ground (0 V): right-pointing triangle left of the frame, trace colour. */
	for (i = 0; i < 9; i++)
		gfx_vline(s, SCOPE_PLOT_X - 4 - i, ui->cy - i, ui->cy + i, SCOPE_COL_TRACE);
}

static void fmt_time_per_div(fmt_t *f, uint32_t ns)
{
	if (ns >= 1000000U && ns % 1000000U == 0) {
		fmt_u32(f, ns / 1000000U, 0);
		fmt_str(f, " ms/div");
	} else if (ns >= 1000U && ns % 1000U == 0) {
		fmt_u32(f, ns / 1000U, 0);
		fmt_str(f, " \xB5s/div");
	} else {
		fmt_u32(f, ns, 0);
		fmt_str(f, " ns/div");
	}
}

static void draw_bottom_labels(const scope_ui_t *ui)
{
	char buf[96];
	fmt_t f;
	int x = SCOPE_PLOT_X, y = SCOPE_PLOT_Y + SCOPE_PLOT_H + 6;

	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, "CH1 ");
	fmt_fixed(&f, ui->cfg.volts_per_div, 3, 0);
	fmt_str(&f, " V/div");
	x += gfx_text(&ui->fb, x, y, fmt_cstr(&f), SCOPE_COL_TRACE, GFX_TRANSPARENT, SCOPE_TEXT_SCALE);

	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, "    ");
	fmt_time_per_div(&f, ui->cfg.time_per_div_ns);
	x += gfx_text(&ui->fb, x, y, fmt_cstr(&f), SCOPE_COL_TEXT, GFX_TRANSPARENT, SCOPE_TEXT_SCALE);

	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, "    T: CH1 rise ");
	fmt_fixed(&f, ((float)ui->cfg.trig_level_code - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE, 2, 0);
	fmt_str(&f, " V");
	if (ui->cfg.trig_auto)
		fmt_str(&f, " auto");
	gfx_text(&ui->fb, x, y, fmt_cstr(&f), SCOPE_COL_TRIG, GFX_TRANSPARENT, SCOPE_TEXT_SCALE);
}

void scope_ui_draw_background(scope_ui_t *ui)
{
	gfx_fill_rect(&ui->fb, 0, 0, ui->fb.w, ui->fb.h, SCOPE_COL_BG);
	draw_graticule(ui);
	draw_markers(ui);
	draw_bottom_labels(ui);
	gfx_fill_rect(&ui->fb, SCOPE_PANEL_X, SCOPE_PANEL_Y, SCOPE_PANEL_W, SCOPE_PANEL_H,
		      SCOPE_COL_PANEL);
	gfx_rect(&ui->fb, SCOPE_PANEL_X, SCOPE_PANEL_Y, SCOPE_PANEL_W, SCOPE_PANEL_H,
		 SCOPE_COL_PBORDER);
	/* The bg copy is only a snapshot/test reference now: the trace erase path computes the plot
	 * background (plot_color) and never reads this 6 MB surface in DDR at runtime. */
	gfx_copy_surface(&ui->bg, &ui->fb);
	/* The screen no longer shows a trace or panel text. */
	scope_ui_init(ui, &ui->fb, &ui->bg, &ui->cfg);
}

/* ------------------------------------------------------------------ trace */

static inline void span_add(int16_t *lo, int16_t *hi, int col, int ya, int yb)
{
	if (col < 0 || col >= SCOPE_PLOT_W)
		return;
	if (ya > yb) { int t = ya; ya = yb; yb = t; }
	if (ya < lo[col]) lo[col] = (int16_t)ya;
	if (yb > hi[col]) hi[col] = (int16_t)yb;
}

/* Samples -> one vertical span per plot column (connected polyline). */
static void rasterize(scope_ui_t *ui, const uint16_t *words, uint32_t n, uint32_t trig_index)
{
	int16_t *lo = ui->new_lo, *hi = ui->new_hi;
	const int ytop = SCOPE_PLOT_Y + 1, ybot = SCOPE_PLOT_Y + SCOPE_PLOT_H - 2;  /* inside frame */
	const int xc = ui->cx - SCOPE_PLOT_X;                                       /* column */
	int prev_x = 0, prev_y = 0, c;
	uint32_t k;

	for (c = 0; c < SCOPE_PLOT_W; c++) {
		lo[c] = SPAN_EMPTY_LO;
		hi[c] = SPAN_EMPTY_HI;
	}
	for (k = 0; k < n; k++) {
		int64_t dxq = ((int64_t)k - (int64_t)trig_index) * ui->px_per_sample_q16;
		int x = xc + (int)((dxq + (dxq >= 0 ? 32768 : -32768)) / 65536);
		int y = code_to_y(ui, rec_word_code(words[k]));

		y = imin(imax(y, ytop), ybot);
		if (k == 0 || x == prev_x) {
			span_add(lo, hi, x, k ? prev_y : y, y);
		} else if (x == prev_x + 1) {
			span_add(lo, hi, prev_x, prev_y, y);
			span_add(lo, hi, x, y, y);
		} else if (x > prev_x) {
			/* Fewer samples than columns: interpolate across the gap. */
			int dx = x - prev_x, dy = y - prev_y;
			for (c = 0; c < dx; c++) {
				int ya = prev_y + dy * c / dx;
				int yb = prev_y + dy * (c + 1) / dx;
				span_add(lo, hi, prev_x + c, ya, yb);
			}
		}
		prev_x = x;
		prev_y = y;
	}
	if (ui->cfg.trace_thickness >= 2) {
		/* Grow by one row and merge with the left neighbour (right to left: in place). */
		for (c = SCOPE_PLOT_W - 1; c >= 0; c--) {
			if (c > 0 && lo[c - 1] <= hi[c - 1]) {
				if (lo[c - 1] < lo[c]) lo[c] = lo[c - 1];
				if (hi[c - 1] > hi[c]) hi[c] = hi[c - 1];
			}
			if (lo[c] <= hi[c] && hi[c] < ybot)
				hi[c]++;
		}
	}
}

/* Restore the computed plot background on a vertical span (no DDR reads). */
static void erase_vspan(const scope_ui_t *ui, int x, int y0, int y1)
{
	const int X = x - SCOPE_PLOT_X;
	uint8_t *p;
	int y;

	y0 = imax(y0, SCOPE_PLOT_Y);
	y1 = imin(y1, SCOPE_PLOT_Y + SCOPE_PLOT_H - 1);
	p = gfx_px(&ui->fb, x, y0);
	for (y = y0; y <= y1; y++, p += ui->fb.stride)
		GFX_TRACE_PX2(p, plot_color(ui, X, y - SCOPE_PLOT_Y));
}

/* Restore (computed background) or paint the part of [a0, a1] that lies outside [b0, b1]. */
static uint32_t span_minus(const scope_ui_t *ui, int x, int a0, int a1, int b0, int b1, int paint)
{
	uint32_t px = 0;
	int r0[2], r1[2], i;

	if (a0 > a1)
		return 0;
	if (b0 > b1) {
		r0[0] = a0; r1[0] = a1;
		r0[1] = 1;  r1[1] = 0;
	} else {
		r0[0] = a0;                r1[0] = imin(a1, b0 - 1);
		r0[1] = imax(a0, b1 + 1);  r1[1] = a1;
	}
	for (i = 0; i < 2; i++) {
		if (r0[i] > r1[i])
			continue;
		if (paint)
			gfx_vline_trace(&ui->fb, x, r0[i], r1[i], SCOPE_COL_TRACE);
		else
			erase_vspan(ui, x, r0[i], r1[i]);
		px += (uint32_t)(r1[i] - r0[i] + 1);
	}
	return px;
}

uint32_t scope_ui_trace_update(scope_ui_t *ui, const uint16_t *words, uint32_t n,
			       uint32_t trig_index)
{
	uint32_t px = 0;
	int16_t *t;
	int c;

	SCOPE_PROBE(SCOPE_STAGE_RASTER, 0);
	rasterize(ui, words, n, trig_index);
	for (c = 0; c < SCOPE_PLOT_W; c++) {
		int o0 = ui->old_lo[c], o1 = ui->old_hi[c];
		int n0 = ui->new_lo[c], n1 = ui->new_hi[c];
		int x = SCOPE_PLOT_X + c;

		if (o0 != n0 || o1 != n1) {
			px += span_minus(ui, x, o0, o1, n0, n1, 0);   /* erase old-only pixels */
			px += span_minus(ui, x, n0, n1, o0, o1, 1);   /* paint new-only pixels */
		}
		SCOPE_PROBE(SCOPE_STAGE_COLUMN, c);   /* column c done (also unchanged ones) */
	}
	t = ui->old_lo; ui->old_lo = ui->new_lo; ui->new_lo = t;
	t = ui->old_hi; ui->old_hi = ui->new_hi; ui->new_hi = t;
	return px;
}

/* ------------------------------------------------------------------ panel */

static void panel_line(scope_ui_t *ui, int row, const char *str, gfx_color_t fg)
{
	const int cw = GFX_FONT_W * SCOPE_TEXT_SCALE;
	const int x0 = SCOPE_PANEL_X + SCOPE_PANEL_PAD;
	const int y = SCOPE_PANEL_Y + SCOPE_PANEL_PAD + row * SCOPE_ROW_PITCH;
	int col, full, end = 0;

	if (row < 0 || row >= SCOPE_PANEL_ROWS)
		return;
	full = ui->shadow_fg[row] != fg;
	for (col = 0; col < SCOPE_PANEL_COLS; col++) {
		char ch = ' ';
		if (!end && str[col] != '\0')
			ch = str[col];
		else
			end = 1;
		if (full || ui->shadow[row][col] != ch) {
			gfx_char(&ui->fb, x0 + col * cw, y, (unsigned char)ch, fg, SCOPE_COL_PANEL,
				 SCOPE_TEXT_SCALE);
			ui->shadow[row][col] = ch;
		}
	}
	ui->shadow_fg[row] = fg;
	SCOPE_PROBE(SCOPE_STAGE_PANEL, row + 1);
}

/* "<label padded to 9 columns><value>" */
static void label(fmt_t *f, char *buf, unsigned cap, const char *lbl)
{
	fmt_init(f, buf, cap);
	fmt_str(f, lbl);
	fmt_pad_to(f, 9);
}

static void fmt_freq(fmt_t *f, float hz)
{
	if (hz >= 1e6f) {
		fmt_fixed(f, hz / 1e6f, 4, 0);
		fmt_str(f, " MHz");
	} else if (hz >= 1e3f) {
		fmt_fixed(f, hz / 1e3f, 4, 0);
		fmt_str(f, " kHz");
	} else {
		fmt_fixed(f, hz, 2, 0);
		fmt_str(f, " Hz");
	}
}

static void fmt_time(fmt_t *f, float s)
{
	if (s >= 1e-3f) {
		fmt_fixed(f, s * 1e3f, 3, 0);
		fmt_str(f, " ms");
	} else {
		fmt_fixed(f, s * 1e6f, 2, 0);
		fmt_str(f, " \xB5s");
	}
}

void scope_ui_panel_update(scope_ui_t *ui, const scope_stats_t *st)
{
	const scope_ui_cfg_t *cfg = &ui->cfg;
	const measure_t *m = &st->meas;
	uint32_t errs = st->err_seq + st->err_len + st->err_stats + st->err_dma + st->err_timeout;
	char buf[SCOPE_PANEL_COLS + 8];
	fmt_t f;
	int r = 0;

	SCOPE_PROBE(SCOPE_STAGE_PANEL, 0);
	panel_line(ui, r++, cfg->src_adc ? "FPGA OSCOPE  REAL (ADC)" : "FPGA OSCOPE  SELF TEST", SCOPE_COL_HEAD);
	panel_line(ui, r++, cfg->src_adc ? "ADC>DMA>DDR>CPU>VDMA>VGA" : "sine>DMA>DDR>CPU>VDMA>VGA",
		   SCOPE_COL_DIM);
	panel_line(ui, r++, "", SCOPE_COL_TEXT);   /* blank: clears rows a layout shift left behind */

	panel_line(ui, r++, "SETTINGS", SCOPE_COL_HEAD);
	label(&f, buf, sizeof(buf), "Source");
	if (cfg->src_adc) {
		fmt_str(&f, "ADC (BNC input)");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		if (st->dac_str) {
			label(&f, buf, sizeof(buf), "DAC");
			fmt_str(&f, st->dac_str);
			panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		}
		label(&f, buf, sizeof(buf), "Range");
		fmt_u32(&f, cfg->afe_range, 0);
		fmt_str(&f, ": ");
		fmt_str(&f, cfg->afe_label);
		fmt_str(&f, cfg->afe_50ohm ? ", 50R " : ", 1M ");
		fmt_str(&f, cfg->afe_ac ? "AC" : "DC");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	} else {
		fmt_str(&f, st->src_name ? st->src_name : "sine");
		fmt_char(&f, ' ');
		fmt_freq(&f, cfg->src_freq_hz);
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "");
		fmt_u32(&f, cfg->src_p2p_codes, 0);
		fmt_str(&f, " codes = ");
		fmt_fixed(&f, (float)cfg->src_p2p_codes * CAL_VOLTS_PER_CODE, 2, 0);
		fmt_str(&f, " Vpp");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	}
	label(&f, buf, sizeof(buf), "Scale");
	fmt_fixed(&f, cfg->volts_per_div, 3, 0);
	fmt_str(&f, " V/div");
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Time");
	fmt_time_per_div(&f, cfg->time_per_div_ns);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Rate");
	fmt_fixed(&f, (float)cfg->sample_rate_hz / 1e6f, 3, 0);
	fmt_str(&f, " MS/s (/");
	fmt_u32(&f, cfg->decim_factor, 0);
	fmt_char(&f, ')');
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Trigger");
	fmt_str(&f, "rise ");
	fmt_fixed(&f, ((float)cfg->trig_level_code - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE, 2, 0);
	fmt_str(&f, cfg->trig_auto ? " V auto" : " V norm");
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	panel_line(ui, r++, "", SCOPE_COL_TEXT);   /* blank: clears rows a layout shift left behind */

	if (st->zero_row[0]) {   /* calibration apps: 8 text rows + blank (32 panel rows in all) */
		int i;
		panel_line(ui, r++, st->zero_title ? st->zero_title : "ZERO LEVEL", SCOPE_COL_HEAD);
		for (i = 0; i < SCOPE_ZERO_ROWS && st->zero_row[i]; i++)
			panel_line(ui, r++, st->zero_row[i], i < 4 ? SCOPE_COL_TEXT : SCOPE_COL_DIM);
		panel_line(ui, r++, "", SCOPE_COL_TEXT);   /* blank: clears rows a layout shift left behind */
	} else {
		panel_line(ui, r++, "MEASUREMENTS", SCOPE_COL_HEAD);
		label(&f, buf, sizeof(buf), "Vpp");
		fmt_fixed(&f, m->vpp_v, 3, 0);
		fmt_str(&f, " V");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "Freq");
		if (m->freq_valid)
			fmt_freq(&f, m->freq_hz);
		else
			fmt_str(&f, "---");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "Period");
		if (m->freq_valid)
			fmt_time(&f, m->period_s);
		else
			fmt_str(&f, "---");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "Mean");
		fmt_fixed(&f, m->mean_v, 3, 0);
		fmt_str(&f, " V");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "Min/Max");
		fmt_fixed(&f, m->vmin_v, 3, 0);
		fmt_str(&f, " / ");
		fmt_fixed(&f, m->vmax_v, 3, 0);
		fmt_str(&f, " V");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
		label(&f, buf, sizeof(buf), "HW trl");
		fmt_fixed(&f, ((float)st->hw_min_code - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE, 3, 0);
		fmt_str(&f, " / ");
		fmt_fixed(&f, ((float)st->hw_max_code - CAL_ZERO_CODES) * CAL_VOLTS_PER_CODE, 3, 0);
		fmt_str(&f, " V");
		panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_DIM);
		panel_line(ui, r++, "", SCOPE_COL_TEXT);   /* blank: clears rows a layout shift left behind */
	}
	panel_line(ui, r++, "ACQUISITION", SCOPE_COL_HEAD);
	label(&f, buf, sizeof(buf), "wfm/s");
	fmt_fixed(&f, st->wfm_per_s, 1, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_OK);
	label(&f, buf, sizeof(buf), "Records");
	fmt_u32(&f, st->records, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Seq");
	fmt_u32(&f, st->last_seq, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Errors");
	fmt_u32(&f, errs, 0);
	panel_line(ui, r++, fmt_cstr(&f), errs ? SCOPE_COL_ERR : SCOPE_COL_OK);
	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, " seq ");
	fmt_u32(&f, st->err_seq, 0);
	fmt_str(&f, " len ");
	fmt_u32(&f, st->err_len, 0);
	fmt_str(&f, " chk ");
	fmt_u32(&f, st->err_stats, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_DIM);
	fmt_init(&f, buf, sizeof(buf));
	fmt_str(&f, " dma ");
	fmt_u32(&f, st->err_dma, 0);
	fmt_str(&f, " timeout ");
	fmt_u32(&f, st->err_timeout, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_DIM);
	label(&f, buf, sizeof(buf), "Auto trg");
	fmt_u32(&f, st->auto_trig, 0);
	panel_line(ui, r++, fmt_cstr(&f), st->auto_trig ? SCOPE_COL_TRIG : SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "CPU/rec");
	fmt_fixed(&f, (float)st->proc_us / 1000.0f, 2, 0);
	fmt_str(&f, " ms");
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Px/rec");
	fmt_u32(&f, st->px_changed, 0);
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	label(&f, buf, sizeof(buf), "Uptime");
	fmt_u32(&f, st->uptime_s, 0);
	fmt_str(&f, " s");
	panel_line(ui, r++, fmt_cstr(&f), SCOPE_COL_TEXT);
	while (r < SCOPE_PANEL_ROWS)   /* clear rows below the last line (layout got shorter) */
		panel_line(ui, r++, "", SCOPE_COL_TEXT);
}
