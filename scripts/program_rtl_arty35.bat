@echo off
setlocal
set XSDB=C:\AMDDesignTools\2025.2\Vitis\bin\xsdb.bat
if not exist "%XSDB%" (
    echo ERROR: Khong tim thay xsdb.bat tai %XSDB%
    exit /b 1
)
call "%XSDB%" "%~dp0program_rtl_arty35.tcl"
exit /b %errorlevel%
