# =============================================================================
#  DNIe-Comun.ps1  -  Funciones compartidas para DNIe en Windows ARM64
#
#  Parte del paquete "DNIe para portatiles Snapdragon X".
#  Contiene el conocimiento acumulado en la migracion; NO ejecutar directamente.
#
#  REGLAS CRITICAS que este codigo implementa (y que suelen ignorarse):
#
#   1) El ATR que se guarda en el registro DEBE venir ya enmascarado.
#      Windows evalua:  (ATR_tarjeta AND ATRMask) == ATR_registrado
#      Si se guarda el ATR crudo, Windows ignora la entrada y certutil -scinfo
#      falla con 0x2 ERROR_FILE_NOT_FOUND.
#
#   2) No se puede escribir en una clave del registro con
#      (Get-Item $ruta).SetValue(...): PowerShell devuelve un manejador de SOLO
#      LECTURA y lanza UnauthorizedAccessException aunque seas administrador.
#      Se usa New-ItemProperty.
#
#   3) Los binarios nativos (opensc-tool, pkcs11-tool, certutil) escriben por
#      stderr y PowerShell lo convierte en excepcion terminante. Se invocan
#      via "cmd /c" para capturar stdout+stderr juntos.
#
#   4) AutoFirma corre emulado (JRE x64) y solo puede cargar DLLs x64.
#      Necesita el OpenSC x64, no el ARM64. Por eso se instalan AMBOS.
# =============================================================================

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

# --- Constantes -------------------------------------------------------------
$script:VERSION_OPENSC      = '0.27.1'
$script:HASH_OPENSC_ARM64   = '16E058DA0B056540E8D4BC452EB5D64BFF0E6A94371C692A3FD087C19F39A08A'
$script:HASH_OPENSC_X64     = '88EA45E848063FF5F3594A457B7F023223472EAE9C9C543F8035F7689BB7B319'
$script:URL_OPENSC_BASE     = "https://github.com/OpenSC/OpenSC/releases/download/$($script:VERSION_OPENSC)"

$script:URL_RAIZ_DNIE2      = 'https://www.dnielectronico.es/ZIP/ACRAIZ-DNIE2.zip'
$script:HASH_RAIZ_DNIE2     = 'EB4D6902FD60ECD50EE58E2C9F20292C391027CE'

$script:DIR_OPENSC_ARM64    = 'C:\Program Files\OpenSC Project\OpenSC_arm64'
$script:DIR_OPENSC_X64      = 'C:\Program Files\OpenSC Project\OpenSC'
$script:NOMBRE_CLAVE        = 'DNIe (OpenSC)'
$script:RAIZ_REGISTRO       = 'HKLM:\SOFTWARE\Microsoft\Cryptography\Calais\SmartCards'
$script:RAIZ_REGISTRO_WOW   = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Cryptography\Calais\SmartCards'

$script:CACHE_DIR = "$env:LOCALAPPDATA\Temp\dnie-snapdragon"

# --- Mensajeria -------------------------------------------------------------
function Escribir-OK    ($m) { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Escribir-Aviso ($m) { Write-Host "  [AVISO] $m" -ForegroundColor Yellow }
function Escribir-Error ($m) { Write-Host "  [ERROR] $m" -ForegroundColor Red }
function Escribir-Info  ($m) { Write-Host "  $m" }
function Escribir-Titulo($m) { Write-Host ''; Write-Host "=== $m ===" -ForegroundColor Cyan }

# --- Permisos y sistema -----------------------------------------------------
function Es-Administrador {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Detectar-Sistema {
    $r = [ordered]@{
        Arquitectura   = $env:PROCESSOR_ARCHITECTURE
        Procesador     = $null
        Sistema        = $null
        EsARM64        = ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64')
        EsSnapdragon   = $false
    }
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cpu) {
        $r.Procesador   = $cpu.Name
        $r.EsSnapdragon = ($cpu.Name -match 'Snapdragon|Qualcomm')
    }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) { $r.Sistema = $os.Caption }
    return [pscustomobject]$r
}

function Requiere-Administrador {
    if (-not (Es-Administrador)) {
        Escribir-Error 'Este paso necesita permisos de administrador.'
        Escribir-Info  'Abre PowerShell como Administrador y vuelve a lanzarlo.'
        return $false
    }
    return $true
}

# --- Descarga y verificacion ------------------------------------------------
function Obtener-HuellaSHA256([string]$fichero) {
    return (Get-FileHash $fichero -Algorithm SHA256).Hash.ToUpper()
}

function Descargar-Verificada {
    <#  Descarga $url a $destino y comprueba su SHA256 contra $hashEsperado.
        Si $hashEsperado es vacio se omite la comprobacion (util cuando el
        contenido se verifica luego por otro metodo, p.ej. huella del .crt
        de un zip). Devuelve $true solo si todo va bien. #>
    param([string]$Url, [string]$Destino, [string]$HashEsperado)

    # PowerShell 5.1 puede quedar en TLS 1.0/1.1 por defecto en equipos
    # antiguos; GitHub y la Policia exigen TLS 1.2+.
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

    if ([string]::IsNullOrWhiteSpace($HashEsperado)) {
        if (Test-Path $Destino) { Remove-Item $Destino -Force }
        Escribir-Info "Descargando $(Split-Path $Destino -Leaf) ..."
        try {
            Invoke-WebRequest -Uri $Url -OutFile $Destino -UseBasicParsing -TimeoutSec 300
            return $true
        } catch {
            Escribir-Error "No se pudo descargar: $Url"
            Escribir-Error "  $($_.Exception.Message)"
            return $false
        }
    }

    if (Test-Path $Destino) {
        $h = Obtener-HuellaSHA256 $Destino
        if ($h -eq $HashEsperado) {
            Escribir-Info "Ya descargado y verificado: $(Split-Path $Destino -Leaf)"
            return $true
        }
        Remove-Item $Destino -Force
    }

    Escribir-Info "Descargando $(Split-Path $Destino -Leaf) ..."
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Destino -UseBasicParsing -TimeoutSec 300
    } catch {
        Escribir-Error "No se pudo descargar: $Url"
        Escribir-Error "  $($_.Exception.Message)"
        return $false
    }

    $h = Obtener-HuellaSHA256 $Destino
    if ($h -ne $HashEsperado) {
        Escribir-Error "El SHA256 NO coincide. Se descarta el fichero."
        Escribir-Error "  esperado: $HashEsperado"
        Escribir-Error "  obtenido: $h"
        Remove-Item $Destino -Force -ErrorAction SilentlyContinue
        return $false
    }
    Escribir-OK "SHA256 verificado: $h"
    return $true
}

function Comprobar-FirmaDigital([string]$fichero) {
    $s = Get-AuthenticodeSignature $fichero
    if ($s.Status -eq 'Valid') {
        Escribir-OK "Firma digital valida ($($s.SignerCertificate.Subject))"
        return $true
    }
    Escribir-Aviso "Firma digital: $($s.Status) - $($s.StatusMessage)"
    return $false
}

# --- Lectura de la tarjeta (SIN PIN) ---------------------------------------
# Reconoce un ATR en la salida de una herramienta. Tolera que el ATR venga
# partido en varias lineas y que los separadores sean ':', espacios o comas.
function Es-ATR([string]$texto) {
    if ([string]::IsNullOrWhiteSpace($texto)) { return $false }
    $unido = ($texto -replace '\s+', ' ')
    return [bool]([regex]::IsMatch($unido, '(?<![0-9A-Fa-f])([0-9A-Fa-f]{2}[ :,]+){5,}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])'))
}

function Hay-Tarjeta {
    <#  Senal POSITIVA: que se lea un ATR. Cualquier otra cosa (error, salida
        vacia, mensaje cambiado) se interpreta como "sin tarjeta". Nunca se
        debe dar por presente una tarjeta por el mero hecho de no ver error. #>
    $tool = Join-Path $script:DIR_OPENSC_ARM64 'tools\opensc-tool.exe'
    if (-not (Test-Path $tool)) { return $false }
    try {
        $out = (cmd /c "`"$tool`" --atr 2>&1") -join ' '
    } catch {
        return $false
    }
    return (Es-ATR $out)
}

function Leer-ATR {
    <#  Devuelve el ATR de la tarjeta como array de bytes, o $null si no hay.
        Operacion de SOLO LECTURA: no pide PIN. #>
    $tool = Join-Path $script:DIR_OPENSC_ARM64 'tools\opensc-tool.exe'
    if (-not (Test-Path $tool)) {
        Escribir-Error "No se encuentra opensc-tool.exe en $script:DIR_OPENSC_ARM64"
        return $null
    }
    $out   = (cmd /c "`"$tool`" --atr 2>&1") -join ' '
    $unido = ($out -replace '\s+', ' ')
    $m = [regex]::Match($unido, '(?<![0-9A-Fa-f])(([0-9A-Fa-f]{2}[ :,]+){5,}[0-9A-Fa-f]{2})(?![0-9A-Fa-f])')
    if (-not $m.Success) { return $null }

    $hex = ($m.Groups[1].Value -replace '[^0-9a-fA-F]', '')
    $bytes = New-Object System.Collections.Generic.List[byte]
    for ($i = 0; $i -lt $hex.Length; $i += 2) {
        $bytes.Add([Convert]::ToByte($hex.Substring($i, 2), 16))
    }
    return ,$bytes.ToArray()
}

function Convertir-Hex([byte[]]$b) {
    return (($b | ForEach-Object { $_.ToString('X2') }) -join '')
}

function Mascara-FamiliaDNIe([int]$longitud) {
    <#  Mascara documentada por OpenSC para la familia DNIe (20 bytes):
        ignora la cabecera de interfaz (byte 2) y los bytes de version del SO
        (11-16), conservando la firma "jDNIe". Asi sigue valiendo si renuevas
        el DNIe. Para otras longitudes se usa mascara exacta. #>
    if ($longitud -eq 20) {
        return [byte[]](0xFF,0xFF,0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,
                        0x00,0x00,0x00,0x00,0x00,0x00,0xFF,0xFF,0xFF)
    }
    $m = New-Object byte[] $longitud
    for ($i = 0; $i -lt $longitud; $i++) { $m[$i] = 0xFF }
    return $m
}

function Es-DNIe([byte[]]$atr) {
    $h = Convertir-Hex $atr
    return ($h -match '6A444E4965')   # "jDNIe" en los historical bytes
}

# --- Registro del minidriver ----------------------------------------------
function Escribir-ValorRegistro([string]$clave, [string]$nombre, $valor, [string]$tipo) {
    # Ver REGLA 2: nunca (Get-Item).SetValue()
    $null = New-ItemProperty -Path $clave -Name $nombre -Value $valor -PropertyType $tipo -Force
}

function Registrar-Minidriver {
    <#  Registra el ATR de la tarjeta -> minidriver de OpenSC en la base Calais.
        Clave: REGLA 1 (el ATR se guarda ENMASCARADO). #>
    param([byte[]]$ATR, [byte[]]$Mascara, [string]$Dll, [string]$Nombre)

    $atrRegistrado = New-Object byte[] $ATR.Length
    for ($i = 0; $i -lt $ATR.Length; $i++) {
        $atrRegistrado[$i] = ($ATR[$i] -band $Mascara[$i])
    }

    foreach ($raiz in @($script:RAIZ_REGISTRO, $script:RAIZ_REGISTRO_WOW)) {
        $clave = Join-Path $raiz $Nombre
        if (Test-Path $clave) { Remove-Item $clave -Recurse -Force }
        New-Item -Path $clave -Force | Out-Null

        Escribir-ValorRegistro $clave 'ATR'                             $atrRegistrado 'Binary'
        Escribir-ValorRegistro $clave 'ATRMask'                         $Mascara       'Binary'
        Escribir-ValorRegistro $clave '80000001'                        $Dll           'String'
        Escribir-ValorRegistro $clave 'Crypto Provider'                 'Microsoft Base Smart Card Crypto Provider' 'String'
        Escribir-ValorRegistro $clave 'Smart Card Key Storage Provider' 'Microsoft Smart Card Key Storage Provider' 'String'
        Escribir-ValorRegistro $clave 'InstalledBy'                     'OpenSC'       'String'
    }

    Escribir-OK "Registrado '$Nombre' (vista nativa y WOW6432Node)"
    Escribir-Info "  ATR crudo   : $(Convertir-Hex $ATR)"
    Escribir-Info "  ATR guardado: $(Convertir-Hex $atrRegistrado)  <- ya enmascarado"
    Escribir-Info "  ATRMask     : $(Convertir-Hex $Mascara)"
    return $atrRegistrado
}

function Eliminar-RegistroDNIe {
    foreach ($raiz in @($script:RAIZ_REGISTRO, $script:RAIZ_REGISTRO_WOW)) {
        $clave = Join-Path $raiz $script:NOMBRE_CLAVE
        if (Test-Path $clave) {
            Remove-Item $clave -Recurse -Force
            Escribir-OK "Eliminada: $clave"
        }
    }
}

# --- Certificados raiz ------------------------------------------------------
function Existe-Raiz([string]$thumbprint) {
    return (Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
            Where-Object { $_.Thumbprint -eq $thumbprint }) -ne $null
}

function Instalar-Raiz {
    <#  Instala un certificado raiz comprobando ANTES su huella contra la
        publicada oficialmente. Nunca instala una raiz sin verificar. #>
    param([string]$Fichero, [string]$HuellaOficial)

    $c = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $Fichero
    $huella = ($c.GetCertHash() | ForEach-Object { $_.ToString('X2') }) -join ''

    if ($huella -ne $HuellaOficial) {
        Escribir-Error "La huella NO coincide con la oficial. NO SE INSTALA."
        Escribir-Error "  descargada: $huella"
        Escribir-Error "  oficial   : $HuellaOficial"
        return $false
    }

    if (Existe-Raiz $huella) {
        Escribir-Info "Ya estaba instalada: $($c.Subject)"
        return $true
    }

    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root','LocalMachine')
    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
    $store.Add($c)
    $store.Close()

    Escribir-OK "Raiz instalada: $($c.Subject)"
    Escribir-Info "  huella verificada: $huella"
    return $true
}

# --- AutoFirma (x64 emulado) -----------------------------------------------
function Ruta-PKCS11X64 {
    return (Join-Path $script:DIR_OPENSC_X64 'pkcs11\opensc-pkcs11.dll')
}

function Existe-AutoFirma {
    return (Test-Path 'C:\Program Files\Autofirma\Autofirma\AutofirmaCommandLine.exe')
}

function Comprobar-AutoFirma {
    <#  Comprueba (sin escribir nada) si AutoFirma puede ver el DNIe.

        NOTA: una primera version de este paquete escribia un fichero
        `.afirma\autofirma-extra-pkcs11.properties` presumiendo que AutoFirma
        lo leia. No hay evidencia de ello: AutoFirma ya listaba los
        certificados del DNIe ANTES de que ese fichero existiera, y ninguna
        documentacion de AutoFirma menciona ese nombre. Se ha retirado ese
        mecanismo inventado; lo que AutoFirma usa en la practica es el
        minidriver/PKCS#11 x64 que instala OpenSC x64. Si el fichero heredado
        existe en el perfil, Desinstalar.ps1 lo limpia. #>
    $dll = Ruta-PKCS11X64
    if (-not (Existe-AutoFirma)) {
        Escribir-Aviso 'AutoFirma no esta instalado. Se omite la comprobacion.'
        Escribir-Info  '        (Solo hace falta para FIRMAR documentos, no para entrar en sedes)'
        return $true
    }
    if (-not (Test-Path $dll)) {
        Escribir-Aviso "Falta el PKCS#11 x64 ($dll). Instala antes OpenSC x64."
        return $false
    }
    Escribir-OK "PKCS#11 x64 presente: $dll"
    if (-not (Hay-Tarjeta)) {
        Escribir-Info '        (sin tarjeta en el lector no se puede comprobar AutoFirma)'
        return $true
    }
    $out = Verificar-AutoFirma
    if ($out -match 'CertAutenticacion' -and $out -match 'CertFirmaDigital') {
        Escribir-OK 'AutoFirma ve los certificados de autenticacion y firma.'
        return $true
    }
    Escribir-Aviso 'AutoFirma NO lista los certificados del DNIe.'
    Escribir-Info  '        Reinicia AutoFirma con el DNIe ya puesto en el lector.'
    if ($out) { Escribir-Info "        Salida: $out" }
    return $false
}

# Compatibilidad: nombre antiguo usado por versiones anteriores del instalador.
function Configurar-AutoFirma { return (Comprobar-AutoFirma) }

function Verificar-AutoFirma {
    $af = 'C:\Program Files\Autofirma\Autofirma\AutofirmaCommandLine.exe'
    if (-not (Test-Path $af)) { return $null }
    $out = (cmd /c "`"$af`" listaliases -store dni 2>&1") -join "`r`n"
    return $out
}

# --- Notificaciones de opensc-notify (opensc.conf) --------------------------
# CLAVE: en OpenSC las notificaciones estan DESACTIVADAS por defecto
# (notify_card_inserted = off). Sin esta configuracion opensc-notify muestra
# el icono pero NUNCA avisa. Ademas el registro de OpenSC (ConfigFile) puede
# apuntar al opensc.conf de la version x64, asi que se escribe en AMBOS.
function Contenido-OpenscConfDNIe {
    return @(
        '# Configuracion anadida por DNIe-Snapdragon-ARM64: notificaciones de opensc-notify.',
        '# En OpenSC vienen desactivadas por defecto (default=off).',
        'app default {',
        '	notify_card_inserted = "DNIe introducido";',
        '	notify_card_inserted_text = "El DNI electronico esta listo para usar";',
        '	notify_card_removed = "DNIe extraido";',
        '	notify_card_removed_text = "Se ha retirado el DNI del lector";',
        '	notify_pin_good = "PIN correcto";',
        '	notify_pin_good_text = "La tarjeta esta desbloqueada";',
        '	notify_pin_bad = "PIN incorrecto";',
        '	notify_pin_bad_text = "CUIDADO: tres PIN erroneos bloquean el DNIe";',
        '}'
    ) -join "`r`n"
}

function Configurar-NotificacionesOpenSC {
    <#  Escribe la configuracion de notificaciones en los opensc.conf de
        OpenSC ARM64 y x64, guardando el original como .bak la primera vez. #>
    $escritos = 0
    foreach ($dir in @($script:DIR_OPENSC_ARM64, $script:DIR_OPENSC_X64)) {
        $conf = Join-Path $dir 'opensc.conf'
        if (-not (Test-Path $conf)) { continue }
        $bak = "$conf.bak"
        try {
            if (-not (Test-Path $bak)) { Copy-Item $conf $bak -Force }
            [System.IO.File]::WriteAllText($conf, (Contenido-OpenscConfDNIe) + "`r`n", [System.Text.Encoding]::ASCII)
            $escritos++
        } catch {
            Escribir-Aviso "No se pudo configurar $conf : $($_.Exception.Message)"
        }
    }
    if ($escritos -gt 0) {
        Escribir-OK "Notificaciones de opensc-notify activadas en $escritos configuracion(es)"
        Escribir-Info '  (opensc-notify las lee al arrancar: reinicialo si estaba abierto)'
    } else {
        Escribir-Aviso 'No se pudo escribir opensc.conf (suele faltar permisos de administrador).'
    }
    return ($escritos -gt 0)
}

function Restaurar-OpenscConf {
    <#  Revierte opensc.conf al original (.bak) si existe; si no, lo deja con
        el bloque por defecto minimo. Lo usa Desinstalar.ps1. #>
    foreach ($dir in @($script:DIR_OPENSC_ARM64, $script:DIR_OPENSC_X64)) {
        $conf = Join-Path $dir 'opensc.conf'
        $bak  = "$conf.bak"
        if (Test-Path $bak) {
            try {
                Copy-Item $bak $conf -Force
                Remove-Item $bak -Force
                Escribir-OK "opensc.conf restaurado: $conf"
            } catch {
                Escribir-Aviso "No se pudo restaurar $conf : $($_.Exception.Message)"
            }
        } elseif (Test-Path $conf) {
            $txt = Get-Content $conf -Raw
            if ($txt -match 'DNIe-Snapdragon-ARM64') {
                [System.IO.File]::WriteAllText($conf, "app default {`r`n}`r`n", [System.Text.Encoding]::ASCII)
                Escribir-OK "opensc.conf limpio (sin copia de seguridad previa): $conf"
            }
        }
    }
}

# --- Indicador de bandeja (a peticion, NO residente) -----------------------
function Configurar-Notify {
    <#  Prepara el indicador de bandeja como herramienta A PETICION.
        Por diseno NO se anade al arranque: se trata de un uso ocasional
        (unas pocas veces al mes) y un proceso residente que hace polling
        continuo seria un mal negocio.
        Quien lo quiera siempre activo puede usar -Autostart. #>
    param([switch]$Autostart)

    $exe   = Join-Path $script:DIR_OPENSC_ARM64 'tools\opensc-notify.exe'
    $lanza = Join-Path $PSScriptRoot 'Iniciar-Indicador.cmd'
    $parar = Join-Path $PSScriptRoot 'Detener.ps1'

    # Sin esto opensc-notify no avisa nunca (notificaciones = off por defecto).
    Configurar-NotificacionesOpenSC | Out-Null

    if ($Autostart) {
        $inicial = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"
        $acceso  = Join-Path $inicial 'DNIe - indicador de bandeja.lnk'
        try {
            $ws = New-Object -ComObject WScript.Shell
            $sc = $ws.CreateShortcut($acceso)
            $sc.TargetPath       = 'cmd.exe'
            $sc.Arguments        = "/c `"$lanza`""
            $sc.WorkingDirectory = $PSScriptRoot
            $sc.Description      = 'Indicador de estado del DNI electronico'
            $sc.Save()
            Escribir-OK "Indicador anadido AL ARRANQUE (opcional, -Autostart)"
            Escribir-Info "  $acceso"
            return $true
        } catch {
            Escribir-Aviso "No se pudo crear el acceso: $($_.Exception.Message)"
            return $false
        }
    }

    Escribir-OK 'Indicador de bandeja disponible A PETICION (no deja procesos residentes)'
    Escribir-Info '  Para usarlo cuando lo necesites:'
    Escribir-Info "    $lanza"
    Escribir-Info '  Para detenerlo:'
    Escribir-Info "    powershell -ExecutionPolicy Bypass -File `"$parar`""
    Escribir-Info ''
    Escribir-Info '  Nota: para tramites puntuales basta con Empezar.ps1, que'
    Escribir-Info '        comprueba el estado y se cierra sin dejar nada activo.'
    return $true
}

function Eliminar-Notify {
    $acceso = Join-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup" 'DNIe - indicador de bandeja.lnk'
    if (Test-Path $acceso) {
        Remove-Item $acceso -Force
        Escribir-OK "Eliminado del arranque: $acceso"
    }
    Get-Process -Name 'opensc-notify' -ErrorAction SilentlyContinue | ForEach-Object {
        Stop-Process -Id $_.Id -Force
        Escribir-OK 'opensc-notify detenido.'
    }
}

# --- Instalacion de OpenSC -------------------------------------------------
function Instalar-OpenSC {
    param([ValidateSet('ARM64','x64')][string]$Arquitectura)

    if (-not (Requiere-Administrador)) { return $false }

    $esArm = ($Arquitectura -eq 'ARM64')
    $nombre = "OpenSC-$($script:VERSION_OPENSC)$(if($esArm){'_arm64'}else{'_x64'}).msi"
    $hash   = $(if ($esArm) { $script:HASH_OPENSC_ARM64 } else { $script:HASH_OPENSC_X64 })
    $dest   = Join-Path $script:CACHE_DIR $nombre
    $url    = "$($script:URL_OPENSC_BASE)/$nombre"

    if (-not (Test-Path $script:CACHE_DIR)) { New-Item -ItemType Directory -Force -Path $script:CACHE_DIR | Out-Null }

    if (-not (Descargar-Verificada -Url $url -Destino $dest -HashEsperado $hash)) { return $false }
    # La firma NO es decorativa: si no es valida, no se instala.
    if (-not (Comprobar-FirmaDigital $dest)) {
        Escribir-Error 'La firma digital del instalador no es valida. NO SE INSTALA.'
        return $false
    }

    Escribir-Info "Instalando OpenSC $Arquitectura ..."
    $logMsi = Join-Path $script:CACHE_DIR "opensc-$Arquitectura-install.log"
    $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i `"$dest`" /qn /norestart /l*v `"$logMsi`""
    # 0 = ok; 3010 = ok pero reinicio pendiente; 1641 = ok, reinicio iniciado.
    if ($p.ExitCode -in @(0, 3010, 1641)) {
        Escribir-OK "OpenSC $Arquitectura instalado. (msiexec: $($p.ExitCode))"
        if ($p.ExitCode -ne 0) { Escribir-Aviso 'Hay un reinicio pendiente; puede afectar al primer uso.' }
        return $true
    }
    Escribir-Error "msiexec devolvio $($p.ExitCode). Log: $logMsi"
    return $false
}

function Existe-OpenSC([string]$Arquitectura) {
    $dir = $(if ($Arquitectura -eq 'ARM64') { $script:DIR_OPENSC_ARM64 } else { $script:DIR_OPENSC_X64 })
    return (Test-Path (Join-Path $dir 'pkcs11\opensc-pkcs11.dll'))
}

# --- Utilidades ------------------------------------------------------------
function Esperar-Tarjeta {
    param([int]$Segundos = 60)
    Escribir-Info "Esperando a que introduzcas el DNIe en el lector (max. $Segundos s)..."
    $limite = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $limite) {
        if (Hay-Tarjeta) { return $true }
        Start-Sleep -Milliseconds 800
    }
    return $false
}
