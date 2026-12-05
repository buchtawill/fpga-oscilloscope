/*
 * fmt.h - tiny bounded string builder. xil_printf has no float support, so numbers for the
 * screen and the UART are formatted here. Pure C (host-testable). Always NUL-terminated;
 * output past the capacity is dropped.
 */
#ifndef FMT_H
#define FMT_H

#include <stdint.h>

typedef struct {
	char    *buf;
	unsigned cap;   /* bytes incl. the NUL */
	unsigned len;
} fmt_t;

void        fmt_init(fmt_t *f, char *buf, unsigned cap);
void        fmt_char(fmt_t *f, char c);
void        fmt_str(fmt_t *f, const char *s);
void        fmt_u32(fmt_t *f, uint32_t v, int width);   /* right-aligned in `width` (0 = none) */
void        fmt_u64(fmt_t *f, uint64_t v, int width);
void        fmt_i32(fmt_t *f, int32_t v, int width);
void        fmt_hex(fmt_t *f, uint32_t v, int digits);  /* zero-padded, no prefix */
/* Fixed point: v rounded to `decimals` (0..6). Non-finite or |v| >= 2^31/10^dec -> "---". */
void        fmt_fixed(fmt_t *f, float v, int decimals, int width);
void        fmt_pad_to(fmt_t *f, unsigned col);         /* spaces up to column `col` */
const char *fmt_cstr(const fmt_t *f);

#endif /* FMT_H */
