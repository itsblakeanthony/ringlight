@echo off
rem Double-click to start RingLight. Runs from this folder, nothing is installed.
if not exist "%~dp0RingLight.ps1" (
  echo RingLight.ps1 is not next to this file. If this came in a ZIP, extract the whole ZIP first.
  pause
  exit /b 1
)
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0RingLight.ps1"
