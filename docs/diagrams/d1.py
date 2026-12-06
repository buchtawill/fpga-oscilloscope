from lib import *
d=Dia('01_board_block_diagram',1700,1200)
d.text('t',40,6,900,28,H('FPGA oscilloscope: board level block diagram (rev A)'),fs=16)
# FPGA
d.box('fpga',620,330,360,340,H('Artix-7 XC7A50T-1FTG256','MicroBlaze V soft CPU','MIG DDR3 controller','VDMA + video out (1080p60)','ad9215_capture + AXI DMA','dac_awg (LTC2630 SPI)','QSPI boot, UART, 7-segment, GPIO'),'blue',fs=13)
# power
d.box('pwr',40,40,420,210,H('Power','5 V input (jack / USB VBUS)','ADP5052 4-buck + LDO PMIC (main rails)','ADP121 / ADP122-123 / ADP124-125 LDOs (low-noise analog, aux)','TPS54116-Q1 (DDR3 VDDQ, VTT, VREF)','analog rails +4V5A / -4V5A / +3V3A','(supplies every block on this page)'),'red',fs=11)
d.box('osc',620,60,150,60,H('100 MHz oscillator'),'blue',fs=11)
d.box('rst',790,60,130,60,H('Reset button'),'blue',fs=11)
d.box('ft',1160,40,440,130,H('FT2232H (FT1), mini-B USB (CN1)','ch A: JTAG (xc7a50t chain)','ch B: UART 115200 (R1 / R2)'),'blue',fs=11)
# left
d.box('ddr',60,330,340,110,H('DDR3 SDRAM','MT41J128M16, x16, 256 MB','FPGA bank 15'),'purple',fs=12)
d.box('flash',60,470,340,110,H('QSPI config flash U4','S25FL128L, 16 MB','bitstream + boot slots, JP1 = Master SPI'),'purple',fs=12)
# right
d.box('vid',1160,300,440,150,H('Video output (1080p60, 148.5 MHz pixel clock)'),'green',cont=True,fs=12)
d.box('adv',1180,340,170,80,H('ADV7125 video DAC (U10)','24-bit RGB'),'green',fs=11)
d.box('j1',1420,340,160,80,H('VGA connector J1','HSYNC / VSYNC direct from FPGA'),'green',fs=11)
d.box('seg',1160,470,440,60,H('4-digit 7-segment display'),'blue',fs=12)
d.box('btn',1160,545,440,60,H('Buttons BTN0 / BTN1 (BTN0 held at boot = slot 1)'),'blue',fs=12)
d.box('stm',1160,620,440,120,H('STM32F103 (U7) + rotary encoder headers ROT1-3, USB-A J2','not used by any firmware yet; J2 host port unusable (errata)'),'grey',fs=11,dashed=True)
# bottom analog
d.box('ain',20,860,110,70,H('AIN BNC','analog input'),'orange',fs=11)
d.box('afe',210,770,420,250,H('Analog front end','AC-coupling relay K4, 50 ohm termination relay K3','1 Mohm divider /1, /5, /20 (relays K1, K0)','ADA4899 buffers x1 / x2 (gain select)','AD8132 single-to-differential driver','6 input ranges, 1 Vpp to 40 Vpp full scale'),'orange',fs=11)
d.box('adc',740,820,240,120,H('AD9215BRUZ-105 ADC','10-bit, parallel CMOS + OR','run at 50 MS/s, two\'s complement'),'orange',fs=11)
d.box('dac',1060,820,260,130,H('LTC2630-LZ12 12-bit DAC (U5)','ADA4899 buffer (IC600)','49.9 ohm series, +-3.3 V (VCC ref)'),'orange',fs=11)
d.box('aout',1420,860,120,70,H('AOUT BNC','analog output'),'orange',fs=11)
P=d.P; PA=d.PA
d.edge('pwr',PA('pwr','r',200),'fpga',PA('fpga','t',660),'FPGA rails',via=[(660,200)],color='#b85450')
d.edge('osc',PA('osc','b',745),'fpga',PA('fpga','t',745),'clk100 (N14)')
d.edge('rst',PA('rst','b',855),'fpga',PA('fpga','t',855),'rst (R3)')
d.edge('fpga',PA('fpga','t',940),'ft',PA('ft','l',80),'JTAG',via=[(940,80)],both=True)
d.edge('fpga',PA('fpga','t',965),'ft',PA('ft','l',130),'UART',via=[(965,130)],both=True)
d.edge('fpga',PA('fpga','r',385),'ddr',PA('ddr','r',385),'DDR3 x16 (bank 15)',both=True) if False else None
d.edge('ddr',PA('ddr','r',385),'fpga',PA('fpga','l',385),'DDR3 x16 (bank 15)',both=True)
d.edge('flash',PA('flash','r',525),'fpga',PA('fpga','l',525),'QSPI x4 (bank 14)',both=True)
d.edge('fpga',PA('fpga','r',380),'adv',PA('adv','l',380),'RGB[23:0], vga_clk',color='#82b366')
d.edge('adv',PA('adv','r',380),'j1',PA('j1','l',380),'R, G, B',color='#82b366')
d.edge('fpga',PA('fpga','r',500),'seg',PA('seg','l',500),'seg[6:0], an[3:0]')
d.edge('btn',PA('btn','l',575),'fpga',PA('fpga','r',575),'btn[1:0] (D5, D6)')
d.edge('fpga',PA('fpga','r',650),'stm',PA('stm','l',650),'SPI + 2 GPIO (unused)',both=True,dashed=True,color='#666666')
d.edge('fpga',PA('fpga','b',660),'afe',PA('afe','t',420),'AFE control: GAIN, ATTEN, 50R, AC-CPL (6 pins)',via=[(660,730),(420,730)],color='#d79b00')
d.edge('fpga',PA('fpga','b',750),'adc',PA('adc','t',750),'adc_clk_out, PDWN',color='#d79b00')
d.edge('adc',PA('adc','t',880),'fpga',PA('fpga','b',880),'10-bit + OR @ 50 MS/s',color='#d79b00')
d.edge('fpga',PA('fpga','b',970),'dac',PA('dac','t',1190),'SPI write-only: CS/LD, SCK, SDI',via=[(970,765),(1190,765)],color='#d79b00')
d.edge('ain',PA('ain','r',895),'afe',PA('afe','r',895) if False else PA('afe','l',895),'AIN',color='#d79b00')
d.edge('afe',PA('afe','r',880),'adc',PA('adc','l',880),'ADCIN+/-',color='#d79b00')
d.edge('dac',PA('dac','r',885),'aout',PA('aout','l',885),'AOUT',color='#d79b00')
d.edge('aout',PA('aout','b',1480),'ain',PA('ain','b',75),'external loopback cable (AOUT -> AIN)',via=[(1480,1075),(75,1075)],color=LOOP,dashed=True,w=3)
# legend
lx=40; ly=1130
for i,(k,t) in enumerate([('blue','FPGA / digital'),('orange','analog'),('purple','memory'),('red','power'),('green','video'),('grey','unused'),]):
    x=lx+i*200
    d.box('lg%d'%i,x,ly,26,18,'',k); d.text('lgt%d'%i,x+34,ly,150,20,t,fs=11)
d.box('lgl',lx+6*200,ly+8,40,1,'',  'white')
d.text('lglt',lx+6*200+50,ly,200,20,'dashed magenta = loopback cable',fs=11)
save(d,'01_board_block_diagram.drawio')
