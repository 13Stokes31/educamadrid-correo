import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);

// Cuenta real sin red, que anota lo que se movería en el servidor.
class _Fake extends FakeAccount {
  _Fake() : super('ficticio', '');
  final moved = <String>[];
  String? error;
  // Lo que tarda el servidor.
  Future<void>? slow;
  @override
  Future<void> loadFolders({bool asked = false}) async =>
      folders = const [inboxFolder, _trash];
  @override
  Future<List<Note>> fetch(Folder f) async => [
    if (f == inboxFolder)
      Note(1, 1, f, true, 'Claustro', DateTime.now(), const [
        Person('Uno', 'uno@educa.madrid.org', 'Remitente'),
      ]),
  ];
  @override
  Future<Content> read(Note n) async => plainContent('Hola');
  @override
  Future<void> moveOnServer(Note n, Folder to) async {
    if (error != null) throw error!;
    await slow;
    if (closed) throw 'Esta cuenta ya está cerrada.';
    moved.add('${n.folder.path}/${n.uid} -> ${to.path}');
  }
}

void main() {
  void size(WidgetTester t, double width) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 810);
    addTearDown(t.view.reset);
  }

  const undo = Duration(seconds: 7);

  for (final width in [390.0, 1250.0]) {
    testWidgets('Archivar, deshacer y recuperar a $width px', (t) async {
      size(t, width);
      await t.pumpWidget(MaterialApp(home: Home([Account.sample()..fill()])));
      // En estrecho son iconos con descripción.
      Finder button(String label) =>
          width < 760 ? find.byTooltip(label) : find.text(label);
      Future<void> act(String subject, String label) async {
        await t.tap(find.text(subject));
        await t.pumpAndSettle();
        await t.tap(button(label));
        await t.pumpAndSettle();
      }

      Future<void> go(String folder) async {
        if (width < 760) {
          await t.tap(find.text('Carpetas'));
          await t.pumpAndSettle();
        }
        await t.tap(find.text(folder).last);
        await t.pumpAndSettle();
      }

      const subject = 'Reunión de coordinación';
      await act(subject, 'Archivar');
      expect(find.text(subject), findsNothing);
      await t.tap(find.text('Deshacer'));
      await t.pumpAndSettle();
      expect(find.text(subject), findsOneWidget);
      await t.pump(undo);
      expect(find.text(subject), findsOneWidget);

      await act(subject, 'Mover a la papelera');
      await t.pump(undo);
      await t.pumpAndSettle();
      expect(find.text('Deshacer'), findsNothing);
      await go('Papelera');
      expect(find.text(subject), findsOneWidget);
      await t.tap(find.text(subject));
      await t.pumpAndSettle();
      expect(button('Mover a la papelera'), findsNothing);
      await t.tap(button('Mover a Entrada'));
      await t.pumpAndSettle();
      await t.pump(undo);
      await t.pumpAndSettle();
      expect(find.text(subject), findsNothing);
    });
  }

  Future<_Fake> open(WidgetTester t) async {
    size(t, 1250);
    final a = _Fake();
    await a.refresh(inboxFolder);
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    await t.tap(find.text('Claustro'));
    await t.pumpAndSettle();
    return a;
  }

  testWidgets('El servidor no se toca mientras se pueda deshacer', (t) async {
    final a = await open(t);
    await t.tap(find.text('Mover a la papelera'));
    await t.pump(const Duration(seconds: 3));
    expect(a.moved, isEmpty);
    await t.pump(const Duration(seconds: 4));
    expect(a.moved, ['INBOX/1 -> Trash']);
  });
  testWidgets('Si falla, el mensaje vuelve a la lista y se avisa', (t) async {
    final a = await open(t);
    a.error = 'Fallo de prueba';
    await t.tap(find.text('Mover a la papelera'));
    await t.pump();
    expect(find.text('Claustro'), findsNothing);
    await t.pump(undo);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Claustro'), findsOneWidget);
    expect(find.text('Fallo de prueba'), findsOneWidget);
  });
  testWidgets('Al cerrar la sesión no se pierde el movimiento', (t) async {
    final a = await open(t);
    a.slow = Future<void>.delayed(const Duration(seconds: 2));
    await t.tap(find.text('Mover a la papelera'));
    await t.pump();
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cerrar sesión'));
    await t.pump();
    expect(a.closed, isFalse);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(a.moved, ['INBOX/1 -> Trash']);
    expect(a.closed, isTrue);
  });
  testWidgets('Al cerrar la ventana tampoco', (t) async {
    final a = await open(t);
    await t.tap(find.text('Mover a la papelera'));
    await t.pump();
    await t.binding.handleRequestAppExit();
    expect(a.moved, ['INBOX/1 -> Trash']);
  });
  testWidgets('Al salir de la aplicación en el móvil tampoco', (t) async {
    final a = await open(t);
    await t.tap(find.text('Mover a la papelera'));
    await t.pump();
    // Android puede cerrarla después sin avisar.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pump();
    expect(a.moved, ['INBOX/1 -> Trash']);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
  });
}
