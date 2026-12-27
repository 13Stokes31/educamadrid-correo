import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/notices.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

Note _note(int uid, {bool seen = false, Folder folder = inboxFolder}) => Note(
  uid,
  7,
  folder,
  seen,
  'Asunto $uid',
  DateTime(2026, 12, 1).add(Duration(minutes: uid)),
  const [Person('Inés Soler', 'ines@example.org', 'Remitente')],
);

class _Server extends FakeAccount {
  _Server(super.user, this.has);
  List<Note> has;
  @override
  Future<List<Note>> fetch(Folder f) async =>
      f.kind == FolderKind.inbox ? has : [];
  @override
  Future<Content> read(Note n) async {
    setSeen([n], true);
    return plainContent('Hola');
  }

  @override
  Future<void> markOnServer(List<Note> all, bool seen) async {}
  @override
  Future<(List<Note>, bool)> searchServer(Folder f, String text) async =>
      (<Note>[], false);
}

void main() {
  const window = MethodChannel('buzon/ventana');
  late List<Object?> told;
  setUp(() {
    told = [];
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(window, (call) async {
          if (call.method == 'sinleer') told.add(call.arguments);
          return null;
        });
  });

  Future<void> open(WidgetTester t, List<Account> accounts) async {
    size(t, 1250);
    for (final a in accounts) {
      await a.refresh(inboxFolder);
    }
    await t.pumpWidget(app(Home(accounts)));
    await t.pumpAndSettle();
  }

  testWidgets('El número sigue a lo que se lee, se mueve y llega', (t) async {
    final a = _Server('ana', [_note(3), _note(2), _note(1, seen: true)]);
    await open(t, [a]);
    expect(told, [2]);
    await t.tap(find.text('Asunto 3'));
    await t.pumpAndSettle();
    expect(told.last, 1);
    a.has = [_note(4), _note(3, seen: true), _note(2), _note(1, seen: true)];
    a.tell!(const News(kind: NewsKind.mail, folder: 'INBOX'));
    await a.refresh(inboxFolder);
    await t.pumpAndSettle();
    a.tell!(const News(kind: NewsKind.mail, folder: 'INBOX'));
    await t.pumpAndSettle();
    expect(told.last, 2);
    // Quitar la aplicación quita también el número.
    await t.pumpWidget(const SizedBox());
    expect(told.last, 0);
  });
  testWidgets('El lateral cuenta también las carpetas sin abrir', (t) async {
    const archive = Folder(
      path: 'Archivo',
      name: 'Archivo',
      kind: FolderKind.archive,
    );
    final a = _Server('ana', [_note(1, seen: true)]);
    a.folders = [...a.folders, archive];
    await open(t, [a]);
    int unread() => a.marks(flagged: false);
    expect(unread(), 0);
    // Acaba de bajar, y nadie ha entrado en Archivo.
    a.copy['Archivo'] = [_note(9, folder: archive), _note(8, folder: archive)];
    a.tell!(const News(kind: NewsKind.mail, folder: 'Archivo'));
    await t.pumpAndSettle();
    expect(unread(), 2);
  });
  testWidgets('Suma las cuentas y lo que no cabe en la lista', (t) async {
    // Los dos más antiguos están sin leer, por debajo de los 200 que se enseñan.
    final a = _Server('ana', [
      for (var i = 250; i > 0; i--) _note(i, seen: i > 2),
    ]);
    final b = _Server('tic', [_note(5)]);
    await open(t, [a, b]);
    expect(a.notes(a.inbox).length, 200);
    expect(told, [3]);
    // Al buscar se lee la lista entera, pero no se cuentan dos veces.
    await a.search(inboxFolder, 'Asunto');
    expect(a.unread, 2);
    await a.showAll(inboxFolder);
    expect(a.unread, 2);
  });
  test('El aviso dice de cuántos correos habla', () {
    final a = _Server('ana', []);
    List<int> counts(int n) => [
      for (final notice in noticesFor(
        a,
        [for (var i = 1; i <= n; i++) _note(i)],
        named: false,
        detail: NoticeDetail.all,
      ))
        notice.count,
    ];
    expect(counts(2), [1, 1]);
    expect(counts(5), [5]);
  });
}
