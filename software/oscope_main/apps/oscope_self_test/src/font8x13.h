/*
 * font8x13.h - 8x13 bitmap font (X.org misc-fixed 8x13B, public domain), see font8x13.c.
 */
#ifndef FONT8X13_H_INCLUDED
#define FONT8X13_H_INCLUDED

#include <stdint.h>

#define FONT8X13_W           8
#define FONT8X13_H           13
#define FONT8X13_FIRST       0x20  /* glyph 0 = ' ' */
#define FONT8X13_LAST        0x7E  /* glyph 94 = '~' */
#define FONT8X13_MICRO_GLYPH 95    /* U+00B5, reached with the byte 0xB5 */
#define FONT8X13_NUM_GLYPHS  96

extern const uint8_t font8x13_glyphs[FONT8X13_NUM_GLYPHS][FONT8X13_H];

/* Glyph index for a byte: ASCII 0x20..0x7E, 0xB5 = micro sign, anything else = '?'. */
static inline unsigned font8x13_index(unsigned char c)
{
	if (c >= FONT8X13_FIRST && c <= FONT8X13_LAST)
		return (unsigned)(c - FONT8X13_FIRST);
	if (c == 0xB5U)
		return FONT8X13_MICRO_GLYPH;
	return (unsigned)('?' - FONT8X13_FIRST);
}

#endif /* FONT8X13_H_INCLUDED */
