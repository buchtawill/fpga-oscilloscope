/*
 * systime.h - 64-bit time from the RISC-V `time` CSR (counts CPU clocks, 87.5 MHz here).
 * The CSR read is 32 bit (wraps every ~49 s); systime_now() extends it and must be called
 * at least once per wrap period (the main loop does, many times per second).
 */
#ifndef SYSTIME_H
#define SYSTIME_H

#include <stdint.h>

void     systime_init(void);
uint64_t systime_now(void);                  /* ticks since systime_init() */
uint32_t systime_hz(void);                   /* ticks per second */
uint32_t systime_ticks_to_us(uint64_t ticks);
uint32_t systime_ticks_to_ms(uint64_t ticks);
uint64_t systime_us_to_ticks(uint32_t us);

#endif /* SYSTIME_H */
