# ad9215_capture datapath

Block diagram of `fpga/shared_ip/ad9215_capture` (top: `rtl/ad9215_capture.sv`).
Registers: `rdl/ad9215_capture.rdl`. Details: `agents/rtl/ad9215_capture_arch.md`.

```mermaid
flowchart LR
    subgraph BOARD["Board"]
        ADC["AD9215 ADC<br/>10-bit, 50 MSPS"]
        AFE["Analog front end<br/>relays + gain"]
        TRIGIN(["trig_in"])
    end

    subgraph ADCCLK["adc_clk domain (50 MHz, from clk_wiz)"]
        direction LR
        IF["ad9215_adc_if<br/>IOB capture D[9:0], OR<br/>ODDR clock forward<br/>offset binary to signed"]
        TS["ad9215_test_src<br/>ADC / const / ramp / saw /<br/>square / triangle / sine / PRBS"]
        DEC["ad9215_decim<br/>sample / average / peak<br/>to 16-bit Q15 word + OR"]
        TRG["ad9215_trigger<br/>level + hysteresis / ext /<br/>force / auto"]
        ACQ["ad9215_acq<br/>ring FSM: IDLE, FILL,<br/>WAIT_FOR_TRIGGER, POST, DONE<br/>64-bit timestamp"]
        LOWZ["ad9215_lowz_det<br/>N consecutive raw OR"]
    end

    RING[("BRAM ring<br/>32K x 16<br/>xpm_memory_sdpram<br/>write: adc_clk / read: aclk")]

    subgraph ACLK["aclk domain (87.5 MHz, MIG ui_clk)"]
        direction LR
        REGS["ad9215_capture_regs<br/>PeakRDL AXI4-Lite<br/>(generated, rdl/out)"]
        CTRL["ad9215_ctrl<br/>ARM gating: ADC wake + relay settle<br/>ERR_STATUS, IRQ, AFE pins, PDWN"]
        RD["ad9215_readout<br/>header 32 B, samples,<br/>trailer 24 B (stats), TLAST"]
    end

    CPU(["MicroBlaze V<br/>s_axil"])
    DMA(["AXI DMA S2MM<br/>m_axis"])
    IRQ(["irq"])

    ADC -- "D[9:0], OR" --> IF
    IF -- "adc_clk_out" --> ADC
    IF -- "code + OR" --> TS --> DEC --> TRG --> ACQ
    IF -- "raw OR" --> LOWZ
    ACQ -- "write addr/data" --> RING
    RING -- "read" --> RD --> DMA
    TRIGIN --> TRG

    CPU <--> REGS <--> CTRL
    CTRL -- "gain_ctl, k1k0,<br/>k_50ohm, k_acCplBar" --> AFE
    CTRL -- "adc_pdwn" --> ADC
    CTRL --> IRQ

    CDC{{"XPM CDC<br/>aclk to adc_clk: cmd + ARM config snapshot, live config<br/>adc_clk to aclk: events (trigger, done), ACQ_STATE, clamp pulse"}}
    CTRL <==> CDC
    CDC <==> ACQ
    LOWZ ==> CDC
    CTRL <-. "release after TLAST,<br/>start/len" .-> RD
```

## Notes
- **Sample word:** `[15:1]` signed Q15 (10-bit code in `[15:6]`, averaging fills the lower bits), `[0]` OR.
- **Packet per record:** 32-byte header (known at readout start), samples, 24-byte trailer
  (min, max, OR count, sum, samples sent, status). TLAST is on the last trailer word.
- **Low-Z clamp** counts raw ADC OR before the test source, so test-pattern OR never fires it.
- **Settle timer** restarts on any AFE register write and when the clamp closes the 50 ohm relay.
- **All clock crossings** use XPM CDC macros; there is no ad-hoc synchronization.
