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

/*
 * Video-output debug GPIO (axi_gpio_vid, inputs only, added 2026-11-29).
 *   CH1 (offset 0x0) = v_axi4s_vid_out status[31:0]: sticky "state reached" bits
 *     [0] idle [1] coarse-align SOF VTG [2] coarse-align SOF FIFO [3..6] fine-align EOL/SOF
 *     [7] fine-align active [8] fine-align LOCK [9..12] lock-maintain EOL/SOF
 *     [13] FIFO pixel error [14] FIFO EOL error [25:16] VTG lag
 *   CH2 (offset 0x8) = [0] locked [1] overflow [2] underflow [3] clk_wiz_vidout locked
 *     [4] VTC/vid_out resetn [5] vtg_ce [6] hsync [7] vsync [8] sof_state [9] active_video
 *     [20:10] FIFO read level
 * Signals are sampled asynchronously from the 148.5 MHz domain (debug only).
 */
#ifdef XPAR_AXI_GPIO_VID_BASEADDR
#define VID_DBG_BASE    XPAR_AXI_GPIO_VID_BASEADDR
#else
#define VID_DBG_BASE    0x40000000U   /* BD address of axi_gpio_vid */
#endif
#define VID_DBG_STATUS  (VID_DBG_BASE + 0x0)
#define VID_DBG_FLAGS   (VID_DBG_BASE + 0x8)
#define VID_DBG_SAMPLES 65536U        /* ~tens of ms of reads: spans > 1 frame (16.7 ms) */

typedef struct {
	u32 status;       /* last CH1 value */
	u32 flags_last;   /* last CH2 value */
	u32 flags_or;     /* OR of all CH2 samples: bit seen high */
	u32 flags_and;    /* AND of all CH2 samples: bit always high */
	u32 fifo_min, fifo_max;
} vid_dbg_t;

/*
 * AXIS stream monitor on VDMA M_AXIS_MM2S -> vid_out (axis_stream_mon, added 2026-11-29).
 * Snapshots of the previous frame, updated at each SOF; read twice, accept when equal.
 *   MON0 CH1 = {line_max[15:0], line_min[15:0]} (beats per line)   CH2 = {lines[15:0], frames[15:0]}
 *   MON1 CH1 = starve cycles (in a line, tvalid = 0)               CH2 = {sof_mid[7:0], bkpres[31:8]}
 * Expected at 1080p: line_min = line_max = 1920, lines = 1080, frames incrementing.
 */
#ifdef XPAR_AXI_GPIO_MON0_BASEADDR
#define MON0_BASE XPAR_AXI_GPIO_MON0_BASEADDR
#else
#define MON0_BASE 0x40010000U
#endif
#ifdef XPAR_AXI_GPIO_MON1_BASEADDR
#define MON1_BASE XPAR_AXI_GPIO_MON1_BASEADDR
#else
#define MON1_BASE 0x40020000U
#endif

/* VDMA MM2S register offsets (PG020) */
#define VDMA_MM2S_DMACR   0x00U
#define VDMA_MM2S_DMASR   0x04U
#define VDMA_PARK_PTR     0x28U
#define VDMA_VERSION      0x2CU
#define VDMA_MM2S_VSIZE   0x50U
#define VDMA_MM2S_HSIZE   0x54U
#define VDMA_MM2S_STRIDE  0x58U
#define VDMA_MM2S_ADDR1   0x5CU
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

/* Sample the debug GPIO many times so pulses (hsync, under/overflow) are seen. */
static void vid_dbg_sample(vid_dbg_t *d)
{
	u32 i, f = 0, lvl;

	d->flags_or = 0;
	d->flags_and = 0xFFFFFFFFU;
	d->fifo_min = 0xFFFFFFFFU;
	d->fifo_max = 0;
	for (i = 0; i < VID_DBG_SAMPLES; i++) {
		f = Xil_In32(VID_DBG_FLAGS);
		d->flags_or |= f;
		d->flags_and &= f;
		lvl = (f >> 10) & 0x7FFU;
		if (lvl < d->fifo_min) d->fifo_min = lvl;
		if (lvl > d->fifo_max) d->fifo_max = lvl;
	}
	d->flags_last = f;
	d->status = Xil_In32(VID_DBG_STATUS);
}

/* Bit state over the sample window: 1 = always high, 0 = always low, T = toggling. */
static char vid_bit(const vid_dbg_t *d, u32 bit)
{
	u32 m = 1U << bit;
	if (d->flags_and & m) return '1';
	if (!(d->flags_or & m)) return '0';
	return 'T';
}

static void vid_dbg_print(const char *when)
{
	vid_dbg_t d;
	u32 s;

	vid_dbg_sample(&d);
	s = d.status;
	INFO("[%s] vid_out locked=%c overflow=%c underflow=%c | clk_wiz_vidout_locked=%c "
	     "vtc_resetn=%c vtg_ce=%c | hsync=%c vsync=%c active=%c sof=%c | fifo_level=%u..%u",
	     when, vid_bit(&d, 0), vid_bit(&d, 1), vid_bit(&d, 2), vid_bit(&d, 3),
	     vid_bit(&d, 4), vid_bit(&d, 5), vid_bit(&d, 6), vid_bit(&d, 7), vid_bit(&d, 9),
	     vid_bit(&d, 8), d.fifo_min, d.fifo_max);
	INFO("[%s] vid_out status=0x%08x reached: idle=%u caln_sof_vtg=%u caln_sof_fifo=%u "
	     "faln=%u%u%u%u faln_active=%u FALN_LOCK=%u laln=%u%u%u%u pix_err=%u eol_err=%u vtg_lag=%u",
	     when, s, s & 1, (s >> 1) & 1, (s >> 2) & 1,
	     (s >> 3) & 1, (s >> 4) & 1, (s >> 5) & 1, (s >> 6) & 1, (s >> 7) & 1, (s >> 8) & 1,
	     (s >> 9) & 1, (s >> 10) & 1, (s >> 11) & 1, (s >> 12) & 1,
	     (s >> 13) & 1, (s >> 14) & 1, (s >> 16) & 0x3FFU);
	if (vid_bit(&d, 3) != '1')
		ERROR("[%s] clk_wiz_vidout not locked: no stable 148.5 MHz pixel clock", when);
	else if (vid_bit(&d, 4) != '1')
		ERROR("[%s] VTC / vid_out held in reset (rst_clk_wiz_0_148M peripheral_aresetn low)", when);
	else if (vid_bit(&d, 0) != '1')
		WARN("[%s] vid_out not (steadily) locked: hsync/vsync are forced low while unlocked", when);
	else if (vid_bit(&d, 6) != 'T' || vid_bit(&d, 7) != 'T')
		WARN("[%s] vid_out locked but hsync/vsync not toggling", when);
	else
		INFO("[%s] video output locked, hsync/vsync toggling", when);
}

/* Read a value that changes asynchronously (once per frame): retry until two reads agree. */
static u32 read_stable(UINTPTR addr)
{
	u32 a, b, i;

	a = Xil_In32(addr);
	for (i = 0; i < 8; i++) {
		b = Xil_In32(addr);
		if (a == b)
			return a;
		a = b;
	}
	return a;
}

/* Debug (1): what the VDMA MM2S channel actually holds after configuration. */
static void vdma_regs_print(void)
{
	UINTPTR b = XPAR_XAXIVDMA_0_BASEADDR;
	u32 cr = Xil_In32(b + VDMA_MM2S_DMACR);
	u32 st = Xil_In32(b + VDMA_MM2S_STRIDE);

	INFO("VDMA MM2S DMACR=0x%08x (RS=%u circular=%u genlock_en=%u genlock_src=%u frmcnt_en=%u "
	     "rd_ptr_num=%u) DMASR=0x%08x PARK=0x%08x VERSION=0x%08x",
	     cr, cr & 1, (cr >> 1) & 1, (cr >> 3) & 1, (cr >> 7) & 1, (cr >> 4) & 1, (cr >> 8) & 0xF,
	     Xil_In32(b + VDMA_MM2S_DMASR), Xil_In32(b + VDMA_PARK_PTR), Xil_In32(b + VDMA_VERSION));
	INFO("VDMA MM2S VSIZE=%u HSIZE=%u STRIDE=%u FRMDLY=%u ADDR1=0x%08x (expect 1080 / %u / %u / 0 / 0x%08x)",
	     Xil_In32(b + VDMA_MM2S_VSIZE), Xil_In32(b + VDMA_MM2S_HSIZE), st & 0xFFFFU, (st >> 24) & 0x1FU,
	     Xil_In32(b + VDMA_MM2S_ADDR1), (u32)STRIDE, (u32)STRIDE, (u32)FB_BASE);
}

/* Debug (2): AXIS stream monitor snapshot of the last complete frame. */
static void stream_mon_print(const char *when)
{
	u32 l  = read_stable(MON0_BASE + 0x0);
	u32 lf = read_stable(MON0_BASE + 0x8);
	u32 sv = read_stable(MON1_BASE + 0x0);
	u32 bp = read_stable(MON1_BASE + 0x8);
	u32 lmin = l & 0xFFFFU, lmax = l >> 16, lines = lf >> 16, frames = lf & 0xFFFFU;

	INFO("[%s] stream: frames=%u lines/frame=%u beats/line min=%u max=%u starve_cycles=%u "
	     "backpressure_cycles~%u sof_mid_line=%u",
	     when, frames, lines, lmin, lmax, sv, (bp & 0xFFFFFFU) << 8, bp >> 24);
	if (frames == 0)
		WARN("[%s] stream: no SOF (tuser) seen on VDMA -> vid_out", when);
	else if (lmin != H_ACTIVE || lmax != H_ACTIVE || lines != V_ACTIVE)
		ERROR("[%s] stream: frame shape %u..%u x %u, expected %u x %u (VDMA config / packing)",
		      when, lmin, lmax, lines, H_ACTIVE, V_ACTIVE);
	else if (sv > 0)
		WARN("[%s] stream: shape OK, but VDMA starved %u cycles/frame (bandwidth/latency)", when, sv);
	else
		INFO("[%s] stream: 1920x1080 frames, no starvation", when);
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

	vid_dbg_print("before VDMA start");   /* expect: clocks/reset ok, not locked */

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
	vdma_regs_print();
	vid_dbg_print("after VDMA start");
	stream_mon_print("after VDMA start");

	/* Every 2 s: video-output status, plus the VDMA status register if it changed. */
	while (1) {
		sleep(2);
		vid_dbg_print("periodic");
		stream_mon_print("periodic");
		sr = Xil_In32(XPAR_XAXIVDMA_0_BASEADDR + XAXIVDMA_TX_OFFSET + XAXIVDMA_SR_OFFSET);
		if (sr != last_sr) {
			WARN("MM2S status changed");
			print_status(sr);
			last_sr = sr;
		}
	}
	return 0;
}
