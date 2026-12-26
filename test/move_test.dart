import 'package:flutter/foundation.dart';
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
    if (f == _trash)
      for (final u in trash)
        Note(u, 1, f, true, 'Tirado $u', DateTime.now(), const []),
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

  // Lo que hay en la papelera del servidor.
  List<int> trash = [];
  @override
  Future<void> eraseOnServer(
    Folder f,
    int uid,
    int validity, {
    bool all = false,
  }) async {
    if (error != null) throw error!;
    moved.add('${f.path} ${all ? 'hasta' : 'solo'} $uid');
    trash = [
      for (final u in trash)
        if (all ? u > uid : u != uid) u,
    ];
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

  group('Papelera', () {
    Future<_Fake> open(WidgetTester t, double width) async {
      size(t, width);
      final a = _Fake()..trash = [4, 5, 6];
      await t.pumpWidget(MaterialApp(home: Home([a])));
      await t.pumpAndSettle();
      // Fuera de la papelera no se ofrece.
      expect(find.text('Vaciar'), findsNothing);
      if (width < 760) {
        await t.tap(find.text('Carpetas'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Papelera').last);
      await t.pumpAndSettle();
      return a;
    }

    Finder dialog(String label) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(label),
    );
    Future<void> press(WidgetTester t, Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    for (final width in [390.0, 1250.0]) {
      testWidgets('Eliminar un mensaje pregunta antes, a $width px', (t) async {
        final a = await open(t, width);
        final button = width < 760
            ? find.byTooltip('Eliminar')
            : find.text('Eliminar');
        await press(t, find.text('Tirado 5'));
        await press(t, button);
        await press(t, dialog('Cancelar'));
        // Sigue abierto y no se ha tocado nada.
        expect(button, findsOneWidget);
        expect(a.moved, isEmpty);
        await press(t, button);
        await press(t, dialog('Eliminar'));
        expect(a.moved, ['Trash solo 5']);
        expect(find.text('Mensaje eliminado.'), findsOneWidget);
        expect(find.text('Tirado 5'), findsNothing);
        expect(find.text('Tirado 4'), findsOneWidget);
      });
      testWidgets('Vaciarla pregunta antes, a $width px', (t) async {
        final a = await open(t, width);
        await press(t, find.text('Vaciar'));
        await press(t, dialog('Cancelar'));
        expect(a.moved, isEmpty);
        await press(t, find.text('Vaciar'));
        // Llega otro mientras se confirma: no se había visto y se queda.
        a.trash.add(7);
        await press(t, dialog('Vaciar'));
        expect(a.moved, ['Trash hasta 6']);
        expect(a.trash, [7]);
        expect(find.textContaining('Tirado'), findsNothing);
        expect(find.text('Vaciar'), findsNothing);
      });
    }
    testWidgets('Si falla lo dice y los mensajes siguen ahí', (t) async {
      (await open(t, 1250)).error = 'Sin conexión.';
      await press(t, find.text('Vaciar'));
      await press(t, dialog('Vaciar'));
      expect(find.text('Sin conexión.'), findsOneWidget);
      expect(find.text('Tirado 4'), findsOneWidget);
    });
    testWidgets('Lo que se acaba de sacar no se elimina al vaciarla', (
      t,
    ) async {
      final a = await open(t, 1250);
      await press(t, find.text('Tirado 5'));
      await press(t, find.text('Mover a Entrada'));
      // El servidor no contesta: el mensaje sigue en la papelera y no se vacía.
      a.error = 'Sin conexión.';
      await press(t, find.text('Vaciar'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Sin conexión.'), findsOneWidget);
      a.error = null;
      await press(t, find.text('Tirado 5'));
      await press(t, find.text('Mover a Entrada'));
      await press(t, find.text('Vaciar'));
      await press(t, dialog('Vaciar'));
      expect(a.moved, ['Trash/5 -> INBOX', 'Trash hasta 6']);
    });
  });
  group('Deslizar en Android', () {
    const subject = 'Reunión de coordinación';
    Future<Account> demo(WidgetTester t) async {
      size(t, 390);
      final a = Account.sample()..fill();
      await t.pumpWidget(MaterialApp(home: Home([a])));
      return a;
    }

    Future<void> swipe(WidgetTester t, String text, double dx) async {
      await t.drag(find.text(text), Offset(dx, 0));
      await t.pumpAndSettle();
    }

    List<String> inside(Account a, FolderKind kind) => [
      for (final n in a.notes(a.folderFor(kind))) n.subject,
    ];
    for (final (dx, kind, says) in [
      (300.0, FolderKind.archive, 'Mensaje archivado.'),
      (-300.0, FolderKind.trash, 'Mensaje movido a la papelera.'),
    ]) {
      testWidgets('A ${dx > 0 ? 'la derecha' : 'la izquierda'}: $says', (
        t,
      ) async {
        final a = await demo(t);
        await swipe(t, subject, dx);
        expect(find.text(subject), findsNothing);
        expect(find.text(says), findsOneWidget);
        await t.tap(find.text('Deshacer'));
        await t.pumpAndSettle();
        expect(find.text(subject), findsOneWidget);
        // Después de deshacer se puede volver a deslizar.
        await swipe(t, subject, dx);
        await t.pump(undo);
        await t.pumpAndSettle();
        expect(inside(a, kind), contains(subject));
        expect(inside(a, FolderKind.inbox), isNot(contains(subject)));
      });
    }
    testWidgets('Un poco no basta, y en la papelera ya no se borra', (t) async {
      final a = await demo(t);
      await swipe(t, subject, 90);
      await swipe(t, subject, -90);
      expect(find.text(subject), findsOneWidget);
      await swipe(t, subject, -300);
      await t.pump(undo);
      await t.pumpAndSettle();
      await t.tap(find.text('Carpetas'));
      await t.pumpAndSettle();
      await t.tap(find.text('Papelera').last);
      await t.pumpAndSettle();
      await swipe(t, subject, -300);
      expect(find.text(subject), findsOneWidget);
      expect(inside(a, FolderKind.trash), contains(subject));
    });
    testWidgets('En el ordenador no se desliza', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await demo(t);
      await swipe(t, subject, -300);
      expect(find.text(subject), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
