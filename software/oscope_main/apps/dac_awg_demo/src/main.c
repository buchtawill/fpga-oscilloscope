/*
 * dac_awg_demo - LTC2630 output (AOUT BNC) demo through the dac_awg core, DDS mode.
 *
 * Loops forever over sine, square, triangle; 20 s per waveform:
 *   0-10 s   frequency sweep 1 kHz -> 100 kHz, logarithmic, full amplitude
 *   10-15 s  amplitude sweep 0 -> full scale at 1 kHz (linear)
 *   15-20 s  amplitude sweep 0 -> full scale at 100 kHz
 * Full scale = +-3.3 V at AOUT unloaded (DAC on its VCC reference, the reset default), half into 50 ohm.
 * Parameters are updated every 1 ms (PHASE_INC / GAIN writes are live and phase-continuous).
 * The CPU only writes registers; the core plays the 4096-entry wavetable at ~1.716 MS/s.
 *
 * Expected limits at 100 kHz (not bugs): ~17 samples per period (steps, no reconstruction
 * filter); the DAC slews 1 V/us (2 V/us at AOUT), so a full-scale 100 kHz square has ~3.3 us
 * edges and a full-scale 100 kHz sine is right at the slew limit.
 *
 * Runs from DDR (default linker script). No libm: sine via a Taylor series, the log sweep via
 * exp() from a Taylor series (both double, FPU).
 * Print format: INFO/WARN/ERROR [dac_awg_demo::function] message
 * 7-seg: DAC0 booted, DAC1 sine, DAC2 square, DAC3 triangle, FA11 core not found
 */
#include <stdint.h>
#include "xparameters.h"
#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xpseudo_asm.h"            /* rdtime() */
#include "dac_awg_regs.h"           /* generated from fpga/shared_ip/dac_awg/rdl/dac_awg.rdl */

#define INFO(fmt, ...)  xil_printf("INFO [dac_awg_demo::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define WARN(fmt, ...)  xil_printf("WARN [dac_awg_demo::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [dac_awg_demo::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

#ifdef XPAR_DAC_AWG_0_BASEADDR
#define DAC_BASE        XPAR_DAC_AWG_0_BASEADDR
#else
#define DAC_BASE        0x44A20000U          /* BD address of dac_awg_0 */
#endif
#define SEVEN_SEG_ADDR  XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define CPU_HZ          XPAR_CPU_CORE_CLOCK_FREQ_HZ   /* time CSR rate = aclk = 87.504375 MHz */
#define ACLK_HZ         87504375.0

#define REG(r)          (DAC_BASE + __builtin_offsetof(dac_awg_regs_t, r))
#define WR(r, v)        Xil_Out32(REG(r), (u32)(v))
#define RD(r)           Xil_In32(REG(r))

#define DAC_ID          0xDAC26301U
#define WT_N            4096
#define WT_PEAK         32767                /* table peak (Q15) */
#define GAIN_FULL       8190                 /* +-2047 codes: +-3.298 V, no clipping */
#define OFFSET_0V       2063                 /* 0 V at AOUT: board-calibrated 2026-12-05 (nominal 2048, +15 codes ~ +24 mV) */
#define SRC_DDS         1
#define FRAME_CYCLES    51                   /* (2*24+1)*HALF_PERIOD 1 + CS_GAP 2 (reset values) */

#define F_START         1000.0
#define F_STOP          100000.0
#define STEP_MS         1U
#define FREQ_SWEEP_MS   10000U
#define AMP_SWEEP_MS    5000U

static const double PI = 3.14159265358979323846;
static double fs;                            /* sample rate, Hz */

static void seven_seg(u32 code) { Xil_Out32(SEVEN_SEG_ADDR, code & 0xFFFFU); }

/* ---------------------------------------------------------------- time */
static u32 t_last_lo, t_hi;
static uint64_t now_ticks(void)
{
	u32 lo = rdtime();
	if (lo < t_last_lo)
		t_hi++;
	t_last_lo = lo;
	return (((uint64_t)t_hi) << 32) | lo;
}
static void wait_until(uint64_t t) { while (now_ticks() < t) ; }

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
typedef enum { WAVE_SINE, WAVE_SQUARE, WAVE_TRIANGLE, WAVE_COUNT } wave_t;
static const char *const WAVE_NAME[WAVE_COUNT] = { "sine", "square", "triangle" };

static void load_table(wave_t w)
{
	int i;
	WR(WT_ADDR, 0);
	for (i = 0; i < WT_N; i++) {
		int v;
		switch (w) {
		case WAVE_SINE:
			v = (int)(WT_PEAK * sin_d(2.0 * PI * i / WT_N) + (i < WT_N / 2 ? 0.5 : -0.5));
			break;
		case WAVE_SQUARE:
			v = (i < WT_N / 2) ? WT_PEAK : -WT_PEAK;
			break;
		default:  /* triangle: -peak at 0, +peak at N/2 */
			v = (i < WT_N / 2) ? (-WT_PEAK + (2 * WT_PEAK * i) / (WT_N / 2))
			                   : ( WT_PEAK - (2 * WT_PEAK * (i - WT_N / 2)) / (WT_N / 2));
			break;
		}
		WR(WT_DATA, (u32)(v & 0xFFFF));   /* WT_ADDR auto-increments */
	}
}

static u32 phase_inc_for(double f)
{
	return (u32)(f / fs * 4294967296.0 + 0.5);
}

static void set_freq(double f) { WR(PHASE_INC, phase_inc_for(f)); }
static void set_amp(double a)          /* a = 0 .. 1 of full scale */
{
	if (a < 0.0) a = 0.0;
	if (a > 1.0) a = 1.0;
	WR(GAIN, (u32)(int)(GAIN_FULL * a + 0.5));
}

static int dac_init(void)
{
	u32 id = RD(ID), rate;
	if (id != DAC_ID) {
		ERROR("dac_awg ID 0x%08x at 0x%08x, expected 0x%08x", id, DAC_BASE, DAC_ID);
		return -1;
	}
	WR(CTRL, 0);
	WR(DAC_CFG, DAC_AWG_REGS__DAC_CFG__REF_VCC_bm);   /* VCC reference: +-3.3 V (reset default) */
	WR(OFFSET, OFFSET_0V);
	rate = (u32)(4294967296.0 / FRAME_CYCLES);         /* fastest rate without overrun */
	WR(RATE_INC, rate);
	fs = ACLK_HZ * rate / 4294967296.0;
	WR(PHASE_OFFSET, 0);
	WR(BURST_COUNT, 0);
	WR(IRQ_STATUS, 0xFFFFFFFFU);
	INFO("dac_awg at 0x%08x, wavetable 2^%d, fs %d S/s, status 0x%08x", DAC_BASE,
	     (int)RD(PARAMS), (int)(fs + 0.5), RD(STATUS));
	return 0;
}

static void report_errors(const char *what)
{
	u32 irq = RD(IRQ_STATUS), cnt = RD(ERR_COUNT);
	if (irq & (DAC_AWG_REGS__IRQ_STATUS__OVERRUN_bm | DAC_AWG_REGS__IRQ_STATUS__CLIP_bm))
		WARN("%s: IRQ_STATUS 0x%x (overrun %d, clip %d), ERR_COUNT 0x%08x", what, irq,
		     (int)((irq >> DAC_AWG_REGS__IRQ_STATUS__OVERRUN_bp) & 1),
		     (int)((irq >> DAC_AWG_REGS__IRQ_STATUS__CLIP_bp) & 1), cnt);
	WR(IRQ_STATUS, 0xFFFFFFFFU);
}

/* ---------------------------------------------------------------- sweeps */
static void freq_sweep(void)
{
	const double ln_ratio = 4.605170185988091;     /* ln(F_STOP / F_START) = ln(100) */
	uint64_t t0 = now_ticks(), step = (uint64_t)CPU_HZ * STEP_MS / 1000U;
	u32 k, n = FREQ_SWEEP_MS / STEP_MS;
	set_amp(1.0);
	for (k = 0; k <= n; k++) {
		double f = F_START * exp_d(ln_ratio * k / n);
		set_freq(f);
		if (k % 1000U == 0)
			INFO("  t %2d s  f %6d Hz  full scale", (int)(k * STEP_MS / 1000U), (int)(f + 0.5));
		wait_until(t0 + (k + 1) * step);
	}
}

static void amp_sweep(double f)
{
	uint64_t t0 = now_ticks(), step = (uint64_t)CPU_HZ * STEP_MS / 1000U;
	u32 k, n = AMP_SWEEP_MS / STEP_MS;
	set_freq(f);
	for (k = 0; k <= n; k++) {
		double a = (double)k / n;
		set_amp(a);
		if (k % 1000U == 0)
			INFO("  f %6d Hz  amplitude %3d %% (+-%4d mV)", (int)(f + 0.5), (int)(100.0 * a + 0.5),
			     (int)(3300.0 * a * GAIN_FULL / 8192.0 + 0.5));
		wait_until(t0 + (k + 1) * step);
	}
}

int main(void)
{
	u32 loop = 0;
	seven_seg(0xDAC0);
	INFO("start: sine / square / triangle, 20 s each: 10 s log sweep 1-100 kHz, 5 s amp 0-100 %% at 1 kHz, 5 s at 100 kHz");
	if (dac_init() != 0) {
		seven_seg(0xFA11);
		return 1;
	}
	for (;;) {
		wave_t w;
		loop++;
		for (w = WAVE_SINE; w < WAVE_COUNT; w++) {
			seven_seg(0xDAC1 + w);
			set_amp(0.0);
			load_table(w);
			set_freq(F_START);
			WR(CTRL, (SRC_DDS << DAC_AWG_REGS__CTRL__SOURCE_bp) | DAC_AWG_REGS__CTRL__ENABLE_bm);
			INFO("loop %d: %s, frequency sweep %d -> %d Hz (log, 10 s)", (int)loop, WAVE_NAME[w],
			     (int)F_START, (int)F_STOP);
			freq_sweep();
			INFO("loop %d: %s, amplitude sweep 0 -> 100 %% at 1 kHz (5 s)", (int)loop, WAVE_NAME[w]);
			amp_sweep(F_START);
			INFO("loop %d: %s, amplitude sweep 0 -> 100 %% at 100 kHz (5 s)", (int)loop, WAVE_NAME[w]);
			amp_sweep(F_STOP);
			WR(CTRL, SRC_DDS << DAC_AWG_REGS__CTRL__SOURCE_bp);   /* back to 0 V while reloading */
			report_errors(WAVE_NAME[w]);
			INFO("frames sent %d, last frame 0x%04x", (int)RD(FRAME_COUNT), RD(LAST_FRAME));
		}
	}
	return 0;
}
