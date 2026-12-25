@echo off
setlocal
title PS5 Remote ESP32 - NON-COMMERCIAL USE ONLY - no money-making or donations
cd /d "%~dp0"
chcp 65001 >nul
echo.
echo   PS5 Remote ESP32 - Setup
echo   NON-COMMERCIAL USE ONLY: this source code may not be used to make
echo   money or to ask for donations in any form.
echo   NON-COMMERCIAL USE ONLY - This source code may not be used to make money or to ask for donations in any form.
echo.
pause
set "SETUP="
if exist "%~dp0tools\setup.ps1" set "SETUP=%~dp0tools\setup.ps1"
if not defined SETUP if exist "%~dp0ps5-remote-esp32\tools\setup.ps1" set "SETUP=%~dp0ps5-remote-esp32\tools\setup.ps1"
if not defined SETUP (
  echo [X] tools\setup.ps1 not found.
  echo     Extract the whole setup package ^(setup_esp32.bat + tools folder^) and run it again.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%SETUP%" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" pause
exit /b %RC%
