import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// La letra que ponen las pruebas es mucho más ancha que la de Buzón: con ella no se sabe si
// las cosas caben de verdad.
Future<void> testExecutable(FutureOr<void> Function() main) async {
  setUpAll(() async {
    final bytes = File('assets/letra/Geist.ttf').readAsBytesSync();
    final font = FontLoader('Geist')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await font.load();
  });
  // Un almacén de claves vacío: nunca el del equipo.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  await main();
}
