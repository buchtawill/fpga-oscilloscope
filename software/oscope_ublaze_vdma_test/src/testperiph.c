/*
 *
 * Xilinx, Inc.
 * XILINX IS PROVIDING THIS DESIGN, CODE, OR INFORMATION "AS IS" AS A 
 * COURTESY TO YOU.  BY PROVIDING THIS DESIGN, CODE, OR INFORMATION AS
 * ONE POSSIBLE   IMPLEMENTATION OF THIS FEATURE, APPLICATION OR 
 * STANDARD, XILINX IS MAKING NO REPRESENTATION THAT THIS IMPLEMENTATION 
 * IS FREE FROM ANY CLAIMS OF INFRINGEMENT, AND YOU ARE RESPONSIBLE 
 * FOR OBTAINING ANY RIGHTS YOU MAY REQUIRE FOR YOUR IMPLEMENTATION
 * XILINX EXPRESSLY DISCLAIMS ANY WARRANTY WHATSOEVER WITH RESPECT TO 
 * THE ADEQUACY OF THE IMPLEMENTATION, INCLUDING BUT NOT LIMITED TO 
 * ANY WARRANTIES OR REPRESENTATIONS THAT THIS IMPLEMENTATION IS FREE 
 * FROM CLAIMS OF INFRINGEMENT, IMPLIED WARRANTIES OF MERCHANTABILITY 
 * AND FITNESS FOR A PARTICULAR PURPOSE.
 */

/*
 * 
 *
 * This file is a generated sample test application.
 *
 * This application is intended to test and/or illustrate some 
 * functionality of your system.  The contents of this file may
 * vary depending on the IP in your system and may use existing
 * IP driver functions.  These drivers will be generated in your
 * SDK application project when you run the "Generate Libraries" menu item.
 *
 */

#include <stdio.h>
#include "xparameters.h"
#include "xil_cache.h"
#include "xintc.h"
#include "intc_header.h"
#include "axivdma_header.h"
#include "xaxivdma.h"

#define VSize 1080
#define HSize 1920

#define FrameSize (1920*1080*3)

u8 frameBuffer[VSize * HSize * 3];

int main (){
	static XIntc intc;
	Xil_ICacheEnable();
	Xil_DCacheEnable();
	print("---Entering main---\n\r");

	int status;
	XAxiVdma axiDMAInstance;
	XAxiVdma_DmaSetup ReadCfg;

	XAxiVdma_Config *CfgPtr = XAxiVdma_LookupConfig(XPAR_AXI_VDMA_0_DEVICE_ID);
	status = XAxiVdma_CfgInitialize(&axiDMAInstance, CfgPtr, CfgPtr->BaseAddress);
	if(status != XST_SUCCESS){
		xil_printf("VDMA Initialization failed");
		return status;
	}

	ReadCfg.VertSizeInput = VSize;
	ReadCfg.HoriSizeInput = HSize*3;
	ReadCfg.Stride = HSize*3;
	ReadCfg.FrameDelay = 0;
	ReadCfg.EnableCircularBuf = 1;
	ReadCfg.EnableSync = 1;
	ReadCfg.PointNum = 0;
	ReadCfg.EnableFrameCounter = 0;
	ReadCfg.FixedFrameStoreAddr = 0;
	status = XAxiVdma_DmaConfig(&axiDMAInstance, XAXIVDMA_READ, &ReadCfg);
	if (status != XST_SUCCESS) {
		xil_printf("Write channel config failed %d\r\n", status);
		return status;
	}

	//	Xil_Out32(XPAR_AXI_VDMA_0_BASEADDR + 0x00, 0x8B);
	//	Xil_Out32(XPAR_AXI_VDMA_0_BASEADDR + 0x5C, 0x81000000);	//MM2S_Start_Address1
	//	Xil_Out32(XPAR_AXI_VDMA_0_BASEADDR + 0x58, HSize*3); 	//MM2S_FRMDLY_STRIDE
	//	Xil_Out32(XPAR_AXI_VDMA_0_BASEADDR + 0x54, HSize*3); 	//MM2S_HSIZE
	//	Xil_Out32(XPAR_AXI_VDMA_0_BASEADDR + 0x50, 1080);		//MM2S_VSIZE
	//1 Frame = 1920 * 1080 * 3 = 6220800 = 0x5EEC00 bytes

//	u32 *addr = (u32*)(&frameBuffer[0]);
	u32 addr = (u32)(&frameBuffer[0]);
	for(int Index = 0; Index < axiDMAInstance.MaxNumFrames; Index++) {
		ReadCfg.FrameStoreStartAddr[Index] = addr;
		addr +=  FrameSize;
	}
	for(u32 i = 0; i < FrameSize; i++){
		frameBuffer[i] = 0xFF;
	}

	status = XAxiVdma_DmaSetBufferAddr(&axiDMAInstance, XAXIVDMA_READ,ReadCfg.FrameStoreStartAddr);

	//	volatile u32 * frame = (volatile u32 *)0x81000000;
	//	for(int i = 0; i<2000; i++){
	//		frame[i] = 0xFFFFFFFF;
	//	}
	//	memset(frame, 0xFF, 4000);
	//	for(u32 x = 0; x < 1920; x++){
	//		for(u32 y = 0; y < 1080; y++){
	//			for(int byte = 0; byte<3; byte++){
	//				frame[1920*y + x + byte] = 0xff;
	//			}
	//		}
	//	}
	Xil_DCacheFlush();

	status = XAxiVdma_DmaStart(&axiDMAInstance,XAXIVDMA_READ);

	print("---Exiting main---\n\r");
	Xil_DCacheDisable();
	Xil_ICacheDisable();
	return 0;
}
