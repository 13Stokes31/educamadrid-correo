import 'dart:async' show StreamIterator;
import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:buzon/src/rust/api.dart';
import 'package:buzon/src/rust/frb_generated.dart';

// Dart y Rust juntos contra el servidor falso, que compila `cargo test`. No sale de este
// equipo.
void check(bool ok, String what) =>
    ok ? null : throw StateError('Falla: $what');

Future<void> until(String what, Future<bool> Function() done) async {
  for (var i = 0; i < 100; i++) {
    if (await done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw StateError('No llega: $what');
}

Future<void> fails(String what, Future<Object?> Function() work) async {
  try {
    await work();
  } catch (_) {
    return;
  }
  throw StateError('Tenía que fallar: $what');
}

Future<void> main() async {
  const base = 'rust/target/release';
  final lib = Platform.isWindows ? 'correo_core.dll' : 'libcorreo_core.so';
  final exe = Platform.isWindows ? '.exe' : '';
  await RustLib.init(
    externalLibrary: ExternalLibrary.open(File('$base/$lib').absolute.path),
  );
  final fake = await Process.start('$base/examples/servidor_falso$exe', []);
  final said = StreamIterator(
    fake.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  final folder = await Directory.systemTemp.createTemp('buzon-prueba-');
  try {
    check(plainText(html: '<p>Ana<br>Ruiz</p>') == 'Ana\nRuiz', 'el texto');

    // Un usuario imposible se rechaza antes de tocar la red.
    await fails('un usuario vacío', () => Engine.open(user: '', password: ''));

    await said.moveNext();
    final [imap, smtp] = said.current.split(' ').map(int.parse).toList();
    final server = Server(
      imap: '127.0.0.1',
      imapPort: imap,
      smtp: '127.0.0.1',
      smtpPort: smtp,
      certificate: await File('rust/pruebas/servidor.pem').readAsString(),
    );
    final copy = LocalCopy(path: '${folder.path}/ficticio.db', key: '0f' * 32);
    Future<Engine> open() => Engine.open(
      server: server,
      user: 'ficticio',
      password: 'ficticia',
      copy: copy,
    );

    var engine = await open();
    final news = <NewsKind>{};
    await engine.sync_(folder: 'INBOX', asked: true);
    await engine.syncFolders(asked: true);
    var over = false;
    engine.news().listen((n) => news.add(n.kind), onDone: () => over = true);
    check((await engine.folders()).length == 5, 'las carpetas');
    var list = await engine.listing(folder: 'INBOX', most: 200);
    check(list.items.first.subject == 'Mensaje 3', 'la lista');
    check(!list.items.first.seen && list.items.last.seen, 'lo leído');
    final uid = list.items.first.uid, validity = list.validity;
    Future<Content> read() =>
        engine.read(folder: 'INBOX', uid: uid, validity: validity);
    check((await read()).text.trim() == 'Texto de Mensaje 3', 'el texto');

    // Preguntaría a los 20 segundos: como al volver a la aplicación, se adelanta.
    engine.rest(resting: true);
    fake.stdin.writeln('nuevo Recién llegado');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    engine.rest(resting: false);
    await until('el correo nuevo', () async {
      list = await engine.listing(folder: 'INBOX', most: 200);
      return list.items.first.subject == 'Recién llegado';
    });
    check(news.contains(NewsKind.mail), 'el aviso de correo nuevo');

    // Lo que sigue sin leer, lo que tiene bandera, cuántos hay y la conversación.
    await engine.flag(
      folder: 'INBOX',
      uids: [uid],
      validity: validity,
      on_: true,
    );
    final flagged = await engine.gather(flagged: true, most: 200);
    check(flagged.single.item.uid == uid, 'los que tienen bandera');
    final unread = await engine.gather(flagged: false, most: 200);
    check(unread.first.item.subject == 'Recién llegado', 'los no leídos');
    final count = (await engine.tally()).firstWhere((t) => t.folder == 'INBOX');
    check(count.all == 4 && count.flagged == 1, 'los números');
    final talk = await engine.talk(folder: 'INBOX', uid: uid);
    check(talk.single.item.uid == uid, 'la conversación');
    check(await engine.used() >= 0, 'lo que ocupa');

    // Un borrador se guarda, se sustituye, se vuelve a abrir y se quita.
    const id = '<b1@educa.madrid.org>';
    Future<void> keep(String body) => engine.saveDraft(
      draft: Draft(
        name: 'Ficticio Pérez',
        to: [Address(name: 'Uno, Dos', email: 'uno@example.org')],
        cc: [],
        bcc: [Address(name: '', email: 'oculta@example.org')],
        subject: 'Excursión',
        body: body,
        thread: '<a@example.org>',
        attachments: [Attachment(name: 'a.pdf', data: utf8.encode('datos'))],
      ),
      id: id,
      asked: true,
    );
    await keep('Primera');
    await engine.sync_(folder: 'Borradores', asked: true);
    await keep('Primera y segunda');
    final drafts = await engine.listing(folder: 'Borradores', most: 200);
    check(drafts.items.length == 1, 'un solo borrador');
    final draft = await engine.openDraft(
      folder: 'Borradores',
      uid: drafts.items.single.uid,
      validity: drafts.validity,
    );
    check(
      draft.id == id &&
          !draft.formatted &&
          draft.draft.body == 'Primera y segunda' &&
          draft.draft.to.single.name == 'Uno, Dos' &&
          draft.draft.bcc.single.email == 'oculta@example.org' &&
          draft.draft.thread == '<a@example.org>' &&
          utf8.decode(draft.draft.attachments.single.data) == 'datos',
      'el borrador, como estaba',
    );
    await engine.dropDraft(id: id);
    final rest = await engine.listing(folder: 'Borradores', most: 200);
    check(rest.items.isEmpty, 'el borrador, quitado');

    // Un envío se puede deshacer o entregar, y lo enviado se encuentra buscando.
    Future<void> post(int hold) => engine.post(
      draft: Draft(
        name: 'Ficticio Pérez',
        to: [Address(name: 'Uno, Dos', email: 'uno@example.org')],
        cc: [],
        bcc: [Address(name: '', email: 'oculta@example.org')],
        subject: 'Excursión',
        body: 'Salimos a las nueve',
        thread: '',
        attachments: [],
      ),
      id: id,
      hold: hold,
    );
    await post(60);
    final waiting = await engine.outbox();
    check(waiting.single.state == SendState.waiting, 'la salida');
    check((await engine.unpost(id: id)).draft.body.isNotEmpty, 'deshacer');
    await post(0);
    final sent = await engine.flush(id: id, asked: false);
    check(sent.state == SendState.sent && sent.note.isEmpty, 'el envío');
    check((await engine.outbox()).isEmpty, 'la salida, vacía');
    final found = await engine.search(folder: 'Enviados', text: 'nueve');
    check(found.items.single.subject == 'Excursión', 'la búsqueda');
    await engine.moveMessages(
      folder: 'Enviados',
      uids: [found.items.single.uid],
      validity: found.validity,
      to: 'Archivo',
    );
    final moved = await engine.search(folder: 'Archivo', text: 'nueve');
    check(moved.items.length == 1, 'lo movido');

    // Sin red, después de cerrar: lo descargado sigue ahí.
    await engine.close(erase: false);
    await until('el fin de los avisos', () async => over);
    fake.stdin.writeln('cortar');
    // Atiende las órdenes por turno: si contesta a la segunda, ya ha hecho la primera.
    fake.stdin.writeln('ver');
    await said.moveNext();
    engine = await open();
    list = await engine.listing(folder: 'INBOX', most: 200);
    check(list.items.length == 4, 'la lista sin red');
    check((await read()).text.trim() == 'Texto de Mensaje 3', 'releer sin red');
    await fails(
      'actualizar sin red',
      () => engine.sync_(folder: 'INBOX', asked: true),
    );
    await engine.mark(
      folder: 'INBOX',
      uids: [uid],
      validity: validity,
      seen: false,
    );

    fake.stdin.writeln('volver');
    fake.stdin.writeln('ver');
    await said.moveNext();
    await engine.sync_(folder: 'INBOX', asked: true);
    fake.stdin.writeln('ver');
    await said.moveNext();
    check(said.current.contains('INBOX=[1,2,3*,4*]'), 'lo marcado sin red');

    await engine.close(erase: true);
    check(await folder.list().isEmpty, 'no queda nada al quitar la cuenta');
    stdout.writeln('Dart → Rust → servidor falso: correcto.');
  } finally {
    await said.cancel();
    fake.kill();
    RustLib.dispose();
    await folder.delete(recursive: true);
  }
}
