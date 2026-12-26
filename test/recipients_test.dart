import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/attachments.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

// Cuenta de demostración que guarda lo que se iba a enviar.
class _Spy extends Account {
  _Spy() : super.sample();
  Draft? sent;
  @override
  Future<bool> send(Draft d) async {
    sent = d;
    return true;
  }
}

Future<_Spy> _home(WidgetTester t, {Size size = const Size(1250, 810)}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final a = _Spy()..fill();
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  return a;
}

Future<void> _press(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

Future<void> _attach(WidgetTester t) async {
  // Con texto si hay sitio; si no, solo el dibujo.
  final wide = find.text('Adjuntar');
  await t.tap(
    wide.evaluate().isEmpty ? find.byTooltip('Adjuntar archivos') : wide,
  );
  await t.pumpAndSettle();
}

XFile _file(String name, int size) =>
    XFile.fromData(Uint8List(size), name: name, path: name);

List<String> _chips(WidgetTester t) => [
  for (final chip in t.widgetList<InputChip>(find.byType(InputChip)))
    (chip.label as Text).data!,
];

void main() {
  testWidgets('Responder a todos incluye a los demás, pero no a uno mismo', (
    t,
  ) async {
    final a = await _home(t);
    await _press(t, 'Reunión de coordinación');
    expect(find.textContaining('CC: Coordinación TIC'), findsOneWidget);
    await _press(t, 'Responder a todos');
    await t.enterText(find.byType(EditableText).last, 'Vale');
    await _press(t, 'Simular');
    await _press(t, 'Simular');
    expect(a.sent!.to, [
      'jefatura@example.org',
      'clara@example.org',
      'marcos@example.org',
    ]);
    expect(a.sent!.cc, ['tic@example.org']);
    expect(a.sent!.bcc, isEmpty);
    expect(a.sent!.subject, 'Re: Reunión de coordinación');
  });
  testWidgets('Responder va solo a quien escribe', (t) async {
    await _home(t);
    await _press(t, 'Reunión de coordinación');
    await _press(t, 'Responder');
    expect(_chips(t), ['jefatura@example.org']);
    expect(find.text('CC'), findsNothing);
  });
  testWidgets('Si no hay nadie más, no se ofrece responder a todos', (t) async {
    await _home(t);
    await _press(t, 'Nuevas lecturas para el trimestre');
    expect(find.text('Responder'), findsOneWidget);
    expect(find.text('Responder a todos'), findsNothing);
  });
  test('Responder a todos respeta Reply-To y no repite', () {
    Person p(String e) => Person('', e, '');
    final n = Note(
      1,
      1,
      inboxFolder,
      true,
      '',
      DateTime.now(),
      [p('uno@example.org')],
      replyTo: [p('lista@example.org')],
      to: [p('YO@example.org'), p('Lista@example.org'), p('dos@example.org')],
      cc: [p('dos@example.org'), p('tres@example.org')],
    );
    final all = n.replyAll('yo@example.org');
    expect(all.to, ['lista@example.org', 'dos@example.org']);
    expect(all.cc, ['tres@example.org']);
    // Al moverlo a otra carpeta no se pierden.
    final moved = n.copyTo(inboxFolder, 2);
    expect((moved.to.length, moved.cc.length), (3, 2));
  });

  testWidgets('Se escriben, pegan y quitan varias direcciones', (t) async {
    final a = await _home(t);
    await _press(t, 'Redactar');
    final to = find.byType(EditableText).first;
    await t.enterText(
      to,
      'Ana <ana@example.org>, luis@example.org; ANA@example.org, eva@',
    );
    await t.pumpAndSettle();
    expect(_chips(t), ['ana@example.org', 'luis@example.org']);
    expect(t.widget<EditableText>(to).controller.text, 'eva@');

    await _press(t, 'CC y CCO');
    await t.enterText(find.byType(EditableText).at(1), 'luis@example.org ');
    await t.enterText(find.byType(EditableText).at(2), 'oculta@example.org');
    await t.enterText(find.byType(EditableText).at(3), 'Asunto');
    await t.enterText(find.byType(EditableText).at(4), 'Texto');
    await _press(t, 'Simular');
    expect(find.textContaining('«eva@» no es una dirección'), findsOneWidget);
    expect(find.textContaining('¿Simular'), findsNothing);

    await t.enterText(to, '');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pumpAndSettle();
    expect(_chips(t), isNot(contains('eva@')));
    await _press(t, 'Simular');
    expect(find.textContaining('CCO oculta@example.org'), findsOneWidget);
    await _press(t, 'Simular');
    expect(a.sent!.to, ['ana@example.org']);
    expect(a.sent!.cc, ['luis@example.org']);
    expect(a.sent!.bcc, ['oculta@example.org']);
  });
  testWidgets('Intro elige la primera sugerencia y el campo sigue listo', (
    t,
  ) async {
    await _home(t);
    await _press(t, 'Redactar');
    final to = find.byType(EditableText).first;
    await t.enterText(to, 'clara');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(_chips(t), ['clara@example.org']);
    await t.enterText(to, 'clara');
    await t.pumpAndSettle();
    // Ya puesta: no se vuelve a sugerir.
    expect(find.widgetWithText(ListTile, 'Clara Ríos'), findsNothing);
  });

  testWidgets('Se adjuntan archivos, se quitan y se envían', (t) async {
    final before = attachmentFiles.askFiles;
    addTearDown(() => attachmentFiles.askFiles = before);
    // En el móvil caben los nombres y las direcciones largas.
    final a = await _home(t, size: const Size(360, 740));
    await t.tap(find.byTooltip('Redactar'));
    await t.pumpAndSettle();
    attachmentFiles.askFiles = () async => [
      _file('Programación didáctica del departamento 2026-2027.pdf', 2048),
      _file('foto.jpg', 1024),
    ];
    await _attach(t);
    expect(find.textContaining('2 adjuntos'), findsOneWidget);
    expect(find.text('PDF  ·  2 kB'), findsOneWidget);
    await t.tap(find.byTooltip('Quitar').last);
    await t.pumpAndSettle();
    expect(find.text('foto.jpg'), findsNothing);

    attachmentFiles.askFiles = () async => [_file('vacio.txt', 0)];
    await _attach(t);
    expect(find.textContaining('«vacio.txt» está vacío'), findsOneWidget);
    attachmentFiles.askFiles = () async => [_file('v.mp4', maxAttachments)];
    await _attach(t);
    expect(find.textContaining('no pueden pasar de 10,0 MB'), findsOneWidget);
    expect(find.text('1 adjunto'), findsOneWidget);
    attachmentFiles.askFiles = () async => [];
    await _attach(t);

    await t.enterText(
      find.byType(EditableText).first,
      'departamento.de.matematicas.con.nombre.largo@example.org,',
    );
    await t.enterText(find.byType(EditableText).at(1), 'Asunto');
    await t.pumpAndSettle(const Duration(seconds: 5));
    await _press(t, 'Simular');
    expect(find.textContaining('1 adjunto'), findsWidgets);
    await _press(t, 'Simular');
    expect(a.sent!.attachments.single.data.length, 2048);
  });
  testWidgets('Un adjunto cuenta como mensaje a medias', (t) async {
    final before = attachmentFiles.askFiles;
    addTearDown(() => attachmentFiles.askFiles = before);
    attachmentFiles.askFiles = () async => [_file('a.pdf', 10)];
    await _home(t);
    await _press(t, 'Redactar');
    await _attach(t);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Guardado en Borradores.'), findsOneWidget);
  });

  test('Los adjuntos que se dejan elegir caben en el servidor', () {
    // Lo que anuncia EducaMadrid (SIZE). Al enviarlos ocupan más: 78 bytes por cada 57.
    const server = 15728640;
    expect(maxAttachments * 78 / 57 + 256 * 1024, lessThan(server));
  });
}
