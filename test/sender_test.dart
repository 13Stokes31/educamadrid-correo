import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';

void main() {
  test('Un nombre con otra dirección no oculta la real', () {
    String label(String name) =>
        Person(name, 'malo@example.net', 'Remitente').label;
    expect(label('Jefatura <jefatura@example.org>'), 'malo@example.net');
    expect(label('jefatura@example.org'), 'malo@example.net');
    // Arrobas de otros alfabetos, casi iguales a la vista.
    expect(label('jefatura＠example.org'), 'malo@example.net');
    expect(label('malo@example.net jefatura@example.org'), 'malo@example.net');
    expect(label('Jefatura'), 'Jefatura');
    expect(label('Malo (MALO@example.net)'), 'Malo (MALO@example.net)');
  });
  test('Externo compara el dominio exacto', () {
    final a = Account('ficticio', 'ficticia');
    bool external(String email) => a.isExternal(Person('', email, ''));
    expect(external('uno@educa.madrid.org'), isFalse);
    expect(external('UNO@EDUCA.MADRID.ORG'), isFalse);
    expect(external('uno@educa.madrid.org.example.net'), isTrue);
    expect(external('uno@otroeduca.madrid.org'), isTrue);
    expect(external('uno@madrid.org'), isTrue);
  });
  for (final width in [390, 1250]) {
    testWidgets('La demo delata la suplantación a $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), 810);
      addTearDown(t.view.reset);
      await t.pumpWidget(const Buzon());
      await t.pump();
      await t.tap(find.text('Probar con datos ficticios'));
      await t.pumpAndSettle();
      expect(find.text('Externo'), findsOneWidget);
      expect(find.text('malo@example.net'), findsOneWidget);
      expect(find.textContaining('jefatura@example.org'), findsNothing);
      await t.tap(find.text('Confirma tu contraseña'));
      await t.pumpAndSettle();
      expect(find.text('Externo'), findsWidgets);
      expect(find.textContaining('jefatura@example.org'), findsNothing);
    });
  }
}
