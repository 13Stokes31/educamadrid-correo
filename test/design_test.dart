import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:buzon/mail_card.dart';
import 'package:buzon/settings.dart';
import 'package:buzon/widgets.dart';
import 'package:buzon/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'pantalla.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  for (final b in Brightness.values) {
    test('Los textos se leen bien en ${b.name}', () {
      final t = Tones.on(b);
      final pairs = {
        for (final (name, ground) in [
          ('cabecera', t.paper),
          ('lista', t.list),
          ('lectura', t.read),
          ('ficha', t.card),
          ('elegida', t.picked),
        ]) ...{
          'texto en $name': [t.ink, ground],
          'secundario en $name': [t.soft, ground],
        },
        'texto del lateral': [t.ink, t.side],
        'secundario del lateral': [t.soft, t.side],
        'enlace en ficha': [t.blue, t.card],
        'acción': [t.onBlue, t.blue],
        'mensaje abierto': [Tones.onSolid, t.solid],
        'secundario del abierto': [Tones.softOnSolid, t.solid],
        'aviso en ficha': [t.red, t.card],
        'aviso en lista': [t.red, t.list],
        'archivar en cabecera': [t.green, t.paper],
        'persona': [t.ink, t.chip],
        'botón gris': [t.ink, t.shade],
        'buscado': [t.ink, t.hit],
        'aviso flotante': [Tones.onNotice, Tones.notice],
        'su segunda línea': [Tones.softOnNotice, Tones.notice],
        'su botón': [Tones.noticeAct, Tones.notice],
        for (final (i, face) in faces.indexed)
          'cara $i': [const Color(0xffffffff), face],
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
      final c = buzonTheme(b).colorScheme;
      expect(Theme.of(context).brightness, b);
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
      // Recién pasada la medianoche, los mensajes de la demo son de ayer.
      expect(find.textContaining(RegExp('^(Hoy|Ayer)')), findsWidgets);
      await side(t, 'Ajustes');
      expect(t.takeException(), isNull);
      await press(t, 'Añadir otra cuenta');
      if (find.byType(SettingsPage).evaluate().isEmpty) await back(t);
      expect(t.takeException(), isNull);
      for (final place in ['Contactos', 'Programados', 'Entrada']) {
        await side(t, place);
        expect(t.takeException(), isNull, reason: place);
      }
      await press(t, 'Redactar');
      expect(t.takeException(), isNull);
      await back(t);
      await tap(t, find.byType(MailCard).first);
      expect(t.takeException(), isNull);
    });
  }
}
