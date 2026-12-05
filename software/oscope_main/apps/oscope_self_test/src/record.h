/*
 * record.h - one ad9215_capture record packet as written to DDR by axi_dma_adc.
 * Layout (16-bit little-endian words; rdl/ad9215_capture.rdl header comment, rtl/ad9215_readout.sv):
 *   32-byte header | n_sent sample words | 24-byte trailer (TLAST on its last word)
 * The layout is not part of the generated register header, so its offsets live here only.
 * Pure C (host-testable).
 */
#ifndef RECORD_H
#define RECORD_H

#include <stdint.h>

#define REC_HDR_BYTES   32U
#define REC_TRL_BYTES   24U
#define REC_BYTES(n)    (REC_HDR_BYTES + 2U * (uint32_t)(n) + REC_TRL_BYTES)

/* Header byte offsets */
#define REC_HDR_FLAGS        0U   /* u16: [5:0] AFE, [7:6] DECIM_MODE, [8] AUTO_TRIG, [9] FORCED */
#define REC_HDR_SEQ          2U   /* u16 */
#define REC_HDR_N_SAMPLES    4U   /* u32: PRE_LEN + POST_LEN requested */
#define REC_HDR_PRE_LEN      8U   /* u32: index of the trigger sample */
#define REC_HDR_TIMESTAMP   12U   /* u64: adc_clk cycle of the trigger */
#define REC_HDR_DECIM       20U   /* u16: DECIM_FACTOR used */
#define REC_HDR_AVG_LOG2    22U   /* u8 */
#define REC_FLAG_AFE_MASK    0x003FU
#define REC_FLAG_DECIM_SHIFT 6U
#define REC_FLAG_AUTO        0x0100U
#define REC_FLAG_FORCED      0x0200U

/* Trailer byte offsets (relative to the trailer start) */
#define REC_TRL_MIN          0U   /* s16, OR bit masked */
#define REC_TRL_MAX          2U   /* s16 */
#define REC_TRL_OR_COUNT     4U   /* u32 */
#define REC_TRL_SUM          8U   /* s64 of (word & ~1) */
#define REC_TRL_N_SENT      16U   /* u32 */
#define REC_TRL_STATUS      20U   /* u16: [0] COMPLETE, [1] ABORTED, [2] ANY_OR */
#define REC_STAT_COMPLETE    0x0001U
#define REC_STAT_ABORTED     0x0002U
#define REC_STAT_ANY_OR      0x0004U

typedef struct {
	uint16_t flags;
	uint16_t seq;
	uint32_t n_requested;
	uint32_t pre_len;
	uint64_t timestamp;
	uint16_t decim_factor;
	uint8_t  avg_log2;
} rec_header_t;

typedef struct {
	int16_t  min, max;      /* sample-word scale (code << 6) */
	uint32_t or_count;
	int64_t  sum;
	uint32_t n_sent;
	uint16_t status;
} rec_trailer_t;

typedef struct {
	rec_header_t   hdr;
	rec_trailer_t  trl;
	const uint16_t *words;  /* n sample words, in the DMA buffer */
	uint32_t       n;
	uint32_t       bytes;   /* packet length received */
} rec_t;

typedef enum {
	REC_OK = 0,
	REC_ERR_SHORT,        /* fewer bytes than header + trailer */
	REC_ERR_LENGTH,       /* bytes != 32 + 2 * n_sent + 24 */
	REC_ERR_ABORTED,      /* trailer ABORTED or not COMPLETE */
	REC_ERR_COUNT,        /* n_sent != n_requested */
	REC_ERR_STATS,        /* trailer min / max / sum / OR count != software recount */
} rec_status_t;

/* Parse and validate the packet structure (length, status, counts). */
rec_status_t record_parse(const uint8_t *buf, uint32_t bytes, rec_t *out);
/* Recount min / max / sum / OR over the samples and compare with the trailer. */
rec_status_t record_check_stats(const rec_t *r);
const char  *record_status_str(rec_status_t st);

/* Sample word: [15:1] signed left-justified (10-bit code in [15:6]), [0] overrange. */
static inline int16_t rec_word_q15(uint16_t w) { return (int16_t)(w & 0xFFFEU); }
static inline int16_t rec_word_code(uint16_t w) { return (int16_t)((int16_t)w >> 6); }
static inline int     rec_word_or(uint16_t w) { return (int)(w & 1U); }

#endif /* RECORD_H */
