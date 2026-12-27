import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/attachments.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'pantalla.dart';

Attachment _file(String name, [int size = 1]) =>
    Attachment(name: name, data: Uint8List(size));

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('buzon-prueba-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('Solo se abren documentos conocidos', () {
    for (final name in ['acta.pdf', 'FOTO.JPG', 'notas.ods']) {
      expect(_file(name).canOpen, isTrue, reason: name);
    }
    for (final name in [
      'acta.pdf.exe',
      'acta.desktop',
      'instalar.sh',
      'entrar.html',
      'macro.docm',
      'pdf',
    ]) {
      expect(_file(name).canOpen, isFalse, reason: name);
    }
    expect(_file('acta.pdf', 0).canOpen, isFalse);
  }, testOn: 'linux');
  test('El tamaño se lee bien', () {
    expect(_file('a', 0).size, 'vacío o dañado');
    expect(_file('a', 900).size, '900 bytes');
    expect(_file('a', 2048).size, '2 kB');
    expect(_file('a', 1572864).size, '1,5 MB');
    expect(fileSize(3 << 29), '1,5 GB');
    expect(roomSize(5 << 30), '5 GB');
    expect(roomSize(561023 * 1024), '548 MB');
    expect(roomSize(1010 << 20), '1 GB');
  });
  test('La copia abierta es privada, de solo lectura y se borra', () async {
    final files = AttachmentFiles();
    late String path;
    files.launch = (p) async => path = p;
    await files.open(Attachment(name: 'a.txt', data: utf8.encode('Hola')));
    expect(File(path).readAsStringSync(), 'Hola');
    expect(File(path).statSync().modeString(), 'r--------');
    final parent = File(path).parent.parent;
    expect(parent.statSync().modeString(), 'rwx------');
    files.clear();
    expect(parent.existsSync(), isFalse);
    files.clear();
  }, testOn: 'linux');

  testWidgets('Se guarda un adjunto y se avisa antes de reemplazar', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
    final file = File('${dir.path}/Material.txt');
    final before = attachmentFiles.askPath;
    addTearDown(() => attachmentFiles.askPath = before);
    attachmentFiles.askPath = (name) async => '${dir.path}/$name';

    await t.pumpWidget(app(Home([Account.sample()..fill()])));
    await t.tap(find.text('Recogida de material'));
    await t.pumpAndSettle();
    Future<void> save() async {
      // Que no quede delante el aviso de antes.
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.longPress(find.byTooltip('Abrir Material.txt'));
      await t.pumpAndSettle();
      await tap(t, find.text('Guardar'));
    }

    expect(find.byTooltip('Abrir Material.txt'), findsOneWidget);
    expect(find.text('37 bytes'), findsOneWidget);
    await save();
    expect(file.readAsStringSync(), contains('Tizas'));

    file.writeAsStringSync('lo mío');
    await save();
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(file.readAsStringSync(), 'lo mío');
    await save();
    // El diálogo de KDE pregunta él mismo: no se pregunta dos veces.
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    attachmentFiles.asksToReplace = true;
    await save();
    expect(find.text('Reemplazar'), findsNothing);
    expect(file.readAsStringSync(), contains('Tizas'));
    file.writeAsStringSync('lo mío');
    attachmentFiles.asksToReplace = false;
    await save();
    await t.tap(find.text('Reemplazar'));
    await t.pumpAndSettle();
    expect(file.readAsStringSync(), contains('Tizas'));
  });
}
