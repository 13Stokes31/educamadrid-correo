import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/address_field.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

String _card(String name, String groups) =>
    'BEGIN:VCARD\r\nFN:$name\r\nEMAIL:${name.toLowerCase()}@example.org\r\n$groups\r\nEND:VCARD\r\n';

// Doce docentes de ESO1B, y uno de ellos también en Dpto.MAT.
final _book = [
  for (var i = 10; i < 22; i++)
    Person('Docente $i', 'd$i@example.org', 'Libreta', [
      'ESO1B',
      if (i == 10) 'Dpto.MAT',
    ]),
  const Person('Mateo', 'mateo@example.org', 'Libreta', ['ESO1BIS']),
];

Future<Addresses> _field(WidgetTester t, {double width = 800}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 900);
  addTearDown(t.view.reset);
  final at = Addresses(const []);
  addTearDown(at.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AddressField('Para', at, contacts: _book, recent: const []),
        ),
      ),
    ),
  );
  return at;
}

List<String> _put(Addresses at) => [for (final p in at.all) p.email];

void main() {
  test('Lee los grupos de la libreta y los conserva al guardarla', () {
    final book = parseBook(
      utf8.encode(
        _card('Ana', r'CATEGORIES:ESO1B,Claustro,Tutores1ºESO') +
            _card('Eva', r'categories:Uno\, dos, Claustro,') +
            _card('Luis', 'NOTE:nada'),
      ),
    );
    expect(book.map((p) => p.groups), [
      ['ESO1B', 'Claustro', 'Tutores1ºESO'],
      ['Uno, dos', 'Claustro'],
      isEmpty,
    ]);
    final again = [
      for (final e in jsonDecode(jsonEncode(book)) as List)
        Person.from(e, 'Libreta'),
    ];
    expect(again.map((p) => p.groups), book.map((p) => p.groups));
    // Las libretas guardadas por versiones anteriores no tienen grupos.
    expect(
      Person.from({'name': 'A', 'email': 'a@example.org'}, 'Libreta').groups,
      isEmpty,
    );
  });
  test('Una dirección en dos fichas suma los grupos de las dos', () {
    final p = merge(const [
      Person('Ana', 'ana@example.org', 'Libreta', ['ESO1A', 'Claustro']),
      Person('Ana R.', 'ANA@example.org', 'Libreta', ['ESO1B', 'Claustro']),
    ]).single;
    expect(p.groups, unorderedEquals(['ESO1A', 'ESO1B', 'Claustro']));
  });
  test('Encuentra el grupo aunque se escriba de otra forma', () {
    List<String> names(String s) => [
      for (final g in findGroups(_book, s)) g.$1,
    ];
    // Primero el que coincide entero.
    for (final s in ['ESO1B', 'eso1b', 'eso 1b', 'ESO-1ºB']) {
      expect(names(s), ['ESO1B', 'ESO1BIS'], reason: s);
    }
    expect(names('mat'), ['Dpto.MAT']);
    expect(findGroups(_book, 'eso1b').first.$2, hasLength(12));
    expect([...names(''), ...names('e'), ...names('º')], isEmpty);
  });
  testWidgets('Al escribir ESO1B se añaden sus direcciones', (t) async {
    final at = await _field(t);
    await t.enterText(find.byType(TextField), 'eso1b');
    await t.pumpAndSettle();
    expect(find.text('Grupos'), findsOneWidget);
    expect(find.text('12 direcciones'), findsOneWidget);
    await t.tap(find.text('ESO1B'));
    await t.pumpAndSettle();
    expect(_put(at), [for (var i = 10; i < 22; i++) 'd$i@example.org']);
    // Con muchas, se enseñan unas pocas hasta que se piden todas.
    expect(find.byType(InputChip), findsNWidgets(6));
    await t.tap(find.text('y 6 más'));
    await t.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(12));
    await t.tap(find.byTooltip('Quitar').last);
    await t.pumpAndSettle();
    expect(_put(at), isNot(contains('d21@example.org')));
    expect(at.chosen, hasLength(11));
  });
  testWidgets('Borrar no quita direcciones que no se ven', (t) async {
    final at = await _field(t);
    await t.enterText(find.byType(TextField), 'eso1b');
    await t.pumpAndSettle();
    // Intro elige la primera sugerencia.
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(at.chosen, hasLength(12));
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pumpAndSettle();
    expect(at.chosen, hasLength(12));
    expect(find.byType(InputChip), findsNWidgets(12));
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pumpAndSettle();
    expect(at.chosen, hasLength(11));
  });
  testWidgets('Intro prefiere a la persona antes que a un grupo entero', (
    t,
  ) async {
    final at = await _field(t, width: 360);
    await t.enterText(find.byType(TextField), 'mat');
    await t.pumpAndSettle();
    expect(find.text('Dpto.MAT'), findsOneWidget);
    expect(find.text('1 dirección'), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(_put(at), ['mateo@example.org']);
  });
  testWidgets('En Contactos se busca por grupo', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 900);
    addTearDown(t.view.reset);
    final a = Account.sample()..fill();
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.pumpAndSettle();
    await t.tap(find.text('Contactos'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'eso1b');
    await t.pumpAndSettle();
    expect(find.text('María García'), findsOneWidget);
    expect(find.text('Inés Soler'), findsOneWidget);
    expect(find.text('Biblioteca'), findsNothing);
    expect(find.text('2 direcciones'), findsOneWidget);
  });
}
