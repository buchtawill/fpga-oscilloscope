#include <stdio.h>
#include "xparameters.h"
#include "xil_types.h"
#include "xstatus.h"
#include "xil_testmem.h"

#include "xil_printf.h"
#include "sleep.h"
#include "xv_tpg.h"
#include "xvidc.h"

#include "platform.h"

XV_tpg tpg_inst;
int Status;

int main(){
	init_platform();


	/* TPG Initialization */
	Status = XV_tpg_Initialize(&tpg_inst, XPAR_V_TPG_0_DEVICE_ID);
	if(Status!= XST_SUCCESS)
	{
		xil_printf("TPG configuration failed\r\n");
		return(XST_FAILURE);
	}

	// Set Resolution to 1920x1080
	XV_tpg_Set_height(&tpg_inst, 1080);
	XV_tpg_Set_width(&tpg_inst, 1920);

	// Set Color Space to RGB
	XV_tpg_Set_colorFormat(&tpg_inst, 0x0);

	//Set pattern to color bar
	XV_tpg_Set_bckgndId(&tpg_inst, XTPG_BKGND_COLOR_BARS);

	Xil_Out32(XPAR_AXI_SEVEN_SEG_V1_0_BASEADDR, 0x0000f00d);

	//Start the TPG
	XV_tpg_EnableAutoRestart(&tpg_inst);
	XV_tpg_Start(&tpg_inst);
	xil_printf("TPG started!\r\n");



	/* End of TPG code*/

	cleanup_platform();
	return 0;
}

