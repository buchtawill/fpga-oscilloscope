/*
 * video.h - framebuffer geometry + VDMA MM2S bring-up (one frame store, circular) and a
 * one-line vid_out status from axi_gpio_vid. Sequence copied from color_bars (HW-verified).
 */
#ifndef VIDEO_H
#define VIDEO_H

#include "gfx.h"

/* Surfaces for the framebuffer (scanned out) and the background copy (DDR, CPU only). */
void video_surfaces(gfx_surface_t *fb, gfx_surface_t *bg);
/* Flush the whole framebuffer from the D-cache (write-through: insurance, ~45 ms). */
void video_flush_fb(void);
/* Configure and start VDMA MM2S on the framebuffer. Returns 0 on success. */
int  video_start(void);
/* "vid_out locked=1 underflow=0 hsync=T vsync=T ..." from axi_gpio_vid CH2, sampled ~20 ms. */
void video_print_status(const char *when);
/* Lock watchdog: one CH2 read per call (cheap, call once per loop pass / record). Logs rate-limited
 * lost / re-locked transitions (ctx = caller's record count, printed on loss). Polling cannot see
 * pulses shorter than the call interval: the sticky CH1 bits in video_print_status() can. */
void video_lock_poll(uint32_t ctx);
/* Raw lock bit: one axi_gpio_vid CH2 read (no logging, no state): 1 = locked. */
int  video_is_locked(void);
void video_lock_counts(uint32_t *lost, uint32_t *regained);
/* VDMA MM2S status register (halted / errors). */
unsigned video_mm2s_status(void);

#endif /* VIDEO_H */
