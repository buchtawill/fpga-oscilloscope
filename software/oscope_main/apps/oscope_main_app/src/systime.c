/*
 * systime.c - wrap-extended `time` CSR (see systime.h).
 */
#include "systime.h"
#include "xil_types.h"
#include "xpseudo_asm.h"   /* rdtime() (uses u32) */
#include "ddr_map.h"       /* HW_CPU_HZ */

static uint32_t last_lo;
static uint32_t hi;
static uint64_t t0;

void systime_init(void)
{
	last_lo = rdtime();
	hi = 0;
	t0 = 0;
	t0 = systime_now();
}

uint64_t systime_now(void)
{
	uint32_t lo = rdtime();

	if (lo < last_lo)
		hi++;
	last_lo = lo;
	return ((((uint64_t)hi) << 32) | lo) - t0;
}

uint32_t systime_hz(void)
{
	return HW_CPU_HZ;
}

uint32_t systime_ticks_to_us(uint64_t ticks)
{
	return (uint32_t)((ticks * 1000000ULL) / HW_CPU_HZ);
}

uint32_t systime_ticks_to_ms(uint64_t ticks)
{
	return (uint32_t)((ticks * 1000ULL) / HW_CPU_HZ);
}

uint64_t systime_us_to_ticks(uint32_t us)
{
	return ((uint64_t)us * HW_CPU_HZ) / 1000000ULL;
}
