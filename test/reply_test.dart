import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

// Cuenta de demostración que recuerda el hilo con el que se envía.
class _Spy extends Account {
  _Spy() : super.sample();
  String? thread;
  @override
  Future<bool> send(
    String to,
    String subject,
    String body, {
    String thread = '',
  }) async {
    this.thread = thread;
    return true;
  }
}

void main() {
  testWidgets('La respuesta lleva el hilo del mensaje original', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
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
        demoBody: 'Hola',
      ),
    ];
    await t.pumpWidget(MaterialApp(home: Home([a])));
    await t.tap(find.text('Claustro'));
    await t.pumpAndSettle();
    await t.tap(find.text('Responder'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).at(2), 'Vale');
    await t.tap(find.text('Simular'));
    await t.pumpAndSettle();
    await t.tap(find.text('Simular').last);
    await t.pumpAndSettle();
    expect(a.thread, '<cero@example.org> <uno@example.org>');
  });
  Future<void> reply(WidgetTester t, String subject) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
    await t.pumpWidget(const Buzon());
    await t.pump();
    await t.tap(find.text('Probar con datos ficticios'));
    await t.pumpAndSettle();
    await t.tap(find.text(subject));
    await t.pumpAndSettle();
  }

  String to(WidgetTester t) =>
      t.widget<EditableText>(find.byType(EditableText).first).controller.text;

  testWidgets('Responder respeta Reply-To y lo avisa', (t) async {
    await reply(t, 'Nuevas lecturas para el trimestre');
    expect(
      find.textContaining('La respuesta irá a prestamos@example.org'),
      findsOneWidget,
    );
    await t.tap(find.text('Responder'));
    await t.pumpAndSettle();
    expect(to(t), 'prestamos@example.org');
  });
  testWidgets('Sin Reply-To responde al remitente y no avisa', (t) async {
    await reply(t, 'Reunión de coordinación');
    expect(find.textContaining('La respuesta irá a'), findsNothing);
    await t.tap(find.text('Responder'));
    await t.pumpAndSettle();
    expect(to(t), 'jefatura@example.org');
  });
}
