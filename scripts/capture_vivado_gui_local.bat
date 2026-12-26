@echo off
setlocal
set VIVADO=C:\AMDDesignTools\2025.2\Vivado\bin\vivado.bat
if not exist "%VIVADO%" (
    echo ERROR: Khong tim thay vivado.bat tai %VIVADO%
    exit /b 1
)
pushd "%~dp0.."
call "%VIVADO%" -mode gui -source scripts/capture_vivado_evidence.tcl -nolog -nojournal
set RC=%ERRORLEVEL%
popd
exit /b %RC%
