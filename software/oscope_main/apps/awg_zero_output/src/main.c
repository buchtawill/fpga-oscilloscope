/*
 * awg_zero_output - static 0 V output + trim helper for the AOUT BNC (dac_awg core, no waveform).
 *
 * Calibration of the LTC2630 output offset / gain with a multimeter on AOUT (BNC, unloaded, DMM
 * in DC volts). The core is left disabled (CTRL.ENABLE = 0): it then holds the idle code
 * OFFSET.CODE on the DAC, so the output is a DC level set by one register:
 *     V_aout = 3.3 V * (2 * code / 4096 - 1)      (DAC on the VCC reference, +-3.3 V span)
 *     code 2048 = 0 V nominal, 1 code = 1.611 mV (about 1.6 mV), code 4095 = +3.298 V, code 0 = -3.300 V
 * Runs from DDR (default linker script). No VDMA / video, no ad9215_capture.
 *
 * UART 115200 8N1, single keys (polled, never blocks):
 *   +  -     code +1 / -1          >  <   code +16 / -16
 *   0        code 2048 (nominal 0 V)
 *   z        back to the stored zero code (starts as 2048); Z stores the CURRENT code as the zero code
 *   h  l     +full scale (4095) / -full scale (0), for the gain check
 *   s        print the current state again      ?   help
 * After every change: code, nominal V, and LAST_FRAME / FRAME_COUNT read back from the core
 * (proof the SPI frame went out). Codes are clamped to 0..4095.
 *
 * 7-seg: the current code as 4 hex digits (0800 = 2048 = 0 V, 0FFF = 4095); FA11 = core not found.
 * Print format: INFO/WARN/ERROR [awg_zero_output::function] message
 */
#include <stdint.h>
#include "xparameters.h"
#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xuartlite_l.h"
#include "sleep.h"
#include "dac_awg_regs.h"           /* generated from fpga/shared_ip/dac_awg/rdl/dac_awg.rdl */

#define INFO(fmt, ...)  xil_printf("INFO [awg_zero_output::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define WARN(fmt, ...)  xil_printf("WARN [awg_zero_output::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [awg_zero_output::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

#ifdef XPAR_DAC_AWG_0_BASEADDR
#define DAC_BASE        XPAR_DAC_AWG_0_BASEADDR
#else
#define DAC_BASE        0x44A20000U          /* BD address of dac_awg_0 */
#endif
#define SEVEN_SEG_ADDR  XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define UART_BASE       XPAR_XUARTLITE_0_BASEADDR

#define REG(r)          (DAC_BASE + __builtin_offsetof(dac_awg_regs_t, r))
#define WR(r, v)        Xil_Out32(REG(r), (u32)(v))
#define RD(r)           Xil_In32(REG(r))

#define DAC_ID          0xDAC26301U
#define CODE_MAX        4095
#define CODE_MID        2048                 /* 0 V at AOUT with the VCC reference */
#define CMD_WRITE_UPDATE 0x3U                /* LTC2630 command 0011 */
#define UV_PER_CODE_X2048 3300000            /* uV = (code - 2048) * 3300000 / 2048 */

#define CODE_ZERO_CAL   2063                 /* board-calibrated 0 V (2026-12-05, Agilent 54622 averaging) */
static int code = CODE_ZERO_CAL;             /* current OFFSET.CODE (starts at the calibrated 0 V) */
static int zero_code = CODE_ZERO_CAL;        /* 'z' target: the trimmed 0 V code */

static void seven_seg(u32 v) { Xil_Out32(SEVEN_SEG_ADDR, v & 0xFFFFU); }

/* Nominal output in volts, 4 decimals, integer math (xil_printf has no %f). */
static void print_volts(int c)
{
	int64_t uv = ((int64_t)(c - CODE_MID) * UV_PER_CODE_X2048) / 2048;
	int neg = uv < 0;
	uint32_t u = (uint32_t)((neg ? -uv : uv) + 50) / 100U;   /* units of 0.1 mV, rounded */

	xil_printf("%c%d.%04d V", neg && u ? '-' : '+', (int)(u / 10000U), (int)(u % 10000U));
}

static void print_state(const char *what)
{
	u32 lf = RD(LAST_FRAME), n = RD(FRAME_COUNT);
	int fcode = (int)((lf & DAC_AWG_REGS__LAST_FRAME__CODE_bm) >> DAC_AWG_REGS__LAST_FRAME__CODE_bp);
	u32 fcmd = (lf & DAC_AWG_REGS__LAST_FRAME__CMD_bm) >> DAC_AWG_REGS__LAST_FRAME__CMD_bp;

	xil_printf("INFO [awg_zero_output::%s] code %d (0x%03x) nominal ", what, code, code);
	print_volts(code);
	xil_printf("   LAST_FRAME code %d cmd %x, FRAME_COUNT %d  %s\r\n", fcode, fcmd, (int)n,
		   (fcode == code && fcmd == CMD_WRITE_UPDATE) ? "(sent)" : "(WARN: not the current code)");
	if (RD(IRQ_STATUS) & DAC_AWG_REGS__IRQ_STATUS__CLIP_bm) {
		WARN("CLIP set in IRQ_STATUS");
		WR(IRQ_STATUS, 0xFFFFFFFFU);
	}
}

/* Write OFFSET.CODE (idle code, ENABLE = 0): the core sends a frame when it changes. */
static void set_code(int c, const char *what)
{
	u32 n0 = RD(FRAME_COUNT);
	int i;

	if (c < 0) c = 0;
	if (c > CODE_MAX) c = CODE_MAX;
	if (c == code) {
		print_state(what);
		return;
	}
	code = c;
	WR(OFFSET, code);
	seven_seg((u32)code);
	for (i = 0; i < 100 && RD(FRAME_COUNT) == n0; i++)   /* frame = ~0.6 us: up to 1 ms */
		usleep(10);
	print_state(what);
}

static void help(void)
{
	xil_printf("\r\n"
	    "awg_zero_output: AOUT static DC level = OFFSET.CODE (dac_awg disabled, idle code)\r\n"
	    "  V = 3.3 V * (2 * code / 4096 - 1); 2048 = 0 V nominal; 1 code = 1.611 mV (~1.6 mV)\r\n"
	    "  Measure: DMM (DC V) on the AOUT BNC, unloaded (no cable / scope input).\r\n"
	    "  Offset: with code 2048, read V0; the code that gives ~0 V is zero_code = 2048 - V0 / 1.611 mV.\r\n"
	    "  Gain:   h = code 4095 (+3.2984 V nominal), l = code 0 (-3.3000 V); compare with the DMM.\r\n"
	    "  keys:   + / -  code +-1     > / <  code +-16     0  code 2048     z  stored zero code\r\n"
	    "          Z  store current code as zero code     h / l  +/- full scale     s  state     ?  help\r\n\r\n");
}

static int dac_init(void)
{
	u32 id = RD(ID);

	if (id != DAC_ID) {
		ERROR("dac_awg ID 0x%08x at 0x%08x, expected 0x%08x", id, DAC_BASE, DAC_ID);
		return -1;
	}
	WR(CTRL, 0);                                        /* ENABLE = 0: hold the idle code */
	WR(DAC_CFG, DAC_AWG_REGS__DAC_CFG__REF_VCC_bm);     /* VCC reference: +-3.3 V span */
	WR(OFFSET, code);                                   /* starts at CODE_ZERO_CAL */
	WR(IRQ_STATUS, 0xFFFFFFFFU);
	INFO("dac_awg at 0x%08x, VCC reference, CTRL.ENABLE = 0, OFFSET.CODE %d, status 0x%08x", DAC_BASE,
	     code, RD(STATUS));
	return 0;
}

int main(void)
{
	seven_seg(0xDAC0);
	if (dac_init() != 0) {
		seven_seg(0xFA11);
		return 1;
	}
	seven_seg((u32)code);
	usleep(1000);                                       /* power-up frames (reference, idle code) */
	help();
	print_state("main");
	for (;;) {
		char k;

		if (XUartLite_IsReceiveEmpty(UART_BASE))
			continue;
		k = (char)XUartLite_RecvByte(UART_BASE);
		switch (k) {
		case '+': set_code(code + 1, "+1"); break;
		case '-': set_code(code - 1, "-1"); break;
		case '>': set_code(code + 16, "+16"); break;
		case '<': set_code(code - 16, "-16"); break;
		case '0': set_code(CODE_MID, "mid"); break;
		case 'z': set_code(zero_code, "zero"); break;
		case 'Z':
			zero_code = code;
			INFO("zero code stored: %d (0x%03x), z returns here", zero_code, zero_code);
			break;
		case 'h': set_code(CODE_MAX, "full+"); break;
		case 'l': set_code(0, "full-"); break;
		case 's': print_state("state"); break;
		case '?': help(); break;
		case '\r': case '\n': case ' ': break;
		default: WARN("unknown key '%c' (? = help)", k); break;
		}
	}
	return 0;
}
