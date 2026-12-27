# Junta lo compilado con las bibliotecas de Visual C++, para que Buzon se abra en un equipo
# que no las tenga, y crea la version portable (zip) y el instalador en build\entrega.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')
$version = (Select-String -Path pubspec.yaml -Pattern '^version: ([0-9.]+)').Matches[0].Groups[1].Value
$salida = 'build\buzon'
if (Test-Path $salida) { throw "Ya existe $salida" }
New-Item -ItemType Directory -Force build\entrega | Out-Null
Copy-Item -Recurse build\windows\x64\runner\Release $salida

$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" | Sort-Object FullName | Select-Object -Last 1
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $crt $dll) $salida
}
Copy-Item assets\letra\OFL.txt (Join-Path $salida 'Licencia de la letra.txt')
Copy-Item LICENSE (Join-Path $salida 'LICENSE.txt')

Compress-Archive -Path $salida -DestinationPath "build\entrega\buzon-$version-windows-portable.zip"
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /Q "/DVersion=$version" windows\instalador\buzon.iss
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Get-ChildItem build\entrega
