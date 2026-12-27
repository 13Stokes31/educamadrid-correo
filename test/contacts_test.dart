import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/main.dart';
import 'package:buzon/service.dart';
import 'package:flutter/widgets.dart';

import 'pantalla.dart';

void main() {
  test('Libreta de ejemplo y búsquedas sin tildes', () {
    final list = parseBook(File('ejemplos/contactos.vcf').readAsBytesSync());
    expect(list.length, 3);
    expect(
      list.where((p) => p.matches('matematicas')).single.email,
      'mates@example.org',
    );
  });
  test(
    'Correos alternativos, pliegues, duplicados y prioridad de la libreta',
    () {
      final list = parseBook(
        utf8.encode(
          'BEGIN:VCARD\r\nFN:María Gar\r\n cía\r\nitem1.EMAIL:Ana@example.org\r\nEMAIL;TYPE=WORK:otro@example.org\r\nEMAIL:ana@example.org\r\nEND:VCARD\r\n',
        ),
      );
      final all = merge([
        const Person('Otro', 'ana@example.org', 'Enviados'),
        ...list,
      ]);
      expect(all.length, 2);
      expect(all.first.name, 'María García');
      expect(merge(all, self: 'otro@example.org').length, 1);
    },
  );
  test('Rechaza un archivo incompleto o sin direcciones', () {
    expect(
      () => parseBook(utf8.encode('BEGIN:VCARD\nEMAIL:mal\nEND:VCARD')),
      throwsFormatException,
    );
    expect(
      () => parseBook(utf8.encode('BEGIN:VCARD\nEMAIL:ana@example.org')),
      throwsFormatException,
    );
  });
  test(
    'El historial respeta el orden, excluye la cuenta y no duplica contactos',
    () {
      const book = [Person('María', 'maria@example.org', 'Libreta')];
      const sent = [
        Person('Otro nombre', 'Maria@example.org', 'Enviados'),
        Person('Marcos', 'marcos@example.org', 'Enviados'),
        Person('Yo', 'yo@example.org', 'Enviados'),
        Person('Ana', 'ana@example.org', 'Enviados'),
        Person('Marcos duplicado', 'MARCOS@example.org', 'Enviados'),
      ];
      expect(recentOnly(book, sent, 'YO@example.org').map((p) => p.name), [
        'Marcos',
        'Ana',
      ]);
      expect(book.length, 1);
    },
  );
  test('Una ficha cortada invalida el archivo completo', () {
    expect(
      () => parseBook(
        utf8.encode('BEGIN:VCARD\nEMAIL:a@example.org\nEND:VCARD\nBEGIN:VCARD'),
      ),
      throwsFormatException,
    );
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('Bandeja, libreta y sugerencias a $width px', (t) async {
      size(t, width);
      await t.pumpWidget(const Buzon());
      await t.pump();
      await press(t, 'Probar con datos ficticios');
      expect(find.text('Reunión de coordinación'), findsOneWidget);
      await side(t, 'Contactos');
      expect(find.text('Se cambian en la web del correo'), findsOneWidget);
      expect(find.text('María García'), findsOneWidget);
      // Quien solo está en Enviados no es un contacto.
      expect(find.text('Marcos Ruiz'), findsNothing);
      expect(find.text('Clara Ríos'), findsNothing);
      await side(t, 'Entrada');
      await press(t, 'Redactar');
      await t.enterText(find.byType(EditableText).first, 'mar');
      await t.pumpAndSettle();
      expect(find.text('Enviados recientes'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('María García')).dy,
        lessThan(t.getTopLeft(find.text('Marcos Ruiz')).dy),
      );
      await t.enterText(find.byType(EditableText).first, 'rios');
      await t.pumpAndSettle();
      await press(t, 'Clara Ríos');
      // No está en la libreta: se ve también su dirección.
      expect(find.text('Clara Ríos  ·  clara@example.org'), findsOneWidget);
      await t.enterText(find.byType(EditableText).at(1), 'Ejemplo');
      await t.enterText(find.byType(EditableText).at(2), 'Hola');
      await press(t, 'Simular el envío');
      await t.pump(Account.hold);
      await t.pumpAndSettle();
      await side(t, 'Enviados');
      expect(find.text('Ejemplo'), findsOneWidget);
      await side(t, 'Contactos');
      expect(find.text('Clara Ríos'), findsNothing);
      await side(t, 'Ajustes');
      await press(t, 'Solo contactos');
      await side(t, 'Entrada');
      await press(t, 'Redactar');
      await t.enterText(find.byType(EditableText).first, 'mar');
      await t.pumpAndSettle();
      expect(find.text('María García'), findsOneWidget);
      expect(find.text('Marcos Ruiz'), findsNothing);
      expect(find.text('Enviados recientes'), findsNothing);
    });
  }

  // Roundcube une líneas al exportar algunas fichas y deja el final pegado a la anterior.
  test('Lee una ficha con el final pegado a la línea anterior', () {
    final book = parseBook(
      utf8.encode(
        'BEGIN:VCARD\r\nFN:Ana\r\nEMAIL:ana@example.orgEND:VCARD\r\n'
        'BEGIN:VCARD\r\nFN:Luis\r\nEMAIL:luis@example.org\r\nNOTE:Tutor END:VCARD\r\n'
        'BEGIN:VCARD\r\nFN:Eva\r\nEMAIL:eva@example.org\r\nEND:VCARD\r\n',
      ),
    );
    expect(
      [for (final p in book) '${p.name} ${p.email}'],
      ['Ana ana@example.org', 'Eva eva@example.org', 'Luis luis@example.org'],
    );
  });
}
