import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// La ventana en Linux (linux/runner/my_application.cc) y en Windows
// (windows/runner/flutter_window.cpp). Escondida, deja un icono junto al reloj con «Abrir
// Buzón» y «Salir». En Android no hace nada.
const _channel = MethodChannel('buzon/ventana');

// Dice si se ha escondido. Sin sitio para el icono no se esconde: no habría cómo volver.
Future<bool> hideWindow() async {
  try {
    return await _channel.invokeMethod<bool>('esconder') ?? false;
  } on MissingPluginException {
    return false;
  }
}

// La vuelve a enseñar, si estaba escondida.
Future<void> showWindow() async {
  try {
    await _channel.invokeMethod<void>('mostrar');
  } on MissingPluginException {
    // Siempre está a la vista.
  }
}

// Si Buzón se ha abierto al iniciar sesión en el equipo y su ventana aún no se ha enseñado.
Future<bool> stillHidden() async {
  try {
    return await _channel.invokeMethod<bool>('callado') ?? false;
  } on MissingPluginException {
    return false;
  }
}

// En ese caso se queda junto al reloj. La ventana solo sale si no está `ready`, porque hay
// que escribir una contraseña, o si no hay sitio para el icono. El panel del escritorio
// puede tardar más que Buzón en ponerse en marcha.
Future<void> stayHidden({required bool ready}) async {
  if (!await stillHidden()) return;
  if (ready) {
    // La pantalla principal es la que mira el correo, y sin ventana Flutter no la montaría.
    WidgetsBinding.instance.scheduleForcedFrame();
    await WidgetsBinding.instance.endOfFrame;
    for (var i = 0; i < 30; i++) {
      if (await hideWindow()) return;
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!await stillHidden()) return;
    }
  }
  await showWindow();
}

// Si Buzón se abre al iniciar sesión en el equipo. Es nulo si aquí no se elige.
Future<bool?> opensAtLogin() async {
  try {
    return await _channel.invokeMethod<bool>('inicio');
  } on MissingPluginException {
    return null;
  }
}

// Dice cómo ha quedado.
Future<bool?> openAtLogin(bool on) async {
  try {
    await _channel.invokeMethod<void>('ponerinicio', on);
  } on MissingPluginException {
    return null;
  }
  return opensAtLogin();
}

// Los mensajes sin leer, para el número del icono junto al reloj y, en Linux, el de la
// barra de ventanas.
Future<void> showUnread(int count) async {
  try {
    await _channel.invokeMethod<void>('sinleer', count);
  } on MissingPluginException {
    // Android pone el número por su cuenta, según los avisos que haya.
  }
}

// Lo que se hace al elegir «Salir».
void onQuit(Future<void> Function()? act) =>
    _channel.setMethodCallHandler(act == null ? null : (_) => act());
