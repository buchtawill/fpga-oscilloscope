#include <stdio.h>
#include "xil_printf.h"
#include "xparameters.h"
#include "xil_io.h"
#include "platform.h"
#include "xil_cache.h"

int main()
{
	init_platform();

//	print("Hello World\n\r");
//	print("Successfully ran Hello World application");
	Xil_DCacheDisable();
	//start transfers by pulsing LSB of slave reg0
	    volatile u32* adc = (volatile u32*)XPAR_ADC_CTL_V2_0_BASEADDR;
	    xil_printf("reg 0: 0x%x\n\r", adc[510]);
	    adc[510] = 0;
	    adc[510] = 1;
	    xil_printf("reg 0: 0x%x\n\r", adc[510]);
//	    adc[510] = 0;
//	Xil_Out32(XPAR_ADC_CTL_V2_0_BASEADDR + 510, 0);
//	Xil_Out32(XPAR_ADC_CTL_V2_0_BASEADDR + 510, 1);
//	u32 bruh = Xil_In32(XPAR_ADC_CTL_V2_0_BASEADDR + 510);
//	Xil_Out32(XPAR_ADC_CTL_V2_0_BASEADDR + 510, 0);


//	for(u32 i = 0; i < 500; i++){
////		xil_printf("Value read from ADC: %x\n\r", Xil_In32(XPAR_ADC_CTL_V2_0_BASEADDR + i));
//		xil_printf("Value read from ADC: 0x%x\n\r", adc[i]);
//	}

	//    float f;
	//    memcpy(&f, &adc[6], 4);
//	xil_printf("Starting DDR test...\r\n");
//	Xil_DCacheDisable();
//	for(u32 i = 0; i<268435456U; i++){
//		Xil_Out8(XPAR_MIG_7SERIES_0_BASEADDR + i, 69);
//		if(Xil_In8(XPAR_MIG_7SERIES_0_BASEADDR + i) != 69){
//			xil_printf("ERROR!!\n\r");
//		}
////		if(i%0xFFFF == 0) xil_printf("Finished testing up to %d\n\r", i);
//	}

	//    xil_printf("Value read from ADC: %b\n\r", adc[6]);
	//    xil_printf("Value read from ADC: %x\n\r", bruh);
	cleanup_platform();
	return 0;
}

