/*
 * ddr_map.h - fixed DDR buffers and hardware bases used by oscope_self_test.
 * DDR: 256 MB at 0x8000_0000 (mig_7series_0); the ELF is linked at the
 * start of DDR (default lscript.ld), everything below lives well above it.
 */
#ifndef DDR_MAP_H
#define DDR_MAP_H

#include "xparameters.h"

/* Hardware bases (xparameters.h, SDT flow). */
#define HW_VDMA_BASE        XPAR_XAXIVDMA_0_BASEADDR
#define HW_ADC_DMA_BASE     XPAR_XAXIDMA_0_BASEADDR        /* axi_dma_adc */
#define HW_CAPTURE_BASE     XPAR_AD9215_CAPTURE_0_BASEADDR
#define HW_VID_GPIO_BASE    XPAR_AXI_GPIO_VID_BASEADDR
#define HW_SEVEN_SEG_BASE   XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define HW_CPU_HZ           XPAR_CPU_CORE_CLOCK_FREQ_HZ

/* Video geometry (fixed 1080p VTC). */
#define FB_WIDTH            1920U
#define FB_HEIGHT           1080U
#define FB_BPP              3U                      /* packed BGR24 */
#define FB_STRIDE           (FB_WIDTH * FB_BPP)     /* 5760 */
#define FB_BYTES            (FB_STRIDE * FB_HEIGHT) /* 6,220,800 */

/* DDR buffers. */
#define DDR_FB_BASE         0x81000000U  /* framebuffer, scanned out by VDMA (as color_bars) */
#define DDR_BG_BASE         0x81800000U  /* background copy: graticule + static labels */
#define DDR_REC_BASE_A      0x82000000U  /* record buffer A (DMA S2MM) */
#define DDR_REC_BASE_B      0x82020000U  /* record buffer B */
#define DDR_REC_BUF_BYTES   0x20000U     /* 128 KB >= 32 + 2 * 32768 + 24 */

#endif /* DDR_MAP_H */
