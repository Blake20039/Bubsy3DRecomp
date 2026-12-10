@echo off
rem Builds Bubsy 3D from your own disc image. See START_HERE.txt.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install.ps1" %*
