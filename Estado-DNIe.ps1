# =============================================================================
#  Estado-DNIe.ps1  -  Icono de bandeja con el ESTADO del DNI electronico
#
#      icono VERDE  = DNIe conectado
#      icono GRIS   = sin tarjeta
#
#  Como se usa: lo lanza Iniciar-Indicador.cmd en una ventana MINIMIZADA.
#  Para pararlo: cierra esa ventana (o "Salir" en el menu del icono).
#
#  SEGURIDAD: no pide PIN y no cambia nada. Solo LEE el estado.
#  Los cambios se guardan en %TEMP%\dnie-indicador.log.
# =============================================================================

#Requires -Version 5.1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:RutaScript = $PSScriptRoot
$script:TOOL_ATR   = 'C:\Program Files\OpenSC Project\OpenSC_arm64\tools\opensc-tool.exe'
$script:LOG        = "$env:TEMP\dnie-indicador.log"

function Escribir-Log([string]$texto) {
    try {
        $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Add-Content -Path $script:LOG -Value "$ts  $texto" -Encoding UTF8
    } catch { }
}

# Reconoce un ATR. Tolera que venga partido en varias lineas.
function Es-ATR([string]$texto) {
    if ([string]::IsNullOrWhiteSpace($texto)) { return $false }
    $unido = ($texto -replace '\s+', ' ')
    return [bool]([regex]::IsMatch($unido, '(?<![0-9A-Fa-f])([0-9A-Fa-f]{2}[ :,]+){5,}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])'))
}

# Senal POSITIVA: que se lea un ATR. Nunca se da por conectada por defecto.
function Estado-Tarjeta {
    if (-not (Test-Path $script:TOOL_ATR)) { return $false }
    try { $out = (cmd /c "`"$script:TOOL_ATR`" --atr 2>&1") -join ' ' } catch { return $false }
    return (Es-ATR $out)
}

function ATR-Actual {
    if (-not (Test-Path $script:TOOL_ATR)) { return $null }
    try { $out = (cmd /c "`"$script:TOOL_ATR`" --atr 2>&1") -join ' ' } catch { return $null }
    $unido = ($out -replace '\s+', ' ')
    $m = [regex]::Match($unido, '(?<![0-9A-Fa-f])(([0-9A-Fa-f]{2}[ :,]+){5,}[0-9A-Fa-f]{2})(?![0-9A-Fa-f])')
    if ($m.Success) { return ($m.Groups[1].Value -replace '[^0-9a-fA-F]','') }
    return $null
}

function Nuevo-Icono([System.Drawing.Color]$color, [bool]$conTarjeta) {
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillEllipse($brush, 2, 2, 28, 28)
    if ($conTarjeta) {
        $blanco = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
        $g.FillRectangle($blanco, 8, 10, 16, 12)
        $chip = New-Object System.Drawing.SolidBrush $color
        $g.FillRectangle($chip, 11, 13, 5, 5)
    } else {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 3
        $g.DrawLine($pen, 9, 23, 23, 9)
    }
    $hIcon = $bmp.GetHicon()
    $icono = [System.Drawing.Icon]::FromHandle($hIcon)
    $g.Dispose()
    return $icono
}

# Objetos en $script: para que los manejadores los resuelvan siempre.
$script:iconoOn  = Nuevo-Icono ([System.Drawing.Color]::FromArgb(34, 160, 70)) $true
$script:iconoOff = Nuevo-Icono ([System.Drawing.Color]::FromArgb(120, 120, 120)) $false

$script:notify = New-Object System.Windows.Forms.NotifyIcon
$script:notify.Icon = $script:iconoOff
$script:notify.Visible = $true
$script:notify.Text = 'Indicador DNIe - comprobando...'

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$script:miEstado = $menu.Items.Add('Estado: comprobando...')
$script:miEstado.Enabled = $false
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miVerificar = $menu.Items.Add('Verificar la cadena completa')
$miCarpeta   = $menu.Items.Add('Abrir la carpeta')
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miSalir     = $menu.Items.Add('Salir')
$script:notify.ContextMenuStrip = $menu

$miVerificar.Add_Click({
    Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File',
        "`"$script:RutaScript\Verificar.ps1`""
})
$miCarpeta.Add_Click({ Start-Process explorer.exe $script:RutaScript })
$miSalir.Add_Click({ Escribir-Log 'terminado (menu Salir)'; $script:corriendo = $false })

function Actualizar-Estado {
    try {
        $presente = Estado-Tarjeta
        $script:ticks++
        if ($presente -ne $script:ultimoEstado) {
            Escribir-Log ("CAMBIO  ->  " + $(if($presente){'CON tarjeta'}else{'SIN tarjeta'}) +
                          "   atr=" + $(if($presente){ATR-Actual}else{'-'}))
        } elseif ($script:ticks % 30 -eq 0) {
            Escribir-Log ("latido  ->  " + $(if($presente){'CON tarjeta'}else{'SIN tarjeta'}))
        }
        if ($presente -eq $script:ultimoEstado) { return }
        $script:ultimoEstado = $presente
        if ($presente) {
            $atr = ATR-Actual
            $script:notify.Icon = $script:iconoOn
            $script:notify.Text = 'DNIe conectado - listo para usar'
            if ($atr) {
                $script:miEstado.Text = "Estado: DNIe CONECTADO  (ATR $($atr.Substring(0,[Math]::Min(16,$atr.Length)))...)"
            } else {
                $script:miEstado.Text = 'Estado: DNIe CONECTADO'
            }
            $script:notify.ShowBalloonTip(3000, 'DNI electronico', 'El DNIe esta listo para usar.', [System.Windows.Forms.ToolTipIcon]::Info)
        } else {
            $script:notify.Icon = $script:iconoOff
            $script:notify.Text = 'Sin DNIe - introduce la tarjeta en el lector'
            $script:miEstado.Text = 'Estado: sin DNIe'
            $script:notify.ShowBalloonTip(3000, 'DNI electronico', 'Se ha extraido el DNI del lector.', [System.Windows.Forms.ToolTipIcon]::Info)
        }
    } catch {
        Escribir-Log ("ERROR   ->  " + $_.Exception.Message)
    }
}

# Bucle principal. No se usa Forms.Timer: su evento Tick a veces no se ejecuta
# en PowerShell y el sintoma es "el icono se pone al arrancar y nunca cambia".
$script:ultimoEstado = $null
$script:ticks = 0
$script:corriendo = $true

Remove-Item $script:LOG -Force -ErrorAction SilentlyContinue
Escribir-Log "indicador iniciado (PID $PID)"

while ($script:corriendo) {
    [System.Windows.Forms.Application]::DoEvents()
    Actualizar-Estado
    Start-Sleep -Milliseconds 2000
}

$script:notify.Visible = $false
$script:notify.Dispose()
Escribir-Log 'indicador terminado'
