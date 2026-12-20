@echo off
rem ---------------------------------------------------------------
rem  Lanzador de Instalar.ps1  (pide permisos de administrador)
rem ---------------------------------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Instalar.ps1" %*
pause
