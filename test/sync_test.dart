import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:buzon/webmail.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _store = FlutterSecureStorage();
const _book = 'buzon.web.v2.ana', _sync = 'buzon.sync.v1.ana';

// Cuenta real sin red.
class _Fake extends FakeAccount {
  _Fake([String user = 'ana']) : super(user, 'ficticia');
  Object? error;
  int asked = 0;
  List<Person> web = const [Person('Eva Sanz', 'eva@example.org', 'Libreta')];
  @override
  Future<void> loadFolders({bool asked = false}) async =>
      folders = const [inboxFolder];
  @override
  Future<List<Note>> fetch(Folder f) async => [];
  @override
  Future<List<Person>> webBook() async {
    asked++;
    if (error != null) throw error!;
    return web;
  }
}

Future<void> _open(WidgetTester t, Account a, {double width = 1250}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  await t.tap(find.text('Contactos').last);
  await t.pumpAndSettle();
}

Future<void> _press(WidgetTester t) async {
  await t.tap(find.text('Sincronizar con la web'));
  await t.pumpAndSettle();
}

String _ago(Duration d) => DateTime.now().subtract(d).toIso8601String();

void main() {
  testWidgets('Al entrar trae los contactos y los guarda con la cuenta', (
    t,
  ) async {
    final a = _Fake()..remembered = true;
    await _open(t, a, width: 360);
    expect(a.asked, 1);
    expect(find.text('Eva Sanz'), findsOneWidget);
    expect(find.text('1 dirección'), findsOneWidget);
    expect(find.textContaining('Al día hoy a las'), findsOneWidget);
    expect(await _store.read(key: _book), contains('eva@example.org'));
    expect(await _store.read(key: _sync), isNotNull);
    // Lo borrado en la web desaparece también aquí.
    a.web = const [];
    await t.pump(const Duration(seconds: 5));
    await _press(t);
    expect(find.text('Eva Sanz'), findsNothing);
  });
  testWidgets('Sin recordar la cuenta, la agenda no se queda en el equipo', (
    t,
  ) async {
    // Por eso se trae otra vez en cada inicio de sesión, sin pulsar nada.
    for (var i = 0; i < 2; i++) {
      final a = _Fake();
      await _open(t, a);
      expect(a.asked, 1);
      expect(find.text('Eva Sanz'), findsOneWidget);
      expect(await _store.read(key: _book), isNull);
      expect(await _store.read(key: _sync), isNull);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets('En un equipo propio se repite sola una vez al día', (t) async {
    for (final (last, expected) in [
      (null, 1),
      (_ago(const Duration(hours: 2)), 0),
      (_ago(const Duration(hours: 25)), 1),
    ]) {
      FlutterSecureStorage.setMockInitialValues({_sync: ?last});
      final a = _Fake()..remembered = true;
      await _open(t, a);
      expect(a.asked, expected, reason: '$last');
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets('Si falla conserva la agenda y no insiste cada poco', (t) async {
    FlutterSecureStorage.setMockInitialValues({
      _sync: _ago(const Duration(days: 3)),
      _book: jsonEncode([
        {'name': 'Luis', 'email': 'luis@example.org'},
      ]),
    });
    final a = _Fake()
      ..remembered = true
      ..error = webDown;
    await _open(t, a);
    expect(find.text('Luis'), findsOneWidget);
    // Sin haberlo pedido, no molesta con un aviso.
    expect(find.textContaining(webDown), findsNothing);
    await t.pump(const Duration(minutes: 9));
    await t.pumpAndSettle();
    expect(a.asked, 1);
    a.syncTried = DateTime.now().subtract(const Duration(minutes: 61));
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(a.asked, 2);
  });
  testWidgets('Con la contraseña rechazada avisa y no vuelve a probar sola', (
    t,
  ) async {
    final a = _Fake()..error = webDenied;
    await _open(t, a);
    expect(find.textContaining(webDenied), findsOneWidget);
    expect(find.textContaining('No se han podido traer'), findsOneWidget);
    // El correo sigue funcionando: su contraseña va por otro camino.
    expect(a.denied, isFalse);
    a.syncTried = DateTime.now().subtract(const Duration(days: 2));
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(a.asked, 1);
    // Al pulsar se prueba otra vez y, si va bien, vuelve a repetirse sola.
    a.error = null;
    await _press(t);
    expect(find.text('Eva Sanz'), findsOneWidget);
    a.synced = a.syncTried = DateTime.now().subtract(const Duration(days: 2));
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(a.asked, 3);
  });
  testWidgets('Al cerrar la sesión se borra la agenda traída', (t) async {
    final a = _Fake()..remembered = true;
    await _open(t, a);
    await _press(t);
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cerrar sesión'));
    await t.pumpAndSettle();
    expect(await _store.read(key: _book), isNull);
    expect(await _store.read(key: _sync), isNull);
  });

  group('Con dos cuentas', () {
    // `at`: cuándo se trajo la de cada una.
    Future<(_Fake, _Fake)> two(
      WidgetTester t, {
      void Function(_Fake a, _Fake b)? before,
    }) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1250, 810);
      addTearDown(t.view.reset);
      final a = _Fake()..remembered = true,
          b = _Fake('luis')..remembered = true;
      before?.call(a, b);
      await t.pumpWidget(MaterialApp(home: Home([a, b])));
      await t.pumpAndSettle();
      return (a, b);
    }

    List<String> names(Account a) => [for (final p in a.book) p.name];

    testWidgets('Se traen de una sola y sirven para las dos', (t) async {
      final (a, b) = await two(t);
      expect(a.asked + b.asked, 1);
      expect(names(a), ['Eva Sanz']);
      expect(names(b), ['Eva Sanz']);
      expect(
        await _store.read(key: 'buzon.web.v2.luis'),
        contains('eva@example.org'),
      );
      expect(await _store.read(key: 'buzon.sync.v1.luis'), isNotNull);
    });
    testWidgets('Si la primera falla se prueba con la siguiente', (t) async {
      for (final error in [webDown, webDenied]) {
        FlutterSecureStorage.setMockInitialValues({});
        final (a, b) = await two(t, before: (a, _) => a.error = error);
        expect((a.asked, b.asked), (1, 1));
        expect(names(a), ['Eva Sanz']);
        expect(names(b), ['Eva Sanz']);
        // Que se rechace una contraseña hay que saberlo siempre.
        expect(
          find.textContaining(webDenied),
          error == webDenied ? findsOneWidget : findsNothing,
        );
        await t.pumpWidget(const SizedBox());
      }
    });
    testWidgets('Una libreta vacía no se copia a las demás', (t) async {
      final (a, b) = await two(t, before: (a, _) => a.web = const []);
      expect((a.asked, b.asked), (1, 1));
      expect(names(a), ['Eva Sanz']);
      expect(names(b), ['Eva Sanz']);
    });
    testWidgets('La que se añade después usa la que ya está al día', (t) async {
      FlutterSecureStorage.setMockInitialValues({
        _sync: _ago(const Duration(hours: 2)),
        _book: jsonEncode([
          {'name': 'Marta', 'email': 'marta@example.org'},
        ]),
      });
      final (a, b) = await two(t);
      expect((a.asked, b.asked), (0, 0));
      expect(names(b), ['Marta']);
    });
    testWidgets('Al pulsar en una, si falla se prueba con la otra', (t) async {
      final (a, b) = await two(t);
      await t.tap(find.text('Contactos').last);
      await t.pumpAndSettle();
      final shown = find.text('luis').evaluate().isEmpty ? a : b;
      a.asked = b.asked = 0;
      a.error = b.error = webDown;
      await _press(t);
      expect((a.asked, b.asked), (1, 1));
      expect(find.textContaining(webDown), findsOneWidget);
      (shown == a ? b : a).error = null;
      await t.pump(const Duration(seconds: 5));
      await _press(t);
      expect(find.textContaining('Contactos al día: 1'), findsOneWidget);
    });
  });
}
