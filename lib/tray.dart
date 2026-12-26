import 'package:flutter/services.dart';

// La ventana en Linux (linux/runner/my_application.cc). Escondida, deja un icono junto al
// reloj con «Abrir Buzón» y «Salir». En los demás sistemas no hace nada.
const _channel = MethodChannel('buzon/ventana');

// Dice si se ha escondido. Sin sitio para el icono no se esconde: no habría cómo volver.
Future<bool> hideWindow() async {
  try {
    return await _channel.invokeMethod<bool>('esconder') ?? false;
  } on MissingPluginException {
    return false;
  }
}

// Lo que se hace al elegir «Salir».
void onQuit(Future<void> Function()? act) =>
    _channel.setMethodCallHandler(act == null ? null : (_) => act());
