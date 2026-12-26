import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/notices.dart';
import 'package:buzon/service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _book = [
  Person('Ana María Ruiz', 'ana@educa.madrid.org', 'Libreta'),
  Person('Luis Soto', 'luis@educa.madrid.org', 'Libreta'),
];

class _Server extends FakeAccount {
  _Server() : super('ana') {
    book = _book;
  }
  @override
  Future<List<Note>> fetch(Folder f) async => f.path != inboxFolder.path
      ? []
      : [
          Note(1, 1, f, false, 'Aula 3', DateTime.now(), [
            person('LUIS@educa.madrid.org'),
          ]),
        ];
}

Future<_Server> _open(WidgetTester t, {double width = 1250}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
  final a = _Server();
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  return a;
}

Future<void> _press(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

void main() {
  test('Sin nombre, o con el usuario en su lugar, vale el de la libreta', () {
    final a = Account('ana', '');
    final all = [
      for (final name in ['', 'luis', 'LUIS@educa.madrid.org', 'Luisito'])
        a.person('Luis@educa.madrid.org', name),
    ];
    final other = a.person('otro@example.net', 'otro');
    expect(all.first.label, 'Luis@educa.madrid.org');
    // La libreta puede llegar después que los mensajes.
    a.book = _book;
    expect(all.map((p) => p.label), [
      ...List.filled(3, 'Luis Soto'),
      'Luisito',
    ]);
    expect(other.label, 'otro');
    expect(a.name, 'Ana María Ruiz');
    // Con otra libreta cambia, y sin ella se queda como estaba.
    a.book = const [];
    expect(all.first.label, 'Luis@educa.madrid.org');
    expect(a.name, '');
  });
  test('El nombre de la libreta no tapa a quien se hace pasar por otro', () {
    final a = Account('ana', '')..book = _book;
    final p = a.person('luis@example.net', 'Ana <ana@educa.madrid.org>');
    expect(p.label, 'luis@example.net');
    expect(addressOf(p).name, '');
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('En la lista, al leer y al responder, a $width px', (t) async {
      final a = await _open(t, width: width);
      expect(find.text('Luis Soto'), findsOneWidget);
      expect(find.textContaining('LUIS@'), findsNothing);
      await _press(t, 'Aula 3');
      // La dirección de verdad sigue a la vista.
      expect(find.textContaining('LUIS@educa.madrid.org'), findsOneWidget);
      await _press(t, 'Responder');
      expect(find.widgetWithText(InputChip, 'Luis Soto'), findsOneWidget);
      expect(find.textContaining('Ana María Ruiz'), findsOneWidget);
      await t.enterText(find.byType(EditableText).last, 'Vale');
      await _press(t, 'Enviar');
      expect(find.textContaining('Enviando a Luis Soto'), findsOneWidget);
      final d = a.posted.values.single;
      expect((d.name, d.to.single.name), ('Ana María Ruiz', 'Luis Soto'));
      expect(d.to.single.email, 'LUIS@educa.madrid.org');
      await t.pump(Account.hold);
      await t.pumpAndSettle();
    });
  }
  testWidgets('Al elegir a alguien se ve su nombre, y al pulsar su dirección', (
    t,
  ) async {
    await _open(t);
    await _press(t, 'Redactar');
    final to = find.byType(EditableText).first;
    await t.enterText(to, 'luis');
    await t.pumpAndSettle();
    await _press(t, 'Luis Soto');
    // También si se escribe la dirección entera.
    await t.enterText(to, 'ana@educa.madrid.org ');
    await t.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Ana María Ruiz'), findsOneWidget);
    expect(find.textContaining('luis@educa'), findsNothing);
    await t.tap(find.widgetWithText(InputChip, 'Luis Soto'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('luis@educa.madrid.org'), findsOneWidget);
    // Da tiempo a leerla.
    await t.pump(const Duration(seconds: 3));
    expect(find.text('luis@educa.madrid.org'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 2));
  });
  testWidgets('Con Buzón cerrado, el aviso también dice el nombre', (t) async {
    FlutterSecureStorage.setMockInitialValues({
      'buzon.web.v2.ana':
          '[{"name":"Luis Soto","email":"luis@educa.madrid.org"}]',
    });
    final a = _Server()..book = const [];
    await checkAccounts([a]).catchError((_) {});
    expect(a.person('luis@educa.madrid.org').label, 'Luis Soto');
  });
}
