/* boot_image.c - see boot_image.h. Portable: built into the bootloader and the host test. */
#include "boot_image.h"

static uint32_t le32(const uint8_t *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

uint32_t bi_crc32(uint32_t crc, const uint8_t *buf, size_t len)
{
	crc = ~crc;
	while (len--) {
		crc ^= *buf++;
		for (int i = 0; i < 8; i++)
			crc = (crc >> 1) ^ (0xEDB88320U & (0U - (crc & 1U)));
	}
	return ~crc;
}

const char *bi_strerror(bi_err_t e)
{
	static const char *const names[BI_ERR_COUNT] = {
		"ok", "empty", "magic", "version", "header", "hdr_crc",
		"seg_range", "seg_data", "entry", "read", "data_crc",
	};
	return (unsigned)e < BI_ERR_COUNT ? names[e] : "?";
}

static int in_ddr(uint32_t addr, uint32_t size)
{
	return addr >= BI_DDR_BASE && addr - BI_DDR_BASE <= BI_DDR_SIZE && size <= BI_DDR_SIZE - (addr - BI_DDR_BASE);
}

bi_err_t bi_parse(const uint8_t *buf, size_t len, bi_image_t *img)
{
	if (len < BI_HEADER_SIZE)
		return BI_ERR_HEADER;
	uint32_t magic = le32(buf);
	if (magic == 0xFFFFFFFFU)
		return BI_ERR_EMPTY;
	if (magic != BI_MAGIC)
		return BI_ERR_MAGIC;
	if (le32(buf + 4) != BI_VERSION)
		return BI_ERR_VERSION;
	uint32_t n = le32(buf + 12);
	if (le32(buf + 8) != BI_HEADER_SIZE || n < 1 || n > BI_MAX_SEGMENTS)
		return BI_ERR_HEADER;
	uint32_t table_end = BI_HEADER_SIZE + n * BI_SEG_SIZE;
	uint32_t total = le32(buf + 20);
	if (total < table_end || total > BI_MAX_IMAGE || len < table_end)
		return BI_ERR_HEADER;

	/* header CRC with the hdr_crc field read as zero */
	uint8_t hdr[BI_HEADER_SIZE];
	for (uint32_t i = 0; i < BI_HEADER_SIZE; i++)
		hdr[i] = (i >= 28 && i < 32) ? 0 : buf[i];
	img->hdr_crc = le32(buf + 28);
	if (bi_crc32(0, hdr, BI_HEADER_SIZE) != img->hdr_crc)
		return BI_ERR_HDR_CRC;

	img->version = BI_VERSION;
	img->n_segments = n;
	img->entry = le32(buf + 16);
	img->total_size = total;
	img->data_crc = le32(buf + 24);
	for (int i = 0; i < 32; i++)
		img->name[i] = (char)buf[32 + i];
	img->name[31] = 0;

	uint32_t prev_end = table_end;
	int entry_ok = 0;
	for (uint32_t i = 0; i < n; i++) {
		const uint8_t *s = buf + BI_HEADER_SIZE + i * BI_SEG_SIZE;
		bi_segment_t *g = &img->seg[i];
		g->dest = le32(s);
		g->file_size = le32(s + 4);
		g->mem_size = le32(s + 8);
		g->data_offset = le32(s + 12);
		if (g->file_size > g->mem_size || g->mem_size == 0 || !in_ddr(g->dest, g->mem_size))
			return BI_ERR_SEG_RANGE;
		if (g->data_offset < prev_end || g->data_offset > total || g->file_size > total - g->data_offset)
			return BI_ERR_SEG_DATA;
		prev_end = g->data_offset + g->file_size;
		if (img->entry >= g->dest && img->entry - g->dest < g->mem_size)
			entry_ok = 1;
	}
	if (!entry_ok || (img->entry & 3U))
		return BI_ERR_ENTRY;
	return BI_OK;
}

bi_err_t bi_load(const bi_image_t *img, const bi_ops_t *ops, uint8_t *scratch, uint32_t scratch_len)
{
	uint32_t crc = 0;
	uint32_t off = BI_HEADER_SIZE;

	while (off < img->total_size) {
		uint32_t n = img->total_size - off;
		if (n > scratch_len)
			n = scratch_len;
		if (ops->read(ops->ctx, off, scratch, n))
			return BI_ERR_READ;
		crc = bi_crc32(crc, scratch, n);
		for (uint32_t i = 0; i < img->n_segments; i++) {
			const bi_segment_t *g = &img->seg[i];
			uint32_t s = g->data_offset, e = g->data_offset + g->file_size;
			uint32_t lo = s > off ? s : off, hi = e < off + n ? e : off + n;
			if (lo < hi)
				ops->write(ops->ctx, g->dest + (lo - s), scratch + (lo - off), hi - lo);
		}
		off += n;
	}
	for (uint32_t i = 0; i < img->n_segments; i++) {
		const bi_segment_t *g = &img->seg[i];
		if (g->mem_size > g->file_size)
			ops->zero(ops->ctx, g->dest + g->file_size, g->mem_size - g->file_size);
	}
	return crc == img->data_crc ? BI_OK : BI_ERR_DATA_CRC;
}
