import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _archive = Folder(path: 'Ar', name: 'Ar', kind: FolderKind.archive);
const _trash = Folder(path: 'Pa', name: 'Pa', kind: FolderKind.trash);

class _Fake extends FakeAccount {
  _Fake() {
    folders = const [inboxFolder, _archive, _trash];
    copy['INBOX'] = [for (var i = 40; i > 0; i--) _note(i, inboxFolder)];
    copy['Pa'] = [_note(7, _trash)];
  }
  static Note _note(int uid, Folder f) => Note(
    uid,
    1,
    f,
    false,
    'Mensaje $uid',
    DateTime.now().subtract(Duration(minutes: 90 - uid)),
    const [Person('Uno', 'uno@educa.madrid.org', 'Remitente')],
    to: const [
      Person('', 'ficticio@educa.madrid.org', ''),
      Person('', 'dos@educa.madrid.org', ''),
    ],
  );
  int updates = 0;
  @override
  Future<void> sync(Folder f, {required bool asked}) async => updates++;
  @override
  Future<Content> read(Note n) async {
    setSeen([n], true);
    return plainContent('Texto de ${n.uid}');
  }
}

void _desktop(String what, Future<void> Function(WidgetTester t) test) =>
    testWidgets(what, (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await test(t);
        await t.pump(const Duration(seconds: 12));
        await t.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

Future<_Fake> _open(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1250, 810);
  addTearDown(t.view.reset);
  final a = _Fake();
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  return a;
}

Future<void> _key(
  WidgetTester t,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? hold,
  String? character,
}) async {
  if (hold != null) await t.sendKeyDownEvent(hold);
  await t.sendKeyEvent(key, character: character);
  if (hold != null) await t.sendKeyUpEvent(hold);
  await t.pumpAndSettle();
}

const _control = LogicalKeyboardKey.controlLeft;
const _shift = LogicalKeyboardKey.shiftLeft;

void main() {
  final search = find.byType(EditableText).first;
  bool shown(WidgetTester t, String text) {
    final at = t.getRect(find.text(text).first);
    return at.top >= 0 && at.bottom <= 810;
  }

  _desktop('Las flechas recorren la lista sin perder de vista el mensaje', (
    t,
  ) async {
    await _open(t);
    await _key(t, LogicalKeyboardKey.arrowDown);
    expect(find.text('Texto de 40'), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await _key(t, LogicalKeyboardKey.arrowDown);
    }
    expect(find.text('Texto de 20'), findsOneWidget);
    expect(shown(t, 'Mensaje 20'), isTrue);
    for (var i = 0; i < 25; i++) {
      await _key(t, LogicalKeyboardKey.arrowUp);
    }
    // Al llegar al principio se queda en él.
    expect(find.text('Texto de 40'), findsOneWidget);
    expect(shown(t, 'Mensaje 40'), isTrue);
  });
  _desktop('Archivar, papelera y seguir por el que queda en su sitio', (
    t,
  ) async {
    final a = await _open(t);
    // Sin nada abierto no hacen nada.
    await _key(t, LogicalKeyboardKey.keyA);
    await _key(t, LogicalKeyboardKey.delete);
    expect(find.text('Deshacer'), findsNothing);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.keyA);
    expect(find.text('Mensaje archivado.'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.arrowDown);
    expect(find.text('Texto de 38'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.delete);
    await t.pump(const Duration(seconds: 7));
    await t.pumpAndSettle();
    expect(a.done, ['mover 39 a Ar', 'mover 38 a Pa']);
  });
  _desktop('En la papelera, Supr pregunta antes de eliminar', (t) async {
    final a = await _open(t);
    await t.tap(find.text('Papelera').first);
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.delete);
    expect(find.text('¿Eliminar este mensaje?'), findsOneWidget);
    // Con la pregunta delante, las teclas no llegan a la lista.
    await _key(t, LogicalKeyboardKey.keyU);
    expect(a.done, isEmpty);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(a.done, isEmpty);
  });
  _desktop('Responder, a todos, reenviar y redactar', (t) async {
    await _open(t);
    await _key(t, LogicalKeyboardKey.arrowDown);
    for (final (key, hold, subject, people) in [
      (LogicalKeyboardKey.keyR, null, 'Re: Mensaje 40', 1),
      (LogicalKeyboardKey.keyR, _shift, 'Re: Mensaje 40', 2),
      (LogicalKeyboardKey.keyF, null, 'Fwd: Mensaje 40', 0),
      (LogicalKeyboardKey.keyN, _control, '', 0),
    ]) {
      await _key(t, key, hold: hold);
      final page = t.widget<Compose>(find.byType(Compose));
      expect(page.subject, subject);
      expect(page.to.length, people);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
    }
  });
  _desktop('U marca como leído o no leído', (t) async {
    final a = await _open(t);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.keyU);
    expect(a.done, ['marcar 40 false']);
    // Se cierra: abierto volvería a contar como leído.
    expect(find.text('Selecciona un mensaje'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.keyA, hold: _control);
    await _key(t, LogicalKeyboardKey.keyU);
    expect(a.notes(inboxFolder).every((n) => n.seen), isTrue);
  });
  _desktop('Escribiendo en el buscador, las letras son letras', (t) async {
    final a = await _open(t);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.keyF, hold: _control);
    expect(t.widget<EditableText>(search).focusNode.hasFocus, isTrue);
    await t.enterText(search, 'mensaje 3');
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.keyA);
    await _key(t, LogicalKeyboardKey.delete);
    await _key(t, LogicalKeyboardKey.keyR);
    expect(find.byType(Compose), findsNothing);
    expect(a.done, isEmpty);
    expect(find.text('Deshacer'), findsNothing);
    await _key(t, LogicalKeyboardKey.escape);
    expect(t.widget<EditableText>(search).controller.text, isEmpty);
    expect(t.widget<EditableText>(search).focusNode.hasFocus, isFalse);
    // Y otra vez cierra el mensaje.
    expect(find.text('Texto de 40'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Texto de 40'), findsNothing);
  });
  _desktop('F5 actualiza y F1, ? y el menú enseñan la ayuda', (t) async {
    final a = await _open(t);
    final before = a.updates;
    await _key(t, LogicalKeyboardKey.f5);
    expect(a.updates, greaterThan(before));
    final help = find.text('Seleccionar hasta ese');
    Future<void> close() async {
      expect(help, findsOneWidget);
      await t.tap(find.text('Cerrar'));
      await t.pumpAndSettle();
    }

    await _key(t, LogicalKeyboardKey.f1);
    await close();
    await _key(t, LogicalKeyboardKey.slash, character: '?');
    await close();
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Atajos de teclado'));
    await t.pumpAndSettle();
    await close();
  });
  _desktop('Ctrl+Intro envía', (t) async {
    final a = await _open(t);
    await _key(t, LogicalKeyboardKey.keyN, hold: _control);
    await t.enterText(find.byType(EditableText).first, 'eva@example.org');
    await t.enterText(find.byType(EditableText).at(1), 'Hola');
    await t.enterText(find.byType(EditableText).last, 'Texto');
    await _key(t, LogicalKeyboardKey.enter, hold: _control);
    expect(find.byType(Compose), findsNothing);
    await t.pump(Account.hold);
    await t.pumpAndSettle();
    expect(a.done, ['enviar']);
  });
  testWidgets('En el móvil no se ofrecen', (t) async {
    await _open(t);
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Atajos de teclado'), findsNothing);
  });
}
