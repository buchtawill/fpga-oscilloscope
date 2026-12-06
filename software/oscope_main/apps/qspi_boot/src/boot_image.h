/*
 * boot_image.h - app image format v1 for the QSPI boot flow (agents/sw/qspi_boot.md).
 * Shared by scripts/pack_app.py (writer), the qspi_boot bootloader and the host test: portable C,
 * no hardware access, no libc beyond stdint/stddef.
 *
 * Little-endian image, one flash slot (<= 1 MB):
 *   header (64 B): 0 magic "OSBI" 0x4942534F  4 version(1)  8 header_size(64)  12 n_segments
 *                  16 entry  20 total_size (header + table + data)  24 data_crc32 (bytes 64..total_size)
 *                  28 hdr_crc32 (header, this field read as 0)  32 name[32] (NUL terminated)
 *   segment table (16 B each, right after the header):
 *                  0 dest  4 file_size  8 mem_size  12 data_offset (from image start)
 *   data: segment bytes in table order (4-byte aligned, zero padding between).
 */
#ifndef BOOT_IMAGE_H
#define BOOT_IMAGE_H

#include <stddef.h>
#include <stdint.h>

#define BI_MAGIC        0x4942534FU
#define BI_VERSION      1U
#define BI_HEADER_SIZE  64U
#define BI_SEG_SIZE     16U
#define BI_MAX_SEGMENTS 8U
#define BI_MAX_IMAGE    0x100000U     /* one slot */
#define BI_HEAD_MAX     (BI_HEADER_SIZE + BI_MAX_SEGMENTS * BI_SEG_SIZE)   /* header + biggest table */

/* Segments must lie in DDR (anything in the LMB would overwrite the running bootloader). */
#define BI_DDR_BASE     0x80000000U
#define BI_DDR_SIZE     0x10000000U

typedef enum {
	BI_OK = 0,
	BI_ERR_EMPTY,        /* erased flash (magic 0xFFFFFFFF) */
	BI_ERR_MAGIC,
	BI_ERR_VERSION,
	BI_ERR_HEADER,       /* header_size / n_segments / total_size out of range */
	BI_ERR_HDR_CRC,
	BI_ERR_SEG_RANGE,    /* segment outside DDR, or file_size > mem_size */
	BI_ERR_SEG_DATA,     /* segment data outside the image / overlapping / before the table */
	BI_ERR_ENTRY,        /* entry not inside a segment (or unaligned) */
	BI_ERR_READ,         /* flash read callback failed */
	BI_ERR_DATA_CRC,
	BI_ERR_COUNT
} bi_err_t;

typedef struct {
	uint32_t dest, file_size, mem_size, data_offset;
} bi_segment_t;

typedef struct {
	uint32_t version, n_segments, entry, total_size, data_crc, hdr_crc;
	char name[32];
	bi_segment_t seg[BI_MAX_SEGMENTS];
} bi_image_t;

/* Standard CRC-32 (reflected 0xEDB88320, init/xorout 0xFFFFFFFF). Start with crc = 0; chain calls. */
uint32_t bi_crc32(uint32_t crc, const uint8_t *buf, size_t len);

/* Name of an error code ("magic", ...). */
const char *bi_strerror(bi_err_t e);

/*
 * Parse + validate the first len bytes of a slot (>= BI_HEADER_SIZE + n_segments * BI_SEG_SIZE,
 * i.e. pass BI_HEAD_MAX bytes or the whole image). Checks magic, version, header CRC, sizes,
 * segment ranges (DDR window, no overflow), data placement (increasing, inside total_size) and
 * the entry. Does not check the data CRC (bi_load does).
 */
bi_err_t bi_parse(const uint8_t *buf, size_t len, bi_image_t *img);

/* Callbacks of bi_load: flash read at an image offset, DDR write / zero-fill at an address. */
typedef struct {
	int  (*read)(void *ctx, uint32_t offset, uint8_t *buf, uint32_t n);    /* 0 = ok */
	void (*write)(void *ctx, uint32_t addr, const uint8_t *src, uint32_t n);
	void (*zero)(void *ctx, uint32_t addr, uint32_t n);
	void *ctx;
} bi_ops_t;

/*
 * Stream the image data (offset 64 .. total_size) in chunks of at most chunk_len bytes through
 * scratch, computing the data CRC over everything and writing each segment's bytes via ops->write
 * while they pass; then zero-fill each segment up to mem_size. BI_ERR_DATA_CRC if the CRC differs
 * (the segments were already written: the caller must not jump). scratch_len >= 4, multiple of 4.
 */
bi_err_t bi_load(const bi_image_t *img, const bi_ops_t *ops, uint8_t *scratch, uint32_t scratch_len);

#endif /* BOOT_IMAGE_H */
