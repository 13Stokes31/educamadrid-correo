import 'dart:ui' show AppExitResponse, AppLifecycleState;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _drafts = Folder(
  path: 'Borradores',
  name: 'Borradores',
  kind: FolderKind.drafts,
);
const _trash = Folder(
  path: 'Papelera',
  name: 'Papelera',
  kind: FolderKind.trash,
);

FakeAccount _account([String user = 'ana']) =>
    FakeAccount(user)..folders = const [inboxFolder, _drafts, _trash];

Future<void> _open(WidgetTester t, List<Account> accounts, {Clock? now}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1250, 810);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(home: Home(accounts, now: now ?? DateTime.now)),
  );
  await t.pumpAndSettle();
}

typedef Clock = DateTime Function();

Future<void> _press(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

Future<void> _write(WidgetTester t, String text) async {
  await t.enterText(find.byType(EditableText).last, text);
  await t.pump();
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

const _turn = Duration(seconds: 16);

// Con un solo borrador, escrito en la web.
class _Web extends FakeAccount {
  _Web() : super('ana') {
    folders = const [inboxFolder, _drafts, _trash];
  }
  @override
  Future<List<Note>> fetch(Folder f) async => [
    if (f.path == _drafts.path && !done.contains('mover 7 a Papelera'))
      Note(7, 1, _drafts, true, 'De la web', DateTime.now(), []),
  ];
}

void main() {
  group('En la demo', () {
    Future<Account> demo(WidgetTester t) async {
      final a = Account.sample()..fill();
      await _open(t, [a]);
      return a;
    }

    List<Note> kept(Account a) => a.notes(a.folderFor(FolderKind.drafts));

    testWidgets('Un borrador se sigue escribiendo y no se repite', (t) async {
      final a = await demo(t);
      expect(kept(a).length, 1);
      await _press(t, 'Redactar');
      await t.enterText(find.byType(EditableText).first, 'ines@example.org');
      await t.enterText(find.byType(EditableText).at(1), 'Excursión');
      await _write(t, 'Primera parte');
      await _back(t);
      expect(find.text('Guardado en Borradores.'), findsOneWidget);
      await _press(t, 'Borradores');
      await _press(t, 'Excursión');
      // Está todo, también la dirección que no se había confirmado.
      expect(find.byType(Compose), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Inés Soler'), findsOneWidget);
      expect(find.text('Primera parte'), findsOneWidget);
      await _write(t, 'Primera parte y segunda');
      await t.pump(_turn);
      await _write(t, 'Primera parte, segunda y tercera');
      await _back(t);
      expect(kept(a).length, 2);
      expect(kept(a).first.sample!.text, 'Primera parte, segunda y tercera');
      // Al enviarlo deja de ser un borrador.
      await _press(t, 'Excursión');
      await _press(t, 'Simular');
      await t.pump(Account.hold);
      await t.pumpAndSettle();
      expect(kept(a).length, 1);
      expect(a.outbox.first.title, 'Excursión');
    });
    testWidgets('Abrirlo y volver no cambia nada', (t) async {
      final a = await demo(t);
      final before = kept(a).single;
      await _press(t, 'Borradores');
      await _press(t, before.title);
      await _back(t);
      expect(kept(a).single, same(before));
      expect(find.textContaining('Guardado'), findsNothing);
    });
    testWidgets('Uno descartado queda en la papelera', (t) async {
      final a = await demo(t);
      await _press(t, 'Borradores');
      await _press(t, kept(a).single.title);
      await _press(t, 'Descartar');
      expect(find.text('Irá a la papelera.'), findsOneWidget);
      await _press(t, 'Descartar');
      expect(kept(a), isEmpty);
      final trash = a.notes(a.folderFor(FolderKind.trash));
      expect(trash.first.title, 'Lecturas para el segundo trimestre');
    });
    testWidgets('Descartar sin haber guardado avisa de que se pierde', (
      t,
    ) async {
      final a = await demo(t);
      await _press(t, 'Redactar');
      await _write(t, 'Nada');
      await _press(t, 'Descartar');
      expect(find.text('El texto se perderá.'), findsOneWidget);
      await _press(t, 'Seguir escribiendo');
      expect(find.text('Nada'), findsOneWidget);
      await _press(t, 'Descartar');
      await _press(t, 'Descartar');
      expect(find.byType(Compose), findsNothing);
      expect(kept(a).length, 1);
    });
  });

  testWidgets('Se guarda solo, y nada se mueve al hacerlo', (t) async {
    final a = _account();
    await _open(t, [a]);
    await _press(t, 'Redactar');
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect(a.done, isEmpty);
    await _write(t, 'Hola');
    final before = t.getRect(find.byType(EditableText).last);
    for (
      var i = 0;
      i < 160 && !find.text('Guardando…').evaluate().isNotEmpty;
      i++
    ) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Guardando…'), findsOneWidget);
    expect(t.getRect(find.byType(EditableText).last), before);
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Guardado en Borradores a las'), findsOneWidget);
    expect(t.getRect(find.byType(EditableText).last), before);
    expect(a.drafts.values.single.body, 'Hola');
    // Sin cambios no se vuelve a guardar.
    await t.pump(_turn);
    await t.pump(_turn);
    expect(a.done, ['guardar']);
  });
  testWidgets('Con adjuntos pesados se guarda menos a menudo', (t) async {
    final a = _account();
    await _open(t, [a]);
    await _press(t, 'Redactar');
    final state = t.state<ComposeState>(find.byType(Compose));
    state.files = [Attachment(name: 'a.pdf', data: Uint8List(12 << 20))];
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(seconds: 15));
    }
    expect(a.done, isEmpty);
    await t.pump(_turn);
    await t.pump(const Duration(seconds: 1));
    expect(a.done, ['guardar']);
  });
  testWidgets('Al enviar se quita el borrador', (t) async {
    final a = _account();
    await _open(t, [a]);
    await _press(t, 'Redactar');
    await t.enterText(find.byType(EditableText).first, 'uno@example.org');
    await t.enterText(find.byType(EditableText).at(1), 'Asunto');
    await _write(t, 'Hola');
    await t.pump(_turn);
    await t.pumpAndSettle();
    // Mientras no sale, no se toca.
    a.down = 'Sin red.';
    await _press(t, 'Enviar');
    expect(find.byType(Compose), findsNothing);
    await t.pump(Account.hold);
    await t.pumpAndSettle();
    expect(a.drafts.length, 1);
    a.down = null;
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(a.done, ['guardar', 'enviar']);
    expect(a.drafts, isEmpty);
  });
  testWidgets('Si no se puede guardar, volver atrás pregunta', (t) async {
    final a = _account()..down = 'Sin red.';
    await _open(t, [a]);
    await _press(t, 'Redactar');
    await _write(t, 'Hola');
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect(find.text('Sin guardar · Sin red.'), findsOneWidget);
    await _back(t);
    expect(find.text('No se ha podido guardar el borrador'), findsOneWidget);
    await _press(t, 'Seguir escribiendo');
    expect(find.text('Hola'), findsOneWidget);
    a.down = null;
    await _back(t);
    expect(find.byType(Compose), findsNothing);
    expect(a.drafts.values.single.body, 'Hola');
  });
  testWidgets('Al cambiar de cuenta, el borrador se va con ella', (t) async {
    final a = _account(), b = _account('tic');
    await _open(t, [a, b]);
    await _press(t, 'Redactar');
    await _write(t, 'Hola');
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect(a.drafts.length, 1);
    await t.tap(find.byType(DropdownButtonFormField<Account>));
    await t.pumpAndSettle();
    await _press(t, b.email);
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect((a.drafts.length, b.drafts.length), (0, 1));
  });
  testWidgets('Uno con formato pasa a la papelera solo si se cambia', (
    t,
  ) async {
    final a = _Web();
    a.opens = const OpenDraft(
      id: '<web@educa.madrid.org>',
      formatted: true,
      draft: Draft(
        name: '',
        to: [],
        cc: [],
        bcc: [Address(name: '', email: 'oculta@example.org')],
        subject: 'De la web',
        body: 'Hola',
        thread: '',
        attachments: [],
      ),
    );
    await _open(t, [a]);
    await _press(t, 'Borradores');
    await _press(t, 'De la web');
    expect(find.textContaining('tenía formato'), findsOneWidget);
    // La copia oculta que ya tenía se ve.
    expect(find.text('oculta@example.org'), findsOneWidget);
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect(a.done, isEmpty);
    await _write(t, 'Hola a todos');
    await t.pump(_turn);
    await t.pumpAndSettle();
    expect(a.done, ['guardar', 'mover 7 a Papelera']);
    expect(a.drafts.keys.single, isNot('<web@educa.madrid.org>'));
  });

  group('Al cerrarse la sesión', () {
    testWidgets('Sin uso, se guarda antes de cerrar la cuenta', (t) async {
      var time = DateTime(2026, 12, 26, 9);
      final a = _account();
      await _open(t, [a], now: () => time);
      await _press(t, 'Redactar');
      await _write(t, 'A medias');
      time = time.add(const Duration(minutes: 4, seconds: 5));
      // El último cambio de texto cuenta como uso.
      await t.pump(const Duration(seconds: 10));
      time = time.add(const Duration(minutes: 4, seconds: 5));
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      expect(find.textContaining('se guardará en Borradores'), findsOneWidget);
      a.drafts.clear();
      a.done.clear();
      t.state<ComposeState>(find.byType(Compose)).body.text = 'Lo último';
      time = time.add(const Duration(minutes: 5));
      await t.tapAt(const Offset(600, 400));
      await t.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(a.closed, isTrue);
      expect(a.done, ['guardar']);
      expect(a.drafts.values.single.body, 'Lo último');
    });
    testWidgets('Al cerrar la ventana se guarda', (t) async {
      final a = _account();
      await _open(t, [a]);
      await _press(t, 'Redactar');
      await _write(t, 'A medias');
      final exit = t.binding.handleRequestAppExit();
      await t.pumpAndSettle();
      expect(await exit, AppExitResponse.exit);
      expect(a.drafts.values.single.body, 'A medias');
    });
    testWidgets('Si no se puede guardar, la ventana no se cierra sin más', (
      t,
    ) async {
      final asked = <String>[];
      const window = MethodChannel('buzon/ventana');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(window, (call) async {
        asked.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(window, null));
      final a = _account()..down = 'Sin red.';
      await _open(t, [a]);
      await _press(t, 'Redactar');
      await _write(t, 'A medias');
      for (final (answer, result) in [
        ('Seguir escribiendo', AppExitResponse.cancel),
        ('Cerrar igualmente', AppExitResponse.exit),
      ]) {
        final exit = t.binding.handleRequestAppExit();
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(
          find.text('No se ha podido guardar el borrador'),
          findsOneWidget,
        );
        expect(find.text('A medias'), findsOneWidget);
        await _press(t, answer);
        expect(await exit, result);
      }
      // Desde el icono, la ventana podía estar escondida.
      expect(asked, ['mostrar', 'mostrar']);
    });
    testWidgets('En el móvil se guarda al pasar a segundo plano', (t) async {
      final a = _account();
      await _open(t, [a]);
      await _press(t, 'Redactar');
      await _write(t, 'A medias');
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump(const Duration(seconds: 1));
      expect(a.drafts.values.single.body, 'A medias');
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();
    });
  });
}
