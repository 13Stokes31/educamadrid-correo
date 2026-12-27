import 'package:buzon/contacts.dart';
import 'package:buzon/service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_account.dart';

const _archive = Folder(
  path: 'Archivo',
  name: 'Archivo',
  kind: FolderKind.archive,
);
const _trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);

Note _note(
  int uid, {
  Folder folder = inboxFolder,
  bool seen = false,
  bool flagged = false,
  DateTime? date,
}) => Note(
  uid,
  1,
  folder,
  seen,
  'Mensaje $uid',
  date ?? DateTime(2026, 10, 9, 8, uid),
  const [Person('Inés Soler', 'ines@example.org', 'Remitente')],
  flagged: flagged,
);

void main() {
  FakeAccount account() => FakeAccount()
    ..folders = const [inboxFolder, _archive, _trash]
    ..copy.addAll({
      'INBOX': [_note(3), _note(2, seen: true, flagged: true)],
      'Archivo': [_note(5, folder: _archive), _note(4, folder: _archive)],
      'Trash': [_note(9, folder: _trash, flagged: true)],
    });

  test('Sin leer y Marcados juntan las carpetas, menos la papelera', () async {
    final a = account();
    await a.reload(inboxFolder);
    await a.gather(flagged: false);
    await a.gather(flagged: true);
    List<int> uids(bool flagged) => [
      for (final n in a.marked(flagged: flagged)) n.uid,
    ];
    expect(uids(false), [5, 4, 3]);
    expect(uids(true), [2]);
    // El número cuenta también las carpetas que no se han abierto.
    expect(a.marks(flagged: false), 3);
    expect(a.unreadIn(_archive), 2);
    expect(a.messagesIn(_trash), 1);

    // Lo que se lee sigue a la vista, pero ya no cuenta.
    await a.mark([a.marked(flagged: false).first], seen: true);
    expect(uids(false), [5, 4, 3]);
    expect(a.marks(flagged: false), 2);
    expect(a.unreadIn(_archive), 1);
    await a.gather(flagged: false, keep: true);
    expect(uids(false), [5, 4, 3]);
    await a.gather(flagged: false);
    expect(uids(false), [4, 3]);
  });

  test('La bandera cambia en todas las listas y se dice al servidor', () async {
    final a = account();
    await a.reload(inboxFolder);
    await a.gather(flagged: false);
    await a.flag([a.marked(flagged: false).last], on: true);
    expect(a.notes(inboxFolder).first.flagged, isTrue);
    expect(a.marks(flagged: true), 2);
    expect(a.done, ['bandera 3 true']);
  });

  test('Lo que se está moviendo deja de contar', () async {
    final a = account();
    await a.reload(inboxFolder);
    await a.gather(flagged: false);
    a.hidden.addAll([a.marked(flagged: false).first, a.notes(inboxFolder)[0]]);
    expect(a.unreadIn(_archive), 1);
    expect(a.unread, 0);
    expect(a.marks(flagged: false), 1);
  });

  test('Las fechas se agrupan por día, semana, mes y meses anteriores', () {
    // Viernes.
    final now = DateTime(2026, 10, 9, 11);
    String group(DateTime d) => _note(1, date: d).group(now);
    expect(group(DateTime(2026, 10, 9, 8)), 'Hoy');
    expect(group(DateTime(2026, 10, 8, 23)), 'Ayer');
    expect(group(DateTime(2026, 10, 5)), 'Esta semana');
    expect(group(DateTime(2026, 10, 4)), 'Este mes');
    expect(group(DateTime(2026, 9, 24)), 'Septiembre');
    expect(group(DateTime(2025, 12, 24)), 'Diciembre de 2025');
    // La semana que empezó el mes pasado sigue siendo esta semana.
    expect(
      _note(1, date: DateTime(2026, 9, 28)).group(DateTime(2026, 10, 1)),
      'Esta semana',
    );
  });
}
