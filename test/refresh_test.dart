import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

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
class _Fake extends FakeAccount {
  _Fake() : super('ficticio', '');
  int asked = 0;
  List<Note> server = [];
  String? error;
  Completer<void>? wait;
  @override
  Future<void> loadFolders({bool asked = false}) async {}
  @override
  Future<List<Note>> fetch(Folder f) async {
    asked++;
    final rows = [...server];
    await wait?.future;
    if (error != null) throw error!;
    return rows;
  }

  int opened = 0;
  @override
  Future<Content> read(Note n) async {
    opened++;
    if (error != null) throw error!;
    return plainContent('Texto de ${n.subject}');
  }
}

// Tarda en leer la copia.
class _Slow extends FakeAccount {
  int asked = 0;
  Completer<void>? wait;
  @override
  Future<(List<Note>, bool, int)> list(Folder f, int most) async {
    asked++;
    final rows = await super.list(f, most);
    await wait?.future;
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
    final a = _Slow()..copy['INBOX'] = [_note(1, 'Primero', seen: false)];
    await a.reload(inboxFolder);
    final n = a.notes(inboxFolder).single;
    a.asked = 0;
    a.wait = Completer();
    final refreshing = a.reload(inboxFolder);
    a.setSeen([n], true);
    a.copy['INBOX'] = [_note(1, 'Primero')];
    a.wait!.complete();
    await refreshing;
    expect(a.asked, 2);
    expect(a.notes(inboxFolder).single.seen, isTrue);
  });
  testWidgets('Al abrir se ve lo descargado sin esperar a la red', (t) async {
    final a = _Fake()
      ..copy['INBOX'] = [_note(1, 'De ayer')]
      ..wait = Completer();
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pump();
    await t.pump();
    expect(find.text('De ayer'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    // Sin red se queda lo que había, y se dice.
    a.error = 'Sin red';
    a.wait!.complete();
    await t.pumpAndSettle();
    expect(find.text('De ayer'), findsOneWidget);
    expect(find.textContaining('Sin actualizar · Sin red'), findsOneWidget);
  });
  testWidgets('El motor avisa y la lista cambia sin pedir nada', (t) async {
    final a = await open(t);
    a.copy['INBOX'] = [_note(2, 'Recién llegado'), _note(1, 'Primero')];
    a.tell!(const News(kind: NewsKind.mail, folder: 'INBOX'));
    await t.pumpAndSettle();
    expect(find.text('Recién llegado'), findsOneWidget);
    expect(a.asked, 0);
  });
  testWidgets('Se dice que no hay red, y al volver se pone al día', (t) async {
    final a = await open(t);
    a.error = 'Sin red';
    a.tell!(const News(kind: NewsKind.offline, folder: ''));
    await t.pumpAndSettle();
    expect(find.textContaining('Sin red'), findsOneWidget);
    expect(find.text('Primero'), findsOneWidget);
    a.error = null;
    a.server = [_note(2, 'De mientras'), ...a.server];
    a.tell!(const News(kind: NewsKind.online, folder: ''));
    await t.pumpAndSettle();
    expect(find.textContaining('Sin red'), findsNothing);
    expect(find.text('De mientras'), findsOneWidget);
  });
  testWidgets('En segundo plano no se espera correo', (t) async {
    final a = await open(t);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    expect(a.resting, isTrue);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    expect(a.resting, isFalse);
    await t.pumpAndSettle();
  });
  for (final width in [1250.0, 420.0]) {
    testWidgets('Lo que no se pudo abrir se abre al volver la red, a $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 810);
      addTearDown(t.view.reset);
      final a = await open(t);
      a.error = 'Sin red';
      a.tell!(const News(kind: NewsKind.offline, folder: ''));
      await t.pumpAndSettle();
      await t.tap(find.text('Primero'));
      await t.pumpAndSettle();
      expect(find.text('Sin red'), findsOneWidget);
      a.error = null;
      a.tell!(const News(kind: NewsKind.online, folder: ''));
      await t.pumpAndSettle();
      expect(find.text('Sin red'), findsNothing);
      expect(find.text('Texto de Primero'), findsOneWidget);
      expect(a.opened, 2);
      // Lo ya abierto, o cerrado, no se vuelve a pedir.
      a.tell!(const News(kind: NewsKind.online, folder: ''));
      await t.pumpAndSettle();
      expect(a.opened, 2);
    });
  }
}
