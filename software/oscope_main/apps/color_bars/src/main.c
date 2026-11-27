/*
 * color_bars - 1080p SMPTE-style colour bars via AXI VDMA (MM2S only)
 *
 * Runs from DDR (default linker script). Framebuffer lives at a fixed DDR
 * address well clear of the program/stack/heap at the start of DDR.
 *
 * Print format: INFO/WARN/ERROR [color_bars::function] message
 */
#include <string.h>
#include "xparameters.h"
#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_cache.h"
#include "xaxivdma.h"
#include "xaxivdma_hw.h"
#include "sleep.h"

#define INFO(fmt, ...)  xil_printf("INFO [color_bars::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define WARN(fmt, ...)  xil_printf("WARN [color_bars::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [color_bars::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

#define FB_BASE        0x81000000U   /* framebuffer, 6,220,800 bytes */
#define H_ACTIVE       1920U
#define V_ACTIVE       1080U
#define BYTES_PP       3U
#define STRIDE         (H_ACTIVE * BYTES_PP)
#define FRAME_BYTES    (STRIDE * V_ACTIVE)
#define NUM_BARS       8U
#define BAR_WIDTH      (H_ACTIVE / NUM_BARS)   /* 240 px */

/* 7-segment status codes (reg0[15:0] = 4 hex digits, bits 15:12 leftmost). The boot code is
 * written before anything else, so the display proves the app started even if UART is dead. */
#define SEVEN_SEG_ADDR  XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define SEG_BOOT        0xC01BU   /* "C01B": color_bars booted / running */
#define SEG_FAIL        0xFA11U   /* "FA11": VDMA setup failed */

/*
 * PIXEL PACKING - the ONLY place that decides the byte order of a pixel.
 * The R/G/B lane order of the board's 24-bit DAC bus is not verified.
 * Default: memory bytes are B,G,R (byte0 = blue, byte1 = green, byte2 = red).
 * Change the three byte assignments below if colours come out swapped.
 */
static inline void put_pixel(u8 *p, u8 r, u8 g, u8 b)
{
	p[0] = b;
	p[1] = g;
	p[2] = r;
}

/* r,g,b for each bar: white, yellow, cyan, green, magenta, red, blue, black */
static const u8 bar_rgb[NUM_BARS][3] = {
	{255, 255, 255}, {255, 255, 0}, {0, 255, 255}, {0, 255, 0},
	{255, 0, 255},   {255, 0, 0},   {0, 0, 255},   {0, 0, 0},
};

static void fill_frame(void)
{
	u8 *fb = (u8 *)FB_BASE;
	u32 bar, x, y;

	/* Build the first line, then replicate it. */
	for (bar = 0; bar < NUM_BARS; bar++) {
		for (x = 0; x < BAR_WIDTH; x++) {
			put_pixel(&fb[(bar * BAR_WIDTH + x) * BYTES_PP],
				  bar_rgb[bar][0], bar_rgb[bar][1], bar_rgb[bar][2]);
		}
	}
	for (y = 1; y < V_ACTIVE; y++)
		memcpy(fb + y * STRIDE, fb, STRIDE);

	/* Make sure DDR (not the write-through cache's view) is what VDMA sees. */
	Xil_DCacheFlushRange((UINTPTR)FB_BASE, FRAME_BYTES);
	INFO("framebuffer filled at 0x%08x, %u bytes", (u32)FB_BASE, (u32)FRAME_BYTES);
}

static void print_status(u32 sr)
{
	INFO("MM2S SR=0x%08x halted=%u idle=%u err_int=%u err_slave=%u err_decode=%u "
	     "err_fsz_less=%u err_lsz_less=%u err_fsz_more=%u",
	     sr,
	     (sr & XAXIVDMA_SR_HALTED_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_IDLE_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_INTERNAL_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_SLAVE_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_DECODE_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_FSZ_LESS_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_LSZ_LESS_MASK) ? 1 : 0,
	     (sr & XAXIVDMA_SR_ERR_FSZ_MORE_MASK) ? 1 : 0);
}

static int start_vdma(XAxiVdma *vdma)
{
	XAxiVdma_Config *cfg;
	XAxiVdma_DmaSetup rd;
	UINTPTR addrs[1];
	int st;

	cfg = XAxiVdma_LookupConfig(XPAR_XAXIVDMA_0_BASEADDR);
	if (cfg == NULL) {
		ERROR("XAxiVdma_LookupConfig failed for base 0x%08x", (u32)XPAR_XAXIVDMA_0_BASEADDR);
		return XST_FAILURE;
	}
	st = XAxiVdma_CfgInitialize(vdma, cfg, cfg->BaseAddress);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_CfgInitialize failed (%d)", st);
		return st;
	}
	INFO("VDMA base 0x%08x hasMm2s=%d hasS2mm=%d sg=%d fstores=%u",
	     (u32)cfg->BaseAddress, cfg->HasMm2S, cfg->HasS2Mm, cfg->HasSG,
	     (u32)cfg->MaxFrameStoreNum);

	memset(&rd, 0, sizeof(rd));
	rd.VertSizeInput = V_ACTIVE;
	rd.HoriSizeInput = STRIDE;       /* bytes per line */
	rd.Stride = STRIDE;              /* bytes between line starts */
	rd.FrameDelay = 0;
	rd.EnableCircularBuf = 1;        /* keep re-reading the frame stores */
	rd.EnableSync = 0;               /* no genlock (no S2MM) */
	rd.PointNum = 0;
	rd.EnableFrameCounter = 0;
	rd.FixedFrameStoreAddr = 0;

	st = XAxiVdma_DmaConfig(vdma, XAXIVDMA_READ, &rd);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaConfig failed (%d)", st);
		return st;
	}
	addrs[0] = FB_BASE;
	st = XAxiVdma_DmaSetBufferAddr(vdma, XAXIVDMA_READ, addrs);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaSetBufferAddr failed (%d)", st);
		return st;
	}
	st = XAxiVdma_DmaStart(vdma, XAXIVDMA_READ);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaStart failed (%d)", st);
		return st;
	}
	INFO("VDMA MM2S started, %ux%u, frame at 0x%08x", H_ACTIVE, V_ACTIVE, (u32)FB_BASE);
	return XST_SUCCESS;
}

int main(void)
{
	XAxiVdma vdma;
	u32 sr, last_sr;

	Xil_Out32(SEVEN_SEG_ADDR, SEG_BOOT);   /* first: boot proof without UART */
	INFO("1080p colour bars starting (7-seg %04x)", SEG_BOOT);

	fill_frame();

	if (start_vdma(&vdma) != XST_SUCCESS) {
		ERROR("VDMA start failed");
		Xil_Out32(SEVEN_SEG_ADDR, SEG_FAIL);
		while (1)
			;
	}

	usleep(100000);
	last_sr = Xil_In32(XPAR_XAXIVDMA_0_BASEADDR + XAXIVDMA_TX_OFFSET + XAXIVDMA_SR_OFFSET);
	print_status(last_sr);
	if (last_sr & (XAXIVDMA_SR_HALTED_MASK | XAXIVDMA_SR_ERR_ALL_MASK))
		WARN("VDMA halted or reporting errors");
	else
		INFO("VDMA running, colour bars should be on the display");

	while (1) {
		sleep(2);
		sr = Xil_In32(XPAR_XAXIVDMA_0_BASEADDR + XAXIVDMA_TX_OFFSET + XAXIVDMA_SR_OFFSET);
		if (sr != last_sr) {
			WARN("MM2S status changed");
			print_status(sr);
			last_sr = sr;
		}
	}
	return 0;
}
