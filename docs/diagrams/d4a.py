from lib import *
d=Dia('04a_dac_awg_rtl',1800,1000)
PA=d.PA
d.text('t',20,6,1500,28,H('dac_awg: internal architecture'),fs=16)
def T(t): return H(t,ts=14)
d.box('p_axil',60,40,260,40,H(None,'s_axil (CPU)'),'white',fs=11)
# register block as a colour-coded register table
d.box('regs',60,120,1340,230,H('dac_awg_regs',ts=15),'blue',va='top',fs=12)
groups=[('Control',('#dae8fc','#6c8ebf'),['ID','PARAMS','CTRL','STATUS','IRQ_STATUS','IRQ_ENABLE']),
        ('Waveform',('#dae8fc','#6c8ebf'),['RATE_INC','PHASE_INC','PHASE_OFFSET','BURST_COUNT','DC_VALUE','WT_ADDR','WT_DATA']),
        ('Output',('#dae8fc','#6c8ebf'),['GAIN','OFFSET','DAC_CFG','SPI_CFG']),
        ('Statistics',('#dae8fc','#6c8ebf'),['LAST_FRAME','FRAME_COUNT','ERR_COUNT'])]
for g,(name,(fc,sc),regs) in enumerate(groups):
    gx=80+g*330
    d.box('rg%d'%g,gx,160,310,175,H(name),'white',fs=12,va='top',fill=fc,stroke=sc,extra='arcSize=4;')
    for i,r in enumerate(regs):
        d.box('r%d_%d'%(g,i),gx+12+(i%2)*147,192+(i//2)*34,139,28,r,'white',fs=11,shape='rect',stroke=sc,extra='fontFamily=Courier New;fontStyle=1;')
Y=540
d.box('pha',280,400,170,80,T('DDS phase accumulator'),'blue')
d.box('wt',510,400,170,80,T('Wavetable BRAM'),'purple')
d.box('pacer',60,Y,170,120,T('Sample pacer'),'blue')
d.box('mux',560,Y,150,120,T('Source mux'),'blue')
d.box('scale',780,Y,200,120,T('Gain / offset'),'blue')
d.box('ltc',1030,Y,460,120,T('ltc2630_ctrl'),'blue',va='top',align='left',extra='spacingLeft=10;')
d.box('spi',1290,Y+35,180,70,H(None,'spi_master'),'white',fs=12,stroke=PAL['blue'][1])
d.box('dacb',1560,Y,220,120,T('LTC2630 DAC'),'orange')
d.box('p_axis',560,Y+240,230,60,H(None,'s_axis (tied off)'),'white',fs=11)
d.box('stat',900,Y+240,520,100,T('Status / IRQ'),'blue')
d.box('p_sync',1520,Y+170,200,40,H(None,'sync'),'white',fs=11)
d.box('p_irq',1520,Y+270,200,40,H(None,'irq'),'white',fs=11)
d.edge('p_axil',PA('p_axil','b',190),'regs',PA('regs','t',190),'')
for b,x in [('pacer',100),('pha',330),('mux',690),('scale',870),('ltc',1140),('spi',1400)]:
    d.edge('regs',PA('regs','b',x),b,PA(b,'t',x),'')
d.edge('pacer',PA('pacer','t',200),'pha',PA('pha','l',440),'tick',via=[(200,440)])
d.edge('pha',PA('pha','r',440),'wt',PA('wt','l',440),'phase')
d.edge('wt',PA('wt','b',600),'mux',PA('mux','t',600),'sample')
d.edge('pacer',PA('pacer','r',Y+60),'mux',PA('mux','l',Y+60),'tick')
d.edge('p_axis',PA('p_axis','t',640),'mux',PA('mux','b',640),'stream')
d.edge('mux',PA('mux','r',Y+60),'scale',PA('scale','l',Y+60),'sample')
d.edge('scale',PA('scale','r',Y+60),'ltc',PA('ltc','l',Y+60),'code')
d.edge('spi',PA('spi','r',Y+70),'dacb',PA('dacb','l',Y+70),'SPI',color='#d79b00')
d.edge('scale',PA('scale','b',920),'stat',PA('stat','t',920),'clip')
d.edge('ltc',PA('ltc','b',1140),'stat',PA('stat','t',1140),'frames')
d.edge('ltc',PA('ltc','b',1460),'p_sync',PA('p_sync','l',Y+190),'',via=[(1460,Y+190)])
d.edge('stat',PA('stat','r',Y+290),'p_irq',PA('p_irq','l',Y+290),'')
legend(d,1420,90,['blue','inst','purple','orange','white'])
save(d,'04a_dac_awg_rtl.drawio')
