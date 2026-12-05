@echo off
rem OEMScout launcher - opens the GUI (no console window)
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0src\OEMScout.GUI.ps1"
