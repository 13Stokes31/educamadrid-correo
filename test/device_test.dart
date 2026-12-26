import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/home.dart';
import 'package:buzon/login.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _store = FlutterSecureStorage();
const _window = MethodChannel('buzon/ventana');

FakeAccount _own(String user) =>
    FakeAccount(user, 'ficticia')..remembered = true;

// La pantalla principal con un reloj que solo avanza cuando lo dice la prueba.
class _Clock {
  DateTime time = DateTime(2026, 12, 26, 9);
  final WidgetTester t;
  _Clock(this.t);

  Future<void> open(List<Account> accounts) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Home(accounts, now: () => time)));
    await t.pumpAndSettle();
  }

  Future<void> wait(Duration d) async {
    for (var gone = Duration.zero; gone < d; gone += _step) {
      time = time.add(_step);
      await t.pump(_step);
    }
    await t.pumpAndSettle();
  }

  static const _step = Duration(seconds: 10);
}

void main() {
  final asked = <String>[];
  // El escritorio: si tiene sitio para el icono, la ventana se esconde.
  void desktop({required bool tray}) {
    asked.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_window, (call) async {
      asked.add(call.method);
      return tray;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_window, null));
  }

  group('Sin uso', () {
    testWidgets('A los 5 minutos se cierra lo que no se mantiene', (t) async {
      final clock = _Clock(t), a = FakeAccount('ana');
      await clock.open([a]);
      await clock.wait(const Duration(minutes: 3, seconds: 50));
      expect(find.textContaining('se cerrará en un minuto'), findsNothing);
      await clock.wait(const Duration(seconds: 20));
      expect(find.textContaining('se cerrará en un minuto'), findsOneWidget);
      expect(a.closed, isFalse);
      await clock.wait(const Duration(minutes: 1));
      expect(a.closed, isTrue);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.textContaining('Se ha cerrado la sesión'), findsOneWidget);
    });
    testWidgets('Mover el ratón o pulsar una tecla vuelve a empezar', (
      t,
    ) async {
      final clock = _Clock(t), a = FakeAccount('ana');
      await clock.open([a]);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(500, 500));
      addTearDown(mouse.removePointer);
      await clock.wait(const Duration(minutes: 4, seconds: 10));
      expect(find.textContaining('se cerrará en un minuto'), findsOneWidget);
      await mouse.moveTo(const Offset(510, 500));
      await t.pumpAndSettle();
      expect(find.textContaining('se cerrará en un minuto'), findsNothing);
      await clock.wait(const Duration(minutes: 3));
      await t.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await clock.wait(const Duration(minutes: 3));
      expect(a.closed, isFalse);
    });
    testWidgets('Escribir con el teclado del móvil cuenta como uso', (t) async {
      final clock = _Clock(t), a = FakeAccount('ana');
      await clock.open([a]);
      await t.tap(find.text('Redactar'));
      await t.pumpAndSettle();
      final body = find.byType(EditableText).last;
      await t.showKeyboard(body);
      for (var i = 0; i < 4; i++) {
        await clock.wait(const Duration(minutes: 3));
        // Llega solo como texto cambiado, sin toques ni teclas.
        t.testTextInput.enterText('Texto $i');
      }
      await clock.wait(const Duration(minutes: 1));
      expect(a.closed, isFalse);
      expect(find.byType(Compose), findsOneWidget);
      await clock.wait(const Duration(minutes: 5));
      expect(a.closed, isTrue);
      expect(find.byType(Compose), findsNothing);
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });
    testWidgets('Tras suspender el equipo, el primer toque no abre nada', (
      t,
    ) async {
      final clock = _Clock(t), a = FakeAccount('ana');
      await clock.open([a]);
      clock.time = clock.time.add(const Duration(hours: 8));
      await t.tapAt(const Offset(600, 400));
      await t.pumpAndSettle();
      expect(a.closed, isTrue);
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });
    testWidgets('La cuenta que se mantiene sigue abierta', (t) async {
      final clock = _Clock(t), own = _own('ana'), guest = FakeAccount('tic');
      await clock.open([own, guest]);
      await clock.wait(const Duration(minutes: 6));
      expect((own.closed, guest.closed), (false, true));
      expect(find.byType(Home), findsOneWidget);
      expect(find.byTooltip('Cuenta'), findsOneWidget);
      await clock.wait(const Duration(hours: 1));
      expect(own.closed, isFalse);
      expect(find.textContaining('se cerrará en un minuto'), findsNothing);
    });
  });

  group('Al cerrar la ventana', () {
    testWidgets('Un equipo propio sigue en segundo plano', (t) async {
      desktop(tray: true);
      final a = _own('ana');
      await _Clock(t).open([a]);
      expect(await t.binding.handleRequestAppExit(), AppExitResponse.cancel);
      expect(asked, ['esconder']);
      expect(a.closed, isFalse);
    });
    testWidgets('Sin sitio para el icono, se cierra', (t) async {
      desktop(tray: false);
      await _Clock(t).open([_own('ana')]);
      expect(await t.binding.handleRequestAppExit(), AppExitResponse.exit);
    });
    testWidgets('Un equipo compartido se cierra del todo', (t) async {
      desktop(tray: true);
      await _Clock(t).open([FakeAccount('ana')]);
      expect(await t.binding.handleRequestAppExit(), AppExitResponse.exit);
      expect(asked, isEmpty);
    });
    testWidgets('En segundo plano solo quedan las cuentas propias', (t) async {
      desktop(tray: true);
      final own = _own('ana'), guest = FakeAccount('tic');
      await _Clock(t).open([own, guest]);
      expect(await t.binding.handleRequestAppExit(), AppExitResponse.cancel);
      await t.pumpAndSettle();
      expect((own.closed, guest.closed), (false, true));
    });
    testWidgets('«Salir», en el icono, cierra de verdad', (t) async {
      desktop(tray: true);
      await _Clock(t).open([_own('ana')]);
      ByteData? reply;
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _window.name,
        _window.codec.encodeMethodCall(const MethodCall('salir')),
        (data) => reply = data,
      );
      await t.pumpAndSettle();
      // En las pruebas Flutter no deja cerrar, pero dice que se ha pedido.
      expect(
        () => _window.codec.decodeEnvelope(reply!),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.message,
            'message',
            contains('exit request'),
          ),
        ),
      );
      expect(asked, isEmpty);
    });
  });

  group('Este equipo', () {
    Future<void> choose(WidgetTester t, String option) async {
      await t.tap(find.byTooltip(RegExp('^Cuentas?\$')).last);
      await t.pumpAndSettle();
      await t.tap(find.text('Este equipo'));
      await t.pumpAndSettle();
      await t.tap(find.text(option));
      await t.pumpAndSettle();
    }

    testWidgets('Al marcarlo como propio se guardan todas las cuentas', (
      t,
    ) async {
      final both = [FakeAccount('ana', 'una'), FakeAccount('tic', 'dos')];
      await _Clock(t).open(both);
      await choose(t, 'Es mío');
      expect(both.every((a) => a.remembered), isTrue);
      expect([for (final a in await Account.saved()) a.user], ['ana', 'tic']);
    });
    testWidgets('Al marcarlo como compartido no queda nada guardado', (
      t,
    ) async {
      FlutterSecureStorage.setMockInitialValues({
        'buzon.accounts.v1': jsonEncode([
          for (final u in ['ana', 'tic'])
            {'user': u, 'password': 'ficticia', 'key': '0f' * 32},
        ]),
        for (final u in ['ana', 'tic']) ...{
          'buzon.name.v1.$u': 'Nombre $u',
          'buzon.recent.v1.$u': 'off',
          'buzon.web.v2.$u': '[]',
          'buzon.sync.v1.$u': DateTime.now().toIso8601String(),
        },
      });
      final both = [_own('ana'), _own('tic')];
      await _Clock(t).open(both);
      await choose(t, 'Es compartido');
      expect(await _store.readAll(), isEmpty);
      expect(both.any((a) => a.remembered || a.closed), isFalse);
      // La sesión sigue a la vista, con sus ajustes.
      expect(find.text('Nombre ana'), findsWidgets);
    });
    testWidgets('En un equipo compartido los ajustes no se guardan', (t) async {
      await _Clock(t).open([FakeAccount('ana')]);
      await t.tap(find.byTooltip('Cuenta'));
      await t.pumpAndSettle();
      await t.tap(find.text('Autocompletado'));
      await t.pumpAndSettle();
      await t.tap(find.text('Solo contactos'));
      await t.pumpAndSettle();
      expect(await _store.readAll(), isEmpty);
    });
    testWidgets('En uno propio, la segunda cuenta viene marcada', (t) async {
      bool? ticked() =>
          t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value;
      await t.pumpWidget(MaterialApp(home: Login(open: [_own('ana')])));
      expect(ticked(), isTrue);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: Login(open: [FakeAccount('ana')])));
      expect(ticked(), isFalse);
    });
  });

  testWidgets(
    '«Cerrar sesión» borra todo lo de esa cuenta y nada de las demás',
    (t) async {
      Map<String, String> kept(String u) => {
        'buzon.name.v1.$u': 'Nombre $u',
        'buzon.recent.v1.$u': 'off',
        // De un VCF, sin haberse traído nunca de la web.
        'buzon.web.v2.$u': '[{"name":"Luis","email":"luis@example.org"}]',
      };
      FlutterSecureStorage.setMockInitialValues({
        'buzon.accounts.v1': jsonEncode([
          for (final u in ['ana', 'tic'])
            {'user': u, 'password': 'ficticia', 'key': '0f' * 32},
        ]),
        ...kept('ana'),
        ...kept('tic'),
      });
      final own = _own('ana')..webRefused = true;
      await _Clock(t).open([own, _own('tic')..webRefused = true]);
      await t.tap(find.byTooltip('Cuentas'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('ana@educa.madrid.org').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Cerrar sesión'));
      await t.pumpAndSettle();
      expect(own.closed, isTrue);
      final left = await _store.readAll();
      expect('$left', isNot(contains('ana')));
      expect(left.keys, {'buzon.accounts.v1', ...kept('tic').keys});
    },
  );

  group('Fijado como compartido por el administrador', () {
    setUp(() {
      final dir = Directory.systemTemp.createTempSync('buzon-marca');
      final before = sharedMark;
      sharedMark = '${dir.path}/compartido';
      File(sharedMark).createSync();
      addTearDown(() {
        sharedMark = before;
        dir.deleteSync(recursive: true);
      });
    });

    testWidgets('Al entrar no se puede mantener la sesión', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1250, 810);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        const MaterialApp(home: Login(create: FakeAccount.new)),
      );
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.textContaining('Este equipo es compartido'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'ana');
      await t.enterText(find.byType(TextField).last, 'ficticia');
      await t.tap(find.text('Iniciar sesión'));
      await t.pumpAndSettle();
      expect(find.byType(Home), findsOneWidget);
      expect(await _store.readAll(), isEmpty);
      // Tampoco se puede cambiar después.
      await t.tap(find.byTooltip('Cuenta'));
      await t.pumpAndSettle();
      expect(find.text('Cerrar sesión'), findsOneWidget);
      expect(find.text('Este equipo'), findsNothing);
    });
    testWidgets('Lo que se guardó antes se borra al abrir', (t) async {
      FlutterSecureStorage.setMockInitialValues({
        'buzon.accounts.v1': jsonEncode([
          {'user': 'ana', 'password': 'ficticia', 'key': '0f' * 32},
        ]),
        'buzon.web.v2.ana': '[]',
      });
      await t.pumpWidget(const Buzon());
      await t.pumpAndSettle();
      expect(find.byType(Login), findsOneWidget);
      expect(await _store.readAll(), isEmpty);
    });
  });
}
