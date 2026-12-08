param(
  [string]$Version = '0.1.0',
  [switch]$Smoke
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

flutter pub get
if ($LASTEXITCODE) { throw 'flutter pub get falhou.' }
flutter build windows --release --no-pub
if ($LASTEXITCODE) { throw 'Build do Windows falhou.' }
$release = (Resolve-Path 'build\windows\x64\runner\Release').Path

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$visualStudio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$visualStudio) { throw 'Visual Studio com ferramentas C++ não encontrado.' }
$crt = Get-ChildItem (Join-Path $visualStudio 'VC\Redist\MSVC') -Directory |
  Sort-Object { [version]$_.Name } -Descending |
  ForEach-Object { Get-ChildItem (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' } |
  Select-Object -First 1
if (!$crt) { throw 'DLLs redistribuíveis do Visual C++ não encontradas.' }
Copy-Item (Join-Path $crt.FullName '*.dll') $release

$inno = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path $inno)) { throw 'Instale o Inno Setup 6.' }
$dist = (New-Item 'dist' -ItemType Directory -Force).FullName
& $inno "/DAppVersion=$Version" "/DReleaseDir=$release" "/DOutDir=$dist" 'packaging\orbita.iss'
if ($LASTEXITCODE) { throw 'Inno Setup falhou.' }
$installer = Join-Path $dist "Orbita-$Version-Windows-x64.exe"
$hash = (Get-FileHash $installer -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  $(Split-Path $installer -Leaf)" | Set-Content (Join-Path $dist 'SHA256SUMS.txt') -Encoding ascii

if ($Smoke) {
  $args = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
  $installed = Join-Path $env:LOCALAPPDATA 'Programs\Orbita\orbita.exe'
  $installation = Start-Process $installer $args -Wait -PassThru
  if ($installation.ExitCode -ne 0 -or !(Test-Path $installed)) { throw 'Instalação limpa falhou.' }
  $process = Start-Process $installed -PassThru
  try {
    Start-Sleep -Seconds 5
    if ($process.HasExited) { throw 'O app encerrou durante o primeiro uso.' }
  } finally {
    if (!$process.HasExited) { Stop-Process -Id $process.Id }
  }
}
