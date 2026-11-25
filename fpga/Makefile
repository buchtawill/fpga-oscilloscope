PROJ ?= oscope_mblaze_adcstream
PROJECTS := oscope_mblaze_adcstream oscope_microblaze_base oscope_microblaze_video \
            oscope_microblaze_video_tpg oscope_ddr_test oscope_periph_test adc_bringup

all:
	@echo "Makefile for vivado projects (Vivado 2023.1, xc7a50tftg256-1)."
	@echo "    project   PROJ=<project>   Create specified vivado project"
	@echo "    bitstream PROJ=<project>   Build bitstream (+ XSA) for the specified project"
	@echo "    clean                      Clean all projects"
	@echo "  projects: $(PROJECTS)"

clean:
	for p in $(PROJECTS); do $(MAKE) -C $$p clean; done

project:
	$(MAKE) -C $(PROJ) project

bitstream:
	$(MAKE) -C $(PROJ) bitstream

.PHONY: all clean project bitstream
