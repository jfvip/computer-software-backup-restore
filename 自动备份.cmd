@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0backup-menu.ps1" -AutoMode
if errorlevel 1 pause
