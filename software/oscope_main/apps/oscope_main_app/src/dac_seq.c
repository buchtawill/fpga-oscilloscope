/*
 * dac_seq.c - non-blocking DAC sequencer (see dac_seq.h). Register-level port of dac_awg_demo
 * (same schedule, same 4096-entry tables, VCC reference, 0 V offset, fastest frame rate).
 * No libm: sine via a Taylor series, the log sweep via exp() from a Taylor series (double).
 */
#include <stdint.h>
#include <stddef.h>
#include "xparameters.h"
#include "xil_types.h"
#include "xil_io.h"
#include "app_config.h"
#include "log.h"
#include "systime.h"
#include "fmt.h"
#include "dac_seq.h"

#if APP_DAC_SEQ   /* compiled out of the draw-only / stress variants */
#include "dac_awg_regs.h"           /* generated from fpga/shared_ip/dac_awg/rdl/dac_awg.rdl */

#ifdef XPAR_DAC_AWG_0_BASEADDR
#define DAC_BASE        XPAR_DAC_AWG_0_BASEADDR
#else
#define DAC_BASE        0x44A20000U          /* BD address of dac_awg_0 */
#endif
#define ACLK_HZ         87504375.0           /* dac_awg sample clock (aclk) */

#define DQ_REG(r)       (DAC_BASE + __builtin_offsetof(dac_awg_regs_t, r))
#define DQ_WR(r, v)     Xil_Out32(DQ_REG(r), (u32)(v))
#define DQ_RD(r)        Xil_In32(DQ_REG(r))

#define DAC_ID          0xDAC26301U
#define WT_N            4096
#define WT_PEAK         32767                /* table peak (Q15) */
#define GAIN_FULL       8190                 /* +-2047 codes: +-3.298 V, no clipping */
#define OFFSET_0V       2063                 /* 0 V at AOUT: board-calibrated 2026-12-05 (nominal 2048, +15 codes ~ +24 mV) */
#define SRC_DDS         1
#define FRAME_CYCLES    51                   /* (2*24+1)*HALF_PERIOD 1 + CS_GAP 2 (reset values) */

#define F_START         100.0
#define F_STOP          10000.0
#define FREQ_SWEEP_MS   10000U
#define AMP_SWEEP_MS    5000U
#define SEG_MS          (FREQ_SWEEP_MS + 2U * AMP_SWEEP_MS)   /* per waveform */
#define LN_RATIO        4.605170185988091    /* ln(F_STOP / F_START) = ln(100) */

typedef enum { WAVE_SINE, WAVE_SQUARE, WAVE_TRIANGLE, WAVE_COUNT } wave_t;
static const char *const WAVE_NAME[WAVE_COUNT] = { "sine", "square", "triangle" };

static const double PI = 3.14159265358979323846;
static double fs;                            /* DAC sample rate, Hz */
static int active;                           /* init found the core */
static int started;
static uint64_t t0;
static int cur_wave = -1, cur_seg = -1;
static u32 last_phase_inc, last_gain;
static double cur_f;
static int cur_amp_pct;
static int16_t sine_tab[WT_N];               /* computed once at init: the reload stays fast */

/* ---------------------------------------------------------------- math (no libm) */
/* sin(x) for any x: reduce to [-pi, pi], then [-pi/2, pi/2], Taylor to x^17 (error < 1e-10) */
static double sin_d(double x)
{
	double x2, term, sum;
	int n;
	while (x > PI)  x -= 2.0 * PI;
	while (x < -PI) x += 2.0 * PI;
	if (x > PI / 2.0)  x = PI - x;
	if (x < -PI / 2.0) x = -PI - x;
	x2 = x * x;
	term = x;
	sum = x;
	for (n = 1; n <= 8; n++) {
		term *= -x2 / ((2.0 * n) * (2.0 * n + 1.0));
		sum += term;
	}
	return sum;
}

/* exp(x) for |x| < ~20: halve until small, Taylor, square back */
static double exp_d(double x)
{
	int k = 0, n;
	double term = 1.0, sum = 1.0;
	while (x > 0.5 || x < -0.5) {
		x *= 0.5;
		k++;
	}
	for (n = 1; n <= 12; n++) {
		term *= x / n;
		sum += term;
	}
	while (k--)
		sum *= sum;
	return sum;
}

/* ---------------------------------------------------------------- DAC core */
static void load_table(wave_t w)
{
	int i;
	DQ_WR(WT_ADDR, 0);
	for (i = 0; i < WT_N; i++) {
		int v;
		switch (w) {
		case WAVE_SINE:
			v = sine_tab[i];
			break;
		case WAVE_SQUARE:
			v = (i < WT_N / 2) ? WT_PEAK : -WT_PEAK;
			break;
		default:  /* triangle: -peak at 0, +peak at N/2 */
			v = (i < WT_N / 2) ? (-WT_PEAK + (2 * WT_PEAK * i) / (WT_N / 2))
			                   : ( WT_PEAK - (2 * WT_PEAK * (i - WT_N / 2)) / (WT_N / 2));
			break;
		}
		DQ_WR(WT_DATA, (u32)(v & 0xFFFF));   /* WT_ADDR auto-increments */
	}
}

/* Write PHASE_INC / GAIN only when the value changed. */
static void set_freq(double f)
{
	u32 inc = (u32)(f / fs * 4294967296.0 + 0.5);
	cur_f = f;
	if (inc != last_phase_inc) {
		DQ_WR(PHASE_INC, inc);
		last_phase_inc = inc;
	}
}

static void set_amp(double a)          /* a = 0 .. 1 of full scale */
{
	u32 g;
	if (a < 0.0) a = 0.0;
	if (a > 1.0) a = 1.0;
	g = (u32)(int)(GAIN_FULL * a + 0.5);
	cur_amp_pct = (int)(100.0 * a + 0.5);
	if (g != last_gain) {
		DQ_WR(GAIN, g);
		last_gain = g;
	}
}

static void report_errors(const char *what)
{
	u32 irq = DQ_RD(IRQ_STATUS), cnt = DQ_RD(ERR_COUNT);
	if (irq & (DAC_AWG_REGS__IRQ_STATUS__OVERRUN_bm | DAC_AWG_REGS__IRQ_STATUS__CLIP_bm))
		WARN("%s: IRQ_STATUS 0x%x (overrun %d, clip %d), ERR_COUNT 0x%08x", what, irq,
		     (int)((irq >> DAC_AWG_REGS__IRQ_STATUS__OVERRUN_bp) & 1),
		     (int)((irq >> DAC_AWG_REGS__IRQ_STATUS__CLIP_bp) & 1), cnt);
	DQ_WR(IRQ_STATUS, 0xFFFFFFFFU);
}

int dac_seq_init(void)
{
	u32 id = DQ_RD(ID), rate;
	int i;

	if (id != DAC_ID) {
		WARN("dac_awg ID 0x%08x at 0x%08x, expected 0x%08x: no DAC output", id, DAC_BASE, DAC_ID);
		return -1;
	}
	for (i = 0; i < WT_N; i++)
		sine_tab[i] = (int16_t)(WT_PEAK * sin_d(2.0 * PI * i / WT_N) + (i < WT_N / 2 ? 0.5 : -0.5));
	DQ_WR(CTRL, 0);
	DQ_WR(DAC_CFG, DAC_AWG_REGS__DAC_CFG__REF_VCC_bm);   /* VCC reference: +-3.3 V (reset default) */
	DQ_WR(OFFSET, OFFSET_0V);
	rate = (u32)(4294967296.0 / FRAME_CYCLES);            /* fastest rate without overrun */
	DQ_WR(RATE_INC, rate);
	fs = ACLK_HZ * rate / 4294967296.0;
	DQ_WR(PHASE_OFFSET, 0);
	DQ_WR(BURST_COUNT, 0);
	DQ_WR(IRQ_STATUS, 0xFFFFFFFFU);
	INFO("dac_awg at 0x%08x, wavetable 2^%d, fs %d S/s, status 0x%08x", DAC_BASE,
	     (int)DQ_RD(PARAMS), (int)(fs + 0.5), DQ_RD(STATUS));
	active = 1;
	return 0;
}

void dac_seq_poll(uint64_t now)
{
	uint32_t e, w, in, seg;
	double f, a;

	if (!active)
		return;
	if (!started) {
		started = 1;
		t0 = now;
	}
	e = systime_ticks_to_ms(now - t0);
	w = (e / SEG_MS) % WAVE_COUNT;
	in = e % SEG_MS;
	seg = in < FREQ_SWEEP_MS ? 0U : in < FREQ_SWEEP_MS + AMP_SWEEP_MS ? 1U : 2U;

	if ((int)w != cur_wave) {
		if (cur_wave >= 0) {   /* previous waveform finished */
			DQ_WR(CTRL, SRC_DDS << DAC_AWG_REGS__CTRL__SOURCE_bp);   /* 0 V while reloading */
			report_errors(WAVE_NAME[cur_wave]);
			INFO("%s: frames sent %d, last frame 0x%04x", WAVE_NAME[cur_wave],
			     (int)DQ_RD(FRAME_COUNT), DQ_RD(LAST_FRAME));
		}
		DQ_WR(CTRL, SRC_DDS << DAC_AWG_REGS__CTRL__SOURCE_bp);
		set_amp(0.0);
		load_table((wave_t)w);
		set_freq(F_START);
		DQ_WR(CTRL, (SRC_DDS << DAC_AWG_REGS__CTRL__SOURCE_bp) | DAC_AWG_REGS__CTRL__ENABLE_bm);
		cur_wave = (int)w;
		cur_seg = -1;
	}
	if ((int)seg != cur_seg) {
		cur_seg = (int)seg;
		if (seg == 0U)
			INFO("loop %d: %s, frequency sweep %d -> %d Hz (log, 10 s)", (int)(e / (SEG_MS * WAVE_COUNT)) + 1,
			     WAVE_NAME[w], (int)F_START, (int)F_STOP);
		else
			INFO("loop %d: %s, amplitude sweep 0 -> 100 %% at %d kHz (5 s)",
			     (int)(e / (SEG_MS * WAVE_COUNT)) + 1, WAVE_NAME[w], seg == 1U ? 1 : 100);
	}

	if (seg == 0U) {
		f = F_START * exp_d(LN_RATIO * in / FREQ_SWEEP_MS);
		a = 1.0;
	} else {
		f = seg == 1U ? F_START : F_STOP;
		a = (double)(in - FREQ_SWEEP_MS - (seg - 1U) * AMP_SWEEP_MS) / AMP_SWEEP_MS;
	}
	set_freq(f);
	set_amp(a);
}

void dac_seq_text(char *buf, unsigned cap, int compact)
{
	fmt_t f;

	fmt_init(&f, buf, cap);
	if (!active || cur_wave < 0) {
		fmt_str(&f, active ? "starting" : "off (core not found)");
		return;
	}
	fmt_str(&f, WAVE_NAME[cur_wave]);
	fmt_char(&f, compact ? '/' : ' ');
	fmt_fixed(&f, (float)(cur_f / 1e3), 1, 0);
	fmt_str(&f, compact ? "kHz/" : " kHz ");
	fmt_u32(&f, (uint32_t)cur_amp_pct, 0);
	fmt_char(&f, '%');
}

#endif /* APP_DAC_SEQ */
