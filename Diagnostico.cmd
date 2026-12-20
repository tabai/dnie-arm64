@echo off
rem ---------------------------------------------------------------
rem  Lanzador de Diagnostico.ps1 (solo lectura)
rem ---------------------------------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Diagnostico.ps1" %*
pause
