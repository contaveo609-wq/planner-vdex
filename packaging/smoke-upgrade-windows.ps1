$ErrorActionPreference = 'Stop'
$installer = (Resolve-Path 'dist\Orbita-0.1.0-Windows-x64.exe').Path
$fixture = Join-Path $env:RUNNER_TEMP 'orbita-fixture'
$silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'

function Run-Installer([string]$Path, [string]$Options) {
  $process = Start-Process $Path $Options -Wait -PassThru
  if ($process.ExitCode -ne 0) { throw "Instalador saiu com código $($process.ExitCode)." }
}

# The first release has no predecessor. Package a 0.0.9 installer fixture using the built app.
Run-Installer $installer ('{0} /DIR="{1}"' -f $silent, $fixture)
$payload = Join-Path $env:RUNNER_TEMP 'orbita-payload'
Copy-Item $fixture $payload -Recurse
Get-ChildItem -LiteralPath $payload -Filter 'unins*' | Remove-Item
$inno = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
& $inno '/DAppVersion=0.0.9' "/DReleaseDir=$payload" "/DOutDir=$env:RUNNER_TEMP" 'packaging\orbita.iss'
if ($LASTEXITCODE) { throw 'Não foi possível empacotar a versão anterior de ensaio.' }
Run-Installer (Join-Path $fixture 'unins000.exe') $silent
Run-Installer (Join-Path $env:RUNNER_TEMP 'Orbita-0.0.9-Windows-x64.exe') $silent

function Start-Orbita {
  $path = Join-Path $env:LOCALAPPDATA 'Programs\Orbita\orbita.exe'
  $process = Start-Process $path -PassThru
  try {
    Start-Sleep -Seconds 6
    if ($process.HasExited) { throw 'O app encerrou na inicialização.' }
  } finally {
    if (!$process.HasExited) { Stop-Process -Id $process.Id }
  }
}

Start-Orbita
$database = Get-ChildItem -LiteralPath $env:APPDATA -Filter orbita.sqlite3 -File -Recurse -ErrorAction SilentlyContinue |
  Select-Object -First 1
if (!$database) { throw 'O app não criou o SQLite.' }
python -c "import json, sqlite3, sys; c=sqlite3.connect(sys.argv[1]); c.execute('INSERT INTO account_snapshot VALUES (?, ?)', ('upgrade-fixture', json.dumps(dict(cursor=42)))); c.commit()" $database.FullName
if ($LASTEXITCODE) { throw 'Falha ao criar o registro de teste.' }

Run-Installer $installer $silent
Start-Orbita
python -c "import json, sqlite3, sys; c=sqlite3.connect(sys.argv[1]); r=c.execute('SELECT contents FROM account_snapshot WHERE account=?', ('upgrade-fixture',)).fetchone(); assert r and json.loads(r[0])['cursor'] == 42" $database.FullName
if ($LASTEXITCODE) { throw 'O conteúdo SQLite não foi preservado.' }
'Instalação 0.0.9 de ensaio e atualização para 0.1.0 preservaram o snapshot.'
