/*
 * stress.c - DDR stress phases against a live 1080p scan-out (APP_DDR_STRESS variant).
 *
 * The MIG map is BANK_ROW_COLUMN on a 256 MB x16 DDR3: bank = (addr - 0x8000_0000) >> 25, so each
 * bank is a contiguous 32 MB and a row is 2 KB. Code, stack, the framebuffer and the bg copy are
 * all in bank 0. Each phase hammers one region with one pattern (sequential, or "col" = accesses
 * 5760 B apart like a vertical trace span) and records whether vid_out keeps its lock.
 *
 * Measurement limits: the lock flag is polled over GPIO once per 64 ops. That poll slightly
 * lowers the op rate, equally in every phase, and a poll cannot see single-cycle underflow
 * pulses, only losses that last long enough to drop lock (slave-mode vid_out needs ~67 ms to
 * re-lock, so a real loss is visible).
 */
#include "app_config.h"
#include "stress.h"

#if APP_DDR_STRESS

#include <stdint.h>
#include <string.h>
#include "xil_io.h"
#include "xil_cache.h"
#include "sleep.h"
#include "ddr_map.h"
#include "log.h"
#include "systime.h"
#include "video.h"
#include "fmt.h"
#include "gfx.h"

#define SEG_STRESS      0x5E00U   /* | phase index */
#define SEG_FAIL_VDMA   0xFA11U   /* VDMA start failed (as main.c / color_bars) */

#define STRESS_PHASE_MS 4000U
#define STRESS_IDLE_MS  2000U
#define STRESS_CHUNK    64U       /* ops between lock polls */
#define STRESS_FILL     0x40U     /* mid grey: 0x40404040 stores leave the picture unchanged */
#define STRESS_FILL32   0x40404040U

/* Every region is the framebuffer size (a multiple of 4 and of FB_STRIDE; < 6 MB). */
#define REGION_BYTES    FB_BYTES
#define REGION_LINES    (REGION_BYTES / FB_STRIDE)

#define BASE_BANK0_FB     DDR_FB_BASE
#define BASE_BANK0_SPARE  0x80400000U   /* above the ELF (< 0x8002_0000) and below the bg copy */
#define BASE_BANK3        0x86000000U

#define DDR_BASE          0x80000000U
#define BANK_OF(a)        (((a) - DDR_BASE) >> 25)
/* The mailbox (0x80FF_FF00) and the other apps' buffers must stay untouched. */
#define MAILBOX_ADDR      0x80FFFF00U

_Static_assert(BANK_OF(BASE_BANK0_FB) == 0, "framebuffer must be in bank 0");
_Static_assert(BANK_OF(BASE_BANK0_FB + REGION_BYTES - 1U) == 0, "fb region leaves bank 0");
_Static_assert(BANK_OF(BASE_BANK0_SPARE) == 0, "spare region must be in bank 0");
_Static_assert(BANK_OF(BASE_BANK0_SPARE + REGION_BYTES - 1U) == 0, "spare region leaves bank 0");
_Static_assert(BANK_OF(BASE_BANK3) == 3, "BANK3 region must be in bank 3");
_Static_assert(BANK_OF(BASE_BANK3 + REGION_BYTES - 1U) == 3, "BANK3 region leaves bank 3");
_Static_assert(BASE_BANK0_SPARE + REGION_BYTES <= MAILBOX_ADDR, "spare region hits the mailbox");
_Static_assert(BASE_BANK0_SPARE + REGION_BYTES <= DDR_BG_BASE, "spare region hits the bg copy");
_Static_assert(BASE_BANK0_SPARE >= 0x80100000U, "spare region too close to code/stack");
_Static_assert(REGION_BYTES % FB_STRIDE == 0 && REGION_BYTES % 4U == 0, "region geometry");

_Static_assert(FB_STRIDE % 3U == 0, "PX patterns step the pixel lane by 3 bytes");

typedef enum { OP_NONE, OP_W8, OP_W16, OP_PX3, OP_PX2, OP_W32, OP_R32 } stress_op_t;

typedef struct {
	const char *name;      /* region + pattern + op, printed after "P<n> " */
	uintptr_t base;
	uint32_t stride;       /* bytes between accesses: element size = seq, FB_STRIDE = col */
	uint32_t lane_step;    /* col: byte lane advance per column (= element size); seq: 0 */
	stress_op_t op;
	uint32_t slow_div;     /* 0 = full speed; N = ~1/N of the ref phase's rate (delay loop) */
	uint32_t bytes_op;     /* bytes written/read per op */
	uint32_t stores_op;    /* CPU stores per op (printed as stores/s when > 1) */
	uint32_t is_ref;       /* rate reference for the slowed phases (BANK0_FB col W, 32-bit) */
} stress_phase_t;

/* Narrow phases come first (the suspects), then the 32-bit/read phases re-check the HW result of
 * 2026-12-05 18:13 UTC (all of them kept lock). FB_STRIDE is a multiple of 3, so PX lanes stay in line. */
static const stress_phase_t phases[] = {
	{ "idle",                 0,                0,         0, OP_NONE, 0,  0, 0, 0 },
	{ "BANK0_FB col W8",      BASE_BANK0_FB,    FB_STRIDE, 1, OP_W8,   0,  1, 1, 0 },
	{ "BANK0_FB seq W8",      BASE_BANK0_FB,    1,         0, OP_W8,   0,  1, 1, 0 },
	{ "BANK0_FB col W16",     BASE_BANK0_FB,    FB_STRIDE, 2, OP_W16,  0,  2, 1, 0 },
	{ "BANK0_FB seq W16",     BASE_BANK0_FB,    2,         0, OP_W16,  0,  2, 1, 0 },
	{ "BANK0_FB col PX3",     BASE_BANK0_FB,    FB_STRIDE, 3, OP_PX3,  0,  3, 3, 0 },
	{ "BANK0_FB col PX2",     BASE_BANK0_FB,    FB_STRIDE, 3, OP_PX2,  0,  3, 2, 0 },
	{ "BANK3 col W8",         BASE_BANK3,       FB_STRIDE, 1, OP_W8,   0,  1, 1, 0 },
	{ "BANK3 col W16",        BASE_BANK3,       FB_STRIDE, 2, OP_W16,  0,  2, 1, 0 },
	{ "BANK3 seq W",          BASE_BANK3,       4,         0, OP_W32,  0,  4, 1, 0 },
	{ "BANK3 col W",          BASE_BANK3,       FB_STRIDE, 4, OP_W32,  0,  4, 1, 0 },
	{ "SPARE seq W",          BASE_BANK0_SPARE, 4,         0, OP_W32,  0,  4, 1, 0 },
	{ "SPARE col W",          BASE_BANK0_SPARE, FB_STRIDE, 4, OP_W32,  0,  4, 1, 0 },
	{ "BANK0_FB seq W",       BASE_BANK0_FB,    4,         0, OP_W32,  0,  4, 1, 0 },
	{ "BANK0_FB col W",       BASE_BANK0_FB,    FB_STRIDE, 4, OP_W32,  0,  4, 1, 1 },
	{ "BANK3 col R",          BASE_BANK3,       FB_STRIDE, 4, OP_R32,  0,  4, 1, 0 },
	{ "SPARE col R",          BASE_BANK0_SPARE, FB_STRIDE, 4, OP_R32,  0,  4, 1, 0 },
	{ "BANK0_FB col R",       BASE_BANK0_FB,    FB_STRIDE, 4, OP_R32,  0,  4, 1, 0 },
	{ "BANK0_FB col W 1/4",   BASE_BANK0_FB,    FB_STRIDE, 4, OP_W32,  4,  4, 1, 0 },
	{ "BANK0_FB col W 1/16",  BASE_BANK0_FB,    FB_STRIDE, 4, OP_W32, 16,  4, 1, 0 },
};
#define N_PHASES (sizeof(phases) / sizeof(phases[0]))
_Static_assert(N_PHASES < 256U, "7-seg shows 0x5E00 | phase index in 8 bits");

#define RELOCK_NA     (-1)   /* locked at phase end: nothing to re-lock */
#define RELOCK_NEVER  (-2)   /* still unlocked after the idle window */

typedef struct {
	uint32_t ops_per_s;
	uint32_t stores_per_s;
	uint32_t mbs_x10;      /* MB/s x 10 */
	uint32_t lost;
	int      locked_end;
	int32_t  relock_ms;
} stress_result_t;

static stress_result_t results[N_PHASES];
static volatile uint32_t sink;   /* keeps the reads alive */

static void seg(uint32_t code)
{
	Xil_Out32(HW_SEVEN_SEG_BASE, code);
}

static int vid_locked(void)
{
	return (int)(Xil_In32(HW_VID_GPIO_BASE + 0x8U) & 1U);   /* axi_gpio_vid CH2 bit 0 */
}

/* Register-only countdown: a volatile C counter would live on the stack, i.e. in DDR bank 0
 * through the write-through cache, and add stores of its own to the delayed phases. */
static inline void spin(uint32_t n)
{
	__asm__ volatile("1: addi %0, %0, -1\n\tbnez %0, 1b" : "+r"(n));
}

/*
 * Access state shared by the chunk loops. off is the byte offset into the region. When it passes
 * the end, `lane` moves on (col: next 4-byte column, wrapping at one line; seq: stays 0) and the
 * walk restarts at the new lane, so every address stays 4-aligned and inside the region.
 */
typedef struct {
	uint32_t off, lane;
} walk_t;

/* One 32-bit store per op, nothing else touches memory in the loop (checked in the objdump). */
__attribute__((noinline))
static void chunk_w32(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step,
		      uint32_t delay)
{
	uint32_t off = w->off, lane = w->lane;
	uint32_t i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		*(volatile uint32_t *)(base + off) = STRESS_FILL32;
		if (delay)
			spin(delay);
		off += stride;
		if (off >= REGION_BYTES) {
			lane += lane_step;
			if (lane >= FB_STRIDE)
				lane = 0;
			off = lane;
		}
	}
	w->off = off;
	w->lane = lane;
}

__attribute__((noinline))
static void chunk_r32(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step)
{
	uint32_t off = w->off, lane = w->lane;
	uint32_t acc = 0, i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		acc += *(volatile uint32_t *)(base + off);
		off += stride;
		if (off >= REGION_BYTES) {
			lane += lane_step;
			if (lane >= FB_STRIDE)
				lane = 0;
			off = lane;
		}
	}
	w->off = off;
	w->lane = lane;
	sink += acc;
}

/* Advance the walk after one op (same rule as chunk_w32). */
#define WALK_NEXT(off, lane, stride, lane_step) do { \
		(off) += (stride); \
		if ((off) >= REGION_BYTES) { \
			(lane) += (lane_step); \
			if ((lane) >= FB_STRIDE) \
				(lane) = 0; \
			(off) = (lane); \
		} \
	} while (0)

/* Narrow stores: the CPU D-cache is write-through, so each of these is its own single-beat AXI
 * write (AWSIZE 0/1). Volatile / may_alias pointers force exactly the sb / sh asked for. */
#define STRESS_FILL16   0x4040U
#define STRESS_FILL24   0x404040U

__attribute__((noinline))
static void chunk_w8(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step)
{
	uint32_t off = w->off, lane = w->lane, i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		*(volatile uint8_t *)(base + off) = (uint8_t)STRESS_FILL;
		WALK_NEXT(off, lane, stride, lane_step);
	}
	w->off = off;
	w->lane = lane;
}

__attribute__((noinline))
static void chunk_w16(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step)
{
	uint32_t off = w->off, lane = w->lane, i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		*(volatile gfx_u16a *)(base + off) = (uint16_t)STRESS_FILL16;
		WALK_NEXT(off, lane, stride, lane_step);
	}
	w->off = off;
	w->lane = lane;
}

/* The old drawing store pattern (gfx_put_px): 3 byte stores per pixel. */
__attribute__((noinline))
static void chunk_px3(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step)
{
	uint32_t off = w->off, lane = w->lane, i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		volatile uint8_t *p = (volatile uint8_t *)(base + off);

		p[0] = (uint8_t)STRESS_FILL24;
		p[1] = (uint8_t)(STRESS_FILL24 >> 8);
		p[2] = (uint8_t)(STRESS_FILL24 >> 16);
		WALK_NEXT(off, lane, stride, lane_step);
	}
	w->off = off;
	w->lane = lane;
}

/* The current drawing pattern: gfx_put_px2 itself (sh + sb on even addresses, sb + sh on odd). */
__attribute__((noinline))
static void chunk_px2(walk_t *w, uintptr_t base, uint32_t stride, uint32_t lane_step)
{
	uint32_t off = w->off, lane = w->lane, i;

	for (i = 0; i < STRESS_CHUNK; i++) {
		gfx_put_px2((uint8_t *)(base + off), STRESS_FILL24);
		WALK_NEXT(off, lane, stride, lane_step);
	}
	w->off = off;
	w->lane = lane;
}

static uint32_t ms_since(uint64_t t0)
{
	return systime_ticks_to_ms(systime_now() - t0);
}

/* Run phase `idx` for STRESS_PHASE_MS, then watch STRESS_IDLE_MS of idle. */
static void run_phase(uint32_t idx, uint32_t delay)
{
	const stress_phase_t *p = &phases[idx];
	stress_result_t *r = &results[idx];
	walk_t w = { 0, 0 };
	uint64_t ops = 0, t0;
	uint32_t lost0, lost1, regained, ms, ms_end;

	seg(SEG_STRESS | idx);
	video_lock_counts(&lost0, &regained);
	t0 = systime_now();
	do {
		switch (p->op) {
		case OP_W8:
			chunk_w8(&w, p->base, p->stride, p->lane_step);
			break;
		case OP_W16:
			chunk_w16(&w, p->base, p->stride, p->lane_step);
			break;
		case OP_PX3:
			chunk_px3(&w, p->base, p->stride, p->lane_step);
			break;
		case OP_PX2:
			chunk_px2(&w, p->base, p->stride, p->lane_step);
			break;
		case OP_W32:
			chunk_w32(&w, p->base, p->stride, p->lane_step, delay);
			break;
		case OP_R32:
			chunk_r32(&w, p->base, p->stride, p->lane_step);
			break;
		default:
			break;      /* idle: poll only */
		}
		if (p->op != OP_NONE)
			ops += STRESS_CHUNK;
		video_lock_poll(idx);
	} while ((ms = ms_since(t0)) < STRESS_PHASE_MS);

	video_lock_poll(idx);
	video_lock_counts(&lost1, &regained);
	r->lost = lost1 - lost0;
	r->locked_end = vid_locked();
	r->ops_per_s = (uint32_t)(ops * 1000U / ms);
	r->stores_per_s = (uint32_t)(ops * p->stores_op * 1000U / ms);
	r->mbs_x10 = (uint32_t)(ops * p->bytes_op * 10U / ((uint64_t)ms * 1000U));   /* ms -> MB/s */

	/* Idle window: does a lost lock come back once the CPU stops? */
	r->relock_ms = r->locked_end ? RELOCK_NA : RELOCK_NEVER;
	t0 = systime_now();
	while ((ms_end = ms_since(t0)) < STRESS_IDLE_MS) {
		video_lock_poll(idx);
		if (!r->locked_end && r->relock_ms == RELOCK_NEVER && vid_locked())
			r->relock_ms = (int32_t)ms_end;
	}
}

static void print_result(uint32_t idx)
{
	const stress_result_t *r = &results[idx];

	if (phases[idx].stores_op > 1U)
		INFO("P%u %s  stores/s=%u (%u per op)", idx, phases[idx].name, r->stores_per_s,
		     phases[idx].stores_op);
	if (r->relock_ms >= 0)
		INFO("P%u %s  ops/s=%u  MB/s=%u.%u  lost=%u  locked_at_end=%d  relock=%dms",
		     idx, phases[idx].name, r->ops_per_s, r->mbs_x10 / 10U, r->mbs_x10 % 10U,
		     r->lost, r->locked_end, (int)r->relock_ms);
	else
		INFO("P%u %s  ops/s=%u  MB/s=%u.%u  lost=%u  locked_at_end=%d  relock=%s",
		     idx, phases[idx].name, r->ops_per_s, r->mbs_x10 / 10U, r->mbs_x10 % 10U,
		     r->lost, r->locked_end, r->relock_ms == RELOCK_NEVER ? "never" : "-");
}

/* Delay-loop iterations per op so that a phase runs at ~1/div of the reference rate: the loop
 * adds (div - 1) op-times. Spin speed is measured once (register-only loop, I-cache hot). */
static uint32_t delay_for(uint32_t div, uint32_t ref_ops_per_s, uint32_t spins_per_s)
{
	uint64_t n;

	if (ref_ops_per_s == 0)
		return 1;
	n = (uint64_t)(div - 1U) * spins_per_s / ref_ops_per_s;
	return n ? (uint32_t)n : 1U;
}

static uint32_t calibrate_spin(void)
{
	const uint32_t n = 2000000U;
	uint64_t t0 = systime_now();
	uint32_t us;

	spin(n);
	us = systime_ticks_to_us(systime_now() - t0);
	return us ? (uint32_t)((uint64_t)n * 1000000U / us) : 1U;
}

static void stress_halt(uint32_t code, const char *why)
{
	ERROR("%s: halting (7-seg %04x)", why, code);
	seg(code);
	for (;;)
		;
}

void stress_run(void)
{
	uint32_t cycle = 0, i, ref = 0, spins_per_s;
	char when[32];
	fmt_t f;

	INFO("DDR STRESS variant: fb 0x%08x (bank %u), spare 0x%08x (bank %u), bank3 0x%08x (bank %u)",
	     (u32)BASE_BANK0_FB, (u32)BANK_OF(BASE_BANK0_FB), (u32)BASE_BANK0_SPARE,
	     (u32)BANK_OF(BASE_BANK0_SPARE), (u32)BASE_BANK3, (u32)BANK_OF(BASE_BANK3));
	INFO("region %u B, phase %u ms + idle %u ms, %u phases/cycle",
	     (u32)REGION_BYTES, STRESS_PHASE_MS, STRESS_IDLE_MS, (u32)N_PHASES);

	/* Uniform grey: 0x40404040 stores into the fb change nothing on screen. */
	memset((void *)DDR_FB_BASE, STRESS_FILL, FB_BYTES);
	Xil_DCacheFlushRange((UINTPTR)DDR_FB_BASE, FB_BYTES);
	if (video_start() != 0)
		stress_halt(SEG_FAIL_VDMA, "VDMA start failed");
	usleep(100000);
	video_print_status("stress start");
	video_lock_poll(0);   /* first read defines the watchdog's initial state */
	spins_per_s = calibrate_spin();
	INFO("spin loop: %u iterations/s", spins_per_s);

	for (i = 0; i < N_PHASES; i++)
		if (phases[i].is_ref)
			ref = i;

	for (;;) {
		cycle++;
		for (i = 0; i < N_PHASES; i++) {
			uint32_t delay = 0;

			if (phases[i].slow_div)
				delay = delay_for(phases[i].slow_div, results[ref].ops_per_s,
						  spins_per_s);
			run_phase(i, delay);
			print_result(i);
		}
		INFO("summary, cycle %u (lost = lock-loss events in the 4 s phase):", cycle);
		for (i = 0; i < N_PHASES; i++)
			print_result(i);
		fmt_init(&f, when, sizeof(when));
		fmt_str(&f, "stress cycle ");
		fmt_u32(&f, cycle, 0);
		fmt_str(&f, " end");
		video_print_status(fmt_cstr(&f));
	}
}

#endif /* APP_DDR_STRESS */
