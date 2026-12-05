/*
 * ddr_test - DDR3 (MIG) bus and full-range memory test, 0x80000000..0x8FFFFFFF
 *
 * Runs ENTIRELY from LMB BRAM (see lscript.ld: every section in lmb_bram_0),
 * so the whole 256 MB of DDR is available for testing.
 *
 * D-cache: on MicroBlaze V the BSP's Xil_DCacheDisable() is an EMPTY macro, so the cache
 * stays on. It is write-through (C_DCACHE_USE_WRITEBACK 0), so every write reaches DDR; every
 * read is forced to come from DDR by invalidating first: rd() per access for the small tests,
 * one Xil_DCacheInvalidate() before each full-range verify pass (8 KB cache << 256 MB, each
 * line is then read exactly once). Keeping the cache on also keeps DDR traffic on M_AXI_DC,
 * the only port the BD connects to the MIG.
 *
 * Print format: INFO/WARN/ERROR [ddr_test::function] message
 * No timing output: xiltimer pulls in too much code for the 16 KB LMB.
 */
#include "xparameters.h"
#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_cache.h"

#define INFO(fmt, ...)  xil_printf("INFO [ddr_test::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [ddr_test::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

#define DDR_BASE        0x80000000U
#define DDR_SIZE        0x10000000U
#define DDR_WORDS       (DDR_SIZE / 4U)
#define PROGRESS_BYTES  0x01000000U          /* report every 16 MB */
#define PROGRESS_WORDS  (PROGRESS_BYTES / 4U)
#define MAX_REPORT      16U
/* 7-segment status codes (reg0[15:0] = 4 hex digits, bits 15:12 leftmost). The boot code is
 * written before anything else, so the display proves the app started even if UART is dead. */
#define SEVEN_SEG_ADDR  XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define SEG_BOOT        0x0DD0U   /* "0DD0": ddr_test booted, tests running */
#define SEG_PASS        0x0DD3U   /* "0DD3": all tests passed */
#define SEG_FAIL        0xFA11U   /* "FA11": at least one test failed */

static volatile u32 *const ddr = (volatile u32 *)DDR_BASE;

static u32 err_count;     /* errors in the current test */
static u32 reported;      /* failures printed in the current test */

/* Read one word from DDR, never from the cache (invalidate its line first). */
static u32 rd(volatile u32 *p)
{
	Xil_DCacheInvalidateRange((UINTPTR)p, 4);
	return *p;
}

static void fail(volatile void *addr, u32 expected, u32 actual)
{
	err_count++;
	if (reported < MAX_REPORT) {
		reported++;
		ERROR("addr=0x%08x expected=0x%08x actual=0x%08x xor=0x%08x",
		      (u32)(UINTPTR)addr, expected, actual, expected ^ actual);
	}
}

static void test_begin(const char *name)
{
	err_count = 0;
	reported = 0;
	INFO("--- %s ---", name);
}

static u32 test_end(const char *name)
{
	if (err_count)
		ERROR("%s FAIL errors=%u", name, err_count);
	else
		INFO("%s PASS", name);
	return err_count;
}

/* Test 1: data bus walking ones / zeros at several addresses */
static u32 test_data_bus(void)
{
	static const u32 offs[] = { 0x0, 0x1, 0x1000, 0x3FFFFFF };
	u32 i, bit, pat, v;

	test_begin("data bus walking 1/0");
	for (i = 0; i < sizeof(offs) / sizeof(offs[0]); i++) {
		volatile u32 *p = &ddr[offs[i]];
		for (bit = 0; bit < 32; bit++) {
			pat = 1U << bit;
			*p = pat;
			v = rd(p);
			if (v != pat)
				fail(p, pat, v);
			pat = ~pat;
			*p = pat;
			v = rd(p);
			if (v != pat)
				fail(p, pat, v);
		}
	}
	return test_end("data bus");
}

/* Test 2: address bus, power-of-two word offsets (Barr) */
static u32 test_addr_bus(void)
{
	const u32 pat = 0xAAAAAAAAU, anti = 0x55555555U;
	u32 off, t, v;

	test_begin("address bus power-of-two");
	ddr[0] = pat;
	for (off = 1; off < DDR_WORDS; off <<= 1)
		ddr[off] = pat;

	/* Stuck-high address line: base shows the antipattern */
	ddr[0] = anti;
	for (off = 1; off < DDR_WORDS; off <<= 1) {
		v = rd(&ddr[off]);
		if (v != pat)
			fail(&ddr[off], pat, v);
	}
	ddr[0] = pat;

	/* Stuck-low / shorted: write antipattern at each offset in turn */
	for (t = 1; t < DDR_WORDS; t <<= 1) {
		ddr[t] = anti;
		v = rd(&ddr[0]);
		if (v != pat)
			fail(&ddr[0], pat, v);
		for (off = 1; off < DDR_WORDS; off <<= 1) {
			v = rd(&ddr[off]);
			if (off != t && v != pat)
				fail(&ddr[off], pat, v);
		}
		v = rd(&ddr[t]);
		if (v != anti)
			fail(&ddr[t], anti, v);
		ddr[t] = pat;
	}
	return test_end("address bus");
}

/* Test 3: full-range address-in-address, pattern = addr ^ xor_mask */
static u32 test_addr_in_addr(const char *name, u32 xor_mask)
{
	u32 i, exp, v;

	test_begin(name);
	for (i = 0; i < DDR_WORDS; i++) {
		ddr[i] = (DDR_BASE + (i << 2)) ^ xor_mask;
		if ((i % PROGRESS_WORDS) == PROGRESS_WORDS - 1)
			INFO("write at 0x%08x, %u MB done", DDR_BASE + (i << 2),
			     ((i + 1) << 2) >> 20);
	}
	Xil_DCacheInvalidate();   /* verify reads must miss and come from DDR */
	for (i = 0; i < DDR_WORDS; i++) {
		exp = (DDR_BASE + (i << 2)) ^ xor_mask;
		v = ddr[i];
		if (v != exp)
			fail(&ddr[i], exp, v);
		if ((i % PROGRESS_WORDS) == PROGRESS_WORDS - 1)
			INFO("verify at 0x%08x, %u MB done, errors=%u",
			     DDR_BASE + (i << 2), ((i + 1) << 2) >> 20, err_count);
	}
	return test_end(name);
}

/* Test 4: byte / halfword lanes (checks DM / byte-enable lines) */
static u32 test_lanes(void)
{
	volatile u8 *b = (volatile u8 *)&ddr[0x100];
	volatile u16 *h = (volatile u16 *)&ddr[0x100];
	u32 i, v, exp;

	test_begin("byte/halfword lanes");
	for (i = 0; i < 4; i++) {
		ddr[0x100] = 0xFFFFFFFFU;
		b[i] = 0x00;
		exp = 0xFFFFFFFFU & ~(0xFFU << (8 * i));
		v = rd(&ddr[0x100]);
		if (v != exp)
			fail(&ddr[0x100], exp, v);

		ddr[0x100] = 0x00000000U;
		b[i] = (u8)(0xA5 + i);
		exp = (u32)(u8)(0xA5 + i) << (8 * i);
		v = rd(&ddr[0x100]);
		if (v != exp)
			fail(&ddr[0x100], exp, v);
	}
	for (i = 0; i < 2; i++) {
		ddr[0x100] = 0xFFFFFFFFU;
		h[i] = 0x0000;
		exp = 0xFFFFFFFFU & ~(0xFFFFU << (16 * i));
		v = rd(&ddr[0x100]);
		if (v != exp)
			fail(&ddr[0x100], exp, v);

		ddr[0x100] = 0x00000000U;
		h[i] = 0xBEEF;
		exp = 0xBEEFU << (16 * i);
		v = rd(&ddr[0x100]);
		if (v != exp)
			fail(&ddr[0x100], exp, v);
	}
	return test_end("lanes");
}

int main(void)
{
	u32 total = 0;

	Xil_Out32(SEVEN_SEG_ADDR, SEG_BOOT);   /* first: boot proof without UART */
	/* No Xil_DCacheDisable(): it is a no-op on MicroBlaze V (see header comment). */
	Xil_DCacheInvalidate();
	INFO("DDR test 0x%08x..0x%08x (%u MB), running from LMB (7-seg %04x)",
	     (u32)DDR_BASE, (u32)(DDR_BASE + DDR_SIZE - 1), (u32)(DDR_SIZE >> 20), SEG_BOOT);

	total += test_data_bus();
	total += test_addr_bus();
	total += test_lanes();
	total += test_addr_in_addr("address-in-address", 0);
	total += test_addr_in_addr("inverse address-in-address", 0xFFFFFFFFU);

	if (total == 0) {
		INFO("RESULT PASS");
		Xil_Out32(SEVEN_SEG_ADDR, SEG_PASS);
	} else {
		ERROR("RESULT FAIL errors=%u", total);
		Xil_Out32(SEVEN_SEG_ADDR, SEG_FAIL);
	}
	while (1)
		;
	return 0;
}
