# =============================================================================
#  Detener.ps1  -  Cierra el indicador de estado del DNIe si quedara abierto
#
#  Normalmente NO hace falta: basta con cerrar la ventana del indicador.
#  Esto es solo un cierre forzoso por si algo quedara colgado.
#
#  No toca la configuracion del DNIe. No pide PIN.
# =============================================================================
$ErrorActionPreference = 'Continue'
$yo = $PID

Write-Host ''
Write-Host '  Cerrando el indicador del DNIe...' -ForegroundColor Cyan

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $yo -and $_.CommandLine -match 'Estado-DNIe\.ps1' } |
    ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        Write-Host "  [OK]   Cerrado (pid $($_.ProcessId))"
    }

Start-Sleep -Milliseconds 700
$quedan = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'Estado-DNIe\.ps1' }).Count

Write-Host ''
if ($quedan -eq 0) {
    Write-Host '  OK: no queda ningun indicador abierto.' -ForegroundColor Green
} else {
    Write-Host "  Quedan $quedan. Cierra la ventana manualmente." -ForegroundColor Yellow
}
Write-Host ''
