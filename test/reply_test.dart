import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'pantalla.dart';

// Cuenta de demostración que recuerda el hilo con el que se envía.
class _Spy extends Account {
  _Spy() : super.sample();
  String? thread;
  @override
  Future<void> post(Draft d, String id) async {
    thread = d.thread;
    await super.post(d, id);
  }
}

void main() {
  testWidgets('La respuesta lleva el hilo del mensaje original', (t) async {
    size(t, 1250);
    final a = _Spy();
    a.mail[inboxFolder.path] = [
      Note(
        1,
        1,
        inboxFolder,
        true,
        'Claustro',
        DateTime.now(),
        const [Person('Uno', 'uno@example.org', 'Remitente')],
        thread: '<cero@example.org> <uno@example.org>',
        sample: plainContent('Hola'),
      ),
    ];
    await t.pumpWidget(app(Home([a])));
    await t.tap(find.text('Claustro'));
    await t.pumpAndSettle();
    await press(t, 'Responder');
    await t.enterText(find.byType(EditableText).at(2), 'Vale');
    await press(t, 'Simular el envío');
    expect(a.thread, '<cero@example.org> <uno@example.org>');
  });
  Future<void> reply(WidgetTester t, String subject) async {
    size(t, 1250);
    await t.pumpWidget(const Buzon());
    await t.pump();
    await t.tap(find.text('Probar con datos ficticios'));
    await t.pumpAndSettle();
    await t.tap(find.text(subject));
    await t.pumpAndSettle();
  }

  String to(WidgetTester t) =>
      (t.widget<InputChip>(find.byType(InputChip)).label as Text).data!;

  testWidgets('Responder respeta Reply-To y lo avisa', (t) async {
    await reply(t, 'Nuevas lecturas para el trimestre');
    expect(
      find.textContaining('La respuesta irá a prestamos@example.org'),
      findsOneWidget,
    );
    await press(t, 'Responder');
    expect(to(t), 'prestamos@example.org');
  });
  testWidgets('Sin Reply-To responde al remitente y no avisa', (t) async {
    await reply(t, 'Reunión de coordinación');
    expect(find.textContaining('La respuesta irá a'), findsNothing);
    await press(t, 'Responder');
    expect(to(t), 'Jefatura de estudios  ·  jefatura@example.org');
  });
}
