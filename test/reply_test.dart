import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/main.dart';

void main() {
  Future<void> reply(WidgetTester t, String subject) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1250, 810);
    addTearDown(t.view.reset);
    await t.pumpWidget(const Buzon());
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
