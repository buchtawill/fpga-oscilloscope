/*
 * host_test.c - host test of boot_image.c (the code the bootloader runs) against real packed ELFs.
 *   host_test <slot.bin> <reference.bin> <expect_mode_addr|0> <expect_mode_value>
 * slot.bin = pack_app.py output ("flash"), reference.bin = `objcopy -O binary` of the same ELF
 * (flat file-backed contents starting at the first segment's dest). g_run_mode (address from nm) is
 * expected to differ from the reference only in that word, which must equal the patched value.
 * Also runs negative tests on mutated copies of the slot image.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "boot_image.h"

#define SIM_SIZE 0x400000U     /* simulated DDR window at BI_DDR_BASE */
static uint8_t sim[SIM_SIZE];
static int fails, checks;

#define CHECK(c, ...) do { checks++; if (!(c)) { fails++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static uint8_t *flash; static uint32_t flash_len; static int read_fail_at = -1;

static int rd(void *c, uint32_t off, uint8_t *buf, uint32_t n)
{
	(void)c;
	if (read_fail_at >= 0 && (int)off >= read_fail_at)
		return 1;
	if (off + n > flash_len)
		return 1;
	memcpy(buf, flash + off, n);
	return 0;
}
static void wr(void *c, uint32_t a, const uint8_t *s, uint32_t n)
{
	(void)c;
	if (a < BI_DDR_BASE || a - BI_DDR_BASE + n > SIM_SIZE) { fails++; printf("FAIL write outside sim DDR %#x+%u\n", a, n); return; }
	memcpy(sim + (a - BI_DDR_BASE), s, n);
}
static void zr(void *c, uint32_t a, uint32_t n)
{
	(void)c;
	if (a < BI_DDR_BASE || a - BI_DDR_BASE + n > SIM_SIZE) { fails++; printf("FAIL zero outside sim DDR\n"); return; }
	memset(sim + (a - BI_DDR_BASE), 0, n);
}

static uint8_t *slurp(const char *p, uint32_t *len)
{
	FILE *f = fopen(p, "rb");
	if (!f) { perror(p); exit(2); }
	fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
	uint8_t *b = malloc(n + 1);
	if (fread(b, 1, n, f) != (size_t)n) exit(2);
	fclose(f);
	*len = (uint32_t)n;
	return b;
}
static void put32(uint8_t *b, uint32_t off, uint32_t v) { for (int i = 0; i < 4; i++) b[off + i] = (uint8_t)(v >> (8 * i)); }
static uint32_t get32(const uint8_t *b, uint32_t off) { return b[off] | (b[off+1] << 8) | (b[off+2] << 16) | ((uint32_t)b[off+3] << 24); }

/* recompute hdr_crc after a deliberate header/table mutation */
static void fix_hdr_crc(uint8_t *img)
{
	uint8_t h[64]; memcpy(h, img, 64); put32(h, 28, 0);
	put32(img, 28, bi_crc32(0, h, 64));
}

static bi_err_t parse_mut(const uint8_t *src, uint32_t len, void (*mut)(uint8_t *), int fix)
{
	uint8_t *m = malloc(len); memcpy(m, src, len);
	if (mut) mut(m);
	if (fix) fix_hdr_crc(m);
	bi_image_t img;
	bi_err_t e = bi_parse(m, len < BI_HEAD_MAX ? len : BI_HEAD_MAX, &img);
	free(m);
	return e;
}

static void m_magic(uint8_t *m)   { m[0] ^= 1; }
static void m_version(uint8_t *m) { put32(m, 4, 2); }
static void m_nseg0(uint8_t *m)   { put32(m, 12, 0); }
static void m_nseg9(uint8_t *m)   { put32(m, 12, 9); }
static void m_hdrcrc(uint8_t *m)  { put32(m, 16, get32(m, 16) + 4); }          /* entry changed, crc not fixed */
static void m_dest_lmb(uint8_t *m){ put32(m, 64, 0x00000100); put32(m, 16, 0x100); }
static void m_dest_hi(uint8_t *m) { put32(m, 64, 0x8FFFF000); put32(m, 16, 0x8FFFF000); }   /* runs past 0x8FFFFFFF */
static void m_dest_wrap(uint8_t *m){ put32(m, 64, 0xFFFFFF00); put32(m, 16, 0xFFFFFF00); put32(m, 72, 0x1000); }
static void m_fs_gt_ms(uint8_t *m){ put32(m, 68, get32(m, 72) + 1); }
static void m_entry_out(uint8_t *m){ put32(m, 16, 0x7FFFFFFC); }
static void m_entry_end(uint8_t *m){ put32(m, 16, get32(m, 64) + get32(m, 72)); }      /* one past the segment */
static void m_entry_unal(uint8_t *m){ put32(m, 16, get32(m, 16) + 2); }
static void m_data_in_table(uint8_t *m){ put32(m, 76, 8); }
static void m_data_past(uint8_t *m){ put32(m, 76, get32(m, 20) - 4); }                 /* data runs past total_size */
static void m_total_big(uint8_t *m){ put32(m, 20, 0x100001); }
static void m_total_small(uint8_t *m){ put32(m, 20, 70); }

static void run_one(const char *slot, const char *refp, uint32_t mode_addr, uint32_t mode_val)
{
	uint32_t len, rlen;
	flash = slurp(slot, &len); flash_len = len;
	uint8_t *ref = slurp(refp, &rlen);
	printf("== %s (%u bytes)\n", slot, len);

	bi_image_t img;
	bi_err_t e = bi_parse(flash, len < BI_HEAD_MAX ? len : BI_HEAD_MAX, &img);
	CHECK(e == BI_OK, "parse: %s", bi_strerror(e));
	CHECK(img.total_size == len, "total_size %u vs file %u", img.total_size, len);
	printf("   name '%s' entry %#x segments %u\n", img.name, img.entry, img.n_segments);

	/* load through bi_load in 252-byte chunks (not 4-aligned multiples of anything: odd chunking) */
	memset(sim, 0xA5, sizeof sim);
	uint8_t scratch[252];
	bi_ops_t ops = { rd, wr, zr, 0 };
	e = bi_load(&img, &ops, scratch, sizeof scratch);
	CHECK(e == BI_OK, "load: %s", bi_strerror(e));

	/* compare: the reference starts at the first segment's dest */
	uint32_t base = img.seg[0].dest;
	CHECK(rlen >= img.seg[0].file_size, "reference shorter (%u) than seg0 file size (%u)", rlen, img.seg[0].file_size);
	uint32_t cmp = rlen < img.seg[0].file_size ? rlen : img.seg[0].file_size;
	uint32_t mism = 0;
	for (uint32_t i = 0; i < cmp; i++) {
		uint32_t a = base + i;
		int is_mode = mode_addr && a >= mode_addr && a < mode_addr + 4;
		if (!is_mode && sim[a - BI_DDR_BASE] != ref[i]) { if (!mism) printf("   first mismatch at %#x\n", a); mism++; }
	}
	CHECK(mism == 0, "%u bytes differ from the ELF contents", mism);
	if (mode_addr) {
		uint32_t got = get32(sim, mode_addr - BI_DDR_BASE);
		CHECK(got == mode_val, "g_run_mode %#x, expected %#x", got, mode_val);
		CHECK(get32(ref, mode_addr - base) != mode_val, "ELF already holds the patched value (test would be vacuous)");
	}
	for (uint32_t i = 0; i < img.n_segments; i++) {      /* bss zero-fill, and no spill beyond mem_size */
		const bi_segment_t *g = &img.seg[i];
		int z = 1;
		for (uint32_t k = g->file_size; k < g->mem_size; k++) z &= sim[g->dest + k - BI_DDR_BASE] == 0;
		CHECK(z, "seg %u: bss not zeroed", i);
		CHECK(g->dest + g->mem_size - BI_DDR_BASE >= SIM_SIZE || sim[g->dest + g->mem_size - BI_DDR_BASE] == 0xA5, "seg %u: wrote past mem_size", i);
	}

	/* negative: data corruption (flip one data byte): CRC mismatch, header still parses */
	flash[len / 2] ^= 0x10;
	e = bi_load(&img, &ops, scratch, sizeof scratch);
	CHECK(e == BI_ERR_DATA_CRC, "corrupt data: got %s", bi_strerror(e));
	flash[len / 2] ^= 0x10;
	e = bi_load(&img, &ops, scratch, sizeof scratch);
	CHECK(e == BI_OK, "restored: %s", bi_strerror(e));
	read_fail_at = 1000; e = bi_load(&img, &ops, scratch, sizeof scratch); read_fail_at = -1;
	CHECK(e == BI_ERR_READ, "read error: got %s", bi_strerror(e));
	/* tiny chunk (4 B) must give the same result */
	uint8_t s4[4]; memset(sim, 0xA5, sizeof sim);
	e = bi_load(&img, &ops, s4, 4);
	CHECK(e == BI_OK && memcmp(sim + (base - BI_DDR_BASE), ref, 64) == 0, "4-byte chunks: %s", bi_strerror(e));

	/* negative header cases (single-segment images: mutation offsets assume seg 0 at byte 64) */
	struct { const char *n; void (*m)(uint8_t *); int fix; bi_err_t want; } t[] = {
		{ "bad magic",            m_magic,        1, BI_ERR_MAGIC },
		{ "bad version",          m_version,      1, BI_ERR_VERSION },
		{ "n_segments 0",         m_nseg0,        1, BI_ERR_HEADER },
		{ "n_segments 9",         m_nseg9,        1, BI_ERR_HEADER },
		{ "header crc",           m_hdrcrc,       0, BI_ERR_HDR_CRC },
		{ "segment in LMB",       m_dest_lmb,     1, BI_ERR_SEG_RANGE },
		{ "segment past DDR end", m_dest_hi,      1, BI_ERR_SEG_RANGE },
		{ "dest + size wraps",    m_dest_wrap,    1, BI_ERR_SEG_RANGE },
		{ "file_size > mem_size", m_fs_gt_ms,     1, BI_ERR_SEG_RANGE },
		{ "entry outside",        m_entry_out,    1, BI_ERR_ENTRY },
		{ "entry one past seg",   m_entry_end,    1, BI_ERR_ENTRY },
		{ "entry unaligned",      m_entry_unal,   1, BI_ERR_ENTRY },
		{ "data inside table",    m_data_in_table,1, BI_ERR_SEG_DATA },
		{ "data past total",      m_data_past,    1, BI_ERR_SEG_DATA },
		{ "total_size > 1 MB",    m_total_big,    1, BI_ERR_HEADER },
		{ "total_size < table",   m_total_small,  1, BI_ERR_HEADER },
	};
	if (img.n_segments == 1) {
		for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
			e = parse_mut(flash, len, t[i].m, t[i].fix);
			CHECK(e == t[i].want, "%s: got %s, want %s", t[i].n, bi_strerror(e), bi_strerror(t[i].want));
		}
	} else printf("   (multi-segment image: mutation table skipped)\n");

	/* empty slot (erased flash) and short buffer */
	uint8_t ff[BI_HEAD_MAX]; memset(ff, 0xFF, sizeof ff);
	e = bi_parse(ff, sizeof ff, &img);
	CHECK(e == BI_ERR_EMPTY, "erased slot: got %s", bi_strerror(e));
	e = bi_parse(flash, 20, &img);
	CHECK(e == BI_ERR_HEADER, "short buffer: got %s", bi_strerror(e));
	e = bi_parse(flash, 64 + 8, &img);                       /* table cut off */
	CHECK(e == BI_ERR_HEADER, "short table: got %s", bi_strerror(e));
	memset(ff, 0, sizeof ff);
	e = bi_parse(ff, sizeof ff, &img);
	CHECK(e == BI_ERR_MAGIC, "zeroed slot: got %s", bi_strerror(e));

	free(flash); free(ref);
}

int main(int argc, char **argv)
{
	/* CRC-32 check value */
	CHECK(bi_crc32(0, (const uint8_t *)"123456789", 9) == 0xCBF43926U, "crc32 check value");
	CHECK(bi_crc32(bi_crc32(0, (const uint8_t *)"1234", 4), (const uint8_t *)"56789", 5) == 0xCBF43926U, "crc32 chaining");
	for (int i = 1; i + 3 < argc + 0; i += 4)
		run_one(argv[i], argv[i + 1], (uint32_t)strtoul(argv[i + 2], 0, 0), (uint32_t)strtoul(argv[i + 3], 0, 0));
	printf("%d checks, %d failed\n", checks, fails);
	return fails ? 1 : 0;
}
