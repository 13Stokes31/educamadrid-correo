import 'package:buzon/contacts.dart';
import 'package:buzon/service.dart';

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
  Future<List<Note>> list(Folder f) async => [...?copy[f.path]];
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
  Future<void> moveOnServer(Note n, Folder to) async =>
      done.add('mover ${n.uid} a ${to.path}');
  @override
  Future<bool> send(Draft d) async {
    if (down != null) throw down!;
    done.add('enviar');
    return true;
  }

  @override
  Future<void> close() async => closed = true;
}
