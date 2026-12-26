import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/attachments.dart';
import 'package:buzon/compose.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:buzon/src/rust/api.dart' show Picture;
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

const _sent = Folder(path: 'En', name: 'En', kind: FolderKind.sent);
// De hoy: quien lo reciba puede leerlo otro día, y «hoy» no le serviría.
final _date = DateTime.now().copyWith(hour: 9, minute: 5);
String _day(DateTime d) =>
    '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')}/${d.year}';

class _Fake extends FakeAccount {
  _Fake() {
    folders = const [inboxFolder, _sent];
    copy['INBOX'] = [
      Note(
        1,
        1,
        inboxFolder,
        true,
        'Horario',
        _date,
        const [Person('Ana Ruiz', 'ana@educa.madrid.org', 'Remitente')],
        to: const [
          Person('', 'ficticio@educa.madrid.org', ''),
          Person('Luis', 'luis@educa.madrid.org', ''),
        ],
        thread: '<uno@example.org>',
      ),
    ];
    copy['En'] = [
      Note(
        2,
        1,
        _sent,
        true,
        'Fwd: Acta',
        _date,
        const [Person('Luis', 'luis@educa.madrid.org', '')],
        to: const [Person('Luis', 'luis@educa.madrid.org', '')],
        bcc: const [Person('', 'oculta@example.org', '')],
      ),
    ];
  }
  int size = 3;
  @override
  Future<void> sync(Folder f, {required bool asked}) async {}
  @override
  Future<Content> read(Note n) async {
    if (down != null) throw down!;
    return Content(
      text: 'Texto original',
      html: '',
      pictures: [
        Picture(id: 'logo', data: Uint8List.fromList([0x89, 0x50, 1, 2])),
      ],
      attachments: [Attachment(name: 'acta.pdf', data: Uint8List(size))],
    );
  }

  Draft? last;
  @override
  void sent(Draft d) => last = d;
}

Future<void> _press(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).last);
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

Future<_Fake> _open(WidgetTester t, {double width = 1250}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
  final a = _Fake();
  await t.pumpWidget(MaterialApp(home: Home([a])));
  await t.pumpAndSettle();
  return a;
}

void main() {
  for (final width in [390.0, 1250.0]) {
    testWidgets('Se reenvía con su texto y sus adjuntos a $width px', (
      t,
    ) async {
      final a = await _open(t, width: width);
      await _press(t, 'Horario');
      await _press(t, 'Reenviar');
      expect(find.byType(Compose), findsOneWidget);
      // Todavía no hay a quién.
      await _press(t, 'Enviar');
      expect(find.textContaining('Indica un destinatario'), findsOneWidget);
      await t.enterText(find.byType(EditableText).first, 'eva@example.org');
      final body = t.widget<EditableText>(find.byType(EditableText).last);
      // Se escribe por delante de lo reenviado.
      expect(body.controller.selection.baseOffset, 0);
      expect(body.controller.text, '''


---------- Mensaje reenviado ----------
De: Ana Ruiz <ana@educa.madrid.org>
Fecha: ${_day(_date)} a las 09:05
Asunto: Horario
Para: ficticio@educa.madrid.org, Luis <luis@educa.madrid.org>

Texto original''');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await _press(t, 'Enviar');
      await t.pump(Account.hold);
      await t.pumpAndSettle();
      expect(emails(a.last!.to), ['eva@example.org']);
      expect(a.last!.subject, 'Fwd: Horario');
      // Es otra conversación.
      expect(a.last!.thread, '');
      expect(a.last!.attachments.map((f) => f.name), [
        'acta.pdf',
        'imagen-1.png',
      ]);
    });
  }
  testWidgets('Lo enviado también, sin contar la copia oculta', (t) async {
    await _open(t);
    await _press(t, 'Enviados');
    await _press(t, 'Fwd: Acta');
    expect(find.text('Responder'), findsNothing);
    await _press(t, 'Reenviar');
    final fields = t.widgetList<EditableText>(find.byType(EditableText));
    expect(fields.elementAt(1).controller.text, 'Fwd: Acta');
    expect(fields.last.controller.text, contains('Para: Luis <luis@'));
    expect(fields.last.controller.text, isNot(contains('oculta@')));
  });
  testWidgets('Salir sin tocar nada no deja un borrador', (t) async {
    final a = await _open(t);
    await _press(t, 'Horario');
    await _press(t, 'Reenviar');
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.byType(Compose), findsNothing);
    expect(a.done, isEmpty);
  });
  testWidgets('Si los adjuntos pesan demasiado lo dice antes de enviar', (
    t,
  ) async {
    final a = await _open(t);
    a.size = maxAttachments;
    await _press(t, 'Horario');
    await _press(t, 'Reenviar');
    await t.enterText(find.byType(EditableText).first, 'eva@example.org');
    await _press(t, 'Enviar');
    expect(find.textContaining('Quita alguno'), findsOneWidget);
    expect(a.posted, isEmpty);
  });
  testWidgets('Si no se puede leer, lo dice y no abre nada', (t) async {
    final a = await _open(t);
    await _press(t, 'Horario');
    a.down = 'Sin conexión.';
    await _press(t, 'Reenviar');
    expect(find.text('Sin conexión.'), findsOneWidget);
    expect(find.byType(Compose), findsNothing);
  });
}
