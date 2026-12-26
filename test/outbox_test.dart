import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/notices.dart';
import 'package:buzon/outbox.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);

Future<void> _press(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

Future<FakeAccount> _open(WidgetTester t, {double width = 1250}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
  final a = FakeAccount()..folders = const [inboxFolder, _trash];
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  return a;
}

// Escribe un mensaje y pulsa Enviar.
Future<void> _send(
  WidgetTester t, [
  String body = 'Hola',
  String subject = 'Excursión',
]) async {
  final narrow = find.byTooltip('Redactar');
  await t.tap(narrow.evaluate().isEmpty ? find.text('Redactar') : narrow);
  await t.pumpAndSettle();
  await t.enterText(find.byType(EditableText).first, 'uno@example.org');
  await t.enterText(find.byType(EditableText).at(1), subject);
  await t.enterText(find.byType(EditableText).last, body);
  await _press(t, 'Enviar');
}

Future<void> _wait(WidgetTester t, [Duration time = Account.hold]) async {
  await t.pump(time);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Deshacer un envío lo abre para seguir escribiendo', (t) async {
    final a = await _open(t);
    await _send(t);
    expect(find.byType(Compose), findsNothing);
    expect(find.text('Enviando a uno@example.org…'), findsOneWidget);
    await t.pump(const Duration(seconds: 8));
    expect(a.done, isEmpty);
    await _press(t, 'Deshacer');
    expect(find.byType(Compose), findsOneWidget);
    expect(find.text('Hola'), findsOneWidget);
    expect(find.text('uno@example.org'), findsOneWidget);
    // Fuera de la salida solo está aquí: se guarda sin esperar.
    expect(a.out, isEmpty);
    expect(a.done, ['guardar']);
    await _press(t, 'Enviar');
    await _wait(t);
    expect(find.text('Mensaje enviado.'), findsOneWidget);
    expect(a.done, ['guardar', 'enviar']);
  });
  for (final (what, subject, body) in [
    ('el asunto', '', 'Hola'),
    ('el texto', 'Excursión', ''),
  ]) {
    testWidgets('Se puede enviar sin $what', (t) async {
      final a = await _open(t);
      await _send(t, body, subject);
      expect(find.textContaining('Enviando'), findsOneWidget);
      expect(find.textContaining('sin $what'), findsOneWidget);
      await _wait(t);
      expect(a.done, ['enviar']);
    });
  }
  testWidgets('Vacío del todo no se envía, y sin asunto se nombra', (t) async {
    final a = (await _open(t))..down = 'No hay conexión con el servidor.';
    await _send(t, ' ', '');
    expect(find.textContaining('El mensaje está vacío'), findsOneWidget);
    await t.enterText(find.byType(EditableText).last, 'Hola');
    await _press(t, 'Enviar');
    await _wait(t);
    expect(a.out, hasLength(1));
    await _press(t, 'Ver');
    expect(find.text('(Sin asunto)'), findsOneWidget);
  });
  testWidgets('Al empezar otro mensaje, el anterior ya sale', (t) async {
    final a = await _open(t);
    await _send(t);
    await _press(t, 'Redactar');
    expect(a.done, ['enviar']);
    expect(find.text('Deshacer'), findsNothing);
  });
  testWidgets('Sin red espera, lo dice y sale solo al volver', (t) async {
    final a = (await _open(t))..down = 'No hay conexión con el servidor.';
    await _send(t);
    await _wait(t);
    expect(find.textContaining('saldrá solo en cuanto se pueda'), findsOne);
    expect(find.text('Un mensaje sin enviar'), findsOneWidget);
    a.down = null;
    a.tell!(const News(kind: NewsKind.online, folder: ''));
    await t.pumpAndSettle();
    expect(a.done, ['enviar']);
    expect(find.text('Un mensaje sin enviar'), findsNothing);
  });
  testWidgets(
    'Tras un corte breve sale enseguida, aunque el motor no lo note',
    (t) async {
      final a = (await _open(t))..down = 'No hay conexión con el servidor.';
      await _send(t);
      await _wait(t);
      a.down = null;
      await _wait(t, const Duration(seconds: 5));
      expect(a.done, ['enviar']);
      expect(find.text('Un mensaje sin enviar'), findsNothing);
    },
  );
  testWidgets('Sin red insiste cada vez más despacio, y para', (t) async {
    final a = (await _open(t))..down = 'No hay conexión con el servidor.';
    await _send(t);
    await _wait(t);
    a.tries = 0;
    await _wait(t, const Duration(seconds: 5));
    expect(a.tries, 1);
    await _wait(t, const Duration(seconds: 6));
    expect(a.tries, 1);
    await _wait(t, const Duration(seconds: 4));
    expect(a.tries, 2);
    // Después queda la actualización de cada tres minutos.
    for (var i = 0; i < 20; i++) {
      await _wait(t, const Duration(minutes: 1));
    }
    final slow = a.tries;
    await _wait(t, const Duration(minutes: 3));
    expect(a.tries - slow, lessThan(3));
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('Uno rechazado se corrige desde Sin enviar, a $width px', (
      t,
    ) async {
      final a = await _open(t, width: width);
      a.answer = const Sent(
        state: SendState.refused,
        note: 'No se ha enviado: el servidor no acepta el destinatario.',
      );
      await _send(t);
      await _wait(t);
      expect(find.textContaining('no acepta el destinatario'), findsOneWidget);
      // Repetirlo solo no serviría de nada.
      a.answer = null;
      await _wait(t, const Duration(minutes: 3));
      expect(a.done, isEmpty);
      await _press(t, 'Ver');
      expect(find.byType(OutboxPage), findsOneWidget);
      expect(find.textContaining('no acepta el destinatario'), findsOneWidget);
      await _press(t, 'Editar');
      expect(find.byType(Compose), findsOneWidget);
      expect(find.byType(OutboxPage), findsNothing);
      await _press(t, 'Enviar');
      await _wait(t);
      expect(a.done, ['guardar', 'enviar']);
    });
  }
  testWidgets('Si puede haber salido, repetirlo se pregunta', (t) async {
    final a = await _open(t);
    a.answer = const Sent(
      state: SendState.unsure,
      note: 'Puede que haya salido.',
    );
    await _send(t);
    await _wait(t);
    a.answer = null;
    await _wait(t, const Duration(minutes: 3));
    expect(a.done, isEmpty);
    await _press(t, 'Ver');
    await _press(t, 'Enviar otra vez');
    expect(find.text('¿Enviarlo otra vez?'), findsOneWidget);
    await _press(t, 'Cancelar');
    expect(a.done, isEmpty);
    await _press(t, 'Enviar otra vez');
    await _press(t, 'Enviar otra vez');
    expect(a.done, ['enviar']);
    // Ya no queda nada que enseñar.
    expect(find.byType(OutboxPage), findsNothing);
  });
  testWidgets('Descartar uno sin enviar lo deja en la papelera', (t) async {
    final a = (await _open(t))..down = 'Sin red.';
    await _send(t);
    await _wait(t);
    await _press(t, 'Ver');
    await _press(t, 'Descartar');
    await _press(t, 'Descartar');
    // Sin red no se puede: sigue en la salida.
    expect(a.out.length, 1);
    expect(find.byType(OutboxPage), findsOneWidget);
    a.down = null;
    await _press(t, 'Descartar');
    await _press(t, 'Descartar');
    expect(a.out, isEmpty);
    expect(a.done, ['guardar', 'papelera']);
  });
  testWidgets('Al cerrar la ventana sale lo que esperaba', (t) async {
    final a = await _open(t);
    await _send(t);
    await t.binding.handleRequestAppExit();
    expect(a.done, ['enviar']);
  });
  testWidgets('Si no puede salir, cerrar la ventana o la sesión pregunta', (
    t,
  ) async {
    const window = MethodChannel('buzon/ventana');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));
    final a = (await _open(t))..down = 'Sin red.';
    await _send(t);
    final closing = t.binding.handleRequestAppExit();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('Hay un mensaje sin enviar'), findsOneWidget);
    expect(find.text('Si cierras Buzón, se perderá.'), findsOneWidget);
    await _press(t, 'Seguir aquí');
    expect((await closing).name, 'cancel');
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await _press(t, 'Cerrar sesión');
    expect(find.text('Hay mensajes sin enviar'), findsOneWidget);
    await _press(t, 'Cancelar');
    expect(a.closed, isFalse);
  });
  testWidgets('Al cerrar la sesión sale antes de borrar la copia', (t) async {
    final a = await _open(t);
    await _send(t);
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await _press(t, 'Cerrar sesión');
    expect(a.done, ['enviar']);
    expect(a.closed, isTrue);
  });
  testWidgets('Con Buzón en segundo plano, Android también lo envía', (
    t,
  ) async {
    final a = (await _open(t))
      ..remembered = true
      ..down = 'No hay conexión con el servidor.';
    await _send(t);
    await _wait(t);
    expect(a.done, isEmpty);
    a.down = null;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'buzon/avisos',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('revisar')),
      null,
    );
    await t.pumpAndSettle();
    expect(a.done, ['enviar']);
  });
  test('Android también lo envía al mirar el correo', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final a = FakeAccount()..remembered = true;
    const draft = Draft(
      name: '',
      to: [Address(name: '', email: 'uno@example.org')],
      cc: [],
      bcc: [],
      subject: 'x',
      body: 'x',
      thread: '',
      attachments: [],
    );
    await a.post(draft, 'a');
    await a.post(draft, 'b');
    a.hold('b', SendState.unsure, 'Puede que haya salido.');
    await checkAccounts([a]);
    expect(a.done, ['enviar']);
    expect(a.out.keys, ['b']);
  });

  group('Mensajes anteriores', () {
    Note note(int uid) => Note(
      uid,
      1,
      inboxFolder,
      true,
      'Mensaje $uid',
      DateTime.now().subtract(Duration(minutes: 5000 - uid)),
      const [Person('Uno', 'uno@educa.madrid.org', 'Remitente')],
    );
    Future<_Long> open(WidgetTester t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 810);
      addTearDown(t.view.reset);
      final a = _Long([for (var i = 450; i > 150; i--) note(i)]);
      a.undone['INBOX'] = [for (var i = 150; i > 0; i--) note(i)];
      await t.pumpWidget(MaterialApp(home: Home([a])));
      await t.pumpAndSettle();
      return a;
    }

    Future<void> down(WidgetTester t, String text) => t.scrollUntilVisible(
      find.text(text),
      600,
      scrollable: find.byType(Scrollable).last,
      maxScrolls: 200,
    );
    testWidgets('Al llegar al final se traen solos, hasta el primero', (
      t,
    ) async {
      final a = await open(t);
      expect(a.notes(inboxFolder).length, 200);
      await down(t, 'Mensaje 1');
      expect(a.notes(inboxFolder).length, 450);
      expect(find.textContaining('mensajes anteriores'), findsNothing);
    });
    testWidgets('Si no hay red se puede volver a pedir', (t) async {
      final a = (await open(t))..down = 'Sin red.';
      await down(t, 'Cargar mensajes anteriores');
      expect(a.notes(inboxFolder).length, 300);
      a.down = null;
      await _press(t, 'Cargar mensajes anteriores');
      expect(a.notes(inboxFolder).length, greaterThan(300));
    });
    testWidgets('El buscador mira en todo lo descargado', (t) async {
      await open(t);
      await t.enterText(find.byType(EditableText).first, 'mensaje 160');
      await t.pumpAndSettle();
      expect(find.text('Mensaje 160'), findsOneWidget);
    });
  });
}

class _Long extends FakeAccount {
  _Long(List<Note> all) {
    copy['INBOX'] = all;
  }
  @override
  Future<void> sync(Folder f, {required bool asked}) async {}
}
