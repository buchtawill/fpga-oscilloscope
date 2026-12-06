
################################################################
# This is a generated script based on design: design_1
#
# Though there are limitations about the generated script,
# the main purpose of this utility is to make learning
# IP Integrator Tcl commands easier.
################################################################

namespace eval _tcl {
proc get_script_folder {} {
   set script_path [file normalize [info script]]
   set script_folder [file dirname $script_path]
   return $script_folder
}
}
variable script_folder
set script_folder [_tcl::get_script_folder]

################################################################
# Check if script is running in correct Vivado version.
################################################################
set scripts_vivado_version 2024.1
set current_vivado_version [version -short]

if { [string first $scripts_vivado_version $current_vivado_version] == -1 } {
   puts ""
   if { [string compare $scripts_vivado_version $current_vivado_version] > 0 } {
      catch {common::send_gid_msg -ssname BD::TCL -id 2042 -severity "ERROR" " This script was generated using Vivado <$scripts_vivado_version> and is being run in <$current_vivado_version> of Vivado. Sourcing the script failed since it was created with a future version of Vivado."}

   } else {
     catch {common::send_gid_msg -ssname BD::TCL -id 2041 -severity "ERROR" "This script was generated using Vivado <$scripts_vivado_version> and is being run in <$current_vivado_version> of Vivado. Please run the script in Vivado <$scripts_vivado_version> then open the design in Vivado <$current_vivado_version>. Upgrade the design by running \"Tools => Report => Report IP Status...\", then run write_bd_tcl to create an updated script."}

   }

   return 1
}

################################################################
# START
################################################################

# To test this script, run the following commands from Vivado Tcl console:
# source design_1_script.tcl


# The design that will be created by this Tcl script contains the following 
# module references:
# axi_seven_seg_v1_0, ad9215_capture_wrapper, vid_blank_gate, dac_awg_wrapper

# Please add the sources of those modules before sourcing this Tcl script.

# If there is no project opened, this script will create a
# project, but make sure you do not have an existing project
# <./myproj/project_1.xpr> in the current working folder.

set list_projs [get_projects -quiet]
if { $list_projs eq "" } {
   create_project project_1 myproj -part xc7a50tftg256-1
}


# CHANGE DESIGN NAME HERE
variable design_name
set design_name design_1

# If you do not already have an existing IP Integrator design open,
# you can create a design using the following command:
#    create_bd_design $design_name

# Creating design if needed
set errMsg ""
set nRet 0

set cur_design [current_bd_design -quiet]
set list_cells [get_bd_cells -quiet]

if { ${design_name} eq "" } {
   # USE CASES:
   #    1) Design_name not set

   set errMsg "Please set the variable <design_name> to a non-empty value."
   set nRet 1

} elseif { ${cur_design} ne "" && ${list_cells} eq "" } {
   # USE CASES:
   #    2): Current design opened AND is empty AND names same.
   #    3): Current design opened AND is empty AND names diff; design_name NOT in project.
   #    4): Current design opened AND is empty AND names diff; design_name exists in project.

   if { $cur_design ne $design_name } {
      common::send_gid_msg -ssname BD::TCL -id 2001 -severity "INFO" "Changing value of <design_name> from <$design_name> to <$cur_design> since current design is empty."
      set design_name [get_property NAME $cur_design]
   }
   common::send_gid_msg -ssname BD::TCL -id 2002 -severity "INFO" "Constructing design in IPI design <$cur_design>..."

} elseif { ${cur_design} ne "" && $list_cells ne "" && $cur_design eq $design_name } {
   # USE CASES:
   #    5) Current design opened AND has components AND same names.

   set errMsg "Design <$design_name> already exists in your project, please set the variable <design_name> to another value."
   set nRet 1
} elseif { [get_files -quiet ${design_name}.bd] ne "" } {
   # USE CASES: 
   #    6) Current opened design, has components, but diff names, design_name exists in project.
   #    7) No opened design, design_name exists in project.

   set errMsg "Design <$design_name> already exists in your project, please set the variable <design_name> to another value."
   set nRet 2

} else {
   # USE CASES:
   #    8) No opened design, design_name not in project.
   #    9) Current opened design, has components, but diff names, design_name not in project.

   common::send_gid_msg -ssname BD::TCL -id 2003 -severity "INFO" "Currently there is no design <$design_name> in project, so creating one..."

   create_bd_design $design_name

   common::send_gid_msg -ssname BD::TCL -id 2004 -severity "INFO" "Making design <$design_name> as current_bd_design."
   current_bd_design $design_name

}

common::send_gid_msg -ssname BD::TCL -id 2005 -severity "INFO" "Currently the variable <design_name> is equal to \"$design_name\"."

if { $nRet != 0 } {
   catch {common::send_gid_msg -ssname BD::TCL -id 2006 -severity "ERROR" $errMsg}
   return $nRet
}

set bCheckIPsPassed 1
##################################################################
# CHECK IPs
##################################################################
set bCheckIPs 1
if { $bCheckIPs == 1 } {
   set list_check_ips "\ 
xilinx.com:ip:mig_7series:4.2\
xilinx.com:ip:proc_sys_reset:5.0\
xilinx.com:ip:axi_uartlite:2.0\
xilinx.com:ip:v_tc:6.2\
xilinx.com:ip:clk_wiz:6.0\
xilinx.com:ip:v_axi4s_vid_out:4.0\
xilinx.com:ip:xlconstant:1.1\
xilinx.com:ip:axi_vdma:6.3\
xilinx.com:ip:axi_intc:4.1\
xilinx.com:ip:mdm_riscv:1.0\
xilinx.com:ip:microblaze_riscv:1.0\
xilinx.com:ip:smartconnect:1.0\
xilinx.com:ip:axi_dma:7.1\
xilinx.com:ip:xlconcat:2.1\
xilinx.com:ip:axi_gpio:2.0\
xilinx.com:ip:axi_quad_spi:3.2\
xilinx.com:ip:lmb_v10:3.0\
xilinx.com:ip:lmb_bram_if_cntlr:4.0\
xilinx.com:ip:blk_mem_gen:8.4\
"

   set list_ips_missing ""
   common::send_gid_msg -ssname BD::TCL -id 2011 -severity "INFO" "Checking if the following IPs exist in the project's IP catalog: $list_check_ips ."

   foreach ip_vlnv $list_check_ips {
      set ip_obj [get_ipdefs -all $ip_vlnv]
      if { $ip_obj eq "" } {
         lappend list_ips_missing $ip_vlnv
      }
   }

   if { $list_ips_missing ne "" } {
      catch {common::send_gid_msg -ssname BD::TCL -id 2012 -severity "ERROR" "The following IPs are not found in the IP Catalog:\n  $list_ips_missing\n\nResolution: Please add the repository containing the IP(s) to the project." }
      set bCheckIPsPassed 0
   }

}

##################################################################
# CHECK Modules
##################################################################
set bCheckModules 1
if { $bCheckModules == 1 } {
   set list_check_mods "\ 
axi_seven_seg_v1_0\
ad9215_capture_wrapper\
vid_blank_gate\
dac_awg_wrapper\
"

   set list_mods_missing ""
   common::send_gid_msg -ssname BD::TCL -id 2020 -severity "INFO" "Checking if the following modules exist in the project's sources: $list_check_mods ."

   foreach mod_vlnv $list_check_mods {
      if { [can_resolve_reference $mod_vlnv] == 0 } {
         lappend list_mods_missing $mod_vlnv
      }
   }

   if { $list_mods_missing ne "" } {
      catch {common::send_gid_msg -ssname BD::TCL -id 2021 -severity "ERROR" "The following module(s) are not found in the project: $list_mods_missing" }
      common::send_gid_msg -ssname BD::TCL -id 2022 -severity "INFO" "Please add source files for the missing module(s) above."
      set bCheckIPsPassed 0
   }
}

if { $bCheckIPsPassed != 1 } {
  common::send_gid_msg -ssname BD::TCL -id 2023 -severity "WARNING" "Will not continue with creation of design due to the error(s) above."
  return 3
}


##################################################################
# MIG PRJ FILE TCL PROCs
##################################################################

proc write_mig_file_design_1_mig_7series_0_0 { str_mig_prj_filepath } {

   file mkdir [ file dirname "$str_mig_prj_filepath" ]
   set mig_prj_file [open $str_mig_prj_filepath  w+]

   puts $mig_prj_file {﻿<?xml version="1.0" encoding="UTF-8" standalone="no" ?>}
   puts $mig_prj_file {<Project NoOfControllers="1">}
   puts $mig_prj_file {  }
   puts $mig_prj_file {<!-- IMPORTANT: This is an internal file that has been generated by the MIG software. Any direct editing or changes made to this file may result in unpredictable behavior or data corruption. It is strongly advised that users do not edit the contents of this file. Re-run the MIG GUI with the required settings if any of the options provided below need to be altered. -->}
   puts $mig_prj_file {  <ModuleName>design_1_mig_7series_0_1</ModuleName>}
   puts $mig_prj_file {  <dci_inouts_inputs>1</dci_inouts_inputs>}
   puts $mig_prj_file {  <dci_inputs>1</dci_inputs>}
   puts $mig_prj_file {  <Debug_En>OFF</Debug_En>}
   puts $mig_prj_file {  <DataDepth_En>1024</DataDepth_En>}
   puts $mig_prj_file {  <LowPower_En>ON</LowPower_En>}
   puts $mig_prj_file {  <XADC_En>Enabled</XADC_En>}
   puts $mig_prj_file {  <TargetFPGA>xc7a50t-ftg256/-1</TargetFPGA>}
   puts $mig_prj_file {  <Version>4.2</Version>}
   puts $mig_prj_file {  <SystemClock>Single-Ended</SystemClock>}
   puts $mig_prj_file {  <ReferenceClock>No Buffer</ReferenceClock>}
   puts $mig_prj_file {  <SysResetPolarity>ACTIVE LOW</SysResetPolarity>}
   puts $mig_prj_file {  <BankSelectionFlag>FALSE</BankSelectionFlag>}
   puts $mig_prj_file {  <InternalVref>1</InternalVref>}
   puts $mig_prj_file {  <dci_hr_inouts_inputs>50 Ohms</dci_hr_inouts_inputs>}
   puts $mig_prj_file {  <dci_cascade>0</dci_cascade>}
   puts $mig_prj_file {  <FPGADevice>}
   puts $mig_prj_file {    <selected>7a/xc7a75t-ftg256</selected>}
   puts $mig_prj_file {    <selected>7a/xc7a100t-ftg256</selected>}
   puts $mig_prj_file {  </FPGADevice>}
   puts $mig_prj_file {  <Controller number="0">}
   puts $mig_prj_file {    <MemoryDevice>DDR3_SDRAM/Components/MT41J128M16XX-125</MemoryDevice>}
   puts $mig_prj_file {    <TimePeriod>2857</TimePeriod>}
   puts $mig_prj_file {    <VccAuxIO>1.8V</VccAuxIO>}
   puts $mig_prj_file {    <PHYRatio>4:1</PHYRatio>}
   puts $mig_prj_file {    <InputClkFreq>100.005</InputClkFreq>}
   puts $mig_prj_file {    <UIExtraClocks>1</UIExtraClocks>}
   puts $mig_prj_file {    <MMCM_VCO>700</MMCM_VCO>}
   puts $mig_prj_file {    <MMCMClkOut0> 3.500</MMCMClkOut0>}
   puts $mig_prj_file {    <MMCMClkOut1>7</MMCMClkOut1>}
   puts $mig_prj_file {    <MMCMClkOut2>1</MMCMClkOut2>}
   puts $mig_prj_file {    <MMCMClkOut3>1</MMCMClkOut3>}
   puts $mig_prj_file {    <MMCMClkOut4>1</MMCMClkOut4>}
   puts $mig_prj_file {    <DataWidth>16</DataWidth>}
   puts $mig_prj_file {    <DeepMemory>1</DeepMemory>}
   puts $mig_prj_file {    <DataMask>1</DataMask>}
   puts $mig_prj_file {    <ECC>Disabled</ECC>}
   puts $mig_prj_file {    <Ordering>Strict</Ordering>}
   puts $mig_prj_file {    <BankMachineCnt>4</BankMachineCnt>}
   puts $mig_prj_file {    <CustomPart>FALSE</CustomPart>}
   puts $mig_prj_file {    <NewPartName/>}
   puts $mig_prj_file {    <RowAddress>14</RowAddress>}
   puts $mig_prj_file {    <ColAddress>10</ColAddress>}
   puts $mig_prj_file {    <BankAddress>3</BankAddress>}
   puts $mig_prj_file {    <MemoryVoltage>1.5V</MemoryVoltage>}
   puts $mig_prj_file {    <C0_MEM_SIZE>268435456</C0_MEM_SIZE>}
   puts $mig_prj_file {    <UserMemoryAddressMap>BANK_ROW_COLUMN</UserMemoryAddressMap>}
   puts $mig_prj_file {    <PinSelection>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="G12" SLEW="" VCCAUX_IO="" name="ddr3_addr[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D11" SLEW="" VCCAUX_IO="" name="ddr3_addr[10]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="E11" SLEW="" VCCAUX_IO="" name="ddr3_addr[11]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="E13" SLEW="" VCCAUX_IO="" name="ddr3_addr[12]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="E12" SLEW="" VCCAUX_IO="" name="ddr3_addr[13]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="H11" SLEW="" VCCAUX_IO="" name="ddr3_addr[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="E15" SLEW="" VCCAUX_IO="" name="ddr3_addr[2]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="F15" SLEW="" VCCAUX_IO="" name="ddr3_addr[3]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D16" SLEW="" VCCAUX_IO="" name="ddr3_addr[4]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="E16" SLEW="" VCCAUX_IO="" name="ddr3_addr[5]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="F13" SLEW="" VCCAUX_IO="" name="ddr3_addr[6]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="F12" SLEW="" VCCAUX_IO="" name="ddr3_addr[7]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D15" SLEW="" VCCAUX_IO="" name="ddr3_addr[8]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D14" SLEW="" VCCAUX_IO="" name="ddr3_addr[9]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="H16" SLEW="" VCCAUX_IO="" name="ddr3_ba[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="H13" SLEW="" VCCAUX_IO="" name="ddr3_ba[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="H12" SLEW="" VCCAUX_IO="" name="ddr3_ba[2]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="J15" SLEW="" VCCAUX_IO="" name="ddr3_cas_n"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="F14" SLEW="" VCCAUX_IO="" name="ddr3_ck_n[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="G14" SLEW="" VCCAUX_IO="" name="ddr3_ck_p[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="H14" SLEW="" VCCAUX_IO="" name="ddr3_cke[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C8" SLEW="" VCCAUX_IO="" name="ddr3_dm[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A13" SLEW="" VCCAUX_IO="" name="ddr3_dm[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A8" SLEW="" VCCAUX_IO="" name="ddr3_dq[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B14" SLEW="" VCCAUX_IO="" name="ddr3_dq[10]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C16" SLEW="" VCCAUX_IO="" name="ddr3_dq[11]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B16" SLEW="" VCCAUX_IO="" name="ddr3_dq[12]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C11" SLEW="" VCCAUX_IO="" name="ddr3_dq[13]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C12" SLEW="" VCCAUX_IO="" name="ddr3_dq[14]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D13" SLEW="" VCCAUX_IO="" name="ddr3_dq[15]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A9" SLEW="" VCCAUX_IO="" name="ddr3_dq[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C9" SLEW="" VCCAUX_IO="" name="ddr3_dq[2]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B10" SLEW="" VCCAUX_IO="" name="ddr3_dq[3]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B12" SLEW="" VCCAUX_IO="" name="ddr3_dq[4]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B11" SLEW="" VCCAUX_IO="" name="ddr3_dq[5]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A12" SLEW="" VCCAUX_IO="" name="ddr3_dq[6]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D8" SLEW="" VCCAUX_IO="" name="ddr3_dq[7]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A14" SLEW="" VCCAUX_IO="" name="ddr3_dq[8]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="C14" SLEW="" VCCAUX_IO="" name="ddr3_dq[9]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A10" SLEW="" VCCAUX_IO="" name="ddr3_dqs_n[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="A15" SLEW="" VCCAUX_IO="" name="ddr3_dqs_n[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B9" SLEW="" VCCAUX_IO="" name="ddr3_dqs_p[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="B15" SLEW="" VCCAUX_IO="" name="ddr3_dqs_p[1]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="G15" SLEW="" VCCAUX_IO="" name="ddr3_odt[0]"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="G16" SLEW="" VCCAUX_IO="" name="ddr3_ras_n"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="D9" SLEW="" VCCAUX_IO="" name="ddr3_reset_n"/>}
   puts $mig_prj_file {      <Pin IN_TERM="" IOSTANDARD="" PADName="J16" SLEW="" VCCAUX_IO="" name="ddr3_we_n"/>}
   puts $mig_prj_file {    </PinSelection>}
   puts $mig_prj_file {    <System_Clock>}
   puts $mig_prj_file {      <Pin Bank="14" PADName="N14(MRCC_P)" name="sys_clk_i"/>}
   puts $mig_prj_file {    </System_Clock>}
   puts $mig_prj_file {    <System_Control>}
   puts $mig_prj_file {      <Pin Bank="34" PADName="R3" name="sys_rst"/>}
   puts $mig_prj_file {      <Pin Bank="Select Bank" PADName="No connect" name="init_calib_complete"/>}
   puts $mig_prj_file {      <Pin Bank="Select Bank" PADName="No connect" name="tg_compare_error"/>}
   puts $mig_prj_file {    </System_Control>}
   puts $mig_prj_file {    <TimingParameters>}
   puts $mig_prj_file {      <Parameters tcke="5" tfaw="40" tras="35" trcd="13.75" trefi="7.8" trfc="160" trp="13.75" trrd="7.5" trtp="7.5" twtr="7.5"/>}
   puts $mig_prj_file {    </TimingParameters>}
   puts $mig_prj_file {    <mrBurstLength name="Burst Length">8 - Fixed</mrBurstLength>}
   puts $mig_prj_file {    <mrBurstType name="Read Burst Type and Length">Sequential</mrBurstType>}
   puts $mig_prj_file {    <mrCasLatency name="CAS Latency">6</mrCasLatency>}
   puts $mig_prj_file {    <mrMode name="Mode">Normal</mrMode>}
   puts $mig_prj_file {    <mrDllReset name="DLL Reset">No</mrDllReset>}
   puts $mig_prj_file {    <mrPdMode name="DLL control for precharge PD">Slow Exit</mrPdMode>}
   puts $mig_prj_file {    <emrDllEnable name="DLL Enable">Enable</emrDllEnable>}
   puts $mig_prj_file {    <emrOutputDriveStrength name="Output Driver Impedance Control">RZQ/7</emrOutputDriveStrength>}
   puts $mig_prj_file {    <emrMirrorSelection name="Address Mirroring">Disable</emrMirrorSelection>}
   puts $mig_prj_file {    <emrCSSelection name="Controller Chip Select Pin">Disable</emrCSSelection>}
   puts $mig_prj_file {    <emrRTT name="RTT (nominal) - On Die Termination (ODT)">RZQ/4</emrRTT>}
   puts $mig_prj_file {    <emrPosted name="Additive Latency (AL)">0</emrPosted>}
   puts $mig_prj_file {    <emrOCD name="Write Leveling Enable">Disabled</emrOCD>}
   puts $mig_prj_file {    <emrDQS name="TDQS enable">Enabled</emrDQS>}
   puts $mig_prj_file {    <emrRDQS name="Qoff">Output Buffer Enabled</emrRDQS>}
   puts $mig_prj_file {    <mr2PartialArraySelfRefresh name="Partial-Array Self Refresh">Full Array</mr2PartialArraySelfRefresh>}
   puts $mig_prj_file {    <mr2CasWriteLatency name="CAS write latency">5</mr2CasWriteLatency>}
   puts $mig_prj_file {    <mr2AutoSelfRefresh name="Auto Self Refresh">Enabled</mr2AutoSelfRefresh>}
   puts $mig_prj_file {    <mr2SelfRefreshTempRange name="High Temparature Self Refresh Rate">Normal</mr2SelfRefreshTempRange>}
   puts $mig_prj_file {    <mr2RTTWR name="RTT_WR - Dynamic On Die Termination (ODT)">Dynamic ODT off</mr2RTTWR>}
   puts $mig_prj_file {    <PortInterface>AXI</PortInterface>}
   puts $mig_prj_file {    <AXIParameters>}
   puts $mig_prj_file {      <C0_C_RD_WR_ARB_ALGORITHM>RD_PRI_REG</C0_C_RD_WR_ARB_ALGORITHM>}
   puts $mig_prj_file {      <C0_S_AXI_ADDR_WIDTH>28</C0_S_AXI_ADDR_WIDTH>}
   puts $mig_prj_file {      <C0_S_AXI_DATA_WIDTH>128</C0_S_AXI_DATA_WIDTH>}
   puts $mig_prj_file {      <C0_S_AXI_ID_WIDTH>4</C0_S_AXI_ID_WIDTH>}
   puts $mig_prj_file {      <C0_S_AXI_SUPPORTS_NARROW_BURST>0</C0_S_AXI_SUPPORTS_NARROW_BURST>}
   puts $mig_prj_file {    </AXIParameters>}
   puts $mig_prj_file {  </Controller>}
   puts $mig_prj_file {</Project>}

   close $mig_prj_file
}
# End of write_mig_file_design_1_mig_7series_0_0()



##################################################################
# DESIGN PROCs
##################################################################


# Hierarchical cell: microblaze_0_local_memory
proc create_hier_cell_microblaze_0_local_memory { parentCell nameHier } {

  variable script_folder

  if { $parentCell eq "" || $nameHier eq "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2092 -severity "ERROR" "create_hier_cell_microblaze_0_local_memory() - Empty argument(s)!"}
     return
  }

  # Get object for parentCell
  set parentObj [get_bd_cells $parentCell]
  if { $parentObj == "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2090 -severity "ERROR" "Unable to find parent cell <$parentCell>!"}
     return
  }

  # Make sure parentObj is hier blk
  set parentType [get_property TYPE $parentObj]
  if { $parentType ne "hier" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2091 -severity "ERROR" "Parent <$parentObj> has TYPE = <$parentType>. Expected to be <hier>."}
     return
  }

  # Save current instance; Restore later
  set oldCurInst [current_bd_instance .]

  # Set parent object as current
  current_bd_instance $parentObj

  # Create cell and set as current instance
  set hier_obj [create_bd_cell -type hier $nameHier]
  current_bd_instance $hier_obj

  # Create interface pins
  create_bd_intf_pin -mode MirroredMaster -vlnv xilinx.com:interface:lmb_rtl:1.0 DLMB

  create_bd_intf_pin -mode MirroredMaster -vlnv xilinx.com:interface:lmb_rtl:1.0 ILMB


  # Create pins
  create_bd_pin -dir I -type clk LMB_Clk
  create_bd_pin -dir I -type rst SYS_Rst

  # Create instance: dlmb_v10, and set properties
  set dlmb_v10 [ create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_v10:3.0 dlmb_v10 ]

  # Create instance: ilmb_v10, and set properties
  set ilmb_v10 [ create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_v10:3.0 ilmb_v10 ]

  # Create instance: dlmb_bram_if_cntlr, and set properties
  set dlmb_bram_if_cntlr [ create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_bram_if_cntlr:4.0 dlmb_bram_if_cntlr ]
  set_property CONFIG.C_ECC {0} $dlmb_bram_if_cntlr


  # Create instance: ilmb_bram_if_cntlr, and set properties
  set ilmb_bram_if_cntlr [ create_bd_cell -type ip -vlnv xilinx.com:ip:lmb_bram_if_cntlr:4.0 ilmb_bram_if_cntlr ]
  set_property CONFIG.C_ECC {0} $ilmb_bram_if_cntlr


  # Create instance: lmb_bram, and set properties
  set lmb_bram [ create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 lmb_bram ]
  set_property -dict [list \
    CONFIG.Memory_Type {True_Dual_Port_RAM} \
    CONFIG.use_bram_block {BRAM_Controller} \
  ] $lmb_bram


  # Create interface connections
  connect_bd_intf_net -intf_net microblaze_0_dlmb [get_bd_intf_pins dlmb_v10/LMB_M] [get_bd_intf_pins DLMB]
  connect_bd_intf_net -intf_net microblaze_0_dlmb_bus [get_bd_intf_pins dlmb_v10/LMB_Sl_0] [get_bd_intf_pins dlmb_bram_if_cntlr/SLMB]
  connect_bd_intf_net -intf_net microblaze_0_dlmb_cntlr [get_bd_intf_pins dlmb_bram_if_cntlr/BRAM_PORT] [get_bd_intf_pins lmb_bram/BRAM_PORTA]
  connect_bd_intf_net -intf_net microblaze_0_ilmb [get_bd_intf_pins ilmb_v10/LMB_M] [get_bd_intf_pins ILMB]
  connect_bd_intf_net -intf_net microblaze_0_ilmb_bus [get_bd_intf_pins ilmb_v10/LMB_Sl_0] [get_bd_intf_pins ilmb_bram_if_cntlr/SLMB]
  connect_bd_intf_net -intf_net microblaze_0_ilmb_cntlr [get_bd_intf_pins ilmb_bram_if_cntlr/BRAM_PORT] [get_bd_intf_pins lmb_bram/BRAM_PORTB]

  # Create port connections
  connect_bd_net -net SYS_Rst_1 [get_bd_pins SYS_Rst] [get_bd_pins dlmb_v10/SYS_Rst] [get_bd_pins dlmb_bram_if_cntlr/LMB_Rst] [get_bd_pins ilmb_v10/SYS_Rst] [get_bd_pins ilmb_bram_if_cntlr/LMB_Rst]
  connect_bd_net -net microblaze_0_Clk [get_bd_pins LMB_Clk] [get_bd_pins dlmb_v10/LMB_Clk] [get_bd_pins dlmb_bram_if_cntlr/LMB_Clk] [get_bd_pins ilmb_v10/LMB_Clk] [get_bd_pins ilmb_bram_if_cntlr/LMB_Clk]

  # Restore current instance
  current_bd_instance $oldCurInst
}


# Procedure to create entire design; Provide argument to make
# procedure reusable. If parentCell is "", will use root.
proc create_root_design { parentCell } {

  variable script_folder
  variable design_name

  if { $parentCell eq "" } {
     set parentCell [get_bd_cells /]
  }

  # Get object for parentCell
  set parentObj [get_bd_cells $parentCell]
  if { $parentObj == "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2090 -severity "ERROR" "Unable to find parent cell <$parentCell>!"}
     return
  }

  # Make sure parentObj is hier blk
  set parentType [get_property TYPE $parentObj]
  if { $parentType ne "hier" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2091 -severity "ERROR" "Parent <$parentObj> has TYPE = <$parentType>. Expected to be <hier>."}
     return
  }

  # Save current instance; Restore later
  set oldCurInst [current_bd_instance .]

  # Set parent object as current
  current_bd_instance $parentObj


  # Create interface ports
  set DDR3_0 [ create_bd_intf_port -mode Master -vlnv xilinx.com:interface:ddrx_rtl:1.0 DDR3_0 ]

  set uart [ create_bd_intf_port -mode Master -vlnv xilinx.com:interface:uart_rtl:1.0 uart ]

  set qspi_flash [ create_bd_intf_port -mode Master -vlnv xilinx.com:interface:spi_rtl:1.0 qspi_flash ]

  set btn [ create_bd_intf_port -mode Master -vlnv xilinx.com:interface:gpio_rtl:1.0 btn ]


  # Create ports
  set clk100 [ create_bd_port -dir I -type clk clk100 ]
  set rst [ create_bd_port -dir I -type rst rst ]
  set_property -dict [ list \
   CONFIG.POLARITY {ACTIVE_LOW} \
 ] $rst
  set seg [ create_bd_port -dir O -from 6 -to 0 seg ]
  set an [ create_bd_port -dir O -from 3 -to 0 an ]
  set vga_clk [ create_bd_port -dir O vga_clk ]
  set vid_out_color [ create_bd_port -dir O -from 23 -to 0 vid_out_color ]
  set vid_out_hsync [ create_bd_port -dir O vid_out_hsync ]
  set vid_out_vsync [ create_bd_port -dir O vid_out_vsync ]
  set adc_data [ create_bd_port -dir I -from 9 -to 0 adc_data ]
  set adc_or [ create_bd_port -dir I adc_or ]
  set adc_clk_out [ create_bd_port -dir O adc_clk_out ]
  set adc_pdwn [ create_bd_port -dir O adc_pdwn ]
  set gain_ctl [ create_bd_port -dir O -from 1 -to 0 gain_ctl ]
  set k1k0 [ create_bd_port -dir O -from 1 -to 0 k1k0 ]
  set k_50ohm [ create_bd_port -dir O k_50ohm ]
  set k_acCplBar [ create_bd_port -dir O k_acCplBar ]
  set dac_cs_n [ create_bd_port -dir O dac_cs_n ]
  set dac_sck [ create_bd_port -dir O dac_sck ]
  set dac_sdi [ create_bd_port -dir O dac_sdi ]

  # Create instance: mig_7series_0, and set properties
  set mig_7series_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:mig_7series:4.2 mig_7series_0 ]

  # Generate the PRJ File for MIG
  set str_mig_folder [get_property IP_DIR [ get_ips [ get_property CONFIG.Component_Name $mig_7series_0 ] ] ]
  set str_mig_file_name mig_b.prj
  set str_mig_file_path ${str_mig_folder}/${str_mig_file_name}
  write_mig_file_design_1_mig_7series_0_0 $str_mig_file_path

  set_property -dict [list \
    CONFIG.BOARD_MIG_PARAM {Custom} \
    CONFIG.MIG_DONT_TOUCH_PARAM {Custom} \
    CONFIG.RESET_BOARD_INTERFACE {Custom} \
    CONFIG.XML_INPUT_FILE {mig_b.prj} \
  ] $mig_7series_0


  # Create instance: microblaze_0_local_memory
  create_hier_cell_microblaze_0_local_memory [current_bd_instance .] microblaze_0_local_memory

  # Create instance: rst_mig_7series_0_87M, and set properties
  set rst_mig_7series_0_87M [ create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_mig_7series_0_87M ]

  # Create instance: axi_uartlite_0, and set properties
  set axi_uartlite_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_uartlite:2.0 axi_uartlite_0 ]
  set_property CONFIG.C_BAUDRATE {115200} $axi_uartlite_0


  # Create instance: axi_seven_seg_v1_0_0, and set properties
  set block_name axi_seven_seg_v1_0
  set block_cell_name axi_seven_seg_v1_0_0
  if { [catch {set axi_seven_seg_v1_0_0 [create_bd_cell -type module -reference $block_name $block_cell_name] } errmsg] } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2095 -severity "ERROR" "Unable to add referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   } elseif { $axi_seven_seg_v1_0_0 eq "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2096 -severity "ERROR" "Unable to referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   }
  
  # Create instance: v_tc_0, and set properties
  set v_tc_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:v_tc:6.2 v_tc_0 ]
  set_property -dict [list \
    CONFIG.HAS_AXI4_LITE {false} \
    CONFIG.VIDEO_MODE {1080p} \
    CONFIG.active_video_generation {true} \
    CONFIG.enable_detection {false} \
    CONFIG.horizontal_blank_generation {true} \
    CONFIG.vertical_blank_generation {true} \
  ] $v_tc_0


  # Create instance: clk_wiz_vidout, and set properties
  set clk_wiz_vidout [ create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_vidout ]
  set_property -dict [list \
    CONFIG.CLKOUT1_JITTER {217.614} \
    CONFIG.CLKOUT1_PHASE_ERROR {245.344} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {148.5} \
    CONFIG.CLK_OUT1_PORT {clk_out148_5} \
    CONFIG.ENABLE_CLOCK_MONITOR {false} \
    CONFIG.MMCM_CLKFBOUT_MULT_F {37.125} \
    CONFIG.MMCM_CLKOUT0_DIVIDE_F {6.250} \
    CONFIG.MMCM_DIVCLK_DIVIDE {4} \
    CONFIG.PRIMITIVE {MMCM} \
  ] $clk_wiz_vidout


  # Create instance: v_axi4s_vid_out_0, and set properties
  set v_axi4s_vid_out_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:v_axi4s_vid_out:4.0 v_axi4s_vid_out_0 ]
  set_property CONFIG.C_ADDR_WIDTH {10} $v_axi4s_vid_out_0


  # Create instance: rst_clk_wiz_0_148M, and set properties
  set rst_clk_wiz_0_148M [ create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_clk_wiz_0_148M ]

  # Create instance: xlconstant_0, and set properties
  set xlconstant_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_0 ]

  # Create instance: axi_vdma_0, and set properties
  set axi_vdma_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_vdma:6.3 axi_vdma_0 ]
  set_property -dict [list \
    CONFIG.c_include_mm2s_dre {1} \
    CONFIG.c_include_s2mm {0} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {24} \
    CONFIG.c_mm2s_linebuffer_depth {512} \
    CONFIG.c_mm2s_max_burst_length {256} \
    CONFIG.c_num_fstores {1} \
  ] $axi_vdma_0


  # Create instance: axi_intc_0, and set properties
  set axi_intc_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_intc:4.1 axi_intc_0 ]

  # Create instance: mdm_1, and set properties
  set mdm_1 [ create_bd_cell -type ip -vlnv xilinx.com:ip:mdm_riscv:1.0 mdm_1 ]
  set_property -dict [list \
    CONFIG.C_ADDR_SIZE {32} \
    CONFIG.C_AVOID_PRIMITIVES {0} \
    CONFIG.C_BRK {0} \
    CONFIG.C_BSCANID {76547328} \
    CONFIG.C_DATA_SIZE {32} \
    CONFIG.C_DBG_MEM_ACCESS {1} \
    CONFIG.C_DBG_REG_ACCESS {0} \
    CONFIG.C_DEBUG_INTERFACE {0} \
    CONFIG.C_INTERCONNECT {2} \
    CONFIG.C_JTAG_CHAIN {2} \
    CONFIG.C_LMB_PROTOCOL {0} \
    CONFIG.C_MB_DBG_PORTS {1} \
    CONFIG.C_M_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M_AXIS_ID_WIDTH {7} \
    CONFIG.C_M_AXI_ADDR_WIDTH {32} \
    CONFIG.C_M_AXI_DATA_WIDTH {32} \
    CONFIG.C_M_AXI_THREAD_ID_WIDTH {1} \
    CONFIG.C_S_AXI_ACLK_FREQ_HZ {100000000} \
    CONFIG.C_S_AXI_ADDR_WIDTH {9} \
    CONFIG.C_S_AXI_DATA_WIDTH {32} \
    CONFIG.C_USE_BSCAN {0} \
    CONFIG.C_USE_CONFIG_RESET {0} \
    CONFIG.C_XMTC {0} \
  ] $mdm_1


  # Create instance: microblaze_0, and set properties
  set microblaze_0 [ create_bd_cell -type ip -vlnv xilinx.com:ip:microblaze_riscv:1.0 microblaze_0 ]
  set_property -dict [list \
    CONFIG.C_ADDR_SIZE {32} \
    CONFIG.C_ASYNC_INTERRUPT {1} \
    CONFIG.C_ASYNC_WAKEUP {3} \
    CONFIG.C_AVOID_PRIMITIVES {0} \
    CONFIG.C_BASE_VECTORS {0x0000000000000000} \
    CONFIG.C_BRANCH_TARGET_CACHE_SIZE {0} \
    CONFIG.C_DATA_SIZE {32} \
    CONFIG.C_DCACHE_BYTE_SIZE {8192} \
    CONFIG.C_DCACHE_FORCE_TAG_LUTRAM {0} \
    CONFIG.C_DCACHE_LINE_LEN {4} \
    CONFIG.C_DCACHE_USE_WRITEBACK {0} \
    CONFIG.C_DC_AXI_MON {0} \
    CONFIG.C_DEBUG_COUNTER_WIDTH {32} \
    CONFIG.C_DEBUG_ENABLED {1} \
    CONFIG.C_DEBUG_EVENT_COUNTERS {5} \
    CONFIG.C_DEBUG_INTERFACE {0} \
    CONFIG.C_DEBUG_LATENCY_COUNTERS {1} \
    CONFIG.C_DEBUG_TRACE_ASYNC_RESET {0} \
    CONFIG.C_DP_AXI_MON {0} \
    CONFIG.C_D_AXI {1} \
    CONFIG.C_D_LMB {1} \
    CONFIG.C_D_LMB_MON {0} \
    CONFIG.C_D_LMB_PROTOCOL {0} \
    CONFIG.C_ECC_USE_CE_EXCEPTION {0} \
    CONFIG.C_ENABLE_DISCRETE_PORTS {0} \
    CONFIG.C_FAULT_TOLERANT {0} \
    CONFIG.C_FREQ {87504375} \
    CONFIG.C_FSL_LINKS {0} \
    CONFIG.C_ICACHE_BYTE_SIZE {4096} \
    CONFIG.C_ICACHE_FORCE_TAG_LUTRAM {0} \
    CONFIG.C_ICACHE_LINE_LEN {4} \
    CONFIG.C_ICACHE_STREAMS {0} \
    CONFIG.C_ICACHE_VICTIMS {0} \
    CONFIG.C_IC_AXI_MON {0} \
    CONFIG.C_ILL_INSTR_EXCEPTION {0} \
    CONFIG.C_INSTANCE {microblaze} \
    CONFIG.C_INTERCONNECT {2} \
    CONFIG.C_INTERRUPT_MON {0} \
    CONFIG.C_IP_AXI_MON {0} \
    CONFIG.C_I_AXI {0} \
    CONFIG.C_I_LMB {1} \
    CONFIG.C_I_LMB_MON {0} \
    CONFIG.C_I_LMB_PROTOCOL {0} \
    CONFIG.C_LMB_DATA_SIZE {32} \
    CONFIG.C_LOCKSTEP_SELECT {0} \
    CONFIG.C_LOCKSTEP_SLAVE {0} \
    CONFIG.C_M0_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M0_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M10_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M10_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M11_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M11_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M12_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M12_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M13_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M13_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M14_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M14_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M15_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M15_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M1_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M1_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M2_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M2_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M3_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M3_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M4_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M4_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M5_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M5_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M6_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M6_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M7_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M7_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M8_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M8_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_M9_AXIS_DATA_WIDTH {32} \
    CONFIG.C_M9_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_MISALIGNED_EXCEPTIONS {0} \
    CONFIG.C_MMU_PRIVILEGED_INSTR {0} \
    CONFIG.C_M_AXI_DC_ADDR_WIDTH {32} \
    CONFIG.C_M_AXI_DC_ARUSER_WIDTH {5} \
    CONFIG.C_M_AXI_DC_AWUSER_WIDTH {5} \
    CONFIG.C_M_AXI_DC_BUSER_WIDTH {1} \
    CONFIG.C_M_AXI_DC_EXCLUSIVE_ACCESS {0} \
    CONFIG.C_M_AXI_DC_RUSER_WIDTH {1} \
    CONFIG.C_M_AXI_DC_THREAD_ID_WIDTH {1} \
    CONFIG.C_M_AXI_DC_USER_SIGNALS {0} \
    CONFIG.C_M_AXI_DC_USER_VALUE {31} \
    CONFIG.C_M_AXI_DC_WUSER_WIDTH {1} \
    CONFIG.C_M_AXI_DP_ADDR_WIDTH {32} \
    CONFIG.C_M_AXI_DP_DATA_WIDTH {32} \
    CONFIG.C_M_AXI_DP_EXCLUSIVE_ACCESS {0} \
    CONFIG.C_M_AXI_DP_THREAD_ID_WIDTH {1} \
    CONFIG.C_M_AXI_D_BUS_EXCEPTION {0} \
    CONFIG.C_M_AXI_IC_ADDR_WIDTH {32} \
    CONFIG.C_M_AXI_IC_ARUSER_WIDTH {5} \
    CONFIG.C_M_AXI_IC_AWUSER_WIDTH {5} \
    CONFIG.C_M_AXI_IC_BUSER_WIDTH {1} \
    CONFIG.C_M_AXI_IC_RUSER_WIDTH {1} \
    CONFIG.C_M_AXI_IC_THREAD_ID_WIDTH {1} \
    CONFIG.C_M_AXI_IC_USER_SIGNALS {0} \
    CONFIG.C_M_AXI_IC_USER_VALUE {31} \
    CONFIG.C_M_AXI_IC_WUSER_WIDTH {1} \
    CONFIG.C_M_AXI_IP_ADDR_WIDTH {32} \
    CONFIG.C_M_AXI_IP_DATA_WIDTH {32} \
    CONFIG.C_M_AXI_IP_THREAD_ID_WIDTH {1} \
    CONFIG.C_M_AXI_I_BUS_EXCEPTION {0} \
    CONFIG.C_NUMBER_OF_PC_BRK {1} \
    CONFIG.C_NUMBER_OF_RD_ADDR_BRK {0} \
    CONFIG.C_NUMBER_OF_WR_ADDR_BRK {0} \
    CONFIG.C_NUM_SYNC_FF_CLK {2} \
    CONFIG.C_NUM_SYNC_FF_CLK_DEBUG {2} \
    CONFIG.C_NUM_SYNC_FF_CLK_IRQ {1} \
    CONFIG.C_NUM_SYNC_FF_DBG_CLK {1} \
    CONFIG.C_NUM_SYNC_FF_DBG_TRACE_CLK {2} \
    CONFIG.C_OPTIMIZATION {0} \
    CONFIG.C_PC_WIDTH {32} \
    CONFIG.C_S0_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S0_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S10_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S10_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S11_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S11_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S12_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S12_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S13_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S13_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S14_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S14_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S15_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S15_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S1_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S1_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S2_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S2_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S3_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S3_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S4_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S4_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S5_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S5_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S6_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S6_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S7_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S7_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S8_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S8_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_S9_AXIS_DATA_WIDTH {32} \
    CONFIG.C_S9_AXIS_PROTOCOL {GENERIC} \
    CONFIG.C_TEMPORAL_DEPTH {0} \
    CONFIG.C_TRACE {0} \
    CONFIG.C_USE_ATOMIC {0} \
    CONFIG.C_USE_BARREL {1} \
    CONFIG.C_USE_BRANCH_TARGET_CACHE {0} \
    CONFIG.C_USE_COMPRESSION {1} \
    CONFIG.C_USE_CONFIG_RESET {0} \
    CONFIG.C_USE_DCACHE {1} \
    CONFIG.C_USE_EXT_BRK {0} \
    CONFIG.C_USE_EXT_NM_BRK {0} \
    CONFIG.C_USE_FPU {1} \
    CONFIG.C_USE_ICACHE {1} \
    CONFIG.C_USE_INTERRUPT {1} \
    CONFIG.C_USE_MMU {0} \
    CONFIG.C_USE_MULDIV {1} \
    CONFIG.C_USE_NON_SECURE {0} \
    CONFIG.G_TEMPLATE_LIST {0} \
  ] $microblaze_0


  # Create instance: axi_smc_mem, and set properties
  set axi_smc_mem [ create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_mem ]
  set_property -dict [list \
    CONFIG.NUM_CLKS {2} \
    CONFIG.NUM_MI {1} \
    CONFIG.NUM_SI {5} \
  ] $axi_smc_mem


  # Create instance: axi_periph, and set properties
  set axi_periph [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_periph ]
  set_property -dict [list \
    CONFIG.NUM_MI {10} \
    CONFIG.NUM_SI {1} \
    CONFIG.STRATEGY {1} \
  ] $axi_periph


  # Create instance: clk_wiz_adc, and set properties
  set clk_wiz_adc [ create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_adc ]
  set_property -dict [list \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {50.000} \
    CONFIG.CLK_OUT1_PORT {clk_out50} \
    CONFIG.ENABLE_CLOCK_MONITOR {false} \
    CONFIG.PRIMITIVE {MMCM} \
    CONFIG.PRIM_IN_FREQ {100.000} \
  ] $clk_wiz_adc


  # Create instance: ad9215_capture_0, and set properties
  set block_name ad9215_capture_wrapper
  set block_cell_name ad9215_capture_0
  if { [catch {set ad9215_capture_0 [create_bd_cell -type module -reference $block_name $block_cell_name] } errmsg] } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2095 -severity "ERROR" "Unable to add referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   } elseif { $ad9215_capture_0 eq "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2096 -severity "ERROR" "Unable to referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   }
  
  # Create instance: axi_dma_adc, and set properties
  set axi_dma_adc [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_adc ]
  set_property -dict [list \
    CONFIG.c_include_mm2s {0} \
    CONFIG.c_include_s2mm {1} \
    CONFIG.c_include_sg {0} \
    CONFIG.c_s2mm_burst_size {16} \
    CONFIG.c_s_axis_s2mm_tdata_width {16} \
    CONFIG.c_sg_length_width {23} \
  ] $axi_dma_adc


  # Create instance: irq_concat, and set properties
  set irq_concat [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 irq_concat ]
  set_property CONFIG.NUM_PORTS {4} $irq_concat


  # Create instance: trig_in_zero, and set properties
  set trig_in_zero [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 trig_in_zero ]
  set_property -dict [list \
    CONFIG.CONST_VAL {0} \
    CONFIG.CONST_WIDTH {1} \
  ] $trig_in_zero


  # Create instance: axi_gpio_vid, and set properties
  set axi_gpio_vid [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_vid ]
  set_property -dict [list \
    CONFIG.C_ALL_INPUTS {1} \
    CONFIG.C_ALL_INPUTS_2 {1} \
    CONFIG.C_GPIO2_WIDTH {21} \
    CONFIG.C_GPIO_WIDTH {32} \
    CONFIG.C_INTERRUPT_PRESENT {0} \
    CONFIG.C_IS_DUAL {1} \
  ] $axi_gpio_vid


  # Create instance: vid_dbg_concat, and set properties
  set vid_dbg_concat [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 vid_dbg_concat ]
  set_property -dict [list \
    CONFIG.IN10_WIDTH {11} \
    CONFIG.NUM_PORTS {11} \
  ] $vid_dbg_concat


  # Create instance: vid_blank_gate_0, and set properties
  set block_name vid_blank_gate
  set block_cell_name vid_blank_gate_0
  if { [catch {set vid_blank_gate_0 [create_bd_cell -type module -reference $block_name $block_cell_name] } errmsg] } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2095 -severity "ERROR" "Unable to add referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   } elseif { $vid_blank_gate_0 eq "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2096 -severity "ERROR" "Unable to referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   }
  
  # Create instance: dac_awg_0, and set properties
  set block_name dac_awg_wrapper
  set block_cell_name dac_awg_0
  if { [catch {set dac_awg_0 [create_bd_cell -type module -reference $block_name $block_cell_name] } errmsg] } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2095 -severity "ERROR" "Unable to add referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   } elseif { $dac_awg_0 eq "" } {
     catch {common::send_gid_msg -ssname BD::TCL -id 2096 -severity "ERROR" "Unable to referenced block <$block_name>. Please add the files for ${block_name}'s definition into the project."}
     return 1
   }
  
  # Create instance: dac_axis_tvalid_zero, and set properties
  set dac_axis_tvalid_zero [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 dac_axis_tvalid_zero ]
  set_property -dict [list \
    CONFIG.CONST_VAL {0} \
    CONFIG.CONST_WIDTH {1} \
  ] $dac_axis_tvalid_zero


  # Create instance: dac_axis_tdata_zero, and set properties
  set dac_axis_tdata_zero [ create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 dac_axis_tdata_zero ]
  set_property -dict [list \
    CONFIG.CONST_VAL {0} \
    CONFIG.CONST_WIDTH {16} \
  ] $dac_axis_tdata_zero


  # Create instance: axi_qspi_flash, and set properties
  set axi_qspi_flash [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_quad_spi:3.2 axi_qspi_flash ]
  set_property -dict [list \
    CONFIG.C_FIFO_DEPTH {256} \
    CONFIG.C_NUM_SS_BITS {1} \
    CONFIG.C_SPI_MEMORY {3} \
    CONFIG.C_SPI_MODE {2} \
    CONFIG.C_TYPE_OF_AXI4_INTERFACE {0} \
    CONFIG.C_USE_STARTUP {1} \
    CONFIG.C_XIP_MODE {0} \
  ] $axi_qspi_flash


  # Create instance: axi_gpio_btn, and set properties
  set axi_gpio_btn [ create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_btn ]
  set_property -dict [list \
    CONFIG.C_ALL_INPUTS {1} \
    CONFIG.C_ALL_INPUTS_2 {1} \
    CONFIG.C_GPIO2_WIDTH {1} \
    CONFIG.C_GPIO_WIDTH {2} \
    CONFIG.C_INTERRUPT_PRESENT {0} \
    CONFIG.C_IS_DUAL {1} \
  ] $axi_gpio_btn


  # Create interface connections
  connect_bd_intf_net -intf_net ad9215_capture_0_m_axis [get_bd_intf_pins ad9215_capture_0/m_axis] [get_bd_intf_pins axi_dma_adc/S_AXIS_S2MM]
  connect_bd_intf_net -intf_net axi_dma_adc_M_AXI_S2MM [get_bd_intf_pins axi_dma_adc/M_AXI_S2MM] [get_bd_intf_pins axi_smc_mem/S03_AXI]
  connect_bd_intf_net -intf_net axi_gpio_btn_GPIO [get_bd_intf_ports btn] [get_bd_intf_pins axi_gpio_btn/GPIO]
  connect_bd_intf_net -intf_net axi_intc_0_interrupt [get_bd_intf_pins axi_intc_0/interrupt] [get_bd_intf_pins microblaze_0/INTERRUPT]
  connect_bd_intf_net -intf_net axi_periph_M00_AXI [get_bd_intf_pins axi_periph/M00_AXI] [get_bd_intf_pins axi_uartlite_0/S_AXI]
  connect_bd_intf_net -intf_net axi_periph_M01_AXI [get_bd_intf_pins axi_periph/M01_AXI] [get_bd_intf_pins axi_seven_seg_v1_0_0/s00_axi]
  connect_bd_intf_net -intf_net axi_periph_M02_AXI [get_bd_intf_pins axi_periph/M02_AXI] [get_bd_intf_pins axi_vdma_0/S_AXI_LITE]
  connect_bd_intf_net -intf_net axi_periph_M03_AXI [get_bd_intf_pins axi_periph/M03_AXI] [get_bd_intf_pins axi_intc_0/s_axi]
  connect_bd_intf_net -intf_net axi_periph_M04_AXI [get_bd_intf_pins axi_periph/M04_AXI] [get_bd_intf_pins axi_dma_adc/S_AXI_LITE]
  connect_bd_intf_net -intf_net axi_periph_M05_AXI [get_bd_intf_pins axi_periph/M05_AXI] [get_bd_intf_pins ad9215_capture_0/s_axil]
  connect_bd_intf_net -intf_net axi_periph_M06_AXI [get_bd_intf_pins axi_periph/M06_AXI] [get_bd_intf_pins axi_gpio_vid/S_AXI]
  connect_bd_intf_net -intf_net axi_periph_M07_AXI [get_bd_intf_pins axi_periph/M07_AXI] [get_bd_intf_pins dac_awg_0/s_axil]
  connect_bd_intf_net -intf_net axi_periph_M08_AXI [get_bd_intf_pins axi_periph/M08_AXI] [get_bd_intf_pins axi_qspi_flash/AXI_LITE]
  connect_bd_intf_net -intf_net axi_periph_M09_AXI [get_bd_intf_pins axi_periph/M09_AXI] [get_bd_intf_pins axi_gpio_btn/S_AXI]
  connect_bd_intf_net -intf_net axi_qspi_flash_SPI_0 [get_bd_intf_ports qspi_flash] [get_bd_intf_pins axi_qspi_flash/SPI_0]
  connect_bd_intf_net -intf_net axi_smc_mem_M00_AXI [get_bd_intf_pins axi_smc_mem/M00_AXI] [get_bd_intf_pins mig_7series_0/S_AXI]
  connect_bd_intf_net -intf_net axi_uartlite_0_UART [get_bd_intf_ports uart] [get_bd_intf_pins axi_uartlite_0/UART]
  connect_bd_intf_net -intf_net axi_vdma_0_M_AXIS_MM2S [get_bd_intf_pins axi_vdma_0/M_AXIS_MM2S] [get_bd_intf_pins v_axi4s_vid_out_0/video_in]
  connect_bd_intf_net -intf_net axi_vdma_0_M_AXI_MM2S [get_bd_intf_pins axi_vdma_0/M_AXI_MM2S] [get_bd_intf_pins axi_smc_mem/S02_AXI]
  connect_bd_intf_net -intf_net mdm_1_M_AXI [get_bd_intf_pins mdm_1/M_AXI] [get_bd_intf_pins axi_smc_mem/S04_AXI]
  connect_bd_intf_net -intf_net microblaze_0_M_AXI_DC [get_bd_intf_pins microblaze_0/M_AXI_DC] [get_bd_intf_pins axi_smc_mem/S00_AXI]
  connect_bd_intf_net -intf_net microblaze_0_M_AXI_DP [get_bd_intf_pins microblaze_0/M_AXI_DP] [get_bd_intf_pins axi_periph/S00_AXI]
  connect_bd_intf_net -intf_net microblaze_0_M_AXI_IC [get_bd_intf_pins microblaze_0/M_AXI_IC] [get_bd_intf_pins axi_smc_mem/S01_AXI]
  connect_bd_intf_net -intf_net microblaze_0_debug [get_bd_intf_pins mdm_1/MBDEBUG_0] [get_bd_intf_pins microblaze_0/DEBUG]
  connect_bd_intf_net -intf_net microblaze_0_dlmb_1 [get_bd_intf_pins microblaze_0/DLMB] [get_bd_intf_pins microblaze_0_local_memory/DLMB]
  connect_bd_intf_net -intf_net microblaze_0_ilmb_1 [get_bd_intf_pins microblaze_0/ILMB] [get_bd_intf_pins microblaze_0_local_memory/ILMB]
  connect_bd_intf_net -intf_net mig_7series_0_DDR3 [get_bd_intf_ports DDR3_0] [get_bd_intf_pins mig_7series_0/DDR3]
  connect_bd_intf_net -intf_net v_tc_0_vtiming_out [get_bd_intf_pins v_tc_0/vtiming_out] [get_bd_intf_pins v_axi4s_vid_out_0/vtiming_in]

  # Create port connections
  connect_bd_net -net ad9215_capture_0_adc_clk_out [get_bd_pins ad9215_capture_0/adc_clk_out] [get_bd_ports adc_clk_out]
  connect_bd_net -net ad9215_capture_0_adc_pdwn [get_bd_pins ad9215_capture_0/adc_pdwn] [get_bd_ports adc_pdwn]
  connect_bd_net -net ad9215_capture_0_gain_ctl [get_bd_pins ad9215_capture_0/gain_ctl] [get_bd_ports gain_ctl]
  connect_bd_net -net ad9215_capture_0_irq [get_bd_pins ad9215_capture_0/irq] [get_bd_pins irq_concat/In2]
  connect_bd_net -net ad9215_capture_0_k1k0 [get_bd_pins ad9215_capture_0/k1k0] [get_bd_ports k1k0]
  connect_bd_net -net ad9215_capture_0_k_50ohm [get_bd_pins ad9215_capture_0/k_50ohm] [get_bd_ports k_50ohm]
  connect_bd_net -net ad9215_capture_0_k_acCplBar [get_bd_pins ad9215_capture_0/k_acCplBar] [get_bd_ports k_acCplBar]
  connect_bd_net -net adc_data_1 [get_bd_ports adc_data] [get_bd_pins ad9215_capture_0/adc_d]
  connect_bd_net -net adc_or_1 [get_bd_ports adc_or] [get_bd_pins ad9215_capture_0/adc_or]
  connect_bd_net -net axi_dma_adc_s2mm_introut [get_bd_pins axi_dma_adc/s2mm_introut] [get_bd_pins irq_concat/In1]
  connect_bd_net -net axi_seven_seg_v1_0_0_an [get_bd_pins axi_seven_seg_v1_0_0/an] [get_bd_ports an]
  connect_bd_net -net axi_seven_seg_v1_0_0_seg [get_bd_pins axi_seven_seg_v1_0_0/seg] [get_bd_ports seg]
  connect_bd_net -net axi_uartlite_0_interrupt [get_bd_pins axi_uartlite_0/interrupt] [get_bd_pins irq_concat/In3]
  connect_bd_net -net axi_vdma_0_mm2s_introut [get_bd_pins axi_vdma_0/mm2s_introut] [get_bd_pins irq_concat/In0]
  connect_bd_net -net clk100_1 [get_bd_ports clk100] [get_bd_pins mig_7series_0/sys_clk_i]
  connect_bd_net -net clk_wiz_0_clk_out148_5 [get_bd_pins clk_wiz_vidout/clk_out148_5] [get_bd_pins v_tc_0/clk] [get_bd_pins v_axi4s_vid_out_0/aclk] [get_bd_pins rst_clk_wiz_0_148M/slowest_sync_clk] [get_bd_ports vga_clk] [get_bd_pins axi_vdma_0/m_axis_mm2s_aclk] [get_bd_pins axi_vdma_0/m_axi_mm2s_aclk] [get_bd_pins axi_smc_mem/aclk1] [get_bd_pins axi_vdma_0/s_axi_lite_aclk] [get_bd_pins axi_periph/M02_ACLK]
  connect_bd_net -net clk_wiz_0_locked [get_bd_pins clk_wiz_vidout/locked] [get_bd_pins rst_clk_wiz_0_148M/dcm_locked] [get_bd_pins vid_dbg_concat/In3]
  connect_bd_net -net clk_wiz_adc_clk_out50 [get_bd_pins clk_wiz_adc/clk_out50] [get_bd_pins ad9215_capture_0/adc_clk]
  connect_bd_net -net dac_awg_0_dac_cs_n [get_bd_pins dac_awg_0/dac_cs_n] [get_bd_ports dac_cs_n]
  connect_bd_net -net dac_awg_0_dac_sck [get_bd_pins dac_awg_0/dac_sck] [get_bd_ports dac_sck]
  connect_bd_net -net dac_awg_0_dac_sdi [get_bd_pins dac_awg_0/dac_sdi] [get_bd_ports dac_sdi]
  connect_bd_net -net dac_axis_tdata_zero_dout [get_bd_pins dac_axis_tdata_zero/dout] [get_bd_pins dac_awg_0/s_axis_tdata]
  connect_bd_net -net dac_axis_tvalid_zero_dout [get_bd_pins dac_axis_tvalid_zero/dout] [get_bd_pins dac_awg_0/s_axis_tvalid]
  connect_bd_net -net irq_concat_dout [get_bd_pins irq_concat/dout] [get_bd_pins axi_intc_0/intr]
  connect_bd_net -net mdm_1_debug_sys_rst [get_bd_pins mdm_1/Debug_SYS_Rst] [get_bd_pins rst_mig_7series_0_87M/mb_debug_sys_rst]
  connect_bd_net -net microblaze_0_Clk [get_bd_pins mig_7series_0/ui_clk] [get_bd_pins microblaze_0_local_memory/LMB_Clk] [get_bd_pins rst_mig_7series_0_87M/slowest_sync_clk] [get_bd_pins axi_uartlite_0/s_axi_aclk] [get_bd_pins axi_seven_seg_v1_0_0/s00_axi_aclk] [get_bd_pins axi_intc_0/s_axi_aclk] [get_bd_pins microblaze_0/Clk] [get_bd_pins axi_smc_mem/aclk] [get_bd_pins axi_periph/ACLK] [get_bd_pins axi_periph/S00_ACLK] [get_bd_pins axi_periph/M00_ACLK] [get_bd_pins axi_periph/M01_ACLK] [get_bd_pins axi_periph/M03_ACLK] [get_bd_pins axi_periph/M04_ACLK] [get_bd_pins axi_periph/M05_ACLK] [get_bd_pins axi_dma_adc/s_axi_lite_aclk] [get_bd_pins axi_dma_adc/m_axi_s2mm_aclk] [get_bd_pins ad9215_capture_0/aclk] [get_bd_pins axi_periph/M06_ACLK] [get_bd_pins axi_gpio_vid/s_axi_aclk] [get_bd_pins mdm_1/M_AXI_ACLK] [get_bd_pins axi_periph/M07_ACLK] [get_bd_pins dac_awg_0/aclk] [get_bd_pins axi_qspi_flash/s_axi_aclk] [get_bd_pins axi_qspi_flash/ext_spi_clk] [get_bd_pins axi_gpio_btn/s_axi_aclk] [get_bd_pins axi_periph/M08_ACLK] [get_bd_pins axi_periph/M09_ACLK]
  connect_bd_net -net mig_7series_0_init_calib_complete [get_bd_pins mig_7series_0/init_calib_complete] [get_bd_pins axi_gpio_btn/gpio2_io_i]
  connect_bd_net -net mig_7series_0_mmcm_locked [get_bd_pins mig_7series_0/mmcm_locked] [get_bd_pins rst_mig_7series_0_87M/dcm_locked]
  connect_bd_net -net mig_7series_0_ui_addn_clk_0 [get_bd_pins mig_7series_0/ui_addn_clk_0] [get_bd_pins mig_7series_0/clk_ref_i]
  connect_bd_net -net mig_7series_0_ui_addn_clk_1 [get_bd_pins mig_7series_0/ui_addn_clk_1] [get_bd_pins axi_seven_seg_v1_0_0/clk100] [get_bd_pins clk_wiz_vidout/clk_in1] [get_bd_pins clk_wiz_adc/clk_in1]
  connect_bd_net -net mig_7series_0_ui_clk_sync_rst [get_bd_pins mig_7series_0/ui_clk_sync_rst] [get_bd_pins rst_mig_7series_0_87M/ext_reset_in] [get_bd_pins clk_wiz_vidout/reset] [get_bd_pins rst_clk_wiz_0_148M/ext_reset_in] [get_bd_pins clk_wiz_adc/reset]
  connect_bd_net -net reset_rtl_0_1 [get_bd_ports rst] [get_bd_pins mig_7series_0/sys_rst]
  connect_bd_net -net rst_clk_wiz_0_148M_peripheral_aresetn [get_bd_pins rst_clk_wiz_0_148M/peripheral_aresetn] [get_bd_pins v_tc_0/resetn] [get_bd_pins v_axi4s_vid_out_0/aresetn] [get_bd_pins vid_dbg_concat/In4] [get_bd_pins axi_vdma_0/axi_resetn] [get_bd_pins axi_periph/M02_ARESETN]
  connect_bd_net -net rst_mig_7series_0_87M_bus_struct_reset [get_bd_pins rst_mig_7series_0_87M/bus_struct_reset] [get_bd_pins microblaze_0_local_memory/SYS_Rst]
  connect_bd_net -net rst_mig_7series_0_87M_mb_reset [get_bd_pins rst_mig_7series_0_87M/mb_reset] [get_bd_pins microblaze_0/Reset]
  connect_bd_net -net rst_mig_7series_0_87M_peripheral_aresetn [get_bd_pins rst_mig_7series_0_87M/peripheral_aresetn] [get_bd_pins mig_7series_0/aresetn] [get_bd_pins axi_uartlite_0/s_axi_aresetn] [get_bd_pins axi_seven_seg_v1_0_0/s00_axi_aresetn] [get_bd_pins axi_intc_0/s_axi_aresetn] [get_bd_pins axi_smc_mem/aresetn] [get_bd_pins axi_periph/ARESETN] [get_bd_pins axi_periph/S00_ARESETN] [get_bd_pins axi_periph/M00_ARESETN] [get_bd_pins axi_periph/M01_ARESETN] [get_bd_pins axi_periph/M03_ARESETN] [get_bd_pins axi_periph/M04_ARESETN] [get_bd_pins axi_periph/M05_ARESETN] [get_bd_pins axi_dma_adc/axi_resetn] [get_bd_pins ad9215_capture_0/aresetn] [get_bd_pins axi_periph/M06_ARESETN] [get_bd_pins axi_gpio_vid/s_axi_aresetn] [get_bd_pins mdm_1/M_AXI_ARESETN] [get_bd_pins axi_periph/M07_ARESETN] [get_bd_pins dac_awg_0/aresetn] [get_bd_pins axi_qspi_flash/s_axi_aresetn] [get_bd_pins axi_gpio_btn/s_axi_aresetn] [get_bd_pins axi_periph/M08_ARESETN] [get_bd_pins axi_periph/M09_ARESETN]
  connect_bd_net -net trig_in_zero_dout [get_bd_pins trig_in_zero/dout] [get_bd_pins ad9215_capture_0/trig_in]
  connect_bd_net -net v_axi4s_vid_out_0_fifo_read_level [get_bd_pins v_axi4s_vid_out_0/fifo_read_level] [get_bd_pins vid_dbg_concat/In10]
  connect_bd_net -net v_axi4s_vid_out_0_locked [get_bd_pins v_axi4s_vid_out_0/locked] [get_bd_pins vid_dbg_concat/In0]
  connect_bd_net -net v_axi4s_vid_out_0_overflow [get_bd_pins v_axi4s_vid_out_0/overflow] [get_bd_pins vid_dbg_concat/In1]
  connect_bd_net -net v_axi4s_vid_out_0_sof_state_out [get_bd_pins v_axi4s_vid_out_0/sof_state_out] [get_bd_pins vid_dbg_concat/In8]
  connect_bd_net -net v_axi4s_vid_out_0_status [get_bd_pins v_axi4s_vid_out_0/status] [get_bd_pins axi_gpio_vid/gpio_io_i]
  connect_bd_net -net v_axi4s_vid_out_0_underflow [get_bd_pins v_axi4s_vid_out_0/underflow] [get_bd_pins vid_dbg_concat/In2]
  connect_bd_net -net v_axi4s_vid_out_0_vid_active_video [get_bd_pins v_axi4s_vid_out_0/vid_active_video] [get_bd_pins vid_dbg_concat/In9] [get_bd_pins vid_blank_gate_0/vid_active_video]
  connect_bd_net -net v_axi4s_vid_out_0_vid_data [get_bd_pins v_axi4s_vid_out_0/vid_data] [get_bd_pins vid_blank_gate_0/vid_data_in]
  connect_bd_net -net v_axi4s_vid_out_0_vid_hsync [get_bd_pins v_axi4s_vid_out_0/vid_hsync] [get_bd_ports vid_out_hsync] [get_bd_pins vid_dbg_concat/In6]
  connect_bd_net -net v_axi4s_vid_out_0_vid_vsync [get_bd_pins v_axi4s_vid_out_0/vid_vsync] [get_bd_ports vid_out_vsync] [get_bd_pins vid_dbg_concat/In7]
  connect_bd_net -net v_axi4s_vid_out_0_vtg_ce [get_bd_pins v_axi4s_vid_out_0/vtg_ce] [get_bd_pins v_tc_0/gen_clken] [get_bd_pins vid_dbg_concat/In5]
  connect_bd_net -net vid_blank_gate_0_vid_data_out [get_bd_pins vid_blank_gate_0/vid_data_out] [get_bd_ports vid_out_color]
  connect_bd_net -net vid_dbg_concat_dout [get_bd_pins vid_dbg_concat/dout] [get_bd_pins axi_gpio_vid/gpio2_io_i]
  connect_bd_net -net xlconstant_0_dout [get_bd_pins xlconstant_0/dout] [get_bd_pins v_axi4s_vid_out_0/aclken] [get_bd_pins v_tc_0/clken] [get_bd_pins v_axi4s_vid_out_0/vid_io_out_ce]

  # Create address segments
  assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces axi_vdma_0/Data_MM2S] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force
  assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces mdm_1/Data] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force
  assign_bd_address -offset 0x44A10000 -range 0x00001000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs ad9215_capture_0/s_axil/reg0] -force
  assign_bd_address -offset 0x41E00000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_dma_adc/S_AXI_LITE/Reg] -force
  assign_bd_address -offset 0x40010000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_gpio_btn/S_AXI/Reg] -force
  assign_bd_address -offset 0x40000000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_gpio_vid/S_AXI/Reg] -force
  assign_bd_address -offset 0x41200000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_intc_0/S_AXI/Reg] -force
  assign_bd_address -offset 0x44A30000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_qspi_flash/AXI_LITE/Reg] -force
  assign_bd_address -offset 0x00010000 -range 0x00001000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_seven_seg_v1_0_0/s00_axi/reg0] -force
  assign_bd_address -offset 0x40600000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_uartlite_0/S_AXI/Reg] -force
  assign_bd_address -offset 0x44A00000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_vdma_0/S_AXI_LITE/Reg] -force
  assign_bd_address -offset 0x44A20000 -range 0x00001000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs dac_awg_0/s_axil/reg0] -force
  assign_bd_address -offset 0x00000000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs microblaze_0_local_memory/dlmb_bram_if_cntlr/SLMB/Mem] -force
  assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force
  assign_bd_address -offset 0x00000000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Instruction] [get_bd_addr_segs microblaze_0_local_memory/ilmb_bram_if_cntlr/SLMB/Mem] -force
  assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces microblaze_0/Instruction] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force
  assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces axi_dma_adc/Data_S2MM] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force


  # Restore current instance
  current_bd_instance $oldCurInst

  validate_bd_design
  save_bd_design
}
# End of create_root_design()


##################################################################
# MAIN FLOW
##################################################################

create_root_design ""


