@echo off
setlocal
title Local Content Scanner - Graphics card setup
set "PKG=%TEMP%\local-content-scanner-gpu"
set "RUNTIME=%~dp0runtime\python.exe"
echo Setting up AI on the graphics card. Close the scanner before continuing.
echo.

rem Offline package: update its own Python. Otherwise use the installed one.
if exist "%RUNTIME%" goto bundled
where py.exe >nul 2>nul
if errorlevel 1 goto nopython
set PY=py -3
set PIP=py -3 -m pip
goto install

:bundled
echo Updating the built-in Python of the offline package.
set PY="%RUNTIME%"
set PIP="%RUNTIME%" -m pip
%PIP% --version >nul 2>nul
if not errorlevel 1 goto install
rem The built-in Python has no installer, so borrow the one from the installed Python.
where py.exe >nul 2>nul
if errorlevel 1 goto nopython
set PIP=py -3 -m pip --python "%RUNTIME%"

:install
%PIP% install nudenet opencv-python
if errorlevel 1 goto failed

rem Download first, so a lost connection leaves the current setup working.
if exist "%PKG%" rmdir /s /q "%PKG%"
%PIP% download --no-deps --only-binary=:all: -d "%PKG%" onnxruntime-directml
if errorlevel 1 goto failed

rem The two AI packages share the same files, so the processor-only one must go first.
%PIP% uninstall -y onnxruntime onnxruntime-directml
%PIP% install --find-links "%PKG%" onnxruntime-directml
if errorlevel 1 goto restore
rmdir /s /q "%PKG%" >nul 2>nul

echo.
%PY% "%~dp0visual_scan.py" --check
echo.
if not "%~1"=="/nopause" pause
exit /b 0

:nopython
echo Python 3 was not found. Install it from https://www.python.org/downloads/windows/
if not "%~1"=="/nopause" pause
exit /b 1

:restore
echo Going back to the processor-only AI package...
%PIP% install onnxruntime

:failed
echo.
echo Graphics card setup did not finish. Check the message above and try again.
if not "%~1"=="/nopause" pause
exit /b 1
