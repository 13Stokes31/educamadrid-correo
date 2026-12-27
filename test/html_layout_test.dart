import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/message.dart';
import 'package:buzon/service.dart';
import 'package:buzon/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _show(WidgetTester t, String html, {double width = 860}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 900);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buzonTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MessageBody(
            Content(
              text: '',
              html: html,
              pictures: const [],
              attachments: const [],
            ),
            notify: (_) {},
            write: (_) {},
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

Rect _box(WidgetTester t, String text) =>
    t.getRect(find.textContaining(text, findRichText: true).last);

void main() {
  // En un navegador, el alto de una tabla es un mínimo: crece con lo que tenga dentro.
  testWidgets('Una tabla con alto fijo no se monta sobre lo que sigue', (
    t,
  ) async {
    final rows = [
      for (var i = 0; i < 6; i++)
        '<tr style="height:20px"><td height="20">Fila $i<br>dos<br>tres</td></tr>',
    ].join();
    await _show(
      t,
      '<table style="height:60px" border="1">$rows</table><p>Después</p>',
    );
    expect(
      _box(t, 'Después').top,
      greaterThanOrEqualTo(_box(t, 'Fila 5').bottom),
    );
  });

  testWidgets('Las columnas respetan la medida que traen', (t) async {
    for (final table in [
      // Porcentajes, en el estilo o como atributo.
      '<table style="width:100%"><tr><td style="width:25%">uno</td><td style="width:75%">dos</td></tr></table>',
      '<table width="100%"><tr><td width="25%">uno</td><td>dos</td></tr></table>',
      // Una medida fija y el resto para la otra.
      '<table width="100%" cellspacing="0" cellpadding="0"><tr><td width="215">uno</td><td>dos</td></tr></table>',
      // La primera fila ocupa las dos columnas.
      '<table width="100%"><tr><td colspan="2">título</td></tr><tr><td width="25%">uno</td><td>dos</td></tr></table>',
    ]) {
      await _show(t, table);
      expect(_box(t, 'dos').left, inInclusiveRange(195, 235), reason: table);
    }
  });

  testWidgets('Una columna estrecha no parte las palabras', (t) async {
    await _show(
      t,
      '<table style="width:300px"><tr><td style="width:80%">Matemáticas de 1.º y 2.º de ESO</td><td style="width:20%">Parciales</td></tr></table>',
    );
    expect(_box(t, 'Parciales').height, lessThan(30));
    // El texto usa toda su columna, no un tanto por ciento de ella.
    await _show(
      t,
      '<table style="width:800px"><tr><td style="width:50%">${'palabra ' * 20}</td><td style="width:50%">dos</td></tr></table>',
    );
    expect(_box(t, 'palabra').width, greaterThan(330));
  });

  testWidgets('En el móvil, una columna fija no deja a la otra sin sitio', (
    t,
  ) async {
    await _show(
      t,
      '<table width="600"><tr><td width="300">uno</td><td>dos palabras</td></tr></table>',
      width: 330,
    );
    expect(_box(t, 'dos palabras').left, lessThan(215));
    // Los márgenes vacíos de los lados sí pueden desaparecer.
    await _show(
      t,
      '<table width="100%"><tr><td></td><td width="600">centro</td><td></td></tr></table>',
      width: 330,
    );
    expect(_box(t, 'centro').width, greaterThan(270));
  });

  testWidgets('Si el ancho mínimo pasa del máximo, manda el mínimo', (t) async {
    await _show(
      t,
      '<div style="max-width:320px;min-width:600px">${'palabra ' * 60}</div>',
    );
    expect(_box(t, 'palabra').width, greaterThan(500));
  });

  testWidgets('Párrafos de Outlook sin hueco de más', (t) async {
    double gap() => _box(t, 'dos').top - _box(t, 'uno').bottom;
    await _show(t, '<p class="MsoNormal">uno</p><p class="MsoNormal">dos</p>');
    expect(gap(), lessThan(2));
    await _show(t, '<p>uno</p><p>dos</p>');
    expect(gap(), greaterThan(8));
  });

  testWidgets('La letra de ancho fijo es una que se lee bien', (t) async {
    String? family(String text) {
      String? found;
      for (final r in t.widgetList<RichText>(find.byType(RichText))) {
        r.text.visitChildren((span) {
          if (span is TextSpan && (span.text ?? '').contains(text)) {
            found = span.style?.fontFamily ?? r.text.style?.fontFamily;
          }
          return true;
        });
      }
      return found;
    }

    await _show(
      t,
      '<div style="font-family: monospace">uno</div><pre>dos</pre><div style="font-family: Verdana, monospace">tres</div>',
    );
    expect(family('uno'), 'Noto Sans Mono');
    expect(family('dos'), 'Noto Sans Mono');
    expect(family('tres'), 'Verdana');
  });
}
