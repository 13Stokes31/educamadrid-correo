# Comprueba en la maquina de GitHub lo que se va a entregar: instala, abre lo instalado y la
# version portable, entra en la demo y guarda capturas en build\entrega\capturas.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')
$capturas = New-Item -ItemType Directory -Force build\entrega\capturas

Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Raton {
  public struct Caja { public int Izq, Arr, Der, Aba; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibraryW(string f);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr v, int x, int y, int an, int al, bool r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr v);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr v, out Caja c);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  public static void Pulsar(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(200);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60);
    mouse_event(4, 0, 0, 0, UIntPtr.Zero);
  }
}
'@
[Raton]::SetProcessDPIAware() | Out-Null

function Captura($nombre) {
  $p = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $b = New-Object System.Drawing.Bitmap $p.Width, $p.Height
  [System.Drawing.Graphics]::FromImage($b).CopyFromScreen(0, 0, 0, 0, $b.Size)
  $b.Save((Join-Path $capturas "$nombre.png"))
}

function Probar($programa, $nombre, $orden = '') {
  if ($orden) { Start-Process $programa $orden } else { Start-Process $programa }
  Start-Sleep 12
  # La portable abre otro programa, el que lleva dentro.
  $buzon = Get-Process buzon -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $buzon) { throw "$nombre no se abre" }
  # Con esta orden no se ve la ventana, salvo que no haya cuentas: aqui no las hay y debe salir.
  $suya = (Get-CimInstance Win32_Process -Filter "ProcessId = $($buzon.Id)").CommandLine
  if ($orden -and $suya -notmatch $orden) { throw "La orden no llega: $suya" }
  # La demo no usa el motor: se comprueba aparte que se puede cargar.
  $motor = Join-Path (Split-Path $buzon.Path) 'correo_core.dll'
  if ([Raton]::LoadLibraryW($motor) -eq [IntPtr]::Zero) { throw "No se carga $motor" }
  if ($buzon.HasExited) { throw "$nombre se ha cerrado solo: $($buzon.ExitCode)" }
  "$nombre abierta: '$($buzon.MainWindowTitle)'"
  $v = $buzon.MainWindowHandle
  [Raton]::MoveWindow($v, 0, 0, 1024, 720, $true) | Out-Null
  [Raton]::SetForegroundWindow($v) | Out-Null
  Start-Sleep 3
  Captura "$nombre-1-entrada"
  # Probar con datos ficticios.
  [Raton]::Pulsar(512, 490)
  Start-Sleep 5
  Captura "$nombre-2-demo"
  # El segundo mensaje, que abre la lectura.
  [Raton]::Pulsar(420, 215)
  Start-Sleep 3
  Captura "$nombre-3-mensaje"
  # Lo que usa de Windows: si falta alguna biblioteca suya, saldria de otra carpeta.
  $buzon.Refresh()
  $buzon.Modules | Where-Object ModuleName -match 'correo_core|flutter|msvcp|vcruntime' |
    ForEach-Object { "  $($_.FileName)" }
  $buzon.CloseMainWindow() | Out-Null
  if (-not $buzon.WaitForExit(10000)) { $buzon.Kill(); throw "$nombre no se cierra" }
  "$nombre se cierra bien"
}

# Desde una carpeta con espacios y acentos, y con una version anterior que debe quitar.
$carpeta = New-Item -ItemType Directory (Join-Path $env:RUNNER_TEMP "Buz$([char]0xF3)n de prueba")
Copy-Item build\entrega\*-portable.exe $carpeta
$portable = (Get-Item "$carpeta\*-portable.exe").FullName
$dentro = "$env:LOCALAPPDATA\Buzon portable"
New-Item -ItemType Directory "$dentro\anterior\data" | Out-Null
Set-Content "$dentro\anterior\buzon.exe" 'x'
Probar $portable 'portable'
$quedan = @(Get-ChildItem $dentro)
if ($quedan.Count -ne 1) { throw "En la carpeta de la portable quedan: $($quedan.Name)" }
$antes = @(Get-ChildItem build\buzon -Recurse -File).Count
$ahora = @(Get-ChildItem $quedan[0].FullName -Recurse -File).Count
if ($antes -ne $ahora) { throw "La portable lleva $ahora archivos de $antes" }
$hecha = $quedan[0].CreationTime
Probar $portable 'portable-otra-vez' '--segundo-plano'
if ((Get-Item $quedan[0].FullName).CreationTime -ne $hecha) { throw 'Se prepara cada vez' }
'La portable se prepara una sola vez'

$instalador = Get-Item build\entrega\*-instalador.exe
$i = Start-Process $instalador '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait -PassThru
if ($i.ExitCode -ne 0) { throw "El instalador ha dado $($i.ExitCode)" }
$destino = "$env:LOCALAPPDATA\Programs\Buzon"
Probar "$destino\buzon.exe" 'instalada'
Get-ChildItem "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Filter 'Buz*' | ForEach-Object Name
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
Set-ItemProperty $run 'org.proyectocorreo.buzon' 'x'
$d = Start-Process "$destino\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES' -Wait -PassThru
Start-Sleep 3
if (Test-Path "$destino\buzon.exe") { throw 'No se ha desinstalado' }
if ((Get-ItemProperty $run).'org.proyectocorreo.buzon') { throw 'Se seguiria abriendo al iniciar sesion' }
'Se desinstala bien'
