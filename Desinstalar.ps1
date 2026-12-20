# =============================================================================
#  Desinstalar.ps1  -  Revierte todo lo que instala el paquete
#
#  Uso:
#     powershell -ExecutionPolicy Bypass -File .\Desinstalar.ps1
#     powershell -ExecutionPolicy Bypass -File .\Desinstalar.ps1 -Todo    (sin preguntar)
#     powershell -ExecutionPolicy Bypass -File .\Desinstalar.ps1 -Todo -ConservarOpenSC
#
#  Quita:
#     - El indicador de estado si estuviera abierto (Estado-DNIe.ps1)
#     - El registro del minidriver del DNIe (vista nativa y WOW6432Node)
#     - El indicador de bandeja (del arranque y del proceso)
#     - La configuracion de notificaciones en opensc.conf (restaura el .bak)
#     - La configuracion de AutoFirma que se anadio
#     - El certificado raiz AC RAIZ DNIE 2 (opcional)
#     - OpenSC ARM64 y x64 (opcional)
#     - La cache de descargas
#
#  NO toca tu DNIe ni ningun dato personal.
# =============================================================================

#Requires -Version 5.1
param(
    [switch]$Todo,             # no preguntar, hacer todo
    [switch]$ConservarOpenSC,  # no desinstalar OpenSC
    [switch]$ConservarRaiz     # no quitar el certificado raiz
)

$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\DNIe-Comun.ps1"

Write-Host ''
Write-Host '  =====================================================' -ForegroundColor Cyan
Write-Host '    DNIe en Windows ARM64 - DESINSTALACION'                -ForegroundColor Cyan
Write-Host '  =====================================================' -ForegroundColor Cyan

if (-not (Requiere-Administrador)) { exit 1 }

if (-not $Todo) {
    Write-Host ''
    Write-Host '  Esto va a revertir la configuracion del DNIe en este equipo.' -ForegroundColor Yellow
    Write-Host '  Tu tarjeta DNIe NO se toca en ningun momento.' -ForegroundColor Yellow
    Write-Host ''
    $r = Read-Host '  Escribo SI para continuar'
    if ($r -ne 'SI') {
        Escribir-Info 'Cancelado. No se ha cambiado nada.'
        exit 0
    }
}

# --- 0. Procesos residentes (ANTES de tocar ficheros) ---------------------
# El indicador (Estado-DNIe.ps1) mantiene opensc-tool en ejecucion
# periodicamente; si desinstalamos OpenSC con el abierto, los MSI pueden
# fallar por ficheros en uso y quedaria un icono huerfano.
Escribir-Titulo '0. Indicadores en ejecucion'
$yo = $PID
$parados = 0
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $yo -and $_.CommandLine -match 'Estado-DNIe\.ps1' } |
    ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        Escribir-OK "Indicador de estado detenido (pid $($_.ProcessId))"
        $parados++
    }
if ($parados -eq 0) { Escribir-Info 'No habia ningun indicador abierto.' }

# --- 1. Registro del minidriver -------------------------------------------
Escribir-Titulo '1. Registro del minidriver'
Eliminar-RegistroDNIe

# --- 2. Indicador de bandeja ----------------------------------------------
Escribir-Titulo '2. Indicador de bandeja'
Eliminar-Notify
Restaurar-OpenscConf

# --- 3. Configuracion de AutoFirma ---------------------------------------
Escribir-Titulo '3. Configuracion de AutoFirma'
$conf = "$env:USERPROFILE\.afirma\autofirma-extra-pkcs11.properties"
if (Test-Path $conf) {
    Remove-Item $conf -Force
    Escribir-OK "Eliminada: $conf"
} else {
    Escribir-Info 'No habia configuracion que eliminar.'
}

# --- 4. Certificado raiz --------------------------------------------------
if (-not $ConservarRaiz) {
    Escribir-Titulo '4. Certificado raiz AC RAIZ DNIE 2'
    $raiz = Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
            Where-Object { $_.Thumbprint -eq $script:HASH_RAIZ_DNIE2 }
    if ($raiz) {
        try {
            $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
            $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
            foreach ($c in $raiz) { $store.Remove($c) }
            $store.Close()
            Escribir-OK 'Raiz AC RAIZ DNIE 2 eliminada.'
        } catch {
            Escribir-Aviso "No se pudo eliminar: $($_.Exception.Message)"
        }
    } else {
        Escribir-Info 'No estaba instalada.'
    }
    Escribir-Info '  Nota: si vuelves a usar el DNIe en este equipo, la necesitaras.'
} else {
    Escribir-Titulo '4. Certificado raiz (conservado por -ConservarRaiz)'
}

# --- 5. OpenSC -------------------------------------------------------------
if (-not $ConservarOpenSC) {
    Escribir-Titulo '5. OpenSC'
    foreach ($nombre in @('OpenSC smartcard framework (ARM 64bit)','OpenSC smartcard framework (64bit)')) {
        $clave = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                                 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' `
                 -ErrorAction SilentlyContinue |
                 Where-Object { $_.DisplayName -eq $nombre } |
                 Select-Object -First 1
        if ($clave) {
            $codigo = Split-Path $clave.PSPath -Leaf
            Escribir-Info "Desinstalando $nombre ..."
            $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/x `"$codigo`" /qn /norestart"
            # 3010/1641 tambien son exito (reinicio pendiente/iniciado).
            if ($p.ExitCode -in @(0, 3010, 1641)) { Escribir-OK "Desinstalado: $nombre (msiexec: $($p.ExitCode))" }
            else { Escribir-Aviso "msiexec devolvio $($p.ExitCode) para $nombre" }
        } else {
            Escribir-Info "No esta instalado: $nombre"
        }
    }
} else {
    Escribir-Titulo '5. OpenSC (conservado por -ConservarOpenSC)'
    Escribir-Info '  Si quieres quitarlo a mano:'
    Escribir-Info '    Panel de control -> Programas -> OpenSC smartcard framework'
}

# --- 6. Cache --------------------------------------------------------------
Escribir-Titulo '6. Cache de descargas'
if (Test-Path $script:CACHE_DIR) {
    Remove-Item $script:CACHE_DIR -Recurse -Force -ErrorAction SilentlyContinue
    Escribir-OK "Eliminada: $script:CACHE_DIR"
} else {
    Escribir-Info 'No habia cache que eliminar.'
}

# --- Resumen ---------------------------------------------------------------
Write-Host ''
Write-Host '  ==========================================' -ForegroundColor Green
Write-Host '    DESINSTALACION COMPLETADA'                  -ForegroundColor Green
Write-Host '  ==========================================' -ForegroundColor Green
Write-Host ''
Write-Host '  Para comprobar que no queda nada:' -ForegroundColor Cyan
Write-Host '    powershell -ExecutionPolicy Bypass -File .\Verificar.ps1'
Write-Host ''
