import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/main.dart';

// Abre la demo y entra en Redactar.
Future<void> openCompose(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1250, 810);
  addTearDown(t.view.reset);
  await t.pumpWidget(const Buzon());
  await t.pump();
  await t.tap(find.text('Probar con datos ficticios'));
  await t.pumpAndSettle();
  await t.tap(find.text('Redactar'));
  await t.pumpAndSettle();
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Volver atrás no pierde el borrador sin avisar', (t) async {
    await openCompose(t);
    await t.enterText(find.byType(EditableText).at(2), 'Texto sin enviar');
    await back(t);
    expect(find.text('Texto sin enviar'), findsOneWidget);
    await t.tap(find.text('Seguir escribiendo'));
    await t.pumpAndSettle();
    expect(find.text('Texto sin enviar'), findsOneWidget);
    await back(t);
    await t.tap(find.text('Descartar'));
    await t.pumpAndSettle();
    expect(find.text('Texto sin enviar'), findsNothing);
    expect(find.text('Reunión de coordinación'), findsOneWidget);
  });
  testWidgets('Volver atrás sin cambios no pregunta', (t) async {
    await openCompose(t);
    await back(t);
    expect(find.text('Descartar'), findsNothing);
    expect(find.text('Reunión de coordinación'), findsOneWidget);
  });
}
