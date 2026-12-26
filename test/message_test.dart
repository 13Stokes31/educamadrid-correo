import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/demo_newsletter.dart';
import 'package:buzon/main.dart';
import 'package:buzon/message.dart';
import 'package:buzon/service.dart';
import 'package:buzon/src/rust/api.dart' show Picture;
import 'package:buzon/theme.dart';
import 'package:material_ui/material_ui.dart';

Content _html(String html, {List<Picture> pictures = const []}) => Content(
  text: 'solo texto',
  html: html,
  pictures: pictures,
  attachments: const [],
);

Future<({List<String> opened, List<String> notes, List<String> mails})> _show(
  WidgetTester t,
  Content content, {
  double width = 800,
  Brightness brightness = Brightness.light,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 900);
  addTearDown(t.view.reset);
  final log = (opened: <String>[], notes: <String>[], mails: <String>[]);
  final before = launchLink;
  launchLink = (url) async => log.opened.add(url);
  addTearDown(() => launchLink = before);
  await t.pumpWidget(
    MaterialApp(
      theme: airmail(brightness),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MessageBody(
            content,
            notify: log.notes.add,
            write: log.mails.add,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return log;
}

Finder _rich(String text) => find.textContaining(text, findRichText: true);
Iterable<ImageProvider> _images(WidgetTester t) =>
    t.widgetList<Image>(find.byType(Image)).map((i) => i.image);

void main() {
  testWidgets('Enseña el formato y no el código', (t) async {
    await _show(
      t,
      _html(
        '<style>p{color:red}</style><p>Hola <b>claustro</b></p>'
        '<script>alert(1)</script><form><input value="clave"></form>',
      ),
    );
    expect(_rich('Hola claustro'), findsOneWidget);
    for (final hidden in ['alert', 'color', '<b>', 'solo texto']) {
      expect(_rich(hidden), findsNothing, reason: hidden);
    }
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('No pide imágenes a internet hasta que se lo piden', (t) async {
    final png = demoNewsletter('').pictures.single.data;
    await _show(
      t,
      _html(
        '<img src="cid:logo%401"><img src="https://example.org/a.png" alt="Foto">'
        '<img src="//example.org/b.png"><img src="file:///etc/hostname">'
        '<img src="asset:assets/x.png"><img src="cid:falta">',
        pictures: [Picture(id: 'logo@1', data: png)],
      ),
    );
    expect(_images(t).single, isA<MemoryImage>());
    expect(_rich('Foto'), findsOneWidget);
    await t.tap(find.text('Mostrar imágenes'));
    await t.pumpAndSettle();
    expect(find.text('Mostrar imágenes'), findsNothing);
    expect(_images(t).whereType<NetworkImage>().map((i) => i.url), [
      'https://example.org/a.png',
      'https://example.org/b.png',
    ]);
    expect(_images(t).whereType<MemoryImage>(), hasLength(1));
    expect(_images(t), hasLength(3));
  });

  testWidgets('Los fondos de internet tampoco se piden', (t) async {
    await _show(
      t,
      _html(
        '<div style="background-image:url(https://example.org/c.png)">a</div>',
      ),
    );
    expect(find.text('Mostrar imágenes'), findsOneWidget);
    final backgrounds = t
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.image != null);
    expect(backgrounds, isEmpty);
  });

  testWidgets('Sin imágenes de internet no se avisa de nada', (t) async {
    await _show(t, _html('<p>Mira https://example.org/a.png</p>'));
    expect(find.text('Mostrar imágenes'), findsNothing);
  });

  testWidgets('Un enlace de fuera enseña a dónde lleva antes de abrirse', (
    t,
  ) async {
    final log = await _show(
      t,
      _html('<a href="https://malo.example.net/x?u=1">educa.madrid.org</a>'),
    );
    await t.tapOnText(find.textRange.ofSubstring('educa.madrid.org'));
    await t.pumpAndSettle();
    expect(log.opened, isEmpty);
    expect(find.text('¿Abrir malo.example.net?'), findsOneWidget);
    expect(find.text('https://malo.example.net/x?u=1'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(log.opened, isEmpty);
    await t.tapOnText(find.textRange.ofSubstring('educa.madrid.org'));
    await t.pumpAndSettle();
    await t.tap(find.text('Abrir'));
    await t.pumpAndSettle();
    expect(log.opened, ['https://malo.example.net/x?u=1']);
  });

  testWidgets('Los enlaces de la Comunidad se abren directamente', (t) async {
    final log = await _show(
      t,
      _html('<a href="https://mediateca.educa.madrid.org/1">Vídeo</a>'),
    );
    await t.tapOnText(find.textRange.ofSubstring('Vídeo'));
    await t.pumpAndSettle();
    expect(log.opened, ['https://mediateca.educa.madrid.org/1']);
  });

  test('Solo se fía de los dominios de la Comunidad', () {
    for (final (url, expected) in [
      ('https://educa.madrid.org/a', true),
      ('https://www.comunidad.madrid/a', true),
      ('http://educa.madrid.org/a', false),
      ('https://educa.madrid.org.example.net', false),
      ('https://falsomadrid.org', false),
      ('https://educa.madrid.org@example.net/', false),
      ('https://otro@educa.madrid.org/', false),
    ]) {
      expect(isTrusted(Uri.parse(url)), expected, reason: url);
    }
  });

  testWidgets('Los demás enlaces no ponen nada en marcha', (t) async {
    final log = await _show(
      t,
      _html(
        '<p><a href="javascript:alert(1)">uno</a></p>'
        '<p><a href="file:///etc/passwd">dos</a></p>'
        '<p><a href="mailto:ana%2Bx@example.org?subject=x">tres</a></p>',
      ),
    );
    for (final link in ['uno', 'dos', 'tres']) {
      await t.tapOnText(find.textRange.ofSubstring(link));
      await t.pumpAndSettle();
    }
    expect(log.opened, isEmpty);
    expect(log.notes, hasLength(2));
    expect(log.mails, ['ana+x@example.org']);
  });

  testWidgets('En un mensaje sin formato también se pulsan los enlaces', (
    t,
  ) async {
    const text = 'https://www.educa.madrid.org/acta. Un saludo';
    final log = await _show(t, plainContent(text));
    expect(find.text(text), findsOneWidget);
    await t.tapAt(t.getTopLeft(find.text(text)) + const Offset(60, 12));
    await t.pumpAndSettle();
    expect(log.opened, ['https://www.educa.madrid.org/acta']);
  });

  testWidgets('En oscuro, lo que trae colores va sobre papel blanco', (
    t,
  ) async {
    Color? paper() => t
        .widgetList<Material>(
          find.descendant(
            of: find.byType(MessageBody),
            matching: find.byType(Material),
          ),
        )
        .firstOrNull
        ?.color;
    await _show(
      t,
      _html('<p style="color:#000">Hola</p>'),
      brightness: Brightness.dark,
    );
    expect(paper(), const Color(0xffffffff));
    await _show(t, _html('<p>Hola</p>'), brightness: Brightness.dark);
    expect(paper(), isNull);
  });

  for (final width in [360.0, 1250.0]) {
    testWidgets('El boletín de la demo cabe a $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Home([Account.sample()..fill()])));
      await t.pumpAndSettle();
      await t.tap(find.text('Nuevas lecturas para el trimestre').first);
      await t.pumpAndSettle();
      expect(_rich('El reloj de arena'), findsOneWidget);
      await t.ensureVisible(find.text('Mostrar imágenes'));
      await t.tap(find.text('Mostrar imágenes'));
      await t.pumpAndSettle();
      expect(find.text('La demo no descarga imágenes.'), findsOneWidget);
      expect(_images(t).whereType<NetworkImage>(), isEmpty);
    });
  }

  testWidgets('Un mensaje grande no se queda a medias', (t) async {
    final rows = [
      for (var i = 0; i < 300; i++) '<tr><td>Fila $i</td><td>dato</td></tr>',
    ].join();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MessageBody(
              _html('<table>$rows</table>'),
              notify: (_) {},
              write: (_) {},
            ),
          ),
        ),
      ),
    );
    // Se prepara en segundo plano: mientras, una barra.
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    for (var i = 0; i < 50 && _rich('Fila 299').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(_rich('Fila 299'), findsOneWidget);
  });
}
