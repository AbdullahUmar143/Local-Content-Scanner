@echo off
setlocal
title Local Content Scanner - Setup
set "APPDIR=%~dp0"
echo Installing Local Content Scanner requirements...

where py.exe >nul 2>nul
if errorlevel 1 (
  echo.
  echo Python 3 was not found.
  echo Install Python 3 from https://www.python.org/downloads/windows/
  echo Select ^"Add Python to PATH^" during installation, then run this setup again.
  pause
  exit /b 1
)

py -3 -m pip install nudenet opencv-python
if errorlevel 1 (
  echo.
  echo Dependency installation failed. Review the message above.
  pause
  exit /b 1
)

rem Installing NudeNet puts back the processor-only AI package, so set up the graphics card again.
call "%APPDIR%Setup-GPU.bat" /nopause

echo.
echo Setup complete. Starting the scanner...
start "Local Content Scanner" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%APPDIR%AdultContentScanner.ps1"
