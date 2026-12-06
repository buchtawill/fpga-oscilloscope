/*
 * video.c - VDMA MM2S start + vid_out status (see video.h).
 */
#include <string.h>
#include "video.h"
#include "ddr_map.h"
#include "log.h"
#include "systime.h"
#include "xil_io.h"
#include "xil_cache.h"
#include "xaxivdma.h"
#include "xaxivdma_hw.h"

/* axi_gpio_vid CH2 (offset 0x8): [0] locked [1] overflow [2] underflow [3] clk_wiz_vidout
 * locked [4] VTC/vid_out resetn [6] hsync [7] vsync (see color_bars / video_pipeline.md). */
#define VID_GPIO_FLAGS     (HW_VID_GPIO_BASE + 0x8U)
/* axi_gpio_vid CH1 (offset 0x0) = v_axi4s_vid_out status[31:0] (HDL v4.0, slave mode). Bits 0..12
 * are STICKY (set on entering a state, cleared only by a vid_out reset, which SW cannot do);
 * 13 fifo_pix_error and 14 fifo_eol_error are live; [25:16] vtg_lag is live (1023 in fine align
 * sends the FSM back to IDLE). LALN_EOL_LEADING (bit 9) = VTG line end before the stream EOL =
 * lost lock by starvation / underflow. */
#define VID_GPIO_STATUS    (HW_VID_GPIO_BASE + 0x0U)
#define VID_ST_STICKY_MASK 0x1FFFU
#define VID_ST_LIVE_ERR    0x6000U
#define VID_ST_LAG(s)      (((s) >> 16) & 0x3FFU)

static const char *const vid_st_name[13] = {
	"IDLE", "CALN_V", "CALN_F", "FALN_EOLLEAD", "FALN_EOLLAG", "FALN_SOFLEAD", "FALN_SOFLAG",
	"FALN_ACT", "LOCK", "LOST_EOLLEAD", "LOST_EOLLAG", "LOST_SOFLEAD", "LOST_SOFLAG",
};
/* Sample window: longer than one 1080p60 frame (16.7 ms) so the 74 us VSYNC pulse and short
 * underflow pulses are caught. Time-based (systime), not a fixed read count. */
#define VID_GPIO_WINDOW_US 20000U

static XAxiVdma vdma;

void video_surfaces(gfx_surface_t *fb, gfx_surface_t *bg)
{
	gfx_surface_init(fb, (void *)DDR_FB_BASE, FB_WIDTH, FB_HEIGHT, FB_STRIDE);
	gfx_surface_init(bg, (void *)DDR_BG_BASE, FB_WIDTH, FB_HEIGHT, FB_STRIDE);
}

void video_flush_fb(void)
{
	Xil_DCacheFlushRange((UINTPTR)DDR_FB_BASE, FB_BYTES);
}

int video_start(void)
{
	XAxiVdma_Config *cfg;
	XAxiVdma_DmaSetup rd;
	UINTPTR addrs[1];
	int st;

	cfg = XAxiVdma_LookupConfig(HW_VDMA_BASE);
	if (cfg == NULL) {
		ERROR("XAxiVdma_LookupConfig failed for base 0x%08x", (u32)HW_VDMA_BASE);
		return -1;
	}
	st = XAxiVdma_CfgInitialize(&vdma, cfg, cfg->BaseAddress);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_CfgInitialize failed (%d)", st);
		return -1;
	}
	memset(&rd, 0, sizeof(rd));
	rd.VertSizeInput = FB_HEIGHT;
	rd.HoriSizeInput = FB_STRIDE;      /* bytes per line */
	rd.Stride = FB_STRIDE;
	rd.FrameDelay = 0;
	rd.EnableCircularBuf = 1;
	rd.EnableSync = 0;
	rd.PointNum = 0;
	rd.EnableFrameCounter = 0;
	rd.FixedFrameStoreAddr = 0;
	st = XAxiVdma_DmaConfig(&vdma, XAXIVDMA_READ, &rd);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaConfig failed (%d)", st);
		return -1;
	}
	addrs[0] = DDR_FB_BASE;
	st = XAxiVdma_DmaSetBufferAddr(&vdma, XAXIVDMA_READ, addrs);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaSetBufferAddr failed (%d)", st);
		return -1;
	}
	st = XAxiVdma_DmaStart(&vdma, XAXIVDMA_READ);
	if (st != XST_SUCCESS) {
		ERROR("XAxiVdma_DmaStart failed (%d)", st);
		return -1;
	}
	INFO("VDMA MM2S started: %ux%u BGR24, stride %u, 1 frame store at 0x%08x",
	     FB_WIDTH, FB_HEIGHT, FB_STRIDE, (u32)DDR_FB_BASE);
	return 0;
}

unsigned video_mm2s_status(void)
{
	return Xil_In32(HW_VDMA_BASE + XAXIVDMA_TX_OFFSET + XAXIVDMA_SR_OFFSET);
}

/* Space-separated names of the sticky bits set in `mask` ("-" if none) into buf. */
static void st_decode(char *buf, size_t n, u32 mask)
{
	size_t len = 0;
	unsigned i;

	buf[0] = '\0';
	for (i = 0; i < 13; i++) {
		size_t l;

		if (!(mask & (1U << i)))
			continue;
		l = strlen(vid_st_name[i]);
		if (len + l + 2 > n)
			break;
		if (len)
			buf[len++] = ' ';
		memcpy(buf + len, vid_st_name[i], l + 1);
		len += l;
	}
	if (!len && n > 1)
		memcpy(buf, "-", 2);
}

static u32 st_prev;      /* CH1 at the previous video_print_status() */
static int st_have_prev;

/* Rate limit for flapping lock: first 10 of each kind, then every 100th. */
static int lock_log_this(u32 count)
{
	return count <= 10U || count % 100U == 0;
}

static int lock_known, lock_state;
static u32 lock_lost, lock_regained;
static uint64_t lock_t_lost;

void video_lock_poll(uint32_t ctx)
{
	int locked = Xil_In32(VID_GPIO_FLAGS) & 1U;
	char names[100];
	u32 st;

	if (!lock_known) {   /* first read defines the initial state, no transition */
		lock_known = 1;
		lock_state = locked;
		return;
	}
	if (locked == lock_state)
		return;
	lock_state = locked;
	if (!locked) {
		lock_lost++;
		lock_t_lost = systime_now();
		if (lock_log_this(lock_lost)) {
			st = Xil_In32(VID_GPIO_STATUS);
			st_decode(names, sizeof(names), st & VID_ST_STICKY_MASK);
			WARN("vid_out LOCK LOST #%u at %u ms, record %u, st=0x%08x lag=%u [%s]",
			     lock_lost, systime_ticks_to_ms(lock_t_lost), ctx, st, VID_ST_LAG(st), names);
		}
	} else {
		lock_regained++;
		if (lock_log_this(lock_regained))
			INFO("vid_out re-locked after %u ms (#%u, record %u)",
			     systime_ticks_to_ms(systime_now() - lock_t_lost), lock_regained, ctx);
	}
}

int video_is_locked(void)
{
	return (int)(Xil_In32(VID_GPIO_FLAGS) & 1U);
}

void video_lock_counts(uint32_t *lost, uint32_t *regained)
{
	*lost = lock_lost;
	*regained = lock_regained;
}

/* 1 = always high, 0 = always low, T = toggling over the sample window. */
static char bit_state(u32 and_v, u32 or_v, unsigned bit)
{
	u32 m = 1U << bit;
	if (and_v & m) return '1';
	if (!(or_v & m)) return '0';
	return 'T';
}

void video_print_status(const char *when)
{
	u32 f = 0, and_v = 0xFFFFFFFFU, or_v = 0, lvl, lvl_min = 0xFFFFFFFFU, lvl_max = 0, n = 0;
	u32 sr = video_mm2s_status();
	uint64_t t0 = systime_now(), win = systime_us_to_ticks(VID_GPIO_WINDOW_US);

	/* CH2 [20:10] = vid_out FIFO read level */
	do {
		f = Xil_In32(VID_GPIO_FLAGS);
		and_v &= f;
		or_v |= f;
		lvl = (f >> 10) & 0x7FFU;
		if (lvl < lvl_min) lvl_min = lvl;
		if (lvl > lvl_max) lvl_max = lvl;
		n++;
	} while (systime_now() - t0 < win);

	INFO("[%s] vid_out locked=%c overflow=%c underflow=%c clk_locked=%c resetn=%c "
	     "hsync=%c vsync=%c fifo=%u..%u | VDMA MM2S SR=0x%08x%s (%u samples / %u ms)",
	     when, bit_state(and_v, or_v, 0), bit_state(and_v, or_v, 1), bit_state(and_v, or_v, 2),
	     bit_state(and_v, or_v, 3), bit_state(and_v, or_v, 4), bit_state(and_v, or_v, 6),
	     bit_state(and_v, or_v, 7), lvl_min, lvl_max, sr,
	     (sr & (XAXIVDMA_SR_HALTED_MASK | XAXIVDMA_SR_ERR_ALL_MASK)) ? " (halted/error)" : "",
	     n, VID_GPIO_WINDOW_US / 1000U);

	/* Sticky CH1 at the end of the window: which vid_out states were ever entered (catches
	 * single-cycle underflow that the 20 ms CH2 sample above cannot). */
	{
		char all[120], fresh[100];
		u32 st = Xil_In32(VID_GPIO_STATUS);
		u32 sticky = st & VID_ST_STICKY_MASK;

		st_decode(all, sizeof(all), sticky);
		st_decode(fresh, sizeof(fresh), st_have_prev ? sticky & ~st_prev : 0);
		INFO("[%s] st=0x%08x lag=%u%s [%s] new: %s", when, st, VID_ST_LAG(st),
		     (st & VID_ST_LIVE_ERR) ? " FIFO_ERR(live)" : "", all,
		     st_have_prev ? fresh : "(first)");
		st_prev = sticky;
		st_have_prev = 1;
	}

	/* One-line verdict, first failing link in the chain (same order as color_bars). */
	if (bit_state(and_v, or_v, 3) != '1')
		ERROR("[%s] clk_wiz_vidout not locked: no stable pixel clock", when);
	else if (bit_state(and_v, or_v, 4) != '1')
		ERROR("[%s] VTC / vid_out held in reset", when);
	else if (bit_state(and_v, or_v, 0) != '1')
		WARN("[%s] vid_out NOT steadily locked (underflow=%c): hsync/vsync forced low while unlocked "
		     "-> monitor 'no signal'; VDMA starved (DDR contention?)", when, bit_state(and_v, or_v, 2));
	else if (bit_state(and_v, or_v, 2) != '0')
		WARN("[%s] vid_out locked but underflow pulses seen (VDMA marginal)", when);
	else if (bit_state(and_v, or_v, 6) != 'T' || bit_state(and_v, or_v, 7) != 'T')
		WARN("[%s] vid_out locked but hsync/vsync not toggling", when);
	else
		INFO("[%s] video output OK: locked, no underflow, hsync/vsync toggling", when);
}
