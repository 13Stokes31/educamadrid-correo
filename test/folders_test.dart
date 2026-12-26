import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _sent = Folder(path: 'Sent', name: 'Sent', kind: FolderKind.sent);
const _trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);

// Cuenta real sin red: responde lo que se le diga para cada carpeta.
class _Fake extends FakeAccount {
  _Fake() : super('ficticio', '');
  final asked = <String>[];
  Folder entry = inboxFolder;
  bool rejects = false;
  int logins = 0;
  Completer<void>? wait;
  void _login() {
    logins++;
    if (rejects) throw 'El servidor $deniedText.';
  }

  @override
  Future<void> loadFolders({bool asked = false}) async {
    _login();
    folders = [entry, _sent, _trash];
  }

  @override
  Future<List<Note>> fetch(Folder f) async {
    asked.add(f.path);
    _login();
    await wait?.future;
    if (f == _trash) throw 'Fallo de prueba';
    return [
      Note(1, 1, f, true, 'En ${f.path}', DateTime.now(), const [
        Person('Uno', 'uno@educa.madrid.org', 'Remitente'),
      ]),
    ];
  }
}

void _size(WidgetTester t, double width) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
}

void main() {
  for (final width in [390.0, 1250.0]) {
    testWidgets('Se abren todas las carpetas a $width px', (t) async {
      _size(t, width);
      await t.pumpWidget(MaterialApp(home: Home([Account.sample()..fill()])));
      Future<void> open(String folder) async {
        if (width < 760) {
          await t.tap(find.text('Carpetas'));
          await t.pumpAndSettle();
        }
        await t.tap(find.text(folder).last);
        await t.pumpAndSettle();
      }

      await open('Papelera');
      expect(find.text('Novedades de enero'), findsOneWidget);
      expect(find.text('Reunión de coordinación'), findsNothing);
      await open('Cursos / 4.º ESO');
      expect(find.text('Ejercicios de repaso'), findsOneWidget);
      await open('Archivo');
      expect(find.text('Acta de la reunión de tutores'), findsOneWidget);
    });
  }
  testWidgets('Cada carpeta se pide al abrirla y enseña su error', (t) async {
    _size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    expect(a.asked, ['INBOX', 'Sent']);
    await t.tap(find.text('Papelera'));
    await t.pumpAndSettle();
    expect(find.text('Sin actualizar · Fallo de prueba'), findsOneWidget);
    await t.tap(find.text('Entrada').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Fallo de prueba'), findsNothing);
    expect(find.text('En INBOX'), findsOneWidget);
    expect(a.asked, ['INBOX', 'Sent', 'Trash', 'INBOX']);
  });
  testWidgets('Entrada sigue marcada con el nombre que da el servidor', (
    t,
  ) async {
    _size(t, 1250);
    final a = _Fake()
      ..entry = const Folder(
        path: 'INBOX',
        name: 'INBOX',
        kind: FolderKind.inbox,
      );
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    final tile = t.widget<ListTile>(find.widgetWithText(ListTile, 'Entrada'));
    expect(tile.selected, isTrue);
  });
  testWidgets('Actualizar prueba una sola vez una contraseña rechazada', (
    t,
  ) async {
    _size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    a.logins = 0;
    a.rejects = true;
    await t.tap(find.byTooltip('Actualizar'));
    await t.pumpAndSettle();
    expect(a.logins, 1);
  });
  testWidgets('La barra de carga no mueve la pantalla', (t) async {
    _size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    // En el lateral basta el usuario: el dominio es siempre el mismo.
    expect(find.text('ficticio'), findsOneWidget);
    expect(find.textContaining('ficticio@'), findsNothing);
    final before = t.getTopLeft(find.text('En INBOX'));
    a.wait = Completer();
    await t.tap(find.widgetWithText(ListTile, 'Entrada'));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(t.getTopLeft(find.text('En INBOX')), before);
    a.wait!.complete();
    await t.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(t.getTopLeft(find.text('En INBOX')), before);
  });
}
