/*
 * dac_seq.h - non-blocking DAC (AOUT) sequencer: the dac_awg_demo schedule driven by elapsed time.
 * Per waveform (sine, square, triangle; repeat) 20 s: 0-10 s log sweep 100 Hz -> 10 kHz at full
 * amplitude, 10-15 s amplitude 0 -> 100 % at 100 Hz, 15-20 s amplitude 0 -> 100 % at 10 kHz.
 * dac_seq_poll() is called once per main-loop pass and computes the parameters from the time, so
 * it stays on schedule whatever the pass time; registers are written only when the value changes.
 * Real-mode, full-app only (needs the dac_awg core + the generated dac_awg_regs.h).
 */
#ifndef DAC_SEQ_H
#define DAC_SEQ_H

#include <stdint.h>

/* 0 = core found and configured, -1 = ID mismatch (WARN logged; dac_seq_poll() then does nothing). */
int  dac_seq_init(void);
/* now = systime_now() ticks. The first call defines t = 0. */
void dac_seq_poll(uint64_t now);
/* Current state as text: compact = "sine/12.3kHz/100%" (UART), else "sine 12.3 kHz 100%" (panel). */
void dac_seq_text(char *buf, unsigned cap, int compact);

#endif /* DAC_SEQ_H */
