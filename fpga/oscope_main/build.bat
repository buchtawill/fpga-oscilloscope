@echo off
rem Windows equivalent of the Makefile.  build.bat <proj|build|bitstream|gui|bdtcl|clean>
rem Override Vivado location with: set VIVADO_DIR=C:\Xilinx\Vivado\2024.1
setlocal
if not defined VIVADO_DIR set "VIVADO_DIR=C:\Xilinx\Vivado\2024.1"
set "VIVADO=%VIVADO_DIR%\bin\vivado.bat"
set "PROJ_DIR=oscope_main_proj"
cd /d "%~dp0"
if /i "%~1"=="clean" goto clean
if not exist "%VIVADO%" ( echo Vivado not found at "%VIVADO%" & exit /b 1 )
if /i "%~1"=="proj"      ( call :clean & call "%VIVADO%" -mode batch -source oscope_top_project.tcl & exit /b )
if /i "%~1"=="gui"       ( call :ensure & start "" "%VIVADO%" %PROJ_DIR%\%PROJ_DIR%.xpr & exit /b )
if /i "%~1"=="build"     ( call :ensure & call "%VIVADO%" -mode batch -source build_synth_impl.tcl & exit /b )
if /i "%~1"=="bitstream" ( call :ensure & call "%VIVADO%" -mode batch -source export_bitstream.tcl & exit /b )
if /i "%~1"=="bdtcl"     ( call "%VIVADO%" -mode batch -source export_bd.tcl & exit /b )
echo usage: build.bat ^<proj^|build^|bitstream^|gui^|bdtcl^|clean^>
exit /b 1

:ensure
if not exist "%PROJ_DIR%\%PROJ_DIR%.xpr" call "%VIVADO%" -mode batch -source oscope_top_project.tcl
exit /b

:clean
del /q vivado*.jou vivado*.log vivado_pid* 2>nul
for %%d in (.Xil NA %PROJ_DIR%) do if exist %%d rmdir /s /q %%d
exit /b 0
