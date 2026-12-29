# Comprueba en la maquina de GitHub lo que Buzon le pide a Windows, con tool/windows_prueba.dart
# en lugar de la aplicacion: asi no hacen falta ni cuenta ni correo. Deja capturas en
# build\entrega\capturas. Va despues de preparar.ps1, porque sustituye lo compilado.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')
flutter build windows --release --no-pub -t tool/windows_prueba.dart
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$capturas = New-Item -ItemType Directory -Force build\entrega\capturas
$zona = New-Item -ItemType Directory (Join-Path $env:RUNNER_TEMP 'buzon prueba')
$env:BUZON_PRUEBA = $zona.FullName
$apuntes = Join-Path $zona 'apuntes.txt'
$programa = (Resolve-Path build\windows\x64\runner\Release\buzon.exe).Path

Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Mano {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr v);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr v, System.Text.StringBuilder t, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr v, out uint p);
  // Que ventana esta delante: numero, clase y programa.
  public static string Delante() {
    IntPtr v = GetForegroundWindow(); uint p = 0; var t = new System.Text.StringBuilder(200);
    if (v == IntPtr.Zero) return "ninguna";
    GetClassNameW(v, t, 200); GetWindowThreadProcessId(v, out p);
    string n = "?"; try { n = System.Diagnostics.Process.GetProcessById((int)p).ProcessName; } catch {}
    return v + " " + t + " " + n;
  }
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr v, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr v, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  public static void Pulsar(int x, int y, bool derecho) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(300);
    mouse_event(derecho ? 8u : 2u, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60);
    mouse_event(derecho ? 16u : 4u, 0, 0, 0, UIntPtr.Zero);
  }
}
'@
[Mano]::SetProcessDPIAware() | Out-Null
$fallos = @()

function Captura($nombre) {
  $p = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $b = New-Object System.Drawing.Bitmap $p.Width, $p.Height
  [System.Drawing.Graphics]::FromImage($b).CopyFromScreen(0, 0, 0, 0, $b.Size)
  $b.Save((Join-Path $capturas "sistema-$nombre.png"))
}
function Espera($que, [scriptblock]$hecho, $segundos = 10) {
  for ($i = 0; $i -lt $segundos * 5; $i++) {
    if (& $hecho) { "bien: $que"; return }
    Start-Sleep -Milliseconds 200
  }
  "FALLA: $que"
  $script:fallos += $que
}
function Apuntado($texto) { (Test-Path $apuntes) -and ((Get-Content $apuntes -Encoding utf8) -contains $texto) }
function Orden($orden) {
  Set-Content (Join-Path $zona 'orden.txt') $orden -Encoding ascii
  Espera "orden $orden" { Apuntado "hecho $orden" }
}
function Olvida { Clear-Content $apuntes }
# Si Flutter cree que la ventana esta delante. Tarda un poco en enterarse: se le pregunta otra vez.
function SeSabeDelante($cuando) {
  Espera "$cuando se sabe delante" {
    Olvida
    Set-Content (Join-Path $zona 'orden.txt') 'estado' -Encoding ascii
    Start-Sleep -Milliseconds 600
    Apuntado 'estado resumed'
  }
  "  dice: $((Get-Content $apuntes -Encoding utf8) -join ', ')"
}
# Un elemento de la pantalla por su nombre, y donde esta.
function Busca($patron) {
  $raiz = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($clase in 'Shell_TrayWnd', 'NotifyIconOverflowWindow', 'Windows.UI.Core.CoreWindow') {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ClassNameProperty, $clase)
    foreach ($v in $raiz.FindAll('Children', $c)) {
      foreach ($e in $v.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($e.Current.Name -match $patron -and -not $e.Current.IsOffscreen) { return $e.Current }
      }
    }
  }
}
function Pulsa($e, [bool]$derecho = $false) {
  $c = $e.BoundingRectangle
  [Mano]::Pulsar([int]($c.X + $c.Width / 2), [int]($c.Y + $c.Height / 2), $derecho)
}
function Icono {
  $e = Busca '12 mensajes sin leer'
  if (-not $e) {
    $mas = Busca 'hidden icons|Notification Chevron'
    if ($mas) { Pulsa $mas; Start-Sleep 2 }
    $e = Busca '12 mensajes sin leer'
  }
  $e
}

# Cierra la ventana: se esconde y Dart se entera.
function Esconde {
  Olvida
  [Mano]::PostMessageW($v, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
  Espera 'al cerrar se esconde' { (Apuntado 'escondida true') -and -not [Mano]::IsWindowVisible($v) }
}
# El aviso sale abajo a la derecha, encima de la barra, con los dos botones en su parte de
# abajo. Windows no lo deja buscar por su nombre. `$que` es de Espera: aqui no se puede usar.
function PulsaAviso($captura, $boton) {
  Start-Sleep 2
  Captura $captura
  $p = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  switch ($boton) {
    'abrir' { [Mano]::Pulsar($p.Right - 200, $p.Bottom - 125, $false) }
    'responder' { [Mano]::Pulsar($p.Right - 283, $p.Bottom - 44, $false) }
    'eliminar' { [Mano]::Pulsar($p.Right - 115, $p.Bottom - 44, $false) }
  }
  $antes = ''
  for ($i = 0; $i -lt 60; $i++) {
    $ahora = [Mano]::Delante()
    if ($ahora -ne $antes) { "  delante a los $($i * 50) ms: $ahora"; $antes = $ahora }
    Start-Sleep -Milliseconds 50
  }
  Captura "$captura-pulsado"
  Espera "al pulsar $boton llega cual es" { Apuntado "$boton uno/7" }
  if ($boton -eq 'eliminar') {
    Espera 'y la ventana sigue escondida' { -not [Mano]::IsWindowVisible($v) }
  } else {
    Espera 'y la ventana queda delante' { [Mano]::IsWindowVisible($v) -and [Mano]::GetForegroundWindow() -eq $v }
  }
}

# Como lo abre Windows al iniciar sesion: sin ventana hasta que se pida.
$buzon = Start-Process $programa '--segundo-plano' -PassThru
Espera 'al iniciar sesion se queda sin ventana' { Apuntado 'callado true' } 30
Orden 'estado'
Espera 'y no se cree delante' { -not (Apuntado 'estado resumed') }
Start-Sleep 2
Captura '0-callado'
$buzon.Refresh()
Espera 'no se ve ninguna ventana' { $buzon.MainWindowHandle -eq 0 }
$otro = Start-Process $programa '--segundo-plano' -PassThru
Espera 'otra vez al iniciar sesion, se cierra sola' { $otro.HasExited }
Start-Sleep 1
$buzon.Refresh()
Espera 'y sigue sin ventana' { $buzon.MainWindowHandle -eq 0 }
$otro = Start-Process $programa -PassThru
Espera 'al abrirlo a mano sale' { $buzon.Refresh(); $buzon.MainWindowHandle -ne 0 }
$v = $buzon.MainWindowHandle
Espera 'delante' { [Mano]::GetForegroundWindow() -eq $v }
SeSabeDelante 'abierta a mano,'
Start-Sleep 1
Captura '0-abierto'

# El interruptor de Ajustes.
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$aprobado = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$clave = 'org.proyectocorreo.buzon'
function Inicio($orden, $sale) {
  Olvida
  Orden $orden
  Espera "$orden da $sale" { Apuntado "inicio $sale" }
}
Inicio 'inicio' 'false'
Inicio 'inicio si' 'true'
Espera 'se apunta en Windows' { (Get-ItemProperty $run).$clave -eq "`"$programa`" --segundo-plano" }
if (-not (Test-Path $aprobado)) { New-Item $aprobado -Force | Out-Null }
Set-ItemProperty $aprobado $clave ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) -Type Binary
Inicio 'inicio' 'false'
Inicio 'inicio si' 'true'
Inicio 'inicio no' 'false'
Espera 'y se quita' { -not (Get-ItemProperty $run).$clave }

# Avisos.
Orden 'avisar'
Espera 'Windows deja avisar' { Apuntado 'permiso true' }
PulsaAviso '1-aviso' 'abrir'
Orden 'quitar'

# Icono junto al reloj.
Orden 'sinleer'
Esconde
if ($buzon.HasExited) { throw 'Se ha cerrado del todo' }
$icono = Icono
Start-Sleep 1
Captura '2-icono'
if ($icono) { Pulsa $icono } else { $fallos += 'no se ve el icono'; 'FALLA: no se ve el icono' }
Espera 'al pulsar el icono vuelve' { [Mano]::IsWindowVisible($v) }
Espera 'y queda delante' { [Mano]::GetForegroundWindow() -eq $v }
SeSabeDelante 'al volver del icono,'
Start-Sleep 1
Captura '3-vuelve'

# Los botones del aviso, con la ventana escondida.
Esconde
Orden 'avisar'
PulsaAviso '6-eliminar' 'eliminar'
Orden 'avisar'
PulsaAviso '7-responder' 'responder'
Orden 'quitar'

# Abrir Buzon otra vez.
Esconde
$otro = Start-Process $programa -PassThru
Espera 'el segundo se cierra solo' { $otro.HasExited }
Espera 'y sale el primero' { [Mano]::IsWindowVisible($v) }

# Enlaces y adjuntos.
Orden 'enlace'
Espera 'el enlace llega entero al navegador' {
  Get-CimInstance Win32_Process | Where-Object CommandLine -match '127\.0\.0\.1:9/buzon\?a=1&b=2'
} 20
Orden 'programa'
Espera 'un programa no se abre como enlace' { Apuntado 'rechazado' }
Orden 'adjunto'
Espera 'el adjunto se abre' { Get-Process | Where-Object MainWindowTitle -match 'Acta de prueba' } 20
Captura '4-adjunto'
$copia = Get-ChildItem "$env:TEMP\buzon-*" -Recurse -Filter 'Acta*' | Select-Object -First 1
Espera 'la copia es de solo lectura' { $copia.IsReadOnly }
Espera 'y lleva la marca de internet' { (Get-Content $copia.FullName -Stream Zone.Identifier) -contains 'ZoneId=3' }
Orden 'limpiar'
Espera 'la copia se borra' { -not (Test-Path $copia.FullName) }

# El menu del icono.
Esconde
$icono = Icono
if ($icono) { Pulsa $icono $true; Start-Sleep 2; Captura '5-menu'; [System.Windows.Forms.SendKeys]::SendWait('{ESC}') }

# El instalador, o Windows al apagarse, piden que se cierre.
[Mano]::SendMessageW($v, 0x16, [IntPtr]1, [IntPtr]1) | Out-Null
Espera 'se cierra del todo cuando lo pide Windows' { (Apuntado 'salir') -and $buzon.HasExited }

Get-ItemProperty 'HKCU:\Software\Classes\AppUserModelId\org.proyectocorreo.buzon' | Format-List DisplayName, IconUri
Copy-Item $apuntes (Join-Path $capturas 'sistema-apuntes.txt')
if (-not $buzon.HasExited) { $buzon.Kill() }
if ($fallos) { throw "Fallan $($fallos.Count): $($fallos -join ', ')" }
'Todo bien'
