@echo off
rem ---------------------------------------------------------------
rem  Lanzador de Desinstalar.ps1  (pide permisos de administrador)
rem ---------------------------------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Desinstalar.ps1" %*
pause
