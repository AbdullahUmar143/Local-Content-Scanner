@echo off
setlocal
echo Installing the local visual scanner. This may take several minutes.
where py >nul 2>nul
if errorlevel 1 (
  echo Python was not found. Install Python 3 from https://www.python.org/downloads/windows/
  echo Make sure "Add Python to PATH" is selected, then run this file again.
  pause
  exit /b 1
)
py -3 -m pip install nudenet
if errorlevel 1 (
  echo Installation failed. Check the message above and try again.
  pause
  exit /b 1
)
rem Installing NudeNet puts back the processor-only AI package, so set up the graphics card again.
call "%~dp0Setup-GPU.bat" /nopause
echo Visual scanning is ready.
pause
