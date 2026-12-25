import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// Se aplica a todas las pruebas: el almacén seguro es uno falso, vacío y en memoria.
// El de verdad no existe aquí y no contestaría nunca.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  await testMain();
}
