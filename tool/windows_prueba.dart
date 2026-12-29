import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:buzon/attachments.dart';
import 'package:buzon/message.dart' show launchLink;
import 'package:buzon/notices.dart';
import 'package:buzon/src/rust/api.dart' show Attachment;
import 'package:buzon/tray.dart';
import 'package:flutter/widgets.dart';

// Lo que Buzón le pide a Windows, sin cuenta ni correo: avisos, icono junto al reloj,
// enlaces y adjuntos. Lo maneja windows/instalador/probar-sistema.ps1: escribe una orden en
// un archivo y mira lo que queda apuntado en otro.
final folder = Directory(Platform.environment['BUZON_PRUEBA']!);

void say(String text) =>
    File('${folder.path}\\apuntes.txt')
        .writeAsStringSync('$text\n', mode: FileMode.append, flush: true);

Future<void> obey(String order) async {
  switch (order) {
    case 'avisar':
      say('permiso ${await allowNotices(ask: true)}');
      await showNotices([
        (
          id: 'uno/7',
          title: 'Inés Soler <prueba>',
          body: 'Reunión & «actas»\nPersonal',
          count: 1,
        ),
      ]);
    case 'quitar':
      await clearNotices();
    case 'estado':
      // Con «resumed» Buzón se creería delante, y no avisaría.
      say('estado ${WidgetsBinding.instance.lifecycleState?.name}');
    case 'inicio si' || 'inicio no':
      say('inicio ${await openAtLogin(order.endsWith('si'))}');
    case 'inicio':
      say('inicio ${await opensAtLogin()}');
    case 'sinleer':
      await showUnread(12);
    case 'enlace':
      await launchLink('http://127.0.0.1:9/buzon?a=1&b=2');
    case 'programa':
      // Solo se abren páginas.
      try {
        await launchLink('calc.exe');
        say('abierto');
      } catch (_) {
        say('rechazado');
      }
    case 'adjunto':
      await attachmentFiles.open(
        Attachment(name: 'Acta de prueba.txt', data: utf8.encode('Hola')),
      );
    case 'limpiar':
      attachmentFiles.clear();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLifecycleListener(
    onExitRequested: () async {
      final hidden = await hideWindow();
      say('escondida $hidden');
      return hidden ? AppExitResponse.cancel : AppExitResponse.exit;
    },
  );
  onQuit(() async {
    say('salir');
    await WidgetsBinding.instance.exitApplication(AppExitType.required);
  });
  onNotices((
    press: (what, id) async => say('${what.method} $id'),
    check: () async {},
  ));
  runApp(
    const ColoredBox(
      color: Color(0xFFE1EBF5),
      child: Center(
        child: Text(
          'Prueba de Windows',
          textDirection: TextDirection.ltr,
          style: TextStyle(color: Color(0xFF0B5CAD), fontSize: 32),
        ),
      ),
    ),
  );
  say('listo');
  await stayHidden(ready: true);
  say('callado ${await stillHidden()}');
  final orders = File('${folder.path}\\orden.txt');
  while (true) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!orders.existsSync()) continue;
    try {
      final order = orders.readAsStringSync().trim();
      orders.deleteSync();
      await obey(order);
      say('hecho $order');
    } on FileSystemException {
      // Todavía se está escribiendo.
    } catch (e) {
      say('fallo ${e.runtimeType}');
    }
  }
}
