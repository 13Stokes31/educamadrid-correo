import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/notices.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

const _channel = MethodChannel('buzon/avisos');
const _store = FlutterSecureStorage();

Note _note(
  int uid, {
  bool seen = false,
  String from = 'ines@educa.madrid.org',
  int validity = 1,
}) => Note(
  uid,
  validity,
  inboxFolder,
  seen,
  'Asunto $uid',
  DateTime(2026, 12, 26, 9),
  [Person('Inés Soler', from, 'Remitente')],
);

class _Server extends FakeAccount {
  _Server([super.user = 'ana']) {
    remembered = true;
    folders = const [
      inboxFolder,
      Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash),
    ];
  }
  List<Note> has = [_note(1, seen: true)];
  String? fails, stays;
  bool left = false;
  @override
  Future<void> moveOnServer(List<Note> all, Folder to) async {
    if (stays case final error?) throw error;
    await super.moveOnServer(all, to);
  }

  @override
  Future<List<Note>> fetch(Folder f) async {
    if (fails case final error?) throw error;
    return f.path == inboxFolder.path ? [...has] : [];
  }

  @override
  Future<Content> read(Note n) async {
    done.add('leer ${n.uid}');
    return plainContent('Hola');
  }

  @override
  Future<void> openCopy() => reload(inboxFolder);
  @override
  Future<void> leave() async => left = true;
  // Llega un mensaje: el motor lo descarga y avisa a la pantalla.
  Future<void> receive(WidgetTester t, List<Note> all) async {
    has = [...all, ...has];
    await sync(inboxFolder, asked: false);
    tell!(const News(kind: NewsKind.mail, folder: 'INBOX'));
    await t.pumpAndSettle();
  }
}

void main() {
  final calls = <(String, Object?)>[];
  bool? allowed;
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  setUp(() {
    calls.clear();
    allowed = true;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add((call.method, call.arguments));
      return call.method == 'permiso' ? allowed : null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  List<String> notices() => [
    for (final (method, data) in calls)
      if (method == 'avisar')
        '${(data! as Map)['title']} | ${(data as Map)['body']}',
  ];
  Future<void> system(String method, [Object? data]) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, data)),
      null,
    );
  }

  Future<void> open(
    WidgetTester t,
    List<Account> accounts, {
    double width = 1250,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 810);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(Home(accounts)));
    await t.pumpAndSettle();
  }

  void focus(WidgetTester t, {required bool on}) {
    t.binding.handleAppLifecycleStateChanged(
      on ? AppLifecycleState.resumed : AppLifecycleState.inactive,
    );
    addTearDown(
      () => t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
  }

  testWidgets('Avisa de lo que llega, y no de lo que ya había', (t) async {
    final a = _Server();
    a.has = [_note(2), _note(1, seen: true)];
    await open(t, [a]);
    focus(t, on: false);
    expect(notices(), isEmpty);
    await a.receive(t, [_note(3), _note(4, seen: true)]);
    expect(notices(), ['Inés Soler | Asunto 3']);
    // Otro cambio en la carpeta no repite el aviso.
    await a.receive(t, []);
    expect(notices(), hasLength(1));
    await a.receive(t, [_note(5, from: 'x@example.net')]);
    expect(notices().last, 'Inés Soler · Externo | Asunto 5');
  });
  testWidgets('Con Buzón delante no avisa y, al volver, se retiran', (t) async {
    final a = _Server();
    await open(t, [a]);
    focus(t, on: true);
    await a.receive(t, [_note(2)]);
    expect(notices(), isEmpty);
    focus(t, on: false);
    await a.receive(t, [_note(3)]);
    expect(notices(), hasLength(1));
    focus(t, on: true);
    await t.pumpAndSettle();
    expect(calls.where((c) => c.$1 == 'quitar').last.$2, ['ana/3']);
  });
  testWidgets('El primer mensaje de un buzón vacío también cuenta', (t) async {
    final a = _Server()..has = [];
    await open(t, [a]);
    focus(t, on: false);
    await a.receive(t, [_note(1)]);
    expect(notices(), ['Inés Soler | Asunto 1']);
  });
  testWidgets('Si el servidor vuelve a numerar no avisa de todo otra vez', (
    t,
  ) async {
    final a = _Server();
    await open(t, [a]);
    focus(t, on: false);
    a.has = [];
    await a.receive(t, [
      for (var i = 1; i < 6; i++) _note(i + 10, validity: 2),
    ]);
    expect(notices(), isEmpty);
    await a.receive(t, [_note(20, validity: 2)]);
    expect(notices(), hasLength(1));
  });
  testWidgets('Muchos a la vez son un solo aviso, y se dice la cuenta', (
    t,
  ) async {
    final a = _Server(), b = _Server('tic')..label = 'TIC';
    await open(t, [a, b]);
    focus(t, on: false);
    await b.receive(t, [for (var i = 2; i < 6; i++) _note(i)]);
    expect(notices(), ['4 correos nuevos | Inés Soler\nTIC']);
  });
  testWidgets('En un equipo compartido no hay avisos', (t) async {
    final a = _Server()..remembered = false;
    await open(t, [a]);
    focus(t, on: false);
    await a.receive(t, [_note(2)]);
    expect(notices(), isEmpty);
    expect(calls.where((c) => c.$1 == 'permiso'), isEmpty);
    await side(t, 'Ajustes');
    expect(find.text('Avisos'), findsNothing);
  });
  testWidgets('Se apagan y se vuelven a encender', (t) async {
    final a = _Server();
    await open(t, [a]);
    expect(calls, contains(('vigilar', true)));
    Future<void> flip() async {
      await side(t, 'Ajustes');
      await press(t, 'Avisar del correo nuevo');
    }

    await flip();
    expect(calls.last, ('vigilar', false));
    expect(await _store.read(key: 'buzon.notices.v1'), 'off');
    focus(t, on: false);
    await a.receive(t, [_note(2)]);
    expect(notices(), isEmpty);
    focus(t, on: true);
    // El sistema no deja: sigue apagado y lo dice.
    allowed = false;
    await flip();
    expect(find.textContaining('no deja avisar'), findsOneWidget);
    expect(await _store.read(key: 'buzon.notices.v1'), 'off');
    allowed = true;
    await flip();
    expect(calls.last, ('vigilar', true));
  });
  testWidgets('Se elige qué enseña cada aviso', (t) async {
    final a = _Server();
    await open(t, [a]);
    Future<void> choose(String what) async {
      focus(t, on: true);
      await side(t, 'Ajustes');
      await press(t, what);
      focus(t, on: false);
    }

    await choose('Solo el nombre');
    await a.receive(t, [_note(2, from: 'x@example.net')]);
    expect(notices().last, 'Inés Soler · Externo | ');
    await choose('Solo «Correo nuevo»');
    await a.receive(t, [_note(3)]);
    expect(notices().last, 'Correo nuevo | ');
    await a.receive(t, [for (var i = 4; i < 8; i++) _note(i)]);
    expect(notices().last, '4 correos nuevos | ');
    // También con Buzón cerrado, y diciendo de qué cuenta es.
    final b = _Server(), c = _Server('tic');
    b.copy[inboxFolder.path] = [_note(1, seen: true)];
    b.has = [_note(2), ...b.has];
    await checkAccounts([b, c]);
    expect(notices().last, 'Correo nuevo | ana');
    await choose('Nombre y asunto');
    await a.receive(t, [_note(9)]);
    expect(notices().last, 'Inés Soler | Asunto 9');
  });
  testWidgets('Al cerrar la sesión se dejan de mirar y se retiran', (t) async {
    final a = _Server();
    await open(t, [a]);
    await signOut(t, 'ana');
    expect(calls, contains(('vigilar', false)));
    expect(await _store.readAll(), isEmpty);
  });
  for (final width in [1250.0, 420.0]) {
    testWidgets('Pulsar el aviso abre el mensaje a $width', (t) async {
      final a = _Server(), b = _Server('tic');
      b.has = [_note(7), _note(1, seen: true)];
      await open(t, [a, b], width: width);
      await system('abrir', 'tic/7');
      await t.pumpAndSettle();
      expect(b.done, ['leer 7']);
    });
  }
  for (final width in [1250.0, 420.0]) {
    testWidgets('«Responder» abre la respuesta a $width', (t) async {
      final a = _Server(), b = _Server('tic');
      b.has = [_note(7), _note(1, seen: true)];
      await open(t, [a, b], width: width);
      await system('responder', 'tic/7');
      await t.pumpAndSettle();
      expect(find.byType(Compose), findsOneWidget);
      expect(find.text('Responder'), findsWidgets);
      expect(find.text('Inés Soler'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Re: Asunto 7'), findsOneWidget);
    });
  }
  testWidgets('«Eliminar» lo lleva a la papelera y no abre nada', (t) async {
    final a = _Server()..has = [_note(7), _note(6)];
    await open(t, [a]);
    await press(t, 'Redactar');
    calls.clear();
    await system('eliminar', 'ana/7');
    await t.pumpAndSettle();
    expect(a.done, ['mover 7 a Trash']);
    // Ni se toca lo que se escribe ni se retiran los demás avisos.
    expect(find.byType(Compose), findsOneWidget);
    expect(calls.where((c) => c.$1 == 'quitar'), isEmpty);
    // Uno que ya no está en Entrada no se vuelve a mover.
    await system('eliminar', 'ana/99');
    await t.pumpAndSettle();
    expect(a.done, hasLength(1));
  });
  testWidgets('Si no se puede eliminar, lo dice otro aviso', (t) async {
    final a = _Server()
      ..has = [_note(7)]
      ..stays = 'Se ha cortado la conexión.';
    await open(t, [a]);
    calls.clear();
    await system('eliminar', 'ana/7');
    await t.pumpAndSettle();
    expect(notices().single, contains('No se ha podido eliminar'));
    expect(notices().single, contains('Se ha cortado la conexión.'));
    expect(find.text('Asunto 7'), findsOneWidget);
  });
  test('«Eliminar» también con Buzón cerrado, en Android', () async {
    final a = _Server(), b = _Server('tic');
    b.copy[inboxFolder.path] = [_note(7)];
    await trashClosed([a, b], 'tic/7');
    expect(a.done, isEmpty);
    expect(b.done, ['mover 7 a Trash']);
    expect((b.left, b.closed), (true, false));
    b.copy[inboxFolder.path] = [_note(7)];
    b.stays = 'Se ha cortado la conexión.';
    await trashClosed([a, b], 'tic/7');
    expect(notices().single, contains('Se ha cortado la conexión.'));
  });
  testWidgets('Pulsar el aviso no quita lo que se está escribiendo', (t) async {
    final a = _Server()..has = [_note(7)];
    await open(t, [a]);
    await press(t, 'Redactar');
    await system('abrir', 'ana/7');
    await t.pumpAndSettle();
    expect(find.byType(Compose), findsOneWidget);
    expect(a.done, isEmpty);
  });
  testWidgets('En segundo plano, Android pide mirar y se avisa', (t) async {
    final a = _Server(), b = _Server('tic')..remembered = false;
    await open(t, [a, b]);
    focus(t, on: false);
    a.has = [_note(2), ...a.has];
    b.has = [_note(2), ...b.has];
    await system('revisar');
    await t.pumpAndSettle();
    expect(notices(), ['Inés Soler | Asunto 2\nana']);
  });
  test(
    'Con Buzón cerrado avisa solo de lo que no estaba en la copia',
    () async {
      final a = _Server();
      a.copy[inboxFolder.path] = [_note(1, seen: true)];
      a.has = [_note(2), ...a.has];
      await checkAccounts([a]);
      expect(notices(), ['Inés Soler | Asunto 2']);
      expect((a.left, a.closed), (true, false));
    },
  );
  test(
    'Con la contraseña rechazada no se insiste cada cuarto de hora',
    () async {
      final a = _Server()..fails = 'El servidor $deniedText.',
          b = _Server('tic');
      b.copy[inboxFolder.path] = [_note(1, seen: true)];
      b.has = [_note(2), ...b.has];
      await checkAccounts([a, b]);
      expect(calls, contains(('vigilar', false)));
      expect(notices().first, startsWith('Inés Soler'));
      expect(notices().last, contains('no puede entrar en ana'));
      calls.clear();
      // Un corte de red no es un rechazo.
      a.fails = 'Se ha cortado la conexión.';
      await checkAccounts([a]);
      expect(calls, isEmpty);
    },
  );
}
