import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _archive = Folder(path: 'Ar', name: 'Ar', kind: FolderKind.archive);
const _trash = Folder(path: 'Pa', name: 'Pa', kind: FolderKind.trash);

Note _note(int uid, Folder f, String subject, {bool seen = true}) => Note(
  uid,
  1,
  f,
  seen,
  subject,
  DateTime.now().subtract(Duration(minutes: uid)),
  const [Person('Uno', 'uno@educa.madrid.org', 'Remitente')],
);

class _Fake extends FakeAccount {
  _Fake([super.user]) {
    folders = const [_trash, inboxFolder, _archive];
    copy['INBOX'] = [_note(1, inboxFolder, 'Claustro')];
  }
  @override
  Future<void> sync(Folder f, {required bool asked}) async {}
  @override
  Future<Content> read(Note n) async {
    setSeen([n], true);
    return plainContent('Texto encontrado');
  }

  // Lo que tarda en contestar cada carpeta y lo que hay en ella.
  final slow = <String, Completer<void>>{};
  bool many = false;
  final asked = <String>[];
  @override
  Future<(List<Note>, bool)> searchServer(Folder f, String text) async {
    asked.add('${f.path}: $text');
    await slow[f.path]?.future;
    if (down != null) throw down!;
    return (
      [
        if (f == _archive) _note(9, f, 'Acta de junio de $user', seen: false),
        if (f == inboxFolder && text == 'junio') _note(4, f, 'Otra cosa'),
      ],
      many && f == _archive,
    );
  }
}

Future<void> _press(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _open(
  WidgetTester t,
  List<Account> accounts, {
  double width = 1250,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Home(accounts)));
  await t.pumpAndSettle();
}

final _box = find.byType(EditableText).first;

void main() {
  for (final width in [390.0, 1250.0]) {
    testWidgets('Se busca en todas las carpetas a $width px', (t) async {
      final a = _Fake();
      await _open(t, [a], width: width);
      await t.enterText(_box, 'junio');
      await t.pumpAndSettle();
      // Mientras se escribe solo se filtra: no se pregunta al servidor.
      expect(find.text('Claustro'), findsNothing);
      expect(a.asked, isEmpty);
      await _press(t, find.text('Buscar en todo el correo'));
      expect(a.asked, ['INBOX: junio', 'Ar: junio', 'Pa: junio']);
      expect(find.text('Resultados'), findsOneWidget);
      // Sale también lo que no lo lleva en el asunto, y de qué carpeta es.
      expect(find.text('Otra cosa'), findsOneWidget);
      expect(find.text('Acta de junio de ficticio'), findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Acta de junio de ficticio'),
            matching: find.byType(ListTile),
          ),
          matching: find.text('Archivo'),
        ),
        findsOneWidget,
      );
      await _press(t, find.text('Acta de junio de ficticio'));
      expect(find.text('Texto encontrado'), findsOneWidget);
      if (width < 760) await _press(t, find.byType(BackButton));
      expect(a.hits.every((n) => n.seen), isTrue);
      await _press(t, find.byTooltip('Borrar la búsqueda'));
      expect(find.text('Claustro'), findsOneWidget);
      expect(find.text('Otra cosa'), findsNothing);
    });
  }
  testWidgets('Los resultados salen según llegan, y Intro también busca', (
    t,
  ) async {
    final a = _Fake()..many = true;
    a.slow['Pa'] = Completer();
    await _open(t, [a]);
    await t.enterText(_box, 'junio');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pump();
    await t.pump();
    expect(find.text('Acta de junio de ficticio'), findsOneWidget);
    expect(find.text('Buscando en las demás carpetas…'), findsOneWidget);
    a.slow['Pa']!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('Hay más'), findsOneWidget);
  });
  testWidgets('Lo que llega tarde de otra búsqueda no se enseña', (t) async {
    final a = _Fake();
    final slow = a.slow['Ar'] = Completer<void>();
    await _open(t, [a]);
    await t.enterText(_box, 'junio');
    await _press2(t, 'Buscar en todo el correo');
    await t.enterText(_box, 'claus');
    await t.pump();
    slow.complete();
    await t.pumpAndSettle();
    expect(find.text('Claustro'), findsOneWidget);
    expect(find.text('Acta de junio de ficticio'), findsNothing);
    expect(a.hits, isEmpty);
  });
  testWidgets('Lo encontrado se puede archivar o mover', (t) async {
    final a = _Fake();
    await _open(t, [a], width: 390);
    await t.enterText(_box, 'junio');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.longPress(find.text('Otra cosa'));
    await t.pumpAndSettle();
    await _press(t, find.text('Acta de junio de ficticio'));
    await _press(t, find.byTooltip('Mover a la papelera'));
    expect(find.text('Otra cosa'), findsNothing);
    await t.pump(const Duration(seconds: 7));
    await t.pumpAndSettle();
    // Cada uno desde su carpeta.
    expect(a.done, ['mover 4 a Pa', 'mover 9 a Pa']);
    expect(find.text('Otra cosa'), findsNothing);
  });
  testWidgets('Sin red lo dice y no sigue con las demás carpetas', (t) async {
    final a = _Fake()..down = 'Sin conexión.';
    await _open(t, [a]);
    await t.enterText(_box, 'junio');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(a.asked.length, 1);
    expect(find.text('Búsqueda sin terminar · Sin conexión.'), findsOneWidget);
  });
  testWidgets('Con todas las cuentas juntas se busca en todas', (t) async {
    final ana = _Fake('ana'), tic = _Fake('tic');
    await _open(t, [ana, tic]);
    await t.enterText(_box, 'junio');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Acta de junio de ana'), findsOneWidget);
    expect(find.text('Acta de junio de tic'), findsOneWidget);
    await _press(t, find.text('Archivo').first);
    expect(find.text('Acta de junio de tic'), findsNothing);
  });
  testWidgets('Sin la tilde también salen, y no se repiten', (t) async {
    final a = _Fake();
    a.copy['Ar'] = [
      _note(9, _archive, 'Acta de junio de ficticio'),
      _note(8, _archive, 'Reunión de junio'),
    ];
    await _open(t, [a]);
    await t.enterText(_box, 'JUNIO reunion');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Reunión de junio'), findsOneWidget);
    await t.enterText(_box, 'acta');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Acta de junio de ficticio'), findsOneWidget);
  });
  testWidgets('En la demo también se busca en el texto', (t) async {
    await _open(t, [Account.sample()..fill()]);
    await t.enterText(_box, 'calendario');
    await t.pumpAndSettle();
    expect(find.text('Reunión de coordinación'), findsNothing);
    await _press(t, find.text('Buscar en todo el correo'));
    expect(find.text('Reunión de coordinación'), findsOneWidget);
    expect(find.text('Calendario de evaluaciones'), findsOneWidget);
  });
}

// Sin esperar a que termine lo que se mueve: la búsqueda sigue en marcha.
Future<void> _press2(WidgetTester t, String text) async {
  await t.pump();
  await t.tap(find.text(text));
  await t.pump();
}
