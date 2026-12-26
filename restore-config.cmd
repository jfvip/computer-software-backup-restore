@echo off
if not "%~1"=="" goto passargs
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0restore-menu.ps1"
if errorlevel 1 pause
goto end
:passargs
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0restore-config.ps1" %*
if errorlevel 1 pause
:end
