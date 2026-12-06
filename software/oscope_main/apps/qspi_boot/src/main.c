/*
 * qspi_boot - first-stage bootloader (agents/sw/qspi_boot.md). Runs from the LMB BRAM init content
 * (baked into the bitstream with updatemem), reads an app image (boot_image.h) from a slot of the
 * config flash S25FL128L through axi_quad_spi, copies it into DDR and jumps to it.
 * Register-level drivers only (no XSpi/XGpio), polled, everything in the LMB (no DDR sections).
 *
 * Slot = {BTN1, BTN0} (active high). Bad / empty slot -> fall back to slot 0 -> halt with error.
 * 7-seg: 0xB00s while loading slot s; 0xE s 0 e (e = bi_err_t code) on halt.
 * Print format: INFO/WARN/ERROR [qspi_boot::function] message
 */
#include <stdint.h>
#include "xparameters.h"
#include "xil_io.h"
#include "xil_cache.h"
#include "xil_printf.h"
#include "boot_image.h"

#define INFO(fmt, ...)  xil_printf("INFO [qspi_boot::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define WARN(fmt, ...)  xil_printf("WARN [qspi_boot::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [qspi_boot::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

/* ---- hardware bases: xparameters.h when the BD has the instances (names axi_qspi_flash /
 * axi_gpio_btn), else the planned addresses; -DQSPI_BASE=... / -DGPIO_BTN_BASE=... override. ---- */
#ifndef QSPI_BASE
#ifdef XPAR_AXI_QSPI_FLASH_BASEADDR
#define QSPI_BASE      XPAR_AXI_QSPI_FLASH_BASEADDR
#else
#define QSPI_BASE      0x44A30000U
#endif
#endif
#ifndef GPIO_BTN_BASE
#ifdef XPAR_AXI_GPIO_BTN_BASEADDR
#define GPIO_BTN_BASE  XPAR_AXI_GPIO_BTN_BASEADDR
#else
#define GPIO_BTN_BASE  0x40010000U
#endif
#endif
#ifndef SEVEN_SEG_BASE
#ifdef XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#define SEVEN_SEG_BASE XPAR_AXI_SEVEN_SEG_V1_0_0_BASEADDR
#else
#define SEVEN_SEG_BASE 0x00010000U
#endif
#endif
#ifdef XPAR_CPU_CORE_CLOCK_FREQ_HZ
#define CPU_HZ         XPAR_CPU_CORE_CLOCK_FREQ_HZ
#else
#define CPU_HZ         87500000U
#endif

/* axi_gpio: DATA (ch1 = buttons, bit0 = BTN0), DATA2 (ch2 = MIG init_calib_complete, bit0) */
#define GPIO_DATA      0x0U
#define GPIO_DATA2     0x8U

/* axi_quad_spi (standard-mode registers, FIFO depth 256) */
#define SPI_SRR        0x40U
#define SPI_CR         0x60U
#define SPI_SR         0x64U
#define SPI_DTR        0x68U
#define SPI_DRR        0x6CU
#define SPI_SSR        0x70U
#define SRR_RESET      0x0000000AU
#define CR_SPE         0x002U
#define CR_MASTER      0x004U
#define CR_TX_RST      0x020U
#define CR_RX_RST      0x040U
#define CR_MANUAL_SS   0x080U
#define CR_INHIBIT     0x100U     /* CPOL = CPHA = 0, MSB first: bits 3, 4, 9 clear */
#define SR_RX_EMPTY    0x01U
#define SPI_FIFO       256U
#define SPI_CHUNK      (SPI_FIFO - 4U)    /* data bytes per read command (4 command bytes) */

#define FLASH_SLOT_BASE 0x400000U
#define FLASH_SLOT_SIZE 0x100000U
#define CALIB_TIMEOUT_MS 1000U

#define SEG_LOADING    0xB000U    /* | slot */
#define SEG_ERROR      0xE000U    /* | slot << 8 | error code */

static inline uint32_t ticks(void)
{
	uint32_t t;
	__asm__ volatile("csrr %0, time" : "=r"(t));
	return t;
}

static uint32_t ms_since(uint32_t t0)
{
	return (ticks() - t0) / (CPU_HZ / 1000U);
}

static void delay_ms(uint32_t ms)
{
	uint32_t t0 = ticks();
	while (ms_since(t0) < ms)
		;
}

static void seg(uint32_t code)
{
	Xil_Out32(SEVEN_SEG_BASE, code);
}

/* ---------------- axi_quad_spi ---------------- */

static void spi_init(void)
{
	Xil_Out32(QSPI_BASE + SPI_SRR, SRR_RESET);
	Xil_Out32(QSPI_BASE + SPI_CR, CR_MASTER | CR_SPE | CR_MANUAL_SS | CR_TX_RST | CR_RX_RST | CR_INHIBIT);
	Xil_Out32(QSPI_BASE + SPI_SSR, 1U);     /* deselected (active low) */
}

/*
 * One chip-select window: send tx[0..n) (NULL = 0xFF filler), capture the same number of bytes into
 * rx (NULL = discard). n <= SPI_FIFO. cs = 0 clocks with the flash deselected (the dummy transfer).
 * The TX FIFO is filled with the master inhibited, then released; RX is drained by count with a
 * timeout, so the last byte is complete when this returns.
 */
static int spi_xfer(const uint8_t *tx, uint8_t *rx, uint32_t n, int cs)
{
	const uint32_t cr = CR_MASTER | CR_SPE | CR_MANUAL_SS;
	Xil_Out32(QSPI_BASE + SPI_CR, cr | CR_TX_RST | CR_RX_RST | CR_INHIBIT);
	Xil_Out32(QSPI_BASE + SPI_CR, cr | CR_INHIBIT);
	Xil_Out32(QSPI_BASE + SPI_SSR, cs ? 0U : 1U);
	for (uint32_t i = 0; i < n; i++)
		Xil_Out32(QSPI_BASE + SPI_DTR, tx ? tx[i] : 0xFFU);
	Xil_Out32(QSPI_BASE + SPI_CR, cr);                       /* go */

	uint32_t got = 0, spin = 0;
	while (got < n && spin < 2000000U) {
		if (!(Xil_In32(QSPI_BASE + SPI_SR) & SR_RX_EMPTY)) {
			uint8_t b = (uint8_t)Xil_In32(QSPI_BASE + SPI_DRR);
			if (rx)
				rx[got] = b;
			got++;
			spin = 0;
		} else {
			spin++;
		}
	}
	Xil_Out32(QSPI_BASE + SPI_SSR, 1U);
	return got == n ? 0 : 1;
}

static int flash_read(uint32_t addr, uint8_t *buf, uint32_t n)
{
	static uint8_t tx[SPI_FIFO], rx[SPI_FIFO];

	while (n) {
		uint32_t c = n > SPI_CHUNK ? SPI_CHUNK : n;
		tx[0] = 0x03;                                   /* READ, 24-bit address */
		tx[1] = (uint8_t)(addr >> 16);
		tx[2] = (uint8_t)(addr >> 8);
		tx[3] = (uint8_t)addr;
		for (uint32_t i = 4; i < 4U + c; i++)
			tx[i] = 0xFF;
		if (spi_xfer(tx, rx, 4U + c, 1))
			return 1;
		for (uint32_t i = 0; i < c; i++)
			buf[i] = rx[4U + i];
		addr += c;
		buf += c;
		n -= c;
	}
	return 0;
}

static int flash_jedec(uint8_t id[3])
{
	uint8_t tx[4] = { 0x9F, 0xFF, 0xFF, 0xFF }, rx[4];

	if (spi_xfer(tx, rx, 4, 1))
		return 1;
	id[0] = rx[1]; id[1] = rx[2]; id[2] = rx[3];
	return 0;
}

/* ---------------- DDR ---------------- */

static int ddr_test(void)
{
	volatile uint32_t *p = (volatile uint32_t *)(uintptr_t)BI_DDR_BASE;
	uint32_t bad = 0;

	for (uint32_t i = 0; i < 64; i++)
		p[i] = (i + 1U) * 0x9E3779B1U;
	Xil_DCacheInvalidate();                     /* read from DDR, not from the write-through D$ */
	for (uint32_t i = 0; i < 64; i++)
		bad += p[i] != (i + 1U) * 0x9E3779B1U;
	return (int)bad;
}

static void ddr_write(void *ctx, uint32_t addr, const uint8_t *src, uint32_t n)
{
	(void)ctx;
	if (!((addr | (uint32_t)(uintptr_t)src | n) & 3U)) {
		volatile uint32_t *d = (volatile uint32_t *)(uintptr_t)addr;
		const uint32_t *s = (const uint32_t *)(const void *)src;
		for (uint32_t i = 0; i < n / 4U; i++)
			d[i] = s[i];
	} else {
		volatile uint8_t *d = (volatile uint8_t *)(uintptr_t)addr;
		for (uint32_t i = 0; i < n; i++)
			d[i] = src[i];
	}
}

static void ddr_zero(void *ctx, uint32_t addr, uint32_t n)
{
	(void)ctx;
	volatile uint8_t *d = (volatile uint8_t *)(uintptr_t)addr;
	for (uint32_t i = 0; i < n; i++)
		d[i] = 0;
}

/* ---------------- boot flow ---------------- */

static uint32_t g_slot_base;

static int flash_read_cb(void *ctx, uint32_t off, uint8_t *buf, uint32_t n)
{
	(void)ctx;
	return flash_read(g_slot_base + off, buf, n);
}

static uint32_t read_buttons(void)
{
	uint32_t held = 3;
	for (int i = 0; i < 8; i++) {
		held &= Xil_In32(GPIO_BTN_BASE + GPIO_DATA);
		delay_ms(1);
	}
	return held & 3U;
}

__attribute__((noreturn)) static void jump(uint32_t entry)
{
	__asm__ volatile("csrc mstatus, %0" :: "r"(8U));     /* MIE off */
	__asm__ volatile("csrw mie, zero");
	Xil_DCacheFlush();
	Xil_ICacheInvalidate();
	__asm__ volatile("fence.i" ::: "memory");
	((void (*)(void))(uintptr_t)entry)();
	for (;;)
		;
}

/* Boot one slot; returns an error code only on failure (success never returns). */
static bi_err_t boot_slot(uint32_t slot)
{
	static uint8_t head[BI_HEAD_MAX];
	static uint8_t scratch[SPI_CHUNK] __attribute__((aligned(4)));
	static const bi_ops_t ops = { flash_read_cb, ddr_write, ddr_zero, 0 };
	bi_image_t img;
	uint32_t t0 = ticks();

	g_slot_base = FLASH_SLOT_BASE + slot * FLASH_SLOT_SIZE;
	seg(SEG_LOADING | slot);
	INFO("slot %d @ flash 0x%x", (int)slot, g_slot_base);
	if (flash_read(g_slot_base, head, BI_HEAD_MAX))
		return BI_ERR_READ;
	bi_err_t e = bi_parse(head, BI_HEAD_MAX, &img);
	if (e != BI_OK)
		return e;
	INFO("image '%s': %d segment(s), %d bytes, entry 0x%x", img.name, (int)img.n_segments,
	     (int)img.total_size, img.entry);
	for (uint32_t i = 0; i < img.n_segments; i++)
		INFO("  seg %d: 0x%x file %d mem %d", (int)i, img.seg[i].dest, (int)img.seg[i].file_size,
		     (int)img.seg[i].mem_size);
	e = bi_load(&img, &ops, scratch, sizeof scratch);
	if (e != BI_OK)
		return e;
	INFO("loaded + CRC ok in %d ms, jumping to 0x%x", (int)ms_since(t0), img.entry);
	jump(img.entry);
}

int main(void)
{
	uint32_t t_start = ticks();

	seg(SEG_LOADING);
	xil_printf("\r\nINFO [qspi_boot::main] qspi_boot v1 (%s %s), CPU %d Hz\r\n", __DATE__, __TIME__,
	           (int)CPU_HZ);

	uint32_t btn = read_buttons();
	uint32_t slot = btn;                               /* {BTN1,BTN0} = slot number */
	INFO("buttons 0x%x -> slot %d", btn, (int)slot);

	uint32_t t0 = ticks();
	while (!(Xil_In32(GPIO_BTN_BASE + GPIO_DATA2) & 1U) && ms_since(t0) < CALIB_TIMEOUT_MS)
		;
	if (Xil_In32(GPIO_BTN_BASE + GPIO_DATA2) & 1U)
		INFO("DDR calibration complete after %d ms", (int)ms_since(t0));
	else
		WARN("DDR init_calib_complete not seen after %d ms: trying anyway", CALIB_TIMEOUT_MS);
	int bad = ddr_test();
	if (bad)
		ERROR("DDR write/readback test: %d bad words", bad);
	else
		INFO("DDR write/readback ok (t=%d ms)", (int)ms_since(t_start));

	spi_init();
	spi_xfer(0, 0, 1, 0);                              /* dummy: STARTUPE2 eats the first SCK edges */
	uint8_t id[3] = { 0, 0, 0 };
	if (flash_jedec(id))
		WARN("JEDEC ID read timed out");
	else if (id[0] == 0x01 && id[1] == 0x60 && id[2] == 0x18)
		INFO("flash JEDEC ID %x %x %x (S25FL128L)", id[0], id[1], id[2]);
	else
		WARN("flash JEDEC ID %x %x %x, expected 1 60 18", id[0], id[1], id[2]);

	bi_err_t e = boot_slot(slot);
	ERROR("slot %d failed: %s", (int)slot, bi_strerror(e));
	if (slot != 0) {
		WARN("falling back to slot 0");
		slot = 0;
		e = boot_slot(0);
		ERROR("slot 0 failed: %s", bi_strerror(e));
	}
	ERROR("no bootable image: halting (7-seg 0x%x)", SEG_ERROR | (slot << 8) | (uint32_t)e);
	seg(SEG_ERROR | (slot << 8) | (uint32_t)e);
	for (;;)
		;
}
