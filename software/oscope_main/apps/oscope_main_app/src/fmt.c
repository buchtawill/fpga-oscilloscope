/*
 * fmt.c - bounded string builder (see fmt.h).
 */
#include "fmt.h"

void fmt_init(fmt_t *f, char *buf, unsigned cap)
{
	f->buf = buf;
	f->cap = cap;
	f->len = 0;
	if (cap)
		buf[0] = '\0';
}

void fmt_char(fmt_t *f, char c)
{
	if (f->len + 1 < f->cap) {
		f->buf[f->len++] = c;
		f->buf[f->len] = '\0';
	}
}

void fmt_str(fmt_t *f, const char *s)
{
	while (*s)
		fmt_char(f, *s++);
}

static void put_digits(fmt_t *f, const char *digits, int n, int neg, int width)
{
	int total = n + (neg ? 1 : 0);

	while (width > total) {
		fmt_char(f, ' ');
		width--;
	}
	if (neg)
		fmt_char(f, '-');
	while (n > 0)
		fmt_char(f, digits[--n]);
}

void fmt_u64(fmt_t *f, uint64_t v, int width)
{
	char d[20];
	int n = 0;

	do {
		d[n++] = (char)('0' + (int)(v % 10U));
		v /= 10U;
	} while (v && n < (int)sizeof(d));
	put_digits(f, d, n, 0, width);
}

void fmt_u32(fmt_t *f, uint32_t v, int width)
{
	char d[10];
	int n = 0;

	do {
		d[n++] = (char)('0' + (int)(v % 10U));
		v /= 10U;
	} while (v && n < (int)sizeof(d));
	put_digits(f, d, n, 0, width);
}

void fmt_i32(fmt_t *f, int32_t v, int width)
{
	char d[10];
	int n = 0;
	uint32_t u = v < 0 ? (uint32_t)(-(int64_t)v) : (uint32_t)v;

	do {
		d[n++] = (char)('0' + (int)(u % 10U));
		u /= 10U;
	} while (u && n < (int)sizeof(d));
	put_digits(f, d, n, v < 0, width);
}

void fmt_hex(fmt_t *f, uint32_t v, int digits)
{
	static const char hx[] = "0123456789ABCDEF";
	int i;

	if (digits < 1) digits = 1;
	if (digits > 8) digits = 8;
	for (i = digits - 1; i >= 0; i--)
		fmt_char(f, hx[(v >> (4 * i)) & 0xFU]);
}

void fmt_fixed(fmt_t *f, float v, int decimals, int width)
{
	static const uint32_t p10[] = {1, 10, 100, 1000, 10000, 100000, 1000000};
	char d[16];
	int n = 0, neg, i;
	uint32_t scale, u;
	float a;

	if (decimals < 0) decimals = 0;
	if (decimals > 6) decimals = 6;
	scale = p10[decimals];
	neg = v < 0.0f;
	a = (neg ? -v : v) * (float)scale + 0.5f;
	if (!(a == a) || a >= 2147483520.0f) {   /* NaN or out of range */
		put_digits(f, "---", 3, 0, width);
		return;
	}
	u = (uint32_t)a;
	if (u == 0)
		neg = 0;                             /* no "-0.00" */
	for (i = 0; i < decimals; i++) {
		d[n++] = (char)('0' + (int)(u % 10U));
		u /= 10U;
	}
	if (decimals)
		d[n++] = '.';
	do {
		d[n++] = (char)('0' + (int)(u % 10U));
		u /= 10U;
	} while (u && n < (int)sizeof(d));
	put_digits(f, d, n, neg, width);
}

void fmt_pad_to(fmt_t *f, unsigned col)
{
	while (f->len < col && f->len + 1 < f->cap)
		fmt_char(f, ' ');
}

const char *fmt_cstr(const fmt_t *f)
{
	return f->buf;
}
