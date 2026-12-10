@echo off
setlocal
rem PIVlab: sets up the BitFlow frame grabber for two OPTRONIS Cyclone-2-2000-M (stereo-PIV, two CoaXPress
rem links per camera). Run once per computer as administrator (right-click -> Run as administrator).
rem One camera on four links needs no setup. This file is the only part of PIVlab that reads or writes the registry.
rem   1. Saves the BitFlow registry settings to BitFlow_registry_backup.reg next to this file (first run only;
rem      double-click it to undo the changes).
rem   2. Copies Optronis-Cyclone-2-2000-M-2links_OLT.bfml (from this folder) into the camera file folder of the
rem      BitFlow SDK (<BFConfigDir>\Ctn).
rem   3. Makes it the default camera file of the frame grabber (registry value DefaultClxFile).
rem   4. Camera files assigned in BitFlow SysReg win over the default: other files are cleared after a
rem      confirmation ("old, incomplete configuration").
set "KEY=HKLM\SYSTEM\CurrentControlSet\Services\BitFlow"
set "BFML=Optronis-Cyclone-2-2000-M-2links_OLT.bfml"
set "HERE=%~dp0"
echo PIVlab: BitFlow frame grabber setup for two OPTRONIS Cyclone-2-2000-M (stereo-PIV)
echo.

net session >nul 2>&1
if errorlevel 1 (
    echo Please run this file as administrator: right-click it and choose "Run as administrator".
    goto :finish
)
if not exist "%HERE%%BFML%" (
    echo The camera file %BFML% was not found next to this file.
    echo Please put both files into the same folder.
    goto :finish
)
set "CFGDIR="
for /f "tokens=2,*" %%a in ('reg query "%KEY%" /v BFConfigDir 2^>nul ^| findstr /i "BFConfigDir"') do set "CFGDIR=%%b"
if not defined CFGDIR (
    echo The BitFlow SDK was not found. Please install the BitFlow SDK first.
    goto :finish
)

rem 1. backup
if not exist "%HERE%BitFlow_registry_backup.reg" (
    reg export "%KEY%" "%HERE%BitFlow_registry_backup.reg" >nul
    if errorlevel 1 (
        echo Could not save the backup to %HERE%BitFlow_registry_backup.reg. Nothing was changed.
        goto :finish
    )
    echo Backup of the BitFlow settings: %HERE%BitFlow_registry_backup.reg
)

rem 2. camera file into the BitFlow SDK
copy /y "%HERE%%BFML%" "%CFGDIR%\Ctn\" >nul
if errorlevel 1 (
    echo Could not copy %BFML% to %CFGDIR%\Ctn
    goto :finish
)
echo Copied %BFML% to %CFGDIR%\Ctn

rem 3. default camera file of the frame grabber
reg add "%KEY%" /v DefaultClxFile /t REG_SZ /d "%BFML%" /f >nul
if errorlevel 1 (
    echo Could not set the default camera file.
    goto :finish
)
echo Default camera file of the frame grabber: %BFML%

rem 4. camera files in BitFlow SysReg (they win over the default)
set "FOUND="
for /f "delims=" %%k in ('reg query "%KEY%\GN2" 2^>nul ^| findstr /i "\\Slot"') do (
    reg query "%%k" /v BFCamList 2>nul | findstr /i ".bfml" | findstr /i /v /c:"%BFML%" >nul && set "FOUND=1"
)
if defined FOUND (
    echo.
    echo Old, incomplete frame grabber configuration found.
    choice /c YN /m "Fix it"
    if errorlevel 2 (
        echo Not fixed. Stereo-PIV needs this fix: run this file again and press Y.
        goto :finish
    )
    for /f "delims=" %%k in ('reg query "%KEY%\GN2" 2^>nul ^| findstr /i "\\Slot"') do (
        reg query "%%k" /v BFCamList 2>nul | findstr /i ".bfml" | findstr /i /v /c:"%BFML%" >nul && (
            reg add "%%k" /v BFCamList /t REG_MULTI_SZ /d "" /f >nul
        )
    )
    echo Fixed.
)
echo.
echo Done. Please restart PIVlab (or MATLAB).

:finish
echo.
pause
endlocal
