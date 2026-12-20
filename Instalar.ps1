# =============================================================================
#  Instalar.ps1  -  Prepara un portatil con Snapdragon X (Windows ARM64)
#                   para usar el DNI electronico
#
#  Uso:
#     powershell -ExecutionPolicy Bypass -File .\Instalar.ps1
#
#  Que hace, en orden:
#     1. Detecta el sistema (avisa si no es ARM64)
#     2. Instala OpenSC ARM64  (minidriver + PKCS#11 para navegadores)
#     3. Instala OpenSC x64    (necesario para AutoFirma, que corre emulado)
#     4. Detecta tu DNIe y registra el minidriver en Windows
#     5. Instala el certificado raiz AC RAIZ DNIE 2 (verificado por huella)
#     6. Comprueba AutoFirma (solo lectura)
#     7. Prepara el indicador de bandeja (a peticion; -ConIndicador = al arranque)
#     8. Verifica todo y muestra un informe
#
#  SEGURIDAD
#     - Ningun paso introduce tu PIN. Si una aplicacion lo pide, TECLEALO TU.
#     - Todo lo que se descarga se verifica por SHA256 y firma digital.
#     - El certificado raiz se comprueba contra la huella oficial de la Policia.
#     - Todo es reversible con .\Desinstalar.ps1
# =============================================================================

#Requires -Version 5.1
param(
    [switch]$SinAutoFirma,     # no configurar AutoFirma
    [switch]$SinNotify,        # no preparar el indicador de bandeja
    [switch]$ConIndicador,     # anadir el indicador AL ARRANQUE (por defecto NO)
    [switch]$SoloVerificar     # no instalar nada, solo verificar
)

$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\DNIe-Comun.ps1"

Write-Host ''
Write-Host '  =====================================================' -ForegroundColor Cyan
Write-Host '    DNI electronico en Windows ARM64 (Snapdragon X)'      -ForegroundColor Cyan
Write-Host '    Instalador - middleware libre OpenSC'                  -ForegroundColor Cyan
Write-Host '  =====================================================' -ForegroundColor Cyan

# --- 1. Sistema -------------------------------------------------------------
Escribir-Titulo '1. Sistema'
$s = Detectar-Sistema
Escribir-Info "  Procesador   : $($s.Procesador)"
Escribir-Info "  Sistema      : $($s.Sistema)"
Escribir-Info "  Arquitectura : $($s.Arquitectura)"

if (-not $s.EsARM64) {
    Escribir-Aviso 'Este equipo NO es ARM64. La herramienta deberia funcionar igualmente,'
    Escribir-Aviso 'pero no necesitas estas triquinuelas: el software oficial del DNIe sirve.'
}
if (-not $s.EsSnapdragon) {
    Escribir-Aviso 'El procesador no parece un Snapdragon. Comprueba que sea Windows on ARM.'
}

if (-not (Requiere-Administrador)) { exit 1 }
Escribir-OK 'Permisos de administrador: correctos'

$erroresInstalacion = 0

if ($SoloVerificar) {
    # Proceso hijo: Verificar.ps1 termina con `exit <fallos>` y con `&`
    # mataria esta consola. Como hijo, su codigo se propaga.
    $pv = Start-Process powershell.exe -Wait -PassThru -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',"`"$PSScriptRoot\Verificar.ps1`""
    exit $pv.ExitCode
}

# --- 2. OpenSC ARM64 --------------------------------------------------------
Escribir-Titulo '2. OpenSC ARM64 (minidriver y PKCS#11 nativos)'
if (Existe-OpenSC 'ARM64') {
    Escribir-OK "Ya instalado en $script:DIR_OPENSC_ARM64"
} else {
    if (-not (Instalar-OpenSC 'ARM64')) {
        Escribir-Error 'No se pudo instalar OpenSC ARM64. Aborto.'
        exit 2
    }
}

# --- 3. OpenSC x64 (para AutoFirma) ---------------------------------------
Escribir-Titulo '3. OpenSC x64 (para AutoFirma, que corre emulado)'
if (Existe-OpenSC 'x64') {
    Escribir-OK "Ya instalado en $script:DIR_OPENSC_X64"
} else {
    if (-not (Instalar-OpenSC 'x64')) {
        $erroresInstalacion++
        Escribir-Aviso 'No se pudo instalar OpenSC x64. AutoFirma no vera el DNIe.'
        Escribir-Aviso 'El resto del sistema (navegadores) si deberia funcionar.'
    }
}
Escribir-Info '  Nota: AutoFirma usa un JRE x64 emulado y no puede cargar el minidriver'
Escribir-Info '        ARM64. Por eso necesita su propio PKCS#11 x64.'

# --- 4. Tarjeta y registro del minidriver ---------------------------------
Escribir-Titulo '4. Registro del minidriver para tu DNIe'

$atr = $null
if (Hay-Tarjeta) {
    $atr = Leer-ATR
} else {
    Escribir-Aviso 'No hay ninguna tarjeta en el lector.'
    Escribir-Info  'Conecta el lector e introduce el DNIe (lector en reposo, LED apagado).'
    Escribir-Info  'Recuerda: introducir la tarjeta NUNCA pide el PIN.'
    if (Esperar-Tarjeta -Segundos 120) {
        $atr = Leer-ATR
    }
}

if (-not $atr) {
    $erroresInstalacion++
    Escribir-Aviso 'No se ha podido leer la tarjeta. El registro del minidriver queda pendiente.'
    Escribir-Info  'Cuando la tengas, ejecuta de nuevo este script o usa Verificar.ps1.'
} else {
    Escribir-OK "ATR leido: $(Convertir-Hex $atr)"
    if (Es-DNIe $atr) {
        Escribir-OK 'Reconocido como DNIe (firma "jDNIe" en los historical bytes)'
    } else {
        Escribir-Aviso 'El ATR no contiene la firma tipica del DNIe. Se registra igualmente.'
    }

    $mascara = Mascara-FamiliaDNIe $atr.Length
    $dll     = Join-Path $script:DIR_OPENSC_ARM64 'minidriver\opensc-minidriver.dll'
    Registrar-Minidriver -ATR $atr -Mascara $mascara -Dll $dll -Nombre $script:NOMBRE_CLAVE | Out-Null
}

# --- 5. Certificado raiz ---------------------------------------------------
Escribir-Titulo '5. Certificado raiz AC RAIZ DNIE 2'
if (Existe-Raiz $script:HASH_RAIZ_DNIE2) {
    Escribir-OK 'Ya estaba instalada.'
} else {
    if (-not (Test-Path $script:CACHE_DIR)) { New-Item -ItemType Directory -Force -Path $script:CACHE_DIR | Out-Null }
    $zip = Join-Path $script:CACHE_DIR 'ACRAIZ-DNIE2.zip'
    $crt = Join-Path $script:CACHE_DIR 'AC RAIZ DNIE 2.crt'

    if (-not (Descargar-Verificada -Url $script:URL_RAIZ_DNIE2 -Destino $zip -HashEsperado '')) {
        Escribir-Error 'No se pudo descargar el certificado raiz.'
    } else {
        try {
            Expand-Archive -Path $zip -DestinationPath $script:CACHE_DIR -Force
        } catch {
            Escribir-Error "No se pudo descomprimir: $($_.Exception.Message)"
        }
    }

    if (Test-Path $crt) {
        if (-not (Instalar-Raiz -Fichero $crt -HuellaOficial $script:HASH_RAIZ_DNIE2)) {
            $erroresInstalacion++
        }
    } else {
        $erroresInstalacion++
        Escribir-Error "No se encontro el .crt dentro del zip ($crt)"
    }
}
Escribir-Info '  La huella se compara con la publicada por la Policia Nacional'
Escribir-Info '  antes de instalar. Una raiz nunca se instala sin verificar.'

# --- 6. AutoFirma ----------------------------------------------------------
if (-not $SinAutoFirma) {
    Escribir-Titulo '6. AutoFirma (comprobacion)'
    if (-not (Comprobar-AutoFirma)) { $erroresInstalacion++ }
} else {
    Escribir-Titulo '6. AutoFirma (omitido por -SinAutoFirma)'
}

# --- 7. Indicador de bandeja (a peticion) ---------------------------------
if (-not $SinNotify) {
    Escribir-Titulo '7. Indicador de bandeja'
    # POR DISENO no se anade al arranque: el DNIe se usa unas pocas veces al
    # mes y un proceso residente con polling continuo no compensa.
    # Usa -ConIndicador si de verdad lo quieres siempre activo.
    Configurar-Notify -Autostart:$ConIndicador | Out-Null
} else {
    Escribir-Titulo '7. Indicador de bandeja (omitido por -SinNotify)'
}

# --- 8. Verificacion --------------------------------------------------------
Escribir-Titulo '8. Verificacion'
# Proceso hijo (Verificar.ps1 termina con exit; con & cerraria esta consola).
$pv = Start-Process powershell.exe -Wait -PassThru -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',"`"$PSScriptRoot\Verificar.ps1`""
if ($pv.ExitCode -ne 0) { Escribir-Aviso "La verificacion reporta $($pv.ExitCode) comprobacion(es) pendiente(s)." }

# --- Resumen ----------------------------------------------------------------
Escribir-Titulo 'Instalacion terminada'
if ($erroresInstalacion -eq 0 -and $pv.ExitCode -eq 0) {
    Escribir-OK 'El equipo esta preparado para usar el DNIe.'
} elseif ($erroresInstalacion -gt 0) {
    Escribir-Aviso "Instalacion incompleta: $erroresInstalacion paso(s) con problema. Revisa el informe de arriba."
} else {
    Escribir-Aviso 'Instalacion aplicada, pero quedan comprobaciones pendientes (ver informe).'
}
Write-Host ''
Write-Host '  Comprobacion rapida:' -ForegroundColor Cyan
Write-Host '    1. Abre el navegador y entra en una sede electronica'
Write-Host '    2. Elige "Acceder con certificado" y selecciona el de AUTENTICACION'
Write-Host '    3. Si te pide PIN, teclealo TU (nunca un script)'
Write-Host ''
Write-Host '  Si algo falla:' -ForegroundColor Cyan
Write-Host '    .\Diagnostico.cmd   (o: powershell -ExecutionPolicy Bypass -File .\Diagnostico.ps1)'
Write-Host ''
Write-Host '  Para revertir todo:' -ForegroundColor Cyan
Write-Host '    .\Desinstalar.cmd'
Write-Host ''

exit ([Math]::Min($erroresInstalacion + $(if ($pv.ExitCode -ne 0) { 1 } else { 0 }), 200))
