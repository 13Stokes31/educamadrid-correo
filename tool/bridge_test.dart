import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:buzon/src/rust/api.dart';
import 'package:buzon/src/rust/frb_generated.dart';

// Deliberately invalid user. Validation must stop before any network operation.
Future<void> main() async {
  final lib = Platform.isWindows ? 'correo_core.dll' : 'libcorreo_core.so';
  await RustLib.init(
    externalLibrary: ExternalLibrary.open(
      File('rust/target/release/$lib').absolute.path,
    ),
  );
  try {
    await mailbox(user: '', password: '', folder: 'INBOX', outgoing: false);
    throw StateError('La validación no ha rechazado la entrada.');
  } catch (e) {
    if (!e.toString().contains('Comprueba el usuario')) rethrow;
    stdout.writeln('Dart → Rust: validación local correcta.');
  } finally {
    RustLib.dispose();
  }
}
