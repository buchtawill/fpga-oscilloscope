/*
 * adc_dma.c - S2MM simple-mode transfers with the XAxiDma driver (see adc_dma.h).
 */
#include "adc_dma.h"
#include "ddr_map.h"
#include "log.h"
#include "xaxidma.h"
#include "xaxidma_hw.h"

#define RESET_POLLS 100000U

static XAxiDma dma;

static uint32_t rx_reg(uint32_t off)
{
	return XAxiDma_ReadReg(HW_ADC_DMA_BASE, XAXIDMA_RX_OFFSET + off);
}

int adc_dma_reset(void)
{
	uint32_t i;

	XAxiDma_Reset(&dma);
	for (i = 0; i < RESET_POLLS; i++)
		if (XAxiDma_ResetIsDone(&dma))
			break;
	if (i == RESET_POLLS) {
		ERROR("S2MM reset timeout, SR=0x%08x", rx_reg(XAXIDMA_SR_OFFSET));
		return -1;
	}
	XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
	return 0;
}

int adc_dma_init(void)
{
	XAxiDma_Config *cfg = XAxiDma_LookupConfig(HW_ADC_DMA_BASE);
	int st;

	if (cfg == NULL) {
		ERROR("XAxiDma_LookupConfig failed for base 0x%08x", (u32)HW_ADC_DMA_BASE);
		return -1;
	}
	st = XAxiDma_CfgInitialize(&dma, cfg);
	if (st != XST_SUCCESS) {
		ERROR("XAxiDma_CfgInitialize failed (%d)", st);
		return -1;
	}
	if (XAxiDma_HasSg(&dma)) {
		ERROR("axi_dma_adc is in SG mode, expected simple mode");
		return -1;
	}
	if (adc_dma_reset() != 0)
		return -1;
	INFO("axi_dma_adc at 0x%08x: S2MM simple mode, length width %u bits, SR=0x%08x",
	     (u32)HW_ADC_DMA_BASE, (u32)XPAR_XAXIDMA_0_SG_LENGTH_WIDTH, rx_reg(XAXIDMA_SR_OFFSET));
	return 0;
}

int adc_dma_arm(uintptr_t buf, uint32_t len)
{
	uint32_t st;

	/* Clear a completion flag left from the previous transfer (W1C). */
	XAxiDma_IntrAckIrq(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
	st = XAxiDma_SimpleTransfer(&dma, (UINTPTR)buf, len, XAXIDMA_DEVICE_TO_DMA);
	if (st != XST_SUCCESS) {
		ERROR("XAxiDma_SimpleTransfer(0x%08x, %u) failed (%u), SR=0x%08x",
		      (u32)buf, len, st, rx_reg(XAXIDMA_SR_OFFSET));
		return -1;
	}
	return 0;
}

adc_dma_state_t adc_dma_poll(void)
{
	uint32_t sr = rx_reg(XAXIDMA_SR_OFFSET);

	if (sr & XAXIDMA_ERR_ALL_MASK)
		return ADC_DMA_ERROR;
	if (sr & (XAXIDMA_IDLE_MASK | XAXIDMA_IRQ_IOC_MASK))
		return ADC_DMA_DONE;
	return ADC_DMA_BUSY;
}

uint32_t adc_dma_bytes(void)
{
	return rx_reg(XAXIDMA_BUFFLEN_OFFSET);
}

uint32_t adc_dma_status(void)
{
	return rx_reg(XAXIDMA_SR_OFFSET);
}
