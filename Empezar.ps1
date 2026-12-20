# =============================================================================
#  Empezar.ps1  -  Punto de entrada para hacer un tramite con el DNIe
#
#  Comprueba que todo esta listo, te lo dice, te ofrece abrir una sede
#  electronica y SE CIERRA. No deja nada corriendo en segundo plano.
#
#  SEGURIDAD: no pide PIN y no cambia nada. Solo LEE.
# =============================================================================

#Requires -Version 5.1
param([switch]$Rapido)

$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\DNIe-Comun.ps1"

Write-Host ''
Write-Host '  ===========================================' -ForegroundColor Cyan
Write-Host '    DNI electronico - comprobacion rapida'       -ForegroundColor Cyan
Write-Host '  ===========================================' -ForegroundColor Cyan

Escribir-Titulo 'Componentes'
$armOk  = Existe-OpenSC 'ARM64'
$x64Ok  = Existe-OpenSC 'x64'
$raizOk = Existe-Raiz $script:HASH_RAIZ_DNIE2
if ($armOk)  { Escribir-OK 'OpenSC ARM64 (navegadores)' }  else { Escribir-Error 'Falta OpenSC ARM64' }
if ($x64Ok)  { Escribir-OK 'OpenSC x64 (AutoFirma)' }      else { Escribir-Aviso 'Falta OpenSC x64 (solo hace falta para firmar)' }
if ($raizOk) { Escribir-OK 'Raiz AC RAIZ DNIE 2' }         else { Escribir-Error 'Falta la raiz AC RAIZ DNIE 2' }
if ((-not $armOk) -or (-not $raizOk)) { Escribir-Aviso 'Faltan componentes. Ejecuta Instalar.cmd' }

Escribir-Titulo 'Tarjeta'
$atr = $null
if (Hay-Tarjeta) { $atr = Leer-ATR }
if ($atr) {
    Escribir-OK 'DNIe en el lector y detectado'
    Escribir-Info "        ATR: $(Convertir-Hex $atr)"
    if (Es-DNIe $atr) { Escribir-Info '        Reconocido como DNIe (firma "jDNIe")' }
    # Listo de verdad = tarjeta legida Y componentes minimos presentes.
    $listo = $armOk -and $raizOk
} else {
    Escribir-Aviso 'No hay ninguna tarjeta en el lector.'
    Escribir-Info  '        Introduce el DNIe (lector conectado, LED apagado) y vuelve'
    Escribir-Info  '        a ejecutar. Meter la tarjeta NUNCA pide el PIN.'
    $listo = $false
}

Write-Host ''
if ($listo) {
    Write-Host '  ==========================================' -ForegroundColor Green
    Write-Host '    TODO LISTO: puedes hacer tu tramite'        -ForegroundColor Green
    Write-Host '  ==========================================' -ForegroundColor Green
} elseif ($atr) {
    Write-Host '  ==========================================' -ForegroundColor Yellow
    Write-Host '    Tarjeta detectada, pero faltan'             -ForegroundColor Yellow
    Write-Host '    componentes (ejecuta Instalar.cmd)'         -ForegroundColor Yellow
    Write-Host '  ==========================================' -ForegroundColor Yellow
} else {
    Write-Host '  ==========================================' -ForegroundColor Yellow
    Write-Host '    Falta introducir el DNIe en el lector'      -ForegroundColor Yellow
    Write-Host '  ==========================================' -ForegroundColor Yellow
}

if ($Rapido -or -not $listo) { Write-Host ''; return }

Write-Host ''
Write-Host '  Si vas a estar un rato, puedes ver el estado en la bandeja.' -ForegroundColor Cyan
Write-Host '  Se activa ahora y lo paras cerrando su ventana.' -ForegroundColor Cyan
Write-Host ''
Write-Host '    1) Si, mostrar el icono de estado'
Write-Host '    2) No, prefiero nada en segundo plano'
Write-Host ''
$ind = Read-Host '  Elige una opcion'
if ($ind -eq '1') {
    $lanz = Join-Path $PSScriptRoot 'Iniciar-Indicador.cmd'
    if (Test-Path $lanz) {
        Start-Process cmd.exe -ArgumentList '/c', "`"$lanz`""
        Start-Sleep -Seconds 2
        Escribir-OK 'Indicador activo: VERDE si hay DNIe, GRIS si no.'
        Escribir-Info '        Para quitarlo: cierra su ventana (o Detener.cmd)'
    }
} else {
    Escribir-Info 'De acuerdo, nada en segundo plano.'
}

$sedes = @(
    @{ N = 'Verificar el DNIe (Policia Nacional)';  U = 'https://www.dnielectronico.es/PortalDNIe/PRF1_Cons02.action?pag=REF_320' },
    @{ N = 'Agencia Tributaria (sede electronica)'; U = 'https://sede.agenciatributaria.gob.es/' },
    @{ N = 'DGT - Trafico';                          U = 'https://sede.dgt.gob.es/' },
    @{ N = 'FNMT - verificar certificado';           U = 'https://www.sede.fnmt.gob.es/certificados/persona-fisica/verificar-estado' }
)

Write-Host ''
Write-Host '  A donde quieres ir?' -ForegroundColor Cyan
Write-Host ''
for ($i = 0; $i -lt $sedes.Count; $i++) { Write-Host ("    {0}) {1}" -f ($i + 1), $sedes[$i].N) }
Write-Host ''
Write-Host '    0) Salir'
Write-Host ''
$el = Read-Host '  Elige una opcion'

if ($el -match '^[1-9]$' -and [int]$el -le $sedes.Count) {
    $dest = $sedes[[int]$el - 1]
    Escribir-OK "Abriendo: $($dest.N)"
    Start-Process $dest.U
    Write-Host ''
    Write-Host '  Recuerda: si te pide el PIN, TECLEALO TU.' -ForegroundColor Yellow
    Write-Host '  Tres PIN erroneos seguidos BLOQUEAN el DNIe.' -ForegroundColor Red
} else {
    Escribir-Info 'Hasta luego.'
}
Write-Host ''
