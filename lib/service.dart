import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'contacts.dart';
import 'demo_newsletter.dart';
import 'src/rust/api.dart' as rust;
import 'src/rust/api.dart' show Attachment, Content, Draft, Folder, FolderKind;
import 'src/rust/frb_generated.dart';
import 'web_contacts.dart';
import 'web_schedule.dart' as web;

export 'src/rust/api.dart' show Attachment, Content, Draft, Folder, FolderKind;

// Mensaje sin formato.
Content plainContent(String text, [List<Attachment> files = const []]) =>
    Content(text: text, html: '', pictures: const [], attachments: files);

// Parte fija del aviso de `DENIED` en rust/src/mail.rs, que lo comprueba en sus pruebas.
const deniedText = 'ha rechazado el usuario o la contraseña';

const inboxFolder = Folder(
  path: 'INBOX',
  name: 'Entrada',
  kind: FolderKind.inbox,
);

extension FolderInfo on Folder {
  String get label => switch (kind) {
    FolderKind.inbox => 'Entrada',
    FolderKind.sent => 'Enviados',
    FolderKind.drafts => 'Borradores',
    FolderKind.archive => 'Archivo',
    FolderKind.junk => 'Correo no deseado',
    FolderKind.trash => 'Papelera',
    FolderKind.other => name,
  };
  // Mensajes propios: interesa a quién van, no de quién son.
  bool get outgoing => kind == FolderKind.sent || kind == FolderKind.drafts;
}

String _pad(int n) => n.toString().padLeft(2, '0');
String _time(DateTime d) => '${_pad(d.hour)}:${_pad(d.minute)}';
// Días de calendario desde una fecha. En UTC, para que el cambio de hora no cuente.
int _daysAgo(DateTime d, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
String when(DateTime d) => switch (_daysAgo(d, DateTime.now())) {
  0 => 'hoy a las ${_time(d)}',
  1 => 'ayer a las ${_time(d)}',
  _ => '${_pad(d.day)}/${_pad(d.month)}/${d.year} a las ${_time(d)}',
};

class Note {
  final int uid, validity;
  final Folder folder;
  bool seen;
  final String subject;
  final DateTime date;
  final List<Person> people, replyTo, to, cc, bcc;
  // Identificadores de la conversación, para que la respuesta no quede suelta.
  final String thread;
  // Lo que se lee al abrirlo en la demo, donde no hay servidor.
  final Content? sample;
  Note(
    this.uid,
    this.validity,
    this.folder,
    this.seen,
    this.subject,
    this.date,
    this.people, {
    this.replyTo = const [],
    this.to = const [],
    this.cc = const [],
    this.bcc = const [],
    this.thread = '',
    this.sample,
  });
  // Como en el servidor: en la otra carpeta es otro mensaje, con otro número.
  Note copyTo(Folder to, int uid) => Note(
    uid,
    validity,
    to,
    seen,
    subject,
    date,
    people,
    replyTo: replyTo,
    to: this.to,
    cc: cc,
    bcc: bcc,
    thread: thread,
    sample: sample,
  );
  bool get outgoing => folder.outgoing;
  // Al actualizar llegan objetos nuevos del mismo mensaje.
  bool same(Note? n) =>
      n != null &&
      n.uid == uid &&
      n.validity == validity &&
      n.folder.path == folder.path;
  // Quien escribe puede pedir que se le conteste en otra dirección (Reply-To).
  Person? get replyTarget => replyTo.firstOrNull ?? people.firstOrNull;
  bool get repliesElsewhere =>
      replyTo.isNotEmpty &&
      !people.any(
        (p) => p.email.toLowerCase() == replyTo.first.email.toLowerCase(),
      );
  // A quién se responde con «Responder a todos»: a quien escribe y a los demás, sin
  // repetir a nadie ni incluir la cuenta propia.
  ({List<String> to, List<String> cc}) replyAll(String self) {
    final seen = {self.toLowerCase()};
    List<String> others(Iterable<Person> people) => [
      for (final p in people)
        if (seen.add(p.email.toLowerCase())) p.email,
    ];
    return (
      to: others([...replyTo.isEmpty ? people : replyTo, ...to]),
      cc: others(cc),
    );
  }

  String get title => subject.isEmpty ? '(Sin asunto)' : subject;
  String get sender => people.isNotEmpty
      ? people.first.label
      : outgoing
      ? 'Sin destinatario'
      : 'Sin dirección';
  int daysAgo(DateTime now) => _daysAgo(date, now);
  String group(DateTime now) => switch (daysAgo(now)) {
    <= 0 => 'Hoy',
    1 => 'Ayer',
    < 7 => 'Últimos 7 días',
    _ => 'Anteriores',
  };
  String get shortDate => switch (daysAgo(DateTime.now())) {
    0 => _time(date),
    1 => 'Ayer',
    _ => '${_pad(date.day)}/${_pad(date.month)}',
  };
  String get longDate => when(date);
}

class Account {
  final String user;
  final String _password;
  final bool demo;
  Account(this.user, this._password) : demo = false;
  Account.sample([this.user = 'demo']) : _password = '', demo = true;
  String get email => !demo
      ? '$user@educa.madrid.org'
      : user == 'demo'
      ? 'docente@example.org'
      : '$user@example.org';
  // Nombre corto y color que la distinguen de las otras cuentas abiertas.
  late String label = user;
  int tint = 0;
  // Agenda de la web, y si al redactar se sugieren también los enviados recientes.
  List<Person> book = const [];
  bool suggestRecent = true;
  // Última vez que se trajo de la web y último intento. Sin la primera no se repite sola.
  DateTime? synced, syncTried;
  // Guardada en este equipo: su agenda también se puede guardar.
  bool remembered = false;
  Future<List<Person>> webBook() => downloadBook(user, _password);
  // Termina cuando se han leído la agenda y los ajustes guardados.
  Future<void> loaded = Future.value();
  // El servidor ha rechazado la contraseña: insistir podría bloquear la cuenta.
  bool denied = false;

  // Cuentas que se recuerdan, con su contraseña, en el almacén seguro del sistema
  // (KWallet en KDE). Solo si se pide al entrar, y hasta que se cierra su sesión.
  static const _store = FlutterSecureStorage();
  static const _savedKey = 'buzon.accounts.v1';
  static Future<List<Account>> saved() async {
    final raw = await _store.read(key: _savedKey);
    return [
      if (raw != null)
        for (final e in jsonDecode(raw) as List)
          Account(e['user'], e['password'])..remembered = true,
    ];
  }

  static Future<void> _write(List<Account> all) => all.isEmpty
      ? _store.delete(key: _savedKey)
      : _store.write(
          key: _savedKey,
          value: jsonEncode([
            for (final a in all) {'user': a.user, 'password': a._password},
          ]),
        );

  Future<void> save() async {
    final all = await saved();
    final i = all.indexWhere((a) => a.user == user);
    i < 0 ? all.add(this) : all[i] = this;
    await _write(all);
    remembered = true;
  }

  Future<void> forget() async {
    final all = await saved();
    final rest = all.where((a) => a.user != user).toList();
    if (rest.length < all.length) await _write(rest);
  }

  // Orienta, pero no demuestra que un remitente interno sea auténtico.
  bool isExternal(Person p) => p.domain != email.split('@').last;
  static Future<void>? _ready;
  static Future<void> start() => _ready ??= RustLib.init(
    externalLibrary: ExternalLibrary.open(
      Platform.isAndroid
          ? 'libcorreo_core.so'
          : Platform.isWindows
          ? '${File(Platform.resolvedExecutable).parent.path}\\correo_core.dll'
          : '${File(Platform.resolvedExecutable).parent.path}/lib/libcorreo_core.so',
    ),
  );
  // Solo Entrada es segura hasta que el servidor dice qué carpetas hay.
  List<Folder> folders = const [inboxFolder];
  // Mensajes descargados de cada carpeta, por su ruta.
  final mail = <String, List<Note>>{};
  // Mensajes que se están moviendo: ya no se enseñan, pero se puede deshacer.
  final hidden = <Note>[];
  List<Note> notes(Folder? f) => [
    for (final n in mail[f?.path] ?? const <Note>[])
      if (!hidden.any(n.same)) n,
  ];
  Folder? folderFor(FolderKind kind) =>
      folders.where((f) => f.kind == kind).firstOrNull;
  Folder? get sentFolder => folderFor(FolderKind.sent);
  List<Note> get outbox => notes(sentFolder);

  Future<void> loadFolders() async {
    if (demo) return;
    await start();
    final all = await rust.folders(user: user, password: _password);
    folders = [
      if (all.every((f) => f.kind != FolderKind.inbox)) inboxFolder,
      ...all,
    ];
  }

  // Cuenta los cambios hechos aquí, para no pisarlos con una lista anterior a ellos.
  int _changes = 0;

  Future<void> refresh(Folder f) async {
    if (demo) return;
    for (var tries = 0; tries < 3; tries++) {
      final before = _changes;
      final rows = await list(f);
      if (before == _changes) {
        mail[f.path] = rows;
        return;
      }
    }
  }

  Future<List<Note>> list(Folder f) async {
    await start();
    final data = jsonDecode(
      await rust.mailbox(
        user: user,
        password: _password,
        folder: f.path,
        outgoing: f.outgoing,
      ),
    );
    return [
      for (final m in data['items'])
        Note(
          m['uid'],
          data['validity'],
          f,
          m['seen'],
          m['subject'],
          DateTime.fromMillisecondsSinceEpoch(m['time'] * 1000),
          [
            for (final a in m['people'])
              Person.from(a, f.outgoing ? 'Enviados' : 'Remitente'),
          ],
          replyTo: [for (final a in m['reply_to']) Person.from(a, 'Remitente')],
          to: [for (final a in m['to']) Person.from(a, 'Para')],
          cc: [for (final a in m['cc']) Person.from(a, 'CC')],
          bcc: [for (final a in m['bcc']) Person.from(a, 'CCO')],
          thread: m['thread'],
        ),
    ];
  }

  // Leer un mensaje también lo marca como leído en el servidor.
  Future<Content> read(Note n) async {
    final content = demo
        ? n.sample!
        : await rust.readMessage(
            user: user,
            password: _password,
            folder: n.folder.path,
            uid: n.uid,
            validity: n.validity,
          );
    setSeen(n, true);
    return content;
  }

  Future<void> markUnread(Note n) async {
    setSeen(n, false);
    if (demo) return;
    try {
      await rust.markUnread(
        user: user,
        password: _password,
        folder: n.folder.path,
        uid: n.uid,
        validity: n.validity,
      );
      // El servidor acaba de cambiar: una lista pedida antes ya no vale.
      _changes++;
    } catch (_) {
      setSeen(n, true);
      rethrow;
    }
  }

  Future<void> move(Note n, Folder to) async {
    _changes++;
    await moveOnServer(n, to);
    _changes++;
    mail[n.folder.path] = [
      for (final m in mail[n.folder.path] ?? const <Note>[])
        if (!m.same(n)) m,
    ];
    if (demo) {
      mail[to.path] = [n.copyTo(to, 1000 + _changes), ...?mail[to.path]];
    }
  }

  Future<void> moveOnServer(Note n, Folder to) async {
    if (demo) return;
    await rust.moveMessage(
      user: user,
      password: _password,
      folder: n.folder.path,
      uid: n.uid,
      validity: n.validity,
      to: to.path,
    );
  }

  // Al actualizar llegan objetos nuevos: se cambian también los de la lista.
  void setSeen(Note n, bool seen) {
    _changes++;
    n.seen = seen;
    for (final m in (mail[n.folder.path] ?? const <Note>[]).where(n.same)) {
      m.seen = seen;
    }
  }

  // Los envíos programados están en la web, no en una carpeta.
  final _planned = <web.Scheduled>[];
  Future<void> schedule(Draft d, DateTime date, {(String, int)? reply}) async {
    if (!demo) {
      return web.scheduleMessage(user, _password, d, date, reply: reply);
    }
    _planned.add(
      web.Scheduled(
        '${date.microsecondsSinceEpoch}-${_planned.length}',
        d.subject,
        [...d.to, ...d.cc, ...d.bcc].join(', '),
        '${web.two(date.day)}-${web.two(date.month)}-${date.year} ${web.two(date.hour)}:${web.two(date.minute)}',
      ),
    );
  }

  Future<List<web.Scheduled>> scheduled() async =>
      demo ? [..._planned] : await web.scheduledMessages(user, _password);
  Future<void> cancelScheduled(String id) async => demo
      ? _planned.removeWhere((m) => m.id == id)
      : await web.cancelScheduled(user, _password, id);

  Future<bool> send(Draft d) async {
    if (!demo) {
      return await rust.sendMessage(user: user, password: _password, draft: d);
    }
    final f = sentFolder!;
    List<Person> people(List<String> emails) => [
      for (final e in emails) Person('', e, 'Enviados'),
    ];
    mail
        .putIfAbsent(f.path, () => [])
        .insert(
          0,
          Note(
            100 + outbox.length,
            1,
            f,
            true,
            d.subject,
            DateTime.now(),
            people([...d.to, ...d.cc]),
            to: people(d.to),
            cc: people(d.cc),
            bcc: people(d.bcc),
            sample: plainContent(d.body, d.attachments),
          ),
        );
    return true;
  }

  void fill() {
    if (!demo) return;
    const sent = Folder(path: 'Sent', name: 'Sent', kind: FolderKind.sent);
    const archive = Folder(
      path: 'Archivo',
      name: 'Archivo',
      kind: FolderKind.archive,
    );
    const course = Folder(
      path: 'Cursos/4ESO',
      name: 'Cursos / 4.º ESO',
      kind: FolderKind.other,
    );
    const trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);
    folders = const [inboxFolder, sent, archive, course, trash];
    void example(
      int i,
      String name,
      String alias,
      String subject,
      String body,
      int minutes, {
      Folder folder = inboxFolder,
      String domain = 'example.org',
      String? replyTo,
      List<Person> to = const [],
      List<Person> cc = const [],
      List<Attachment> files = const [],
      Content? sample,
    }) {
      mail
          .putIfAbsent(folder.path, () => [])
          .add(
            Note(
              i,
              1,
              folder,
              folder != inboxFolder || i > 2,
              subject,
              DateTime.now().subtract(Duration(minutes: minutes)),
              [
                Person(
                  name,
                  '$alias@$domain',
                  folder.outgoing ? 'Enviados' : 'Remitente',
                ),
              ],
              replyTo: [if (replyTo != null) Person('', replyTo, 'Remitente')],
              to: to,
              cc: cc,
              sample: sample ?? plainContent(body, files),
            ),
          );
    }

    // La segunda cuenta de la demo, para ver cómo se juntan.
    if (user != 'demo') {
      label = 'Coordinación';
      example(
        1,
        'Soporte de aulas',
        'soporte',
        'Portátiles del carro 2',
        'Hola,\n\nLos portátiles del carro 2 ya están revisados.\n\nSoporte de aulas',
        34,
      );
      example(
        3,
        'Secretaría',
        'secretaria',
        'Pedido de cables',
        'El pedido de cables llega el martes.',
        1500,
      );
      example(
        1,
        'Soporte de aulas',
        'soporte',
        'Revisión de los portátiles',
        '¿Podéis revisar los del carro 2?',
        2000,
        folder: sent,
      );
      return;
    }
    label = 'Docente';
    example(
      1,
      'Jefatura de estudios',
      'jefatura',
      'Reunión de coordinación',
      'Buenos días,\n\nNos vemos el jueves a las 11:15 en la biblioteca para cerrar el calendario de evaluaciones.\n\nGracias por traer vuestras propuestas.\n\nUn saludo,\nJefatura de estudios',
      12,
      to: [
        Person('', email, 'Para'),
        const Person('Clara Ríos', 'clara@example.org', 'Para'),
        const Person('Marcos Ruiz', 'marcos@example.org', 'Para'),
      ],
      cc: const [Person('Coordinación TIC', 'tic@example.org', 'CC')],
    );
    example(
      2,
      'Clara Ríos',
      'clara',
      'Actividades de Matemáticas · 4.º ESO',
      'Hola,\n\n¿Revisamos juntos las actividades de polinomios del próximo viernes?\n\nGracias,\nClara',
      52,
    );
    example(
      3,
      'Biblioteca',
      'biblioteca',
      'Nuevas lecturas para el trimestre',
      'Ya podéis reservar los nuevos ejemplares en el recreo.',
      185,
      replyTo: 'prestamos@example.org',
      sample: demoNewsletter(
        'Ya podéis reservar los nuevos ejemplares en el recreo.',
      ),
    );
    example(
      4,
      'Coordinación TIC',
      'tic',
      'Aula de informática disponible',
      'La segunda aula vuelve a estar disponible a partir del lunes.',
      1480,
    );
    example(
      6,
      'Jefatura <jefatura@example.org>',
      'malo',
      'Confirma tu contraseña',
      'Ejemplo de suplantación: el nombre dice ser Jefatura, pero la dirección real es otra.',
      1600,
      domain: 'example.net',
    );
    example(
      5,
      'Secretaría',
      'secretaria',
      'Recogida de material',
      'Tenéis el material preparado en conserjería. Va la lista adjunta.',
      2900,
      files: [
        Attachment(
          name: 'Material.txt',
          data: utf8.encode('Ejemplo de adjunto:\n- Tizas\n- Folios\n'),
        ),
        Attachment(
          name: 'Reparto por departamentos.csv',
          data: utf8.encode('Departamento;Tizas\nMatemáticas;4\nLengua;4\n'),
        ),
      ],
    );
    example(
      3,
      'Marcos Ruiz',
      'marcos',
      'Horario del jueves',
      'Confirmado, gracias.',
      26,
      folder: sent,
    );
    example(
      1,
      'Clara Ríos',
      'clara',
      'Propuesta de ejercicios',
      'Te envío la propuesta mañana.',
      65,
      folder: sent,
    );
    example(
      2,
      'Jefatura de estudios',
      'jefatura',
      'Calendario de evaluaciones',
      'El jueves me viene bien.',
      150,
      folder: sent,
    );
    example(
      1,
      'Orientación',
      'orientacion',
      'Acta de la reunión de tutores',
      'Os envío el resumen de lo que acordamos en noviembre.',
      40000,
      folder: archive,
    );
    example(
      1,
      'Clara Ríos',
      'clara',
      'Ejercicios de repaso',
      'He dejado los ejercicios de repaso en la carpeta del curso.',
      12000,
      folder: course,
    );
    example(
      1,
      'Editorial de ejemplo',
      'boletin',
      'Novedades de enero',
      'Descubre el catálogo de este trimestre.\n\n[Ver el catálogo][1]\n\n[1]: https://example.net/catalogo',
      7000,
      folder: trash,
      domain: 'example.net',
    );
  }
}
