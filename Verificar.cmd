@echo off
rem ---------------------------------------------------------------
rem  Lanzador de Verificar.ps1 (solo lectura)
rem ---------------------------------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Verificar.ps1" %*
pause
