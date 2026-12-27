import 'dart:convert';

import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

// La firma: de dónde sale, dónde se pone y cómo se cambia.
const _store = FlutterSecureStorage();
const _key = 'buzon.sign.v1.ficticio';

class _Fake extends FakeAccount {
  _Fake([super.user]);
  int asked = 0;
  @override
  Future<String> webSignature() {
    asked++;
    return super.webSignature();
  }
}

TextField _body(WidgetTester t) => t.widget(find.byType(TextField).last);

Future<void> _open(WidgetTester t, List<Account> all, {double width = 1250}) {
  size(t, width);
  return t.pumpWidget(app(Home(all))).then((_) => t.pumpAndSettle());
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('La primera vez se trae de la web, y después manda la de aquí', (
    t,
  ) async {
    final a = _Fake()
      ..webSign = 'Ana Ruiz\nIES de Prueba'
      ..remembered = true;
    await _open(t, [a]);
    expect(a.asked, 1);
    expect(jsonDecode((await _store.read(key: _key))!), {
      'on': true,
      'text': 'Ana Ruiz\nIES de Prueba',
    });
    await side(t, 'Ajustes');
    expect(find.text('Ana Ruiz'), findsOneWidget);
    await tap(t, find.text('Ana Ruiz'));
    await t.enterText(find.byType(TextField).last, 'Ana, de Física\n');
    await press(t, 'Guardar');
    expect(find.text('Ana, de Física'), findsOneWidget);
    // Al volver a abrir Buzón no se pregunta a la web.
    final b = _Fake()
      ..webSign = 'Otra'
      ..remembered = true;
    await t.pumpWidget(const SizedBox());
    await _open(t, [b]);
    expect(b.asked, 0);
    await press(t, 'Redactar');
    expect(_body(t).controller!.text, '\n\n-- \nAna, de Física');
    expect(_body(t).controller!.selection.end, 0);
  });

  testWidgets('En un equipo compartido no se guarda, y sin web no estorba', (
    t,
  ) async {
    final a = _Fake()..webError = 'Sin conexión.';
    await _open(t, [a]);
    expect(a.asked, 1);
    expect(await _store.read(key: _key), isNull);
    await press(t, 'Redactar');
    expect(_body(t).controller!.text, isEmpty);
    await back(t);
    // Se puede pedir después.
    await side(t, 'Ajustes');
    await tap(t, find.text('Sin firma'));
    await press(t, 'Traer la de la web');
    expect(find.text('Sin conexión.'), findsOneWidget);
    a.webError = null;
    await press(t, 'Traer la de la web');
    expect(find.text('En la web no tienes ninguna firma.'), findsOneWidget);
    a.webSign = 'Ana Ruiz';
    await press(t, 'Traer la de la web');
    await press(t, 'Guardar');
    expect(a.sign, 'Ana Ruiz');
    expect(await _store.read(key: _key), isNull);
  });

  testWidgets('Solo la firma no es un mensaje, y no deja borradores', (
    t,
  ) async {
    final a = _Fake()..webSign = 'Ana Ruiz';
    await _open(t, [a]);
    await press(t, 'Redactar');
    await back(t);
    expect(a.drafts, isEmpty);
    await press(t, 'Redactar');
    await t.enterText(find.byType(TextField).first, 'eva@example.org');
    await press(t, 'Enviar');
    expect(find.textContaining('El mensaje está vacío'), findsOneWidget);
    expect(a.posted, isEmpty);
    final body = _body(t).controller!;
    body.text = 'Hola:${body.text}';
    await press(t, 'Enviar');
    expect(a.posted.values.single.body, 'Hola:\n\n-- \nAna Ruiz');
  });

  testWidgets('Al cambiar de cuenta cambia la firma, si no se ha tocado', (
    t,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final a = _Fake('docente')..webSign = 'Ana Ruiz';
    final b = _Fake('tic')..webSign = 'Coordinación TIC';
    final c = _Fake('otra');
    await _open(t, [a, b, c]);
    Future<void> from(Account old, Account x) async {
      await tap(t, find.text(old.email).last);
      await tap(t, find.text(x.email).last);
    }

    await press(t, 'Redactar');
    final body = _body(t).controller!;
    body.text = 'Hola:${body.text}';
    await from(a, b);
    expect(body.text, 'Hola:\n\n-- \nCoordinación TIC');
    await from(b, c);
    expect(body.text, 'Hola:');
    await from(c, a);
    expect(body.text, 'Hola:\n\n-- \nAna Ruiz');
    body.text = 'Hola:\n\n-- \nAna';
    await from(a, b);
    expect(body.text, 'Hola:\n\n-- \nAna');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('En el móvil se puede quitar sin perder el texto', (t) async {
    final a = _Fake()
      ..webSign = 'Ana Ruiz'
      ..remembered = true;
    await _open(t, [a], width: 400);
    await side(t, 'Ajustes');
    await tap(t, find.text('Ana Ruiz'));
    await tap(t, find.text('Ponerla en lo que escriba'));
    await press(t, 'Guardar');
    expect(find.text('No se pone'), findsOneWidget);
    expect((a.sign, a.signature), ('Ana Ruiz', ''));
    expect(await _store.read(key: _key), contains('"on":false'));
    // Al cerrar la sesión no queda en el móvil.
    await signOut(t, a.label);
    expect(await _store.read(key: _key), isNull);
  });
}
