import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/home.dart';
import 'package:buzon/mail_card.dart';
import 'package:buzon/scheduled.dart';
import 'package:buzon/service.dart';
import 'package:buzon/web_schedule.dart';
import 'package:buzon/webmail.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

// La web tarda, y contesta con lo que había al preguntarle.
class _Slow extends FakeAccount {
  Duration wait = Duration.zero;
  @override
  Future<List<Scheduled>> scheduled() async {
    final old = [...plans];
    await Future<void>.delayed(wait);
    return old;
  }

  @override
  Future<int> cancelScheduled(String id) async {
    loadPlanned().ignore();
    plans.removeWhere((m) => m.id == id);
    return 1;
  }
}

Future<void> _open(WidgetTester t, List<Account> all, double width) async {
  size(t, width, 780);
  await t.pumpWidget(app(Home(all)));
  await t.pumpAndSettle();
}

void main() {
  for (final width in [360.0, 1250.0]) {
    testWidgets('Programa, enseña y cancela un envío a $width', (t) async {
      final a = Account.sample()..fill();
      await _open(t, [a], width);
      final before = a.outbox.length;
      await press(t, 'Redactar');
      await t.enterText(find.byType(EditableText).at(0), 'luis@example.org');
      await t.enterText(find.byType(EditableText).at(1), 'Reunión del lunes');
      await t.enterText(find.byType(EditableText).at(2), 'Hola');
      await press(t, 'Programar el envío');
      await press(t, 'Mañana a las 8:00');
      expect(find.byType(Compose), findsNothing);
      expect(
        find.textContaining('Programado: sale mañana a las 8:00'),
        findsOneWidget,
      );
      // No se ha enviado: no está en Enviados.
      expect(a.outbox.length, before);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await side(t, 'Programados');
      expect(card(t, 'Reunión del lunes').text, 'Sale mañana a las 8:00');
      await press(t, 'Reunión del lunes');
      await press(t, 'Cancelar el envío');
      await press(t, 'Dejarlo programado');
      expect(a.planned, hasLength(1));
      await press(t, 'Cancelar el envío');
      await press(t, 'Cancelar el envío');
      expect(a.planned, isEmpty);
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
  testWidgets('Al cancelar deja de contarse sin esperar a la web', (t) async {
    final a = _Slow()
      ..plans.add(
        const Scheduled(
          '1',
          'Claustro',
          'luis@example.org',
          '01-02-2099 08:00',
        ),
      );
    await _open(t, [a], 1250);
    await side(t, 'Programados');
    await press(t, 'Claustro');
    await press(t, 'Cancelar el envío');
    // Justo antes de cancelar había una lista en camino, que todavía lo trae.
    a.wait = const Duration(seconds: 20);
    await t.tap(named('Cancelar el envío').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(a.planned, isEmpty);
    expect(find.text('Claustro'), findsNothing);
    await t.pump(const Duration(seconds: 20));
    await t.pumpAndSettle();
    expect(a.planned, isEmpty);
  });
  testWidgets('No deja elegir una hora pasada', (t) async {
    await t.pumpWidget(
      app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () => pickMoment(c, now: DateTime(2026, 12, 26, 23, 30)),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tap(t, find.text('abrir'));
    await press(t, 'Elegir día y hora');
    bool ready() => t
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Programar'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .enabled;
    expect(ready(), isTrue);
    await tap(t, find.text('Mañana, 27/12/2026'));
    await press(t, 'Hoy, 26/12/2026');
    expect(find.text('Ya ha pasado'), findsOneWidget);
    expect(ready(), isFalse);
  });
  for (final width in [360.0, 1250.0]) {
    testWidgets('Un envío programado se cambia sin cancelarlo, a $width', (
      t,
    ) async {
      final a = Account.sample()..fill();
      await _open(t, [a], width);
      await press(t, 'Redactar');
      await t.enterText(find.byType(EditableText).at(0), 'luis@example.org');
      await t.enterText(find.byType(EditableText).at(1), 'Reunión');
      await t.enterText(find.byType(EditableText).at(2), 'Hola');
      await press(t, 'Programar el envío');
      await press(t, 'Mañana a las 8:00');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      final at = a.planned.single.time;
      await side(t, 'Programados');
      // Si no se cambia nada, sigue como estaba.
      await tap(t, find.byType(MailCard));
      await press(t, 'Editar');
      expect(find.widgetWithText(TextField, 'Hola'), findsOneWidget);
      await press(t, 'Salir sin cambiar nada');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.byType(Compose), findsNothing);
      expect(a.planned.single.subject, 'Reunión');
      expect(a.planned.single.time, at);
      await side(t, 'Programados');
      await tap(t, find.byType(MailCard));
      await press(t, 'Editar');
      await t.enterText(find.byType(EditableText).at(1), 'Reunión nueva');
      await press(t, 'Guardar');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(a.planned.single.subject, 'Reunión nueva');
      expect(a.planned.single.time, at);
    });
  }
  testWidgets('Cada cuenta tiene los suyos y un fallo se puede repetir', (
    t,
  ) async {
    final a = FakeAccount('ana'), b = FakeAccount('tic');
    a.plans.add(
      const Scheduled('1', 'De Ana', 'x@example.org', '15-01-2099 08:30'),
    );
    b.webError = webDown;
    await _open(t, [a, b], 1250);
    await side(t, 'Programados');
    expect(find.text('De Ana'), findsOneWidget);
    expect(
      find.textContaining('tic · Sin actualizar · $webDown'),
      findsOneWidget,
    );
    await side(t, 'tic');
    expect(find.text('De Ana'), findsNothing);
    b.webError = null;
    // Volver a pulsar la carpeta la actualiza.
    await side(t, 'Programados');
    expect(find.textContaining(webDown), findsNothing);
    expect(find.text('No hay envíos programados.'), findsOneWidget);
  });
  test('Dice los días en español', () {
    final now = DateTime(2026, 12, 26, 23, 30);
    expect(momentName(DateTime(2026, 12, 26, 23, 45), now), 'hoy a las 23:45');
    expect(momentName(DateTime(2026, 12, 27, 8), now), 'mañana a las 8:00');
    expect(
      momentName(DateTime(2027, 1, 4, 8, 5), now),
      'el 04/01/2027 a las 8:05',
    );
    expect(momentName(DateTime(2026, 12, 31, 9), now), 'el jueves a las 9:00');
  });
}
