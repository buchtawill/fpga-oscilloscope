/*
 * gfx.h - drawing primitives on a packed BGR24 surface (bytes B, G, R per pixel; see
 * agents/rtl/video_pipeline.md "Framebuffer pixel format"). Pure C: no Xilinx headers, so it
 * also runs on the host (test/host_sim.c). All functions clip to the surface.
 */
#ifndef GFX_H
#define GFX_H

#include <stdint.h>
#include "app_config.h"

typedef struct {
	uint8_t *base;    /* pixel (0, 0) */
	int      w, h;    /* pixels */
	int      stride;  /* bytes between line starts */
} gfx_surface_t;

/* Colour: 0xRRGGBB. GFX_TRANSPARENT as text background = leave pixels unchanged. */
typedef uint32_t gfx_color_t;
#define GFX_RGB(r, g, b)  ((((gfx_color_t)(r) & 0xFFU) << 16) | (((gfx_color_t)(g) & 0xFFU) << 8) | \
			   ((gfx_color_t)(b) & 0xFFU))
#define GFX_TRANSPARENT   0xFFFFFFFFU

/* Text cell of the built-in 8x13 font at scale 1. */
#define GFX_FONT_W 8
#define GFX_FONT_H 13

void gfx_surface_init(gfx_surface_t *s, void *base, int w, int h, int stride);

/* THE pixel packing (byte order B, G, R): unchecked, for inner loops. */
static inline uint8_t *gfx_px(const gfx_surface_t *s, int x, int y)
{
	return s->base + y * s->stride + x * 3;
}
static inline void gfx_put_px(uint8_t *p, gfx_color_t c)
{
	p[0] = (uint8_t)c;          /* blue  */
	p[1] = (uint8_t)(c >> 8);   /* green */
	p[2] = (uint8_t)(c >> 16);  /* red   */
}

/*
 * The D-cache is write-through, so every store is its own single-beat AXI write to DDR. Fewer,
 * wider stores are the whole point of the helpers below. may_alias: the 16/32-bit stores view
 * the byte surface without strict-aliasing UB.
 */
typedef uint16_t __attribute__((may_alias)) gfx_u16a;
typedef uint32_t __attribute__((may_alias)) gfx_u32a;

/*
 * Trace-path pixel store (erase / paint of the trace per record; init-time drawing keeps using
 * gfx_put_px2). Diagnostic build APP_NO_FB_WRITES: no store at all, but an empty volatile asm
 * consumes address and colour, so the compiler still computes both and keeps every loop as is.
 */
#if APP_NO_FB_WRITES
#define GFX_TRACE_PX2(p, c) __asm__ volatile("" : : "r"(p), "r"(c))
#else
#define GFX_TRACE_PX2(p, c) gfx_put_px2((p), (c))
#endif

/* gfx_put_px with 2 stores instead of 3 (little-endian CPU; halfword stores must be aligned). */
static inline void gfx_put_px2(uint8_t *p, gfx_color_t c)
{
	if (((uintptr_t)p & 1U) == 0) {
		*(gfx_u16a *)p = (uint16_t)c;               /* B, G */
		p[2] = (uint8_t)(c >> 16);                  /* R */
	} else {
		p[0] = (uint8_t)c;                          /* B */
		*(gfx_u16a *)(p + 1) = (uint16_t)(c >> 8);  /* G, R at an even address */
	}
}

/* Copy n bytes with byte stores up to 4-alignment, then 32-bit stores, then a 16/8-bit tail. */
void gfx_write_bytes(uint8_t *dst, const uint8_t *src, int n);

void gfx_pixel(const gfx_surface_t *s, int x, int y, gfx_color_t c);
void gfx_hline(const gfx_surface_t *s, int x0, int x1, int y, gfx_color_t c);   /* inclusive */
void gfx_vline(const gfx_surface_t *s, int x, int y0, int y1, gfx_color_t c);   /* inclusive */
void gfx_vline_trace(const gfx_surface_t *s, int x, int y0, int y1, gfx_color_t c); /* GFX_TRACE_PX2 */
void gfx_fill_rect(const gfx_surface_t *s, int x, int y, int w, int h, gfx_color_t c);
void gfx_rect(const gfx_surface_t *s, int x, int y, int w, int h, gfx_color_t c); /* 1 px outline */
void gfx_line(const gfx_surface_t *s, int x0, int y0, int x1, int y1, gfx_color_t c);

/* Copy pixels from src to dst at the same coordinates (surfaces of equal size). */
void gfx_copy_vspan(const gfx_surface_t *dst, const gfx_surface_t *src, int x, int y0, int y1);
void gfx_copy_rect(const gfx_surface_t *dst, const gfx_surface_t *src, int x, int y, int w, int h);
void gfx_copy_surface(const gfx_surface_t *dst, const gfx_surface_t *src);

/*
 * Text, 8x13 font scaled by `scale` (1..8). Bytes 0x20..0x7E, 0xB5 = micro sign, others '?'.
 * bg = GFX_TRANSPARENT draws only the glyph pixels. Returns the width drawn in pixels.
 */
int gfx_char(const gfx_surface_t *s, int x, int y, unsigned char ch, gfx_color_t fg,
	     gfx_color_t bg, int scale);
int gfx_text(const gfx_surface_t *s, int x, int y, const char *str, gfx_color_t fg,
	     gfx_color_t bg, int scale);
int gfx_text_width(const char *str, int scale);

#endif /* GFX_H */
