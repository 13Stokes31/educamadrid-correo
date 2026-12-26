import 'package:buzon/contacts.dart';
import 'package:buzon/service.dart';

// Direcciones sin nombre, y al revés.
List<Address> to(List<String> emails) => [
  for (final e in emails) Address(name: '', email: e),
];
List<String> emails(List<Address> all) => [for (final a in all) a.email];

// Cuenta sin motor ni red, para las pruebas de la interfaz. Como en la de verdad, se
// enseña lo descargado, y solo `sync` va al servidor. Cada prueba dice qué hay en él con
// `fetch`.
class FakeAccount extends Account {
  FakeAccount([super.user = 'ficticio', super.password = '']);
  // Lo descargado de cada carpeta.
  final copy = <String, List<Note>>{};
  // Con esto se le cuentan novedades, como hace el motor.
  void Function(News)? tell;
  bool? resting;
  bool closed = false;

  Future<List<Note>> fetch(Folder f) async => [];
  @override
  Future<void> sync(Folder f, {required bool asked}) async =>
      copy[f.path] = await fetch(f);
  @override
  Future<(List<Note>, bool, int)> list(Folder f, int most) async {
    final all = copy[f.path] ?? const <Note>[];
    return (
      [...all.take(most)],
      all.length > most || (undone[f.path]?.isNotEmpty ?? false),
      all.where((n) => !n.seen).length,
    );
  }

  // Lo más antiguo de cada carpeta, que aún no se ha descargado.
  final undone = <String, List<Note>>{};
  @override
  Future<void> fetchOlder(Folder f) async {
    if (down != null) throw down!;
    final some = [...?undone[f.path]?.take(100)];
    undone[f.path]?.removeRange(0, some.length);
    copy[f.path] = [...?copy[f.path], ...some];
  }

  @override
  Future<void> loadFolders({bool asked = false}) async {}
  @override
  Future<void> readFolders() async {}
  @override
  Future<void> listen(void Function(News) told) async => tell = told;
  @override
  void rest(bool resting) => this.resting = resting;
  // Se pide sola al entrar: aquí no puede llegar a la web de verdad.
  @override
  Future<List<Person>> webBook() async => book;
  // Los borradores del servidor, y lo que se le ha ido pidiendo con ellos.
  final drafts = <String, Draft>{}, done = <String>[];
  // Si no es nulo, el servidor no contesta y este es el motivo.
  String? down;
  @override
  Future<void> saveDraft(Draft d, String id, {required bool asked}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (down != null) throw down!;
    done.add(closed ? 'guardar tarde' : 'guardar');
    drafts[id] = d;
  }

  @override
  Future<OpenDraft> openDraft(Note n) async => opens!;
  OpenDraft? opens;
  @override
  Future<void> dropDraft(String id, {required bool trash}) async {
    if (down != null) throw down!;
    done.add(trash ? 'papelera' : 'quitar');
    drafts.remove(id);
  }

  @override
  Future<void> moveOnServer(List<Note> all, Folder to) async =>
      done.add('mover ${all.map((n) => n.uid).join(',')} a ${to.path}');
  @override
  Future<void> markOnServer(List<Note> all, bool seen) async =>
      done.add('marcar ${all.map((n) => n.uid).join(',')} $seen');
  // La bandeja de salida, con lo que se dirá al entregar cada mensaje. Sin nada, sale.
  final out = <String, Outgoing>{}, posted = <String, Draft>{};
  Sent? answer;
  // Veces que se ha intentado entregar algo.
  int tries = 0;
  @override
  Future<void> post(Draft d, String id) async {
    posted[id] = d;
    hold(id, SendState.waiting, '');
  }

  void hold(String id, SendState state, String note) => out[id] = Outgoing(
    id: id,
    people: const [],
    subject: posted[id]!.subject,
    state: state,
    note: note,
  );
  @override
  Future<void> readOutbox() async => waiting = [...out.values];
  @override
  Future<OpenDraft> unpost(String id) async {
    out.remove(id);
    return OpenDraft(id: id, draft: posted.remove(id)!, formatted: false);
  }

  @override
  Future<Sent> flush(String id, {required bool asked}) async {
    tries++;
    final end =
        answer ??
        Sent(
          state: down == null ? SendState.sent : SendState.waiting,
          note: down ?? '',
        );
    if (end.state != SendState.sent) {
      hold(id, end.state, end.note);
      return end;
    }
    done.add('enviar');
    out.remove(id);
    drafts.remove(id);
    sent(posted.remove(id)!);
    return end;
  }

  void sent(Draft d) {}

  @override
  Future<void> close() async => closed = true;
}
