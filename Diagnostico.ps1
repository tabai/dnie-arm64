# =============================================================================
#  Diagnostico.ps1  -  Por que falla el DNIe y que hacer
#
#  Uso:
#     powershell -ExecutionPolicy Bypass -File .\Diagnostico.ps1
#
#  Es de SOLO LECTURA: no cambia nada y no pide PIN.
#  Diagnostica los fallos tipicos y sugiere la solucion concreta.
# =============================================================================

#Requires -Version 5.1
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\DNIe-Comun.ps1"

Write-Host ''
Write-Host '  =====================================================' -ForegroundColor Cyan
Write-Host '    Diagnostico del DNIe en Windows ARM64'                  -ForegroundColor Cyan
Write-Host '  =====================================================' -ForegroundColor Cyan

function Hallazgo([string]$sintoma, [string]$causa, [string]$solucion) {
    Write-Host ''
    Write-Host "  SINTOMA : $sintoma" -ForegroundColor Yellow
    Write-Host "  CAUSA   : $causa"    -ForegroundColor White
    Write-Host "  SOLUCION: $solucion" -ForegroundColor Green
}

# --- A. El lector ----------------------------------------------------------
Escribir-Titulo 'A. Lector y tarjeta'
$tool = Join-Path $script:DIR_OPENSC_ARM64 'tools\pkcs11-tool.exe'
$slots = ''
if (Test-Path $tool) { $slots = (cmd /c "`"$tool`" --list-slots 2>&1") -join "`r`n" }
Write-Host $slots

# Senal POSITIVA (Hay-Tarjeta lee el ATR). No fiarse de "(empty)": si el
# lector esta desconectado, pkcs11-tool ni siquiera imprime slots.
if (-not (Existe-OpenSC 'ARM64')) {
    Hallazgo 'No se puede comprobar la tarjeta: falta OpenSC ARM64' `
        'Sin opensc-tool no hay forma de leer el ATR, y cualquier otra lectura seria una conjetura.' `
        'Ejecuta Instalar.cmd instalando OpenSC ARM64.'
} elseif (Hay-Tarjeta) {
    $atrD = Leer-ATR
    if ($atrD -and (Es-DNIe $atrD)) {
        Escribir-OK 'La tarjeta se detecta y es un DNI electronico (DGP-FNMT).'
    } else {
        Hallazgo 'Hay una tarjeta pero no se reconoce como DNIe' `
            'Puede no ser un DNIe, o el driver card-dnie de OpenSC no la identifica.' `
            'Comprueba que sea un DNIe vigente. Si lo es, ejecuta Instalar.cmd con la tarjeta puesta.'
    }
} else {
    Hallazgo 'No se lee ninguna tarjeta' `
        'El DNIe no esta bien introducido, el lector no le da corriente al chip, o el lector no esta conectado.' `
        'Saca el DNIe y vuelvelo a meter con el lector conectado y en reposo (LED apagado). Nunca desconectes el USB con la tarjeta puesta.'
}

# --- B. El registro --------------------------------------------------------
Escribir-Titulo 'B. Registro del minidriver (la causa mas frecuente)'
$clave = Join-Path $script:RAIZ_REGISTRO $script:NOMBRE_CLAVE
if (-not (Test-Path $clave)) {
    Hallazgo 'No existe la entrada del DNIe en la base Calais' `
        'Windows no sabe que minidriver cargar para tu tarjeta.' `
        'Ejecuta Instalar.cmd con el DNIe en el lector.'
} else {
    $it   = Get-Item $clave
    $atrR = Convertir-Hex ([byte[]]$it.GetValue('ATR'))
    $msk  = Convertir-Hex ([byte[]]$it.GetValue('ATRMask'))
    $dll  = $it.GetValue('80000001')
    Escribir-Info "  ATR guardado : $atrR"
    Escribir-Info "  ATRMask      : $msk"
    Escribir-Info "  Minidriver   : $dll"

    # REGLA: el ATR guardado debe ser (ATR_guardado AND ATRMask) == ATR_guardado
    $atrB = [byte[]]$it.GetValue('ATR')
    $mskB = [byte[]]$it.GetValue('ATRMask')
    $correcto = $true
    for ($i = 0; $i -lt $atrB.Length; $i++) {
        if (($atrB[$i] -band $mskB[$i]) -ne $atrB[$i]) { $correcto = $false; break }
    }
    if ($correcto) {
        Escribir-OK 'El ATR esta correctamente enmascarado.'
    } else {
        Hallazgo 'certutil -scinfo falla con 0x2 ERROR_FILE_NOT_FOUND y la linea "Tarjeta:" sale vacia' `
            'El ATR guardado NO esta enmascarado. Windows evalua (ATR_tarjeta AND ATRMask) == ATR_registrado, asi que ignora la entrada. Es el error mas comun y el mas dificil de intuir.' `
            'Reejecuta Instalar.ps1: guarda ATR = ATR AND ATRMask. (Ver DNIe-Comun.ps1, REGLA 1.)'
    }

    if (-not (Test-Path $dll)) {
        Hallazgo 'El minidriver apuntado no existe' `
            "La ruta registrada no tiene fichero: $dll" `
            'Reinstala OpenSC ARM64 y vuelve a ejecutar Instalar.ps1.'
    } else {
        $b = [System.IO.File]::ReadAllBytes($dll)
        $pe = [BitConverter]::ToInt32($b,60); $m = [BitConverter]::ToUInt16($b,$pe+4)
        if ($m -eq 0xAA64) { Escribir-OK 'El minidriver es ARM64 (correcto para navegadores nativos).' }
        elseif ($m -eq 0x8664) {
            Hallazgo 'Navegadores ARM64 no ven el DNIe' `
                'El minidriver registrado es x64. Un proceso ARM64 no puede cargarlo.' `
                'Instala OpenSC ARM64 y reejecuta Instalar.ps1 para que registre el ARM64.'
        }
    }
}

# --- C. Servicios ----------------------------------------------------------
Escribir-Titulo 'C. Servicios de Windows'
# OJO: ScDeviceEnum es de arranque bajo demanda: parado en reposo es NORMAL.
# El que debe estar en marcha es SCardSvr (Tarjeta inteligente).
foreach ($n in @('SCardSvr','ScDeviceEnum')) {
    $svc = Get-Service $n -ErrorAction SilentlyContinue
    if (-not $svc) { continue }
    if ($svc.Status -eq 'Running') {
        Escribir-OK "$n : $($svc.Status)"
    } elseif ($n -eq 'ScDeviceEnum') {
        Escribir-Info "  $n : $($svc.Status) ($($svc.StartType)) - normal en reposo, arranca a demanda"
    } else {
        Escribir-Aviso "$n : $($svc.Status) ($($svc.StartType))"
        Escribir-Info  ("        Deberia arrancarse solo; si no, inicia-lo con: Start-Service $n")
    }
}

# --- D. Cadena de confianza ------------------------------------------------
Escribir-Titulo 'D. Cadena de confianza'
$dnie2 = [bool](Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $script:HASH_RAIZ_DNIE2 })
if ($dnie2) {
    Escribir-OK 'AC RAIZ DNIE 2 instalada.'
} else {
    Hallazgo 'certutil dice CERT_E_CHAINING / "no se pudo crear la cadena"' `
        'Falta el certificado raiz AC RAIZ DNIE 2 en el almacen de confianza.' `
        'Ejecuta Instalar.cmd (la descarga, verifica la huella contra la oficial de la Policia y la instala).'
}

$log = "$env:TEMP\dnie-diagnostico-certutil.txt"
cmd /c "certutil -scinfo > `"$log`" 2>&1" | Out-Null
$lineas = Get-Content $log -ErrorAction SilentlyContinue
if ($lineas | Select-String -Pattern 'CERT_E_UNTRUSTEDCA') {
    Hallazgo 'CERT_E_UNTRUSTEDCA aunque la cadena "se valida"' `
        'Windows no considera de confianza una raiz instalada manualmente.' `
        'Suele ser inocuo en navegadores. Si una sede te la rechaza, instala la raiz tambien en "Entidades de certificacion de terceros" (LocalMachine\AuthRoot) o abrela con doble clic -> Instalar certificado -> selecciona ese almacen.'
}

# --- E. AutoFirma ----------------------------------------------------------
Escribir-Titulo 'E. AutoFirma (para FIRMAR, no para entrar)'
if (-not (Existe-AutoFirma)) {
    Escribir-Info 'AutoFirma no esta instalado.'
    Escribir-Info '  Solo hace falta si vas a firmar documentos. Para entrar en sedes no.'
} else {
    $dll = Ruta-PKCS11X64
    if (-not (Test-Path $dll)) {
        Hallazgo 'AutoFirma no ve ningun certificado del DNIe' `
            'AutoFirma corre emulado con un JRE x64 y NO puede cargar el minidriver ARM64. Necesita el PKCS#11 x64 de OpenSC.' `
            'Instala OpenSC x64 (Instalar.cmd lo hace) y reinicia AutoFirma.'
    } else {
        Escribir-OK "PKCS#11 x64 disponible: $dll"
        if (-not (Hay-Tarjeta)) {
            Escribir-Aviso 'No se puede comprobar AutoFirma: no hay tarjeta en el lector.'
            Escribir-Info  '        Introduce el DNIe y vuelve a ejecutar el diagnostico.'
        } else {
            $out = Verificar-AutoFirma
            if ($out) {
                Write-Host $out
                if ($out -match 'CertAutenticacion') {
                    Escribir-OK 'AutoFirma ve los certificados del DNIe.'
                } else {
                    Hallazgo 'AutoFirma no lista los certificados del DNIe' `
                        'El modulo PKCS#11 no se ha cargado o la tarjeta no esta activa.' `
                        'Reinicia AutoFirma con el DNIe ya puesto en el lector.'
                }
            }
        }
    }
}

# --- F. Arquitectura del navegador ---------------------------------------
Escribir-Titulo 'F. Navegador'
$navs = @(
    @{ N = 'Brave';  P = 'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe' },
    @{ N = 'Edge';   P = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' },
    @{ N = 'Edge';   P = 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' },
    @{ N = 'Chrome'; P = 'C:\Program Files\Google\Chrome\Application\chrome.exe' },
    @{ N = 'Firefox';P = 'C:\Program Files\Mozilla Firefox\firefox.exe' }
)
foreach ($n in $navs) {
    if (Test-Path $n.P) {
        $b = [System.IO.File]::ReadAllBytes($n.P)
        $pe = [BitConverter]::ToInt32($b,60); $m = [BitConverter]::ToUInt16($b,$pe+4)
        $tag = switch ($m) { 0x8664 {'x64 EMULADO'} 0xAA64 {'ARM64 NATIVO'} 0x14C {'x86 EMULADO'} default {"0x$($m.ToString('X4'))"} }
        Escribir-Info "  $($n.N): $tag"
        if ($m -ne 0xAA64) {
            Escribir-Info '     -> Al ser emulado, lee el almacen de Windows pero puede tener'
            Escribir-Info '        problemas con el minidriver. Si falla, prueba con Edge ARM64.'
        }
    }
}

# --- G. Consejos finales --------------------------------------------------
Escribir-Titulo 'G. Reglas de oro'
Write-Host ''
Write-Host '  1. Introducir el DNIe en el lector NUNCA pide PIN.' -ForegroundColor White
Write-Host '  2. El PIN solo lo pide un programa cuando firma o autentica.' -ForegroundColor White
Write-Host '     Si te lo piden, TECLEALO TU. Ningun script de este paquete lo hace.' -ForegroundColor White
Write-Host '  3. Tres PIN erroneos seguidos BLOQUEAN el DNIe y hay que ir a comisaria.' -ForegroundColor Red
Write-Host '  4. Nunca desconectes el lector USB con la DNIe puesta.' -ForegroundColor White
Write-Host '  5. Si el PIN queda bloqueado, solo se desbloquea presencialmente.' -ForegroundColor White
Write-Host ''

# --- Resumen ---------------------------------------------------------------
Escribir-Titulo 'Diagnostico terminado'
Escribir-Info 'Si sigue sin ir, ejecuta Verificar.ps1 y guarda la salida completa.'
Escribir-Info 'Con eso y el log de certutil se puede localizar el problema.'
Write-Host ''
Escribir-Info "  Log de certutil: $log"
Write-Host ''
