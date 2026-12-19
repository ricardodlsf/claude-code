<#
  Diagnóstico del parpadeo de la app de escritorio de Claude en Windows.
  Sin parámetros: solo lee y reporta (no cambia nada).
  -Reparar       : rehace la preferencia de GPU de Windows para la ruta actual de claude.exe
                   y borra las entradas que apuntan a versiones que ya no existen.
  -CrearLanzador : crea en el escritorio "Claude (sin GPU).lnk", que lanza siempre
                   la versión más nueva con --disable-gpu-compositing.
#>
param(
  [switch]$Reparar,
  [switch]$CrearLanzador
)

$ErrorActionPreference = 'Continue'
function Titulo($t) { Write-Host "`n== $t ==" -ForegroundColor Cyan }

# --- 1. Localizar claude.exe (Squirrel o MSIX) ---
Titulo 'Instalación de Claude'
$squirrelRoot = Join-Path $env:LOCALAPPDATA 'AnthropicClaude'
$exeActual = $null
$versiones = @()
if (Test-Path $squirrelRoot) {
  $versiones = Get-ChildItem $squirrelRoot -Directory -Filter 'app-*' |
    Sort-Object { try { [version]($_.Name -replace '^app-', '') } catch { [version]'0.0' } }
  if ($versiones) {
    $exeActual = Join-Path $versiones[-1].FullName 'claude.exe'
    Write-Host "Tipo: Squirrel (se actualiza en carpetas app-X.Y.Z)"
    Write-Host "Versiones en disco: $($versiones.Name -join ', ')"
  }
}
$msix = Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exeActual -and $msix) {
  $exeActual = Join-Path $msix.InstallLocation 'claude.exe'
  Write-Host "Tipo: MSIX ($($msix.PackageFullName))"
}
if (-not $exeActual -or -not (Test-Path $exeActual)) {
  $proc = Get-Process -Name 'claude' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($proc) { $exeActual = $proc.Path }
}
if ($exeActual -and (Test-Path $exeActual)) {
  $ver = (Get-Item $exeActual).VersionInfo.ProductVersion
  Write-Host "claude.exe actual: $exeActual (versión $ver)"
} else {
  Write-Host 'No encuentro claude.exe. Abre la app y vuelve a ejecutar el script.' -ForegroundColor Yellow
}

# --- 2. Preferencias de GPU por aplicación (Configuración > Pantalla > Gráficos) ---
Titulo 'Preferencia de GPU de Windows'
$gpuKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$entradas = @()
if (Test-Path $gpuKey) {
  $props = (Get-ItemProperty $gpuKey).PSObject.Properties |
    Where-Object { $_.Name -match 'claude' -and $_.Name -notmatch '^PS' }
  foreach ($p in $props) {
    $existe = Test-Path $p.Name
    $entradas += [pscustomobject]@{ Ruta = $p.Name; Valor = $p.Value; Existe = $existe }
  }
}
if ($entradas) {
  $entradas | Format-Table -AutoSize
  $huerfanas = $entradas | Where-Object { -not $_.Existe }
  $actualOk  = $entradas | Where-Object { $_.Ruta -ieq $exeActual }
  if ($huerfanas) {
    Write-Host "CAUSA PROBABLE: hay $(@($huerfanas).Count) preferencia(s) de GPU para versiones de Claude que ya no existen." -ForegroundColor Yellow
  }
  if (-not $actualOk) {
    Write-Host 'La versión actual NO tiene preferencia de GPU: el arreglo anterior ya no se aplica.' -ForegroundColor Yellow
  }
} else {
  Write-Host 'Ninguna preferencia de GPU para Claude.'
}

# --- 3. Accesos directos y sus argumentos ---
Titulo 'Accesos directos'
$shell = New-Object -ComObject WScript.Shell
$sitios = @(
  [Environment]::GetFolderPath('Desktop'),
  (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
  (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar')
)
foreach ($s in $sitios) {
  if (-not (Test-Path $s)) { continue }
  Get-ChildItem $s -Filter '*Claude*.lnk' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $l = $shell.CreateShortcut($_.FullName)
    $argumentos = if ($l.Arguments) { $l.Arguments } else { '(sin argumentos)' }
    Write-Host "$($_.FullName)`n   -> $($l.TargetPath) $argumentos"
  }
}

# --- 4. MPO (Multiplane Overlay) ---
Titulo 'MPO (Multiplane Overlay)'
$mpo = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name OverlayTestMode -ErrorAction SilentlyContinue).OverlayTestMode
if ($mpo -eq 5) { Write-Host 'MPO desactivado (OverlayTestMode=5).' }
else { Write-Host 'MPO activo. Si tienes NVIDIA o varios monitores, es candidato nº1 (ver SKILL.md, paso 1).' -ForegroundColor Yellow }

# --- 5. GPU y monitores ---
Titulo 'GPU y monitores'
Get-CimInstance Win32_VideoController | ForEach-Object {
  Write-Host "$($_.Name) | driver $($_.DriverVersion) ($($_.DriverDate)) | $($_.CurrentRefreshRate) Hz"
}

# --- Acciones opcionales ---
if ($Reparar -and $exeActual -and (Test-Path $exeActual)) {
  Titulo 'Reparar preferencia de GPU'
  if (-not (Test-Path $gpuKey)) { New-Item $gpuKey -Force | Out-Null }
  $valor = ($entradas | Where-Object { $_.Valor } | Select-Object -Last 1).Valor
  if (-not $valor) { $valor = 'GpuPreference=1;' }  # 1 = ahorro de energía (GPU integrada)
  foreach ($h in ($entradas | Where-Object { -not $_.Existe })) {
    Remove-ItemProperty $gpuKey -Name $h.Ruta
    Write-Host "Borrada: $($h.Ruta)"
  }
  Set-ItemProperty $gpuKey -Name $exeActual -Value $valor
  Write-Host "Puesta: $exeActual = $valor. Cierra Claude del todo (también de la bandeja) y ábrelo."
}

if ($CrearLanzador) {
  Titulo 'Crear lanzador sin GPU'
  if (-not (Test-Path $squirrelRoot)) {
    Write-Host 'Solo para la instalación Squirrel; con MSIX usa los pasos 1-3 de SKILL.md.' -ForegroundColor Yellow
  } else {
    $cmd = "`$v = Get-ChildItem '$squirrelRoot' -Directory -Filter 'app-*' | Sort-Object { [version](`$_.Name -replace '^app-','') } | Select-Object -Last 1; Start-Process (Join-Path `$v.FullName 'claude.exe') '--disable-gpu-compositing'"
    $lnk = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Claude (sin GPU).lnk'))
    $lnk.TargetPath = 'powershell.exe'
    $lnk.Arguments = "-NoProfile -WindowStyle Hidden -Command `"$cmd`""
    if ($exeActual) { $lnk.IconLocation = "$exeActual,0" }
    $lnk.Save()
    Write-Host 'Creado "Claude (sin GPU).lnk" en el escritorio. Cierra Claude del todo antes de usarlo.'
  }
}
