/*
 * adc_dma.h - axi_dma_adc (AXI DMA 7.1, S2MM only, simple mode, 23-bit length), polled.
 * One transfer per record packet: arm with a buffer >= the packet, the transfer ends at TLAST,
 * the received byte count is read back from S2MM_LENGTH.
 */
#ifndef ADC_DMA_H
#define ADC_DMA_H

#include <stdint.h>

typedef enum { ADC_DMA_BUSY = 0, ADC_DMA_DONE, ADC_DMA_ERROR } adc_dma_state_t;

int             adc_dma_init(void);                        /* reset, IRQs off; 0 = ok */
int             adc_dma_arm(uintptr_t buf, uint32_t len);   /* start one S2MM transfer; 0 = ok */
adc_dma_state_t adc_dma_poll(void);
uint32_t        adc_dma_bytes(void);                        /* bytes of the finished transfer */
uint32_t        adc_dma_status(void);                       /* raw S2MM_DMASR */
int             adc_dma_reset(void);                        /* after an error / timeout; 0 = ok */

#endif /* ADC_DMA_H */
