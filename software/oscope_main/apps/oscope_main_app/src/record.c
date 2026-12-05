/*
 * record.c - record packet parsing and self-checks (see record.h).
 */
#include "record.h"

static inline uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static inline uint32_t rd32(const uint8_t *p) { return (uint32_t)rd16(p) | ((uint32_t)rd16(p + 2) << 16); }
static inline uint64_t rd64(const uint8_t *p) { return (uint64_t)rd32(p) | ((uint64_t)rd32(p + 4) << 32); }

rec_status_t record_parse(const uint8_t *buf, uint32_t bytes, rec_t *out)
{
	const uint8_t *t;

	out->bytes = bytes;
	out->words = (const uint16_t *)(const void *)(buf + REC_HDR_BYTES);
	out->n = 0;
	if (bytes < REC_HDR_BYTES + REC_TRL_BYTES)
		return REC_ERR_SHORT;

	out->hdr.flags        = rd16(buf + REC_HDR_FLAGS);
	out->hdr.seq          = rd16(buf + REC_HDR_SEQ);
	out->hdr.n_requested  = rd32(buf + REC_HDR_N_SAMPLES);
	out->hdr.pre_len      = rd32(buf + REC_HDR_PRE_LEN);
	out->hdr.timestamp    = rd64(buf + REC_HDR_TIMESTAMP);
	out->hdr.decim_factor = rd16(buf + REC_HDR_DECIM);
	out->hdr.avg_log2     = buf[REC_HDR_AVG_LOG2];

	t = buf + bytes - REC_TRL_BYTES;
	out->trl.min      = (int16_t)rd16(t + REC_TRL_MIN);
	out->trl.max      = (int16_t)rd16(t + REC_TRL_MAX);
	out->trl.or_count = rd32(t + REC_TRL_OR_COUNT);
	out->trl.sum      = (int64_t)rd64(t + REC_TRL_SUM);
	out->trl.n_sent   = rd32(t + REC_TRL_N_SENT);
	out->trl.status   = rd16(t + REC_TRL_STATUS);

	if (REC_BYTES(out->trl.n_sent) != bytes)
		return REC_ERR_LENGTH;
	out->n = out->trl.n_sent;
	if ((out->trl.status & REC_STAT_ABORTED) || !(out->trl.status & REC_STAT_COMPLETE))
		return REC_ERR_ABORTED;
	if (out->trl.n_sent != out->hdr.n_requested)
		return REC_ERR_COUNT;
	return REC_OK;
}

rec_status_t record_check_stats(const rec_t *r)
{
	int16_t mn = 0x7FFE, mx = (int16_t)0x8000;
	int64_t sum = 0;
	uint32_t orc = 0, i;

	for (i = 0; i < r->n; i++) {
		uint16_t w = r->words[i];
		int16_t v = rec_word_q15(w);
		if (v < mn) mn = v;
		if (v > mx) mx = v;
		sum += v;
		orc += w & 1U;
	}
	if (mn != r->trl.min || mx != r->trl.max || sum != r->trl.sum || orc != r->trl.or_count ||
	    ((r->trl.status & REC_STAT_ANY_OR) != 0) != (orc != 0))
		return REC_ERR_STATS;
	return REC_OK;
}

const char *record_status_str(rec_status_t st)
{
	switch (st) {
	case REC_OK:          return "ok";
	case REC_ERR_SHORT:   return "short packet";
	case REC_ERR_LENGTH:  return "length mismatch";
	case REC_ERR_ABORTED: return "aborted/incomplete";
	case REC_ERR_COUNT:   return "sample count mismatch";
	case REC_ERR_STATS:   return "trailer stats mismatch";
	}
	return "?";
}
