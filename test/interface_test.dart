import 'dart:io';

import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/mail_card.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:buzon/settings.dart';
import 'package:buzon/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

// Mensajes de entrada, del más nuevo al más antiguo. Los impares, sin leer.
class _Fake extends FakeAccount {
  final letters = [
    for (var i = 5; i > 0; i--)
      Note(
        i,
        1,
        inboxFolder,
        i.isEven,
        'Asunto $i',
        DateTime(2026, 12, 20, 10, i),
        const [Person('Luis', 'luis@example.org', '')],
      ),
  ];
  @override
  Future<List<Note>> fetch(Folder f) async => letters;
}

Future<_Fake> _open(WidgetTester t, {double width = 1250}) async {
  size(t, width);
  final a = _Fake()..folders = const [inboxFolder];
  await t.pumpWidget(app(Home([a])));
  await t.pumpAndSettle();
  return a;
}

void main() {
  test('Ajustes enseña la versión que se instala', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version: '));
    expect(line.split(' ').last.split('+').first, version);
  });
  testWidgets('El botón derecho actúa sin abrir el mensaje', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await _open(t);
      Future<void> menu(String title) async {
        await t.tap(find.text(title).first, buttons: kSecondaryButton);
        await t.pumpAndSettle();
      }

      await tap(t, find.text('Asunto 5').first);
      await menu('Asunto 2');
      expect(card(t, 'Asunto 2').aimed, isTrue);
      expect(card(t, 'Asunto 5').open, isTrue);
      expect(find.text('Marcar como no leído'), findsWidgets);
      await tap(t, find.text('Marcar con bandera').last);
      expect(card(t, 'Asunto 2').flagged, isTrue);
      expect(card(t, 'Asunto 2').aimed, isFalse);
      expect(card(t, 'Asunto 5').flagged, isFalse);
      expect(card(t, 'Asunto 5').open, isTrue);
      await menu('Asunto 2');
      await tap(t, find.text('Quitar la bandera').last);
      expect(card(t, 'Asunto 2').flagged, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets('El menú del botón derecho se cierra al pulsar en otro sitio', (
    t,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await _open(t);
      // El hueco de la lista, otra ficha, y la columna de la lectura.
      final card = t.getCenter(find.text('Asunto 1').first);
      for (final at in [
        const Offset(420, 760),
        card,
        const Offset(1000, 400),
      ]) {
        await t.tap(find.text('Asunto 5').first, buttons: kSecondaryButton);
        await t.pumpAndSettle();
        expect(find.text('Reenviar'), findsOneWidget);
        await t.tapAt(at);
        await t.pumpAndSettle();
        expect(find.text('Reenviar'), findsNothing, reason: '$at');
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('Sin leer y Marcados reúnen los suyos, a $width px', (t) async {
      final a = await _open(t, width: width);
      List<String> titles() => [
        for (final c in t.widgetList<MailCard>(find.byType(MailCard))) c.title,
      ];
      await side(t, 'Sin leer');
      expect(titles(), ['Asunto 5', 'Asunto 3', 'Asunto 1']);
      await side(t, 'Marcados');
      expect(titles(), isEmpty);
      a.letters[1].flagged = true;
      await side(t, 'Entrada');
      await side(t, 'Marcados');
      expect(titles(), ['Asunto 4']);
    });
    testWidgets('Lo anterior de la conversación va plegado, a $width px', (
      t,
    ) async {
      final a = await _open(t, width: width);
      // De la más antigua a la más nueva.
      a.talks.add(a.letters.reversed.toList());
      await tap(t, find.text('Asunto 5').first);
      // El de justo antes queda a la vista.
      expect(find.text('3 mensajes anteriores'), findsOneWidget);
      await tap(t, find.text('3 mensajes anteriores'));
      expect(find.text('3 mensajes anteriores'), findsNothing);
    });
  }
  testWidgets('Las barras del móvil no tapan nada', (t) async {
    t.view.padding = const FakeViewPadding(top: 50, bottom: 30);
    await _open(t, width: 390);
    // La franja de abajo es del color de lo que hay encima.
    Color under() =>
        t.widget<ColoredBox>(find.byKey(const ValueKey('franja'))).color;
    expect(under(), Tones.light.list);
    await press(t, 'Carpetas');
    expect(t.getTopLeft(find.text('Bandeja')).dy, greaterThan(50));
    expect(t.getBottomLeft(find.byTooltip('Ajustes')).dy, lessThan(780));
    await side(t, 'Entrada');
    await tap(t, find.text('Asunto 5').first);
    expect(under(), Tones.light.read);
  });
  // Los usa el menú de copiar y pegar de Android cuando no caben todos los botones.
  testWidgets('Van los iconos que usa el propio Flutter', (t) async {
    final fonts = await rootBundle.loadString('FontManifest.json');
    expect(fonts, contains('MaterialIcons'));
  });
  testWidgets('El modo oscuro se recuerda, si la cuenta también', (t) async {
    addTearDown(() => themeMode.value = ThemeMode.system);
    size(t, 1250);
    final a = FakeAccount()
      ..folders = const [inboxFolder]
      ..remembered = true;
    await t.pumpWidget(
      ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (_, mode, _) => MaterialApp(
          theme: buzonTheme(Brightness.light),
          darkTheme: buzonTheme(Brightness.dark),
          themeMode: mode,
          home: Home([a]),
        ),
      ),
    );
    await t.pumpAndSettle();
    Brightness now() => Theme.of(t.element(find.byType(Home))).brightness;
    expect(now(), Brightness.light);
    await press(t, 'Claro u oscuro');
    await tap(t, find.text('Oscuro').last);
    expect(now(), Brightness.dark);
    expect(await const FlutterSecureStorage().read(key: modeKey), 'dark');
    // Al abrir la aplicación otra vez, ya sale oscura.
    themeMode.value = ThemeMode.system;
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(const Buzon());
    await t.pumpAndSettle();
    expect(themeMode.value, ThemeMode.dark);
  });
}
