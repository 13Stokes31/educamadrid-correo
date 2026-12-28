import 'package:flutter/services.dart';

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
