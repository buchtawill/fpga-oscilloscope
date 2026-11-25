@echo off
rem Windows equivalent of the Makefiles.
rem   build.bat project   <proj>   recreate <proj>\<proj>_proj
rem   build.bat bitstream <proj>   recreate + synth/impl/bitstream (+ XSA)
rem   build.bat bdtcl     <proj>   export block design(s) to <proj>\src\bd\<name>.tcl
rem   build.bat clean     [proj]   remove generated files (all projects if none given)
rem Override the Vivado install with:  set VIVADO_DIR=C:\Xilinx\Vivado\2024.1
setlocal enableextensions
if not defined VIVADO_DIR set "VIVADO_DIR=C:\Xilinx\Vivado\2024.1"
set "VIVADO=%VIVADO_DIR%\bin\vivado.bat"
set "ROOT=%~dp0"
set "CMD=%~1"
set "PROJ=%~2"
if not defined PROJ set "PROJ=oscope_mblaze_adcstream"
set "PROJECTS=oscope_mblaze_adcstream oscope_microblaze_base oscope_microblaze_video oscope_microblaze_video_tpg oscope_ddr_test oscope_periph_test adc_bringup"

if /i "%CMD%"=="clean"     goto clean
if not exist "%VIVADO%" ( echo Vivado not found at "%VIVADO%" & exit /b 1 )
if not exist "%ROOT%%PROJ%\project.tcl" ( echo Unknown project "%PROJ%". Projects: %PROJECTS% & exit /b 1 )
if /i "%CMD%"=="project"   goto project
if /i "%CMD%"=="bitstream" goto bitstream
if /i "%CMD%"=="bdtcl"     goto bdtcl
echo usage: build.bat ^<project^|bitstream^|bdtcl^|clean^> [proj]
echo projects: %PROJECTS%
exit /b 1

:project
call :clean_one %PROJ%
pushd "%ROOT%%PROJ%"
call "%VIVADO%" -mode batch -source create_proj.tcl
set ERR=%ERRORLEVEL%
popd
exit /b %ERR%

:bitstream
call :project || exit /b 1
pushd "%ROOT%%PROJ%"
call "%VIVADO%" -mode batch -source export_bitstream.tcl
set ERR=%ERRORLEVEL%
popd
exit /b %ERR%

:bdtcl
pushd "%ROOT%%PROJ%"
call "%VIVADO%" -mode batch -source ..\scripts\export_bd_tcl.tcl -tclargs "%ROOT%%PROJ%"
set ERR=%ERRORLEVEL%
popd
exit /b %ERR%

:clean
if not "%~2"=="" ( call :clean_one %~2 & exit /b 0 )
for %%p in (%PROJECTS%) do call :clean_one %%p
exit /b 0

:clean_one
pushd "%ROOT%%~1" || exit /b 0
del /q vivado*.jou vivado*.log vivado*.str 2>nul
for %%d in (.Xil NA "%~1_proj") do if exist %%d rmdir /s /q %%d
popd
exit /b 0
