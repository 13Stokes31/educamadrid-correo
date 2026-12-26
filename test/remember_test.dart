import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/login.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _store = FlutterSecureStorage();
const _key = 'buzon.accounts.v1';

// Cuenta real sin red.
class _Fake extends FakeAccount {
  _Fake(super.user, super.password);
  String? error;
  int listed = 0;
  @override
  Future<void> loadFolders({bool asked = false}) async {
    listed++;
    folders = const [
      inboxFolder,
      Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash),
    ];
  }

  @override
  Future<List<Note>> fetch(Folder f) async {
    if (error != null) throw error!;
    return [
      Note(1, 1, f, true, 'De $user', DateTime.now(), const [
        Person('Uno', 'uno@educa.madrid.org', 'Remitente'),
      ]),
    ];
  }
}

void _saved(List<(String, String)> accounts) =>
    FlutterSecureStorage.setMockInitialValues({
      _key: jsonEncode([
        for (final (user, password) in accounts)
          {'user': user, 'password': password},
      ]),
    });

void main() {
  Future<void> enter(WidgetTester t, {required bool remember}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Login(create: _Fake.new)));
    await t.enterText(find.byType(TextField).first, 'ana');
    await t.enterText(find.byType(TextField).last, 'ficticia');
    if (remember) await t.tap(find.byType(CheckboxListTile));
    await t.pump();
    await t.tap(find.text('Iniciar sesión'));
    await t.pumpAndSettle();
    expect(find.text('De ana'), findsOneWidget);
  }

  testWidgets('Sin marcar la casilla no se guarda la contraseña', (t) async {
    await enter(t, remember: false);
    expect(await _store.read(key: _key), isNull);
    expect('${await _store.readAll()}', isNot(contains('ficticia')));
  });
  testWidgets('Al marcarla se guarda, y cerrar la sesión la borra', (t) async {
    await enter(t, remember: true);
    final [a] = await Account.saved();
    expect(a.user, 'ana');
    expect(await _store.read(key: _key), contains('ficticia'));
    await t.tap(find.byTooltip('Cuenta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cerrar sesión'));
    await t.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(await _store.read(key: _key), isNull);
  });
  testWidgets('Una contraseña rechazada no se guarda', (t) async {
    _Fake? made;
    await t.pumpWidget(
      MaterialApp(
        home: Login(create: (u, p) => made = _Fake(u, p)..error = 'No vale'),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'ana');
    await t.enterText(find.byType(TextField).last, 'ficticia');
    await t.ensureVisible(find.byType(CheckboxListTile));
    await t.tap(find.byType(CheckboxListTile));
    await t.pump();
    await t.ensureVisible(find.text('Iniciar sesión'));
    await t.tap(find.text('Iniciar sesión'));
    await t.pumpAndSettle();
    expect(find.text('No vale'), findsOneWidget);
    expect(await _store.read(key: _key), isNull);
    expect(made!.closed, isTrue);
  });
  test('Cada cuenta se guarda y se borra por separado', () async {
    await Account('ana', 'una').save();
    await Account('tic', 'dos').save();
    await Account('ana', 'tres').save();
    // La misma cuenta no se repite: vale su última contraseña.
    final all = jsonDecode((await _store.read(key: _key))!) as List;
    expect(
      [for (final a in all) (a['user'], a['password'])],
      [('ana', 'tres'), ('tic', 'dos')],
    );
    // Cada una con la clave de su copia: 32 bytes al azar.
    expect(all.first['key'], matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(all.first['key'], isNot(all.last['key']));
    await Account('ana', '').forget();
    expect([for (final a in await Account.saved()) a.user], ['tic']);
  });
  test('La clave de la copia no cambia, ni al guardar otra vez', () async {
    // Guardada con una versión que todavía no tenía copia.
    _saved([('ana', 'una')]);
    Future<String> key() async =>
        (jsonDecode((await _store.read(key: _key))!) as List).first['key'];
    await Account.saved();
    final first = await key();
    expect(first, hasLength(64));
    await Account.saved();
    await Account('ana', 'otra').save();
    expect(await key(), first);
  });
  testWidgets('Con cuentas guardadas se abre sin pedir contraseña', (t) async {
    _saved([('ana', 'una'), ('tic', 'dos')]);
    await t.pumpWidget(const Buzon());
    await t.pumpAndSettle();
    expect(find.text('Contraseña'), findsNothing);
    expect(find.byTooltip('Cuentas'), findsOneWidget);
    // Aquí no hay motor: cada cuenta dice que no se ha podido actualizar.
    expect(find.textContaining('ana · Sin actualizar'), findsOneWidget);
    expect(find.textContaining('tic · Sin actualizar'), findsOneWidget);
  });
  testWidgets('Si el almacén falla se pide la contraseña y se avisa', (
    t,
  ) async {
    FlutterSecureStorage.setMockInitialValues({_key: 'estropeado'});
    await t.pumpWidget(const Buzon());
    await t.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(
      find.textContaining('No se pudo consultar el almacén'),
      findsOneWidget,
    );
    expect(find.textContaining('estropeado'), findsNothing);
  });
  testWidgets('Si se abre sin red, las carpetas llegan al volver la red', (
    t,
  ) async {
    final a = _Fake('ana', 'una')..error = 'Sin red';
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    expect(find.textContaining('Sin red'), findsOneWidget);
    a.error = null;
    a.folders = const [inboxFolder];
    a.listed = 0;
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(find.text('De ana'), findsOneWidget);
    expect(a.listed, 1);
    // Una vez conocidas, no se vuelven a pedir cada tres minutos.
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(a.listed, 1);
  });

  testWidgets('Marcar la casilla no mueve nada', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final size in const [Size(1250, 810), Size(400, 800)]) {
      t.view.physicalSize = size;
      await t.pumpWidget(const MaterialApp(home: Login()));
      await t.pumpAndSettle();
      List<Rect> places() => [
        for (final e in find.byType(Text).evaluate())
          t.getRect(find.byWidget(e.widget)),
      ];
      final before = places();
      await t.tap(find.byType(CheckboxListTile));
      await t.pumpAndSettle();
      expect(
        t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      expect(places(), before, reason: '$size');
      await t.pumpWidget(const SizedBox());
    }
  });
}
