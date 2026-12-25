import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

Note _note(int uid, String subject, {bool seen = true}) => Note(
  uid,
  1,
  inboxFolder,
  seen,
  subject,
  DateTime.now(),
  const [Person('Uno', 'uno@educa.madrid.org', 'Remitente')],
);

// Cuenta real sin red: cada petición devuelve la lista del momento o un error.
class _Fake extends Account {
  _Fake() : super('ficticio', '');
  int asked = 0;
  List<Note> server = [];
  String? error;
  Completer<void>? wait;
  @override
  Future<void> loadFolders() async {}
  @override
  Future<List<Note>> list(Folder f) async {
    asked++;
    final rows = [...server];
    await wait?.future;
    if (error != null) throw error!;
    return rows;
  }
}

void main() {
  const wait = Duration(minutes: 3);

  Future<_Fake> open(WidgetTester t) async {
    final a = _Fake()..server = [_note(1, 'Primero')];
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    a.asked = 0;
    return a;
  }

  testWidgets('La lista se actualiza sola y en silencio', (t) async {
    final a = await open(t);
    a.server = [_note(2, 'Nuevo'), ...a.server];
    a.wait = Completer();
    await t.pump(wait);
    expect(a.asked, 1);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    a.wait!.complete();
    await t.pumpAndSettle();
    expect(find.text('Nuevo'), findsOneWidget);
  });
  testWidgets('Al volver a la ventana se actualiza, sin repetirse', (t) async {
    final a = await open(t);
    Future<void> back() async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    }

    await back();
    expect(a.asked, 1);
    await back();
    expect(a.asked, 1);
    await t.pump(const Duration(seconds: 31));
    await back();
    expect(a.asked, 2);
  });
  testWidgets('No insiste con una contraseña rechazada', (t) async {
    final a = await open(t);
    a.error = 'El servidor $deniedText.';
    await t.pump(wait);
    await t.pump(wait);
    await t.pump(wait);
    expect(a.asked, 1);
    expect(find.textContaining(deniedText), findsOneWidget);
    // Un fallo de red sí se vuelve a intentar.
    a.error = 'Sin red';
    await t.tap(find.byTooltip('Actualizar'));
    await t.pumpAndSettle();
    a.asked = 0;
    await t.pump(wait);
    expect(a.asked, 1);
  });
  test('Una lista antigua no pisa lo que se acaba de marcar', () async {
    final a = _Fake()..server = [_note(1, 'Primero', seen: false)];
    await a.refresh(inboxFolder);
    final n = a.notes(inboxFolder).single;
    a.asked = 0;
    a.wait = Completer();
    final refreshing = a.refresh(inboxFolder);
    a.setSeen(n, true);
    a.server = [_note(1, 'Primero')];
    a.wait!.complete();
    await refreshing;
    expect(a.asked, 2);
    expect(a.notes(inboxFolder).single.seen, isTrue);
  });
}
