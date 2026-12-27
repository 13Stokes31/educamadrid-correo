import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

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

void main() {
  for (final width in [390.0, 1250.0]) {
    testWidgets('Se abren todas las carpetas a $width px', (t) async {
      size(t, width);
      await t.pumpWidget(app(Home([Account.sample()..fill()])));
      await side(t, 'Papelera');
      expect(find.text('Novedades de enero'), findsOneWidget);
      expect(find.text('Reunión de coordinación'), findsNothing);
      await side(t, 'Cursos / 4.º ESO');
      expect(find.text('Ejercicios de repaso'), findsOneWidget);
      await side(t, 'Archivo');
      expect(find.text('Acta de la reunión de tutores'), findsOneWidget);
    });
  }
  testWidgets('Cada carpeta se pide al abrirla y enseña su error', (t) async {
    size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(app(Home([a])));
    await t.pumpAndSettle();
    expect(a.asked, ['INBOX', 'Sent']);
    await side(t, 'Papelera');
    expect(find.text('Sin actualizar · Fallo de prueba'), findsOneWidget);
    await side(t, 'Entrada');
    expect(find.textContaining('Fallo de prueba'), findsNothing);
    expect(find.text('En INBOX'), findsOneWidget);
    expect(a.asked, ['INBOX', 'Sent', 'Trash', 'INBOX']);
  });
  testWidgets('Entrada sigue marcada con el nombre que da el servidor', (
    t,
  ) async {
    size(t, 1250);
    final a = _Fake()
      ..entry = const Folder(
        path: 'INBOX',
        name: 'INBOX',
        kind: FolderKind.inbox,
      );
    await a.refresh(inboxFolder);
    await t.pumpWidget(app(Home([a])));
    await t.pumpAndSettle();
    expect(
      t.getSemantics(aside('Entrada')),
      isSemantics(isSelected: true, label: 'Entrada'),
    );
  });
  testWidgets('Actualizar prueba una sola vez una contraseña rechazada', (
    t,
  ) async {
    size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(app(Home([a])));
    await t.pumpAndSettle();
    a.logins = 0;
    a.rejects = true;
    await pull(t);
    expect(a.logins, 1);
  });
  testWidgets('La barra de carga no mueve la pantalla', (t) async {
    size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(app(Home([a])));
    await t.pumpAndSettle();
    final before = t.getTopLeft(find.text('En INBOX'));
    a.wait = Completer();
    await t.tap(aside('Entrada'));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(t.getTopLeft(find.text('En INBOX')), before);
    a.wait!.complete();
    await t.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(t.getTopLeft(find.text('En INBOX')), before);
  });
}
