import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:buzon/stamp.dart';
import 'package:buzon/theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  for (final b in Brightness.values) {
    test('Los textos se leen bien en ${b.name}', () {
      final c = airmail(b).colorScheme;
      final pairs = {
        'texto': [c.onSurface, c.surfaceDim],
        'secundario en fondo': [c.onSurfaceVariant, c.surfaceDim],
        'secundario en ficha': [c.onSurfaceVariant, c.surfaceContainerLowest],
        'acción': [c.onPrimary, c.primary],
        'enlace en ficha': [c.primary, c.surfaceContainerLowest],
        'enlace en adjunto': [c.primary, c.secondaryContainer],
        'selección': [c.onSecondaryContainer, c.secondaryContainer],
        'aviso en ficha': [c.error, c.surfaceContainerLowest],
        'aviso en panel': [c.error, c.surface],
        'deshacer': [c.inversePrimary, c.inverseSurface],
        for (final (i, ink) in stampColors(b).indexed)
          'sello $i': [stampInk, ink],
      };
      for (final MapEntry(:key, :value) in pairs.entries) {
        expect(
          _contrast(value[0], value[1]),
          greaterThanOrEqualTo(4.5),
          reason: key,
        );
      }
    });
  }
  for (final b in Brightness.values) {
    testWidgets('Sigue el modo ${b.name} del sistema', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = b;
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(const Buzon());
      await t.pump();
      final context = t.element(find.text('Buzón'));
      final c = airmail(b).colorScheme;
      expect(Theme.of(context).scaffoldBackgroundColor, c.surfaceDim);
      expect(DefaultTextStyle.of(context).style.color, c.onSurface);
    });
  }
  test('Iniciales del sello', () {
    expect(initials('Marta Lozano Gil'), 'ML');
    expect(initials('GARCÍA PÉREZ, ÓSCAR'), 'GP');
    expect(initials('Envíos'), 'EN');
    expect(initials('Jefatura de estudios'), 'JE');
    expect(initials('malo@example.net'), 'MA');
    expect(initials('ana.ruiz@example.net'), 'AR');
    expect(initials('·'), '?');
    expect(initials(''), '?');
  });
  test('Los mensajes se agrupan por día de calendario', () {
    String group(DateTime d, DateTime now) =>
        Note(1, 1, inboxFolder, true, '', d, const []).group(now);
    final now = DateTime(2026, 3, 30, 0, 5);
    expect(group(DateTime(2026, 3, 30), now), 'Hoy');
    expect(group(DateTime(2026, 3, 31), now), 'Hoy');
    // Cinco minutos antes ya es ayer, aunque ese día durase 23 horas.
    expect(group(DateTime(2026, 3, 29, 23, 59), now), 'Ayer');
    expect(group(DateTime(2026, 3, 29), now), 'Ayer');
    // Es lunes: el sábado ya es de la semana pasada.
    expect(group(DateTime(2026, 3, 28, 23), now), 'Este mes');
    expect(group(DateTime(2026, 3, 1), now), 'Este mes');
    expect(group(DateTime(2026, 2, 28, 23), now), 'Febrero');
    expect(group(DateTime(2025, 12, 31), now), 'Diciembre de 2025');
  });
  // La letra de las pruebas es mucho más ancha que la de verdad.
  setUpAll(() async {
    final bytes = File('assets/letra/SchibstedGrotesk.ttf').readAsBytesSync();
    final font = FontLoader('Schibsted Grotesk')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await font.load();
  });
  // DISENO.md pide que aguante la letra del sistema al 200 %.
  for (final width in [390.0, 800.0, 1250.0]) {
    testWidgets('Cabe con la letra al doble a $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 810);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(const Buzon());
      await t.pump();
      await t.ensureVisible(find.text('Probar con datos ficticios'));
      await t.tap(find.text('Probar con datos ficticios'));
      await t.pumpAndSettle();
      expect(find.text('Hoy'), findsNothing);
      // Recién pasada la medianoche, los mensajes de la demo son de ayer.
      expect(find.textContaining(RegExp('^(Hoy|Ayer)')), findsWidgets);
      await t.tap(find.byTooltip('Cuenta'));
      await t.pumpAndSettle();
      await t.tap(find.text('Añadir cuenta'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(
        width < 760 ? find.byTooltip('Redactar') : find.text('Redactar'),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.byType(Stamp).at(width < 760 ? 1 : 2));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
