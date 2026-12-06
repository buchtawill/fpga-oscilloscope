from lib import *
d=Dia('05_memory_map',1500,1640)
PA=d.PA
d.text('t',40,8,1400,28,H('Memory maps: QSPI flash layout and MicroBlaze V address space (not to scale)'),fs=16)
# flash
d.box('fl',40,60,330,640,H('QSPI flash U4 S25FL128L (16 MB)'),'purple',cont=True)
d.box('f_bit',60,110,290,120,H('0x00_0000 - 0x3F_FFFF','bitstream (compressed, 1.62 MiB)','incl. bootloader qspi_boot in the LMB BRAM init'),'blue',fs=11)
d.box('f_s0',60,250,290,80,H('0x40_0000  slot 0 (default)','oscope_main_app (MODE=real)'),'yellow',fs=11)
d.box('f_s1',60,350,290,80,H('0x50_0000  slot 1 (BTN0 held)','color_bars'),'yellow',fs=11)
d.box('f_s2',60,450,290,60,H('0x60_0000  slot 2','free'),'white',fs=11,dashed=True)
d.box('f_s3',60,525,290,60,H('0x70_0000  slot 3','free'),'white',fs=11,dashed=True)
d.box('f_fr',60,600,290,80,H('0x80_0000 - 0xFF_FFFF','free'),'white',fs=11,dashed=True)
d.box('note',40,730,330,250,H('How it boots','Power-on: the FPGA configures from flash (SPI x4); the bitstream initialises the LMB BRAM with the bootloader.','qspi_boot reads {BTN1, BTN0} = slot number, checks the slot image (CRC32), copies its segments to DDR and jumps to the entry point.','Slot n = 0x40_0000 + n x 0x10_0000.','Addresses: system_bd.tcl (assign_bd_address).'),'grey',fs=11,align='left',va='top')
# mb map
d.box('mb',560,60,900,1560,H('MicroBlaze V address space (data + instruction), low addresses at top'),'grey',cont=True)
d.box('lram',580,110,860,160,H('Local RAM: LMB BRAM, 64 KB (I + D)'),'purple',cont=True)
d.box('lmb',600,150,820,100,H('0x0000_0000 - 0x0000_FFFF','boot: qspi_boot (code, data, 2 KB stack), BRAM init from the bitstream','after the jump: app hot data (.lmb_bss) + 16 KB stack'),'yellow',fs=11)
d.box('perc',580,300,860,580,H('Peripherals (AXI4-Lite via axi_periph, 10 slaves)'),'blue',cont=True)
per=[('0x0001_0000','axi_seven_seg_v1_0_0','4 KB'),('0x4000_0000','axi_gpio_vid','64 KB'),('0x4001_0000','axi_gpio_btn','64 KB'),('0x4060_0000','axi_uartlite_0','64 KB'),('0x4120_0000','axi_intc_0','64 KB'),('0x41E0_0000','axi_dma_adc (S_AXI_LITE)','64 KB'),('0x44A0_0000','axi_vdma_0 (S_AXI_LITE)','64 KB'),('0x44A1_0000','ad9215_capture_0','4 KB'),('0x44A2_0000','dac_awg_0','4 KB'),('0x44A3_0000','axi_qspi_flash','64 KB')]
for i,(a,n,s) in enumerate(per):
    d.box('pr%d'%i,600,340+i*52,820,44,H(a+'   '+n+'   ('+s+')'),'blue',fs=11)
d.box('gap',580,910,860,50,H('0x44A4_0000 - 0x7FFF_FFFF  unmapped'),'white',fs=11,dashed=True)
d.box('dram',580,990,860,610,H('DDR3 (MIG), 256 MB: 0x8000_0000 - 0x8FFF_FFFF'),'purple',cont=True)
d.box('d_app',600,1030,820,90,H('0x8000_0000  app code + data (entry point)','oscope_main_app or color_bars, loaded by the bootloader'),'yellow',fs=11)
d.box('d_f1',600,1130,820,40,H('free'),'white',fs=11,dashed=True)
d.box('d_fb',600,1180,820,70,H('0x8100_0000  framebuffer','1920 x 1080 x 3 B = 6,220,800 B, scanned out by the VDMA'),'green',fs=11)
d.box('d_bg',600,1260,820,70,H('0x8180_0000  background copy','graticule + static labels, 6,220,800 B'),'purple',fs=11)
d.box('d_ra',600,1340,820,60,H('0x8200_0000  ADC record buffer A (128 KB)','written by axi_dma_adc S2MM'),'blue',fs=11)
d.box('d_rb',600,1410,820,60,H('0x8202_0000  ADC record buffer B (128 KB)'),'blue',fs=11)
d.box('d_fr',600,1480,820,100,H('0x8204_0000 - 0x8FFF_FFFF','free'),'white',fs=11,dashed=True)
d.edge('f_bit',PA('f_bit','r',170),'lmb',PA('lmb','l',170),'BRAM init at configuration',color='#6c8ebf',w=3)
d.edge('f_s0',PA('f_s0','r',290),'d_app',PA('d_app','l',1050),'copy',via=[(480,290),(480,1050)],color='#d6b656',w=3,lrel=-0.6)
d.edge('f_s1',PA('f_s1','r',390),'d_app',PA('d_app','l',1085),'copy',via=[(430,390),(430,1085)],color='#d6b656',w=3,lrel=-0.8)
save(d,'05_memory_map.drawio')
