# =============================================================================
#  Verificar.ps1  -  Comprueba los 4 eslabones de la cadena del DNIe
#
#  Uso:
#     powershell -ExecutionPolicy Bypass -File .\Verificar.ps1
#
#  Es de SOLO LECTURA: no cambia nada y no pide PIN.
#
#     1. Capa fisica / PCSC      -> OpenSC ve la tarjeta
#     2. Minidriver de Windows   -> certutil resuelve el nombre y lee los certificados
#     3. Cadena de confianza     -> llega hasta AC RAIZ DNIE 2
#     4. AutoFirma               -> ve los certificados del DNIe
# =============================================================================

#Requires -Version 5.1
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\DNIe-Comun.ps1"

$script:FALLOS = 0
$script:SALTADOS = 0
# Inicializada SIEMPRE: sin esto, si falta OpenSC el script explotaba con
# "La variable '$script:HAY_TARJETA' no se ha establecido" (StrictMode).
$script:HAY_TARJETA = $false
function Comprobar([string]$titulo, [bool]$ok, [string]$detalle) {
    if ($ok) { Escribir-OK $titulo }
    else     { Escribir-Error $titulo; $script:FALLOS++ }
    if ($detalle) { Escribir-Info "        $detalle" }
}
function Omitir([string]$titulo, [string]$motivo) {
    Escribir-Aviso "$titulo  (omitido)"
    if ($motivo) { Escribir-Info "        $motivo" }
    $script:SALTADOS++
}

Write-Host ''
Write-Host '  =====================================================' -ForegroundColor Cyan
Write-Host '    Verificacion del DNIe - informe de la cadena'          -ForegroundColor Cyan
Write-Host '  =====================================================' -ForegroundColor Cyan

$s = Detectar-Sistema
Escribir-Info "  $($s.Procesador)  |  $($s.Sistema)  |  $($s.Arquitectura)"
Escribir-Info ''

# --- 0. Componentes instalados --------------------------------------------
Escribir-Titulo '0. Componentes instalados'
$armOk = Existe-OpenSC 'ARM64'
$x64Ok = Existe-OpenSC 'x64'
Comprobar 'OpenSC ARM64 (minidriver + PKCS#11)' $armOk $script:DIR_OPENSC_ARM64
Comprobar 'OpenSC x64 (para AutoFirma)'        $x64Ok $script:DIR_OPENSC_X64

# --- 1. Capa fisica --------------------------------------------------------
Escribir-Titulo '1. Capa fisica / PCSC (sin PIN)'
if (-not $armOk) {
    Escribir-Aviso 'Sin OpenSC ARM64 no se puede comprobar la capa fisica.'
    $script:FALLOS++
} else {
    $tool = Join-Path $script:DIR_OPENSC_ARM64 'tools\pkcs11-tool.exe'
    $out  = (cmd /c "`"$tool`" --list-slots 2>&1") -join "`r`n"
    Write-Host $out

    # Senal POSITIVA (Hay-Tarjeta lee el ATR), no "ausencia de (empty)":
    # si el lector esta desconectado, pkcs11-tool no imprime "(empty)" y la
    # version negativa decia falsamente que habia tarjeta.
    $script:HAY_TARJETA = (Hay-Tarjeta)
    $esNuestro = ($out -match 'DNI electr')   # "DNI electronico"
    Comprobar 'La tarjeta se detecta' $script:HAY_TARJETA ''
    if ($script:HAY_TARJETA) {
        Comprobar 'Reconocida como DNI electronico (DGP-FNMT)' $esNuestro ''
    } else {
        Escribir-Info '        Introduce el DNIe en el lector y vuelve a ejecutar.'
        Escribir-Info '        Los apartados 2 y 4 se omiten hasta que este puesta.'
    }
}

# --- 2. Minidriver de Windows ---------------------------------------------
Escribir-Titulo '2. Minidriver de Windows (certutil -scinfo)'
$log    = "$env:TEMP\dnie-verificacion-certutil.txt"
$lineas = @()
if (-not $script:HAY_TARJETA) {
    Omitir 'Windows resuelve el nombre del tipo de tarjeta' 'Sin tarjeta en el lector no hay nada que resolver.'
    Omitir 'Certificados legidos por el minidriver'         'Sin tarjeta en el lector.'
} else {
    cmd /c "certutil -scinfo > `"$log`" 2>&1" | Out-Null
    $lineas = @(Get-Content $log -ErrorAction SilentlyContinue)
    # Locale-independiente: certutil localizada imprime "Tarjeta:" o "Card:".
    $nombreResuelto = [bool]($lineas | Select-String -Pattern '(Tarjeta|Card):\s*\S')
    Comprobar 'Windows resuelve el nombre del tipo de tarjeta' $nombreResuelto ''
    if (-not $nombreResuelto) {
        Escribir-Info '        Si "Tarjeta:" sale vacio, el ATR del registro no esta bien'
        Escribir-Info '        enmascarado. Reejecuta Instalar.ps1 con el DNIe puesto.'
    }

    $certs = @($lineas | Select-String -Pattern 'CERT_TRUST_HAS_KEY_MATCH_ISSUER').Count
    Comprobar 'Certificados legidos por el minidriver' ($certs -ge 1) "$certs referencias a claves encontradas"
    if ($certs -ge 2) { Escribir-OK '        Se ven los dos: autenticacion y firma' }
}

# --- 3. Cadena de confianza ------------------------------------------------
Escribir-Titulo '3. Cadena de confianza'
$raices = Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
          Where-Object { $_.Subject -match 'DNIE' }
Comprobar 'Hay raices DNIE instaladas' ($raices.Count -gt 0) ''
foreach ($r in $raices) { Escribir-Info "        $($r.Subject)" }

$dnie2 = [bool](Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $script:HASH_RAIZ_DNIE2 })
Comprobar 'AC RAIZ DNIE 2 (la que usan los DNIe actuales)' $dnie2 ''

if (-not $script:HAY_TARJETA -or $lineas.Count -eq 0) {
    # Sin tarjeta no hay cadena que evaluar: NO darla por buena.
    Omitir 'La cadena cierra hasta una raiz de confianza' 'Sin tarjeta no se ha podido comprobar la cadena.'
} else {
    $cadenaOk = -not [bool]($lineas | Select-String -Pattern 'CERT_E_CHAINING|PARTIAL_CHAIN')
    Comprobar 'La cadena cierra hasta una raiz de confianza' $cadenaOk ''

    $untrusted = [bool]($lineas | Select-String -Pattern 'CERT_E_UNTRUSTEDCA')
    if ($untrusted) {
        Escribir-Aviso 'CERT_E_UNTRUSTEDCA: la cadena se valida pero la politica de Windows'
        Escribir-Aviso '  no confia en la raiz por estar instalada manualmente. Suele ser'
        Escribir-Aviso '  inocuo en navegadores; si una sede te la rechaza, mira Diagnostico.ps1.'
    }
}

# --- 4. AutoFirma ----------------------------------------------------------
Escribir-Titulo '4. AutoFirma (x64 emulado)'
if (Existe-AutoFirma) {
    $dll = Ruta-PKCS11X64
    Comprobar 'PKCS#11 x64 disponible para AutoFirma' (Test-Path $dll) $dll

    if (-not $script:HAY_TARJETA) {
        Omitir 'AutoFirma ve el certificado de AUTENTICACION' 'Sin tarjeta en el lector.'
        Omitir 'AutoFirma ve el certificado de FIRMA'        'Sin tarjeta en el lector.'
    } else {
        $out = Verificar-AutoFirma
        if ($null -eq $out) {
            Escribir-Aviso 'No se pudo consultar AutoFirma.'
        } else {
            Write-Host $out
            Comprobar 'AutoFirma ve el certificado de AUTENTICACION' ($out -match 'CertAutenticacion') ''
            Comprobar 'AutoFirma ve el certificado de FIRMA'        ($out -match 'CertFirmaDigital') ''
        }
    }
} else {
    Escribir-Aviso 'AutoFirma no esta instalado. Se omite este paso.'
    Escribir-Info  '        (Solo hace falta si vas a FIRMAR documentos, no para entrar)'
}

# --- 5. Indicador de bandeja -----------------------------------------------
Escribir-Titulo '5. Indicador de bandeja (opcional, a peticion)'
$exe   = Join-Path $script:DIR_OPENSC_ARM64 'tools\opensc-notify.exe'
$vbs   = Join-Path $PSScriptRoot 'Iniciar-Indicador.cmd'
$parar = Join-Path $PSScriptRoot 'Detener.ps1'
Comprobar 'opensc-notify.exe disponible' (Test-Path $exe) $exe
Comprobar 'Lanzador a peticion'          (Test-Path $vbs) $vbs
Comprobar 'Herramienta de parada'        (Test-Path $parar) $parar

# El indicador NO es residente por diseno: no se cuenta como fallo.
$activo = [bool](Get-Process -Name 'opensc-notify' -ErrorAction SilentlyContinue)
$auto   = Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\DNIe - indicador de bandeja.lnk"
if ($activo) { Escribir-Info '        (indicador en ejecucion ahora mismo)' }
else { Escribir-Info '        (sin procesos residentes: es el comportamiento deseado)' }
if ($auto) { Escribir-Aviso '        Ojo: hay arranque automatico activado (opcional -ConIndicador)' }

# --- Resumen ---------------------------------------------------------------
Write-Host ''
if ($script:FALLOS -eq 0 -and $script:SALTADOS -eq 0) {
    Write-Host '  ==========================================' -ForegroundColor Green
    Write-Host '    TODO CORRECTO: los 4 eslabones funcionan' -ForegroundColor Green
    Write-Host '  ==========================================' -ForegroundColor Green
} elseif ($script:FALLOS -eq 0) {
    Write-Host '  ==========================================' -ForegroundColor Green
    Write-Host '    Todo lo comprobado funciona'               -ForegroundColor Green
    Write-Host "    ($script:SALTADOS omitidos por no haber tarjeta)" -ForegroundColor Green
    Write-Host '  ==========================================' -ForegroundColor Green
    Write-Host ''
    Write-Host '  Vuelve a ejecutar con el DNIe en el lector para el informe completo.' -ForegroundColor Cyan
} else {
    Write-Host '  ==========================================' -ForegroundColor Yellow
    Write-Host "    $script:FALLOS comprobacion(es) pendiente(s)" -ForegroundColor Yellow
    Write-Host '  ==========================================' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '  Prueba: powershell -ExecutionPolicy Bypass -File .\Diagnostico.ps1' -ForegroundColor Cyan
}
Write-Host ''
Write-Host "  Log de certutil: $log" -ForegroundColor DarkGray
Write-Host ''

# Codigo de salida util para automatizacion (solo cuenta fallos, no omitidos).
# OJO: usa `exit`, por eso Instalar.ps1 lo invoca como proceso hijo, no con &.
exit ([Math]::Min($script:FALLOS, 200))
