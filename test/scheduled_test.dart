import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/home.dart';
import 'package:buzon/scheduled.dart';
import 'package:buzon/service.dart';
import 'package:buzon/web_schedule.dart';
import 'package:buzon/webmail.dart';
import 'package:material_ui/material_ui.dart';

class _Fake extends Account {
  _Fake(super.user) : super.sample();
  Object? error;
  @override
  Future<List<Scheduled>> scheduled() async =>
      error == null ? await super.scheduled() : throw error!;
}

Future<void> _open(WidgetTester t, List<Account> all, double width) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 780);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Home(all)));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _goToScheduled(WidgetTester t, double width) async {
  if (width < 600) await _tap(t, find.text('Carpetas'));
  await _tap(t, find.text('Programados'));
}

void main() {
  for (final width in [360.0, 1250.0]) {
    testWidgets('Programa, enseña y cancela un envío a $width', (t) async {
      final a = Account.sample()..fill();
      await _open(t, [a], width);
      final before = a.outbox.length;
      await _tap(
        t,
        width < 600 ? find.byIcon(Icons.edit_outlined) : find.text('Redactar'),
      );
      await t.enterText(find.byType(TextField).at(0), 'luis@example.org');
      await t.enterText(
        find.widgetWithText(TextField, 'Asunto'),
        'Reunión del lunes',
      );
      await t.enterText(
        find.widgetWithText(TextField, 'Escribe tu mensaje…'),
        'Hola',
      );
      await _tap(t, find.byTooltip('Programar envío'));
      await _tap(t, find.text('Mañana a las 8:00'));
      expect(find.textContaining('Sale mañana a las 8:00'), findsOneWidget);
      expect(find.textContaining('Para luis@example.org'), findsOneWidget);
      await _tap(t, find.text('Programar'));
      expect(
        find.textContaining('Programado: sale mañana a las 8:00'),
        findsOneWidget,
      );
      // No se ha enviado: no está en Enviados.
      expect(a.outbox.length, before);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await _goToScheduled(t, width);
      expect(find.text('Reunión del lunes'), findsOneWidget);
      expect(find.textContaining('08:00'), findsOneWidget);
      await _tap(t, find.text('Cancelar'));
      await _tap(t, find.text('Mantener'));
      expect(find.text('Reunión del lunes'), findsOneWidget);
      await _tap(t, find.text('Cancelar'));
      await _tap(t, find.text('Cancelar envío'));
      expect(find.text('Reunión del lunes'), findsNothing);
      expect(find.text('No hay envíos programados.'), findsOneWidget);
      expect(find.textContaining('Lo tienes en Borradores'), findsOneWidget);
      // Vuelve entero, para poder cambiarlo.
      final n = a.mail['Drafts']!.first;
      final d = (await a.openDraft(n)).draft;
      expect(
        [n.subject, d.to.single.email, d.body],
        ['Reunión del lunes', 'luis@example.org', 'Hola'],
      );
    });
  }
  testWidgets('No deja elegir una hora pasada', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => pickMoment(c, DateTime(2026, 12, 26, 23, 30)),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await _tap(t, find.text('abrir'));
    FilledButton button() =>
        t.widget(find.widgetWithText(FilledButton, 'Elegir'));
    expect(button().onPressed, isNotNull);
    await _tap(t, find.text('mañana'));
    await _tap(t, find.text('hoy').last);
    expect(find.text('Esa hora ya ha pasado.'), findsOneWidget);
    expect(button().onPressed, isNull);
  });
  testWidgets('Cada cuenta tiene los suyos y un fallo se puede repetir', (
    t,
  ) async {
    final a = _Fake('demo')..fill(), b = _Fake('coordinacion')..fill();
    b.error = webDown;
    await _open(t, [a, b], 1250);
    await _goToScheduled(t, 1250);
    expect(find.text('No hay envíos programados.'), findsOneWidget);
    await _tap(t, find.widgetWithText(ChoiceChip, b.label));
    expect(find.text(webDown), findsOneWidget);
    expect(find.text('No hay envíos programados.'), findsNothing);
    b.error = null;
    await _tap(t, find.byTooltip('Actualizar'));
    expect(find.text(webDown), findsNothing);
    expect(find.text('No hay envíos programados.'), findsOneWidget);
  });
  test('Dice los días en español', () {
    final now = DateTime(2026, 12, 26, 23, 30);
    expect(momentName(DateTime(2026, 12, 26, 23, 45), now), 'hoy a las 23:45');
    expect(momentName(DateTime(2026, 12, 27, 8), now), 'mañana a las 8:00');
    expect(momentName(DateTime(2027, 1, 4, 8, 5), now), 'lun 4 ene a las 8:05');
  });
}
