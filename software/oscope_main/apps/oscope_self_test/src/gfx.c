/*
 * gfx.c - BGR24 drawing primitives (see gfx.h).
 */
#include <string.h>
#include "gfx.h"
#include "font8x13.h"

static inline int imin(int a, int b) { return a < b ? a : b; }
static inline int imax(int a, int b) { return a > b ? a : b; }

void gfx_surface_init(gfx_surface_t *s, void *base, int w, int h, int stride)
{
	s->base = (uint8_t *)base;
	s->w = w;
	s->h = h;
	s->stride = stride;
}

void gfx_pixel(const gfx_surface_t *s, int x, int y, gfx_color_t c)
{
	if (x < 0 || y < 0 || x >= s->w || y >= s->h)
		return;
	gfx_put_px(gfx_px(s, x, y), c);
}

void gfx_hline(const gfx_surface_t *s, int x0, int x1, int y, gfx_color_t c)
{
	uint8_t *p;
	int x;

	if (x0 > x1) { int t = x0; x0 = x1; x1 = t; }
	if (y < 0 || y >= s->h)
		return;
	x0 = imax(x0, 0);
	x1 = imin(x1, s->w - 1);
	p = gfx_px(s, x0, y);
	for (x = x0; x <= x1; x++, p += 3)
		gfx_put_px(p, c);
}

static inline __attribute__((always_inline))
void vline_impl(const gfx_surface_t *s, int x, int y0, int y1, gfx_color_t c, int trace)
{
	uint8_t *p;
	int y;

	if (y0 > y1) { int t = y0; y0 = y1; y1 = t; }
	if (x < 0 || x >= s->w)
		return;
	y0 = imax(y0, 0);
	y1 = imin(y1, s->h - 1);
	p = gfx_px(s, x, y0);
	for (y = y0; y <= y1; y++, p += s->stride) {
		if (trace)
			GFX_TRACE_PX2(p, c);
		else
			gfx_put_px2(p, c);
	}
}

void gfx_vline(const gfx_surface_t *s, int x, int y0, int y1, gfx_color_t c)
{
	vline_impl(s, x, y0, y1, c, 0);
}

void gfx_vline_trace(const gfx_surface_t *s, int x, int y0, int y1, gfx_color_t c)
{
	vline_impl(s, x, y0, y1, c, 1);
}

void gfx_fill_rect(const gfx_surface_t *s, int x, int y, int w, int h, gfx_color_t c)
{
	int x0 = imax(x, 0), y0 = imax(y, 0);
	int x1 = imin(x + w, s->w), y1 = imin(y + h, s->h);  /* exclusive */
	int yy;

	if (x0 >= x1 || y0 >= y1)
		return;
	gfx_hline(s, x0, x1 - 1, y0, c);
	/* Replicate the first line (memcpy is much faster than per-pixel stores). */
	for (yy = y0 + 1; yy < y1; yy++)
		memcpy(gfx_px(s, x0, yy), gfx_px(s, x0, y0), (size_t)(x1 - x0) * 3U);
}

void gfx_rect(const gfx_surface_t *s, int x, int y, int w, int h, gfx_color_t c)
{
	if (w <= 0 || h <= 0)
		return;
	gfx_hline(s, x, x + w - 1, y, c);
	gfx_hline(s, x, x + w - 1, y + h - 1, c);
	gfx_vline(s, x, y, y + h - 1, c);
	gfx_vline(s, x + w - 1, y, y + h - 1, c);
}

void gfx_line(const gfx_surface_t *s, int x0, int y0, int x1, int y1, gfx_color_t c)
{
	int dx = x1 > x0 ? x1 - x0 : x0 - x1;
	int dy = y1 > y0 ? y0 - y1 : y1 - y0;   /* -|dy| */
	int sx = x0 < x1 ? 1 : -1;
	int sy = y0 < y1 ? 1 : -1;
	int err = dx + dy;

	for (;;) {
		gfx_pixel(s, x0, y0, c);
		if (x0 == x1 && y0 == y1)
			break;
		int e2 = 2 * err;
		if (e2 >= dy) { err += dy; x0 += sx; }
		if (e2 <= dx) { err += dx; y0 += sy; }
	}
}

void gfx_copy_vspan(const gfx_surface_t *dst, const gfx_surface_t *src, int x, int y0, int y1)
{
	const uint8_t *ps;
	uint8_t *pd;
	int y;

	if (y0 > y1) { int t = y0; y0 = y1; y1 = t; }
	if (x < 0 || x >= dst->w)
		return;
	y0 = imax(y0, 0);
	y1 = imin(y1, dst->h - 1);
	pd = gfx_px(dst, x, y0);
	ps = gfx_px(src, x, y0);
	for (y = y0; y <= y1; y++, pd += dst->stride, ps += src->stride) {
		pd[0] = ps[0];
		pd[1] = ps[1];
		pd[2] = ps[2];
	}
}

void gfx_copy_rect(const gfx_surface_t *dst, const gfx_surface_t *src, int x, int y, int w, int h)
{
	int x0 = imax(x, 0), y0 = imax(y, 0);
	int x1 = imin(x + w, dst->w), y1 = imin(y + h, dst->h);
	int yy;

	if (x0 >= x1 || y0 >= y1)
		return;
	for (yy = y0; yy < y1; yy++)
		memcpy(gfx_px(dst, x0, yy), gfx_px(src, x0, yy), (size_t)(x1 - x0) * 3U);
}

void gfx_copy_surface(const gfx_surface_t *dst, const gfx_surface_t *src)
{
	gfx_copy_rect(dst, src, 0, 0, dst->w, dst->h);
}

void gfx_write_bytes(uint8_t *dst, const uint8_t *src, int n)
{
	while (n > 0 && ((uintptr_t)dst & 3U)) {
		*dst++ = *src++;
		n--;
	}
	while (n >= 4) {
		uint32_t v;
		memcpy(&v, src, 4);   /* src may be unaligned; dst is aligned here */
		*(gfx_u32a *)dst = v;
		dst += 4;
		src += 4;
		n -= 4;
	}
	if (n >= 2) {
		uint16_t v;
		memcpy(&v, src, 2);
		*(gfx_u16a *)dst = v;
		dst += 2;
		src += 2;
		n -= 2;
	}
	if (n > 0)
		*dst = *src;
}

/*
 * Opaque cell fully on the surface: render each output pixel row once into a local buffer and
 * write it with wide stores (a glyph row repeats `scale` times).
 */
static void gfx_char_opaque(const gfx_surface_t *s, int x, int y, const uint8_t *g,
			    gfx_color_t fg, gfx_color_t bg, int scale)
{
	uint8_t buf[GFX_FONT_W * 8 * 3];
	const int nbytes = GFX_FONT_W * scale * 3;
	int row, col, sy, sx;

	for (row = 0; row < GFX_FONT_H; row++) {
		uint8_t bits = g[row];
		uint8_t *q = buf;
		for (col = 0; col < GFX_FONT_W; col++) {
			gfx_color_t c = ((bits >> (7 - col)) & 1) ? fg : bg;
			for (sx = 0; sx < scale; sx++, q += 3)
				gfx_put_px(q, c);
		}
		for (sy = 0; sy < scale; sy++)
			gfx_write_bytes(gfx_px(s, x, y + row * scale + sy), buf, nbytes);
	}
}

int gfx_char(const gfx_surface_t *s, int x, int y, unsigned char ch, gfx_color_t fg,
	     gfx_color_t bg, int scale)
{
	const uint8_t *g = font8x13_glyphs[font8x13_index(ch)];
	int row, col, sy, sx;

	if (scale < 1)
		scale = 1;
	/* Fully on-surface cells take the fast unchecked path. */
	int inside = x >= 0 && y >= 0 && x + GFX_FONT_W * scale <= s->w &&
		     y + GFX_FONT_H * scale <= s->h;

	if (inside && scale <= 8 && fg != GFX_TRANSPARENT && bg != GFX_TRANSPARENT) {
		gfx_char_opaque(s, x, y, g, fg, bg, scale);
		return GFX_FONT_W * scale;
	}

	for (row = 0; row < GFX_FONT_H; row++) {
		uint8_t bits = g[row];
		for (sy = 0; sy < scale; sy++) {
			int py = y + row * scale + sy;
			for (col = 0; col < GFX_FONT_W; col++) {
				int on = (bits >> (7 - col)) & 1;
				gfx_color_t c = on ? fg : bg;
				if (c == GFX_TRANSPARENT)
					continue;
				for (sx = 0; sx < scale; sx++) {
					int px = x + col * scale + sx;
					if (inside)
						gfx_put_px(gfx_px(s, px, py), c);
					else
						gfx_pixel(s, px, py, c);
				}
			}
		}
	}
	return GFX_FONT_W * scale;
}

int gfx_text(const gfx_surface_t *s, int x, int y, const char *str, gfx_color_t fg,
	     gfx_color_t bg, int scale)
{
	int x0 = x;

	while (*str)
		x += gfx_char(s, x, y, (unsigned char)*str++, fg, bg, scale);
	return x - x0;
}

int gfx_text_width(const char *str, int scale)
{
	return (int)strlen(str) * GFX_FONT_W * (scale < 1 ? 1 : scale);
}
