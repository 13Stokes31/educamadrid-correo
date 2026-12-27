import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'contacts.dart';
import 'demo_newsletter.dart';
import 'src/rust/api.dart' as rust;
import 'src/rust/api.dart'
    show
        Address,
        Attachment,
        Content,
        Draft,
        Folder,
        FolderKind,
        News,
        OpenDraft,
        Outgoing,
        SendState,
        Sent;
import 'src/rust/frb_generated.dart';
import 'web_contacts.dart';
import 'web_schedule.dart' as web;
import 'web_signature.dart';

export 'src/rust/api.dart'
    show
        Address,
        Attachment,
        Content,
        Draft,
        Folder,
        FolderKind,
        News,
        NewsKind,
        OpenDraft,
        Outgoing,
        SendState,
        Sent;

// Mensaje sin formato.
Content plainContent(String text, [List<Attachment> files = const []]) =>
    Content(text: text, html: '', pictures: const [], attachments: files);

// Parte fija del aviso de `DENIED` en rust/src/server.rs, que lo comprueba en sus pruebas.
const deniedText = 'ha rechazado el usuario o la contraseña';

// Así va en el mensaje. Un nombre que contiene otra dirección no se repite.
Address addressOf(Person p) =>
    Address(name: p.label == p.email ? '' : p.name, email: p.email);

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
String clock(DateTime d) => '${d.hour}:${_pad(d.minute)}';
// Días de calendario desde una fecha. En UTC, para que el cambio de hora no cuente.
int _daysAgo(DateTime d, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
String newDraftId() {
  final random = Random.secure();
  final id = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  return '<${id.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}@educa.madrid.org>';
}

String when(DateTime d) => switch (_daysAgo(d, DateTime.now())) {
  0 => 'hoy a las ${clock(d)}',
  1 => 'ayer a las ${clock(d)}',
  _ => fullDate(d),
};
String dayDate(DateTime d) => '${_pad(d.day)}/${_pad(d.month)}/${d.year}';
String fullDate(DateTime d) => '${dayDate(d)} a las ${clock(d)}';
const _months = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

// El asunto, o que no lo tiene.
String titled(String subject) => subject.isEmpty ? '(Sin asunto)' : subject;

class Note {
  final int uid, validity;
  final Folder folder;
  bool seen, flagged;
  // Ya se ha contestado.
  bool answered;
  final bool clip;
  // Cómo empieza el texto. Vacío si no se sabe todavía.
  final String glimpse;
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
    this.answered = false,
    this.flagged = false,
    this.clip = false,
    this.glimpse = '',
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
    answered: answered,
    flagged: flagged,
    clip: clip,
    glimpse: glimpse,
    sample: sample,
  );
  // Lo que lo distingue de cualquier otro de la cuenta.
  (String, int, int) get key => (folder.path, validity, uid);
  bool get outgoing => folder.outgoing;
  // Al actualizar llegan objetos nuevos del mismo mensaje.
  bool same(Note? n) => n != null && n.key == key;
  // Quien escribe puede pedir que se le conteste en otra dirección (Reply-To).
  Person? get replyTarget => replyTo.firstOrNull ?? people.firstOrNull;
  bool get repliesElsewhere =>
      replyTo.isNotEmpty &&
      !people.any(
        (p) => p.email.toLowerCase() == replyTo.first.email.toLowerCase(),
      );
  // A quién se responde con «Responder a todos»: a quien escribe y a los demás, sin
  // repetir a nadie ni incluir la cuenta propia.
  ({List<Person> to, List<Person> cc}) replyAll(String self) {
    final seen = {self.toLowerCase()};
    List<Person> others(Iterable<Person> people) => [
      for (final p in people)
        if (seen.add(p.email.toLowerCase())) p,
    ];
    return (
      to: others([...replyTo.isEmpty ? people : replyTo, ...to]),
      cc: others(cc),
    );
  }

  String get title => titled(subject);
  // Lo que mira el buscador sin preguntar al servidor.
  String get headline =>
      '$sender $title ${people.map((p) => p.email).join(' ')}';
  // Cómo empieza al reenviarlo. La copia oculta no se cuenta a nadie.
  String get forwarded {
    String names(List<Person> all) => [
      for (final p in all)
        p.label == p.email ? p.email : '${p.label} <${p.email}>',
    ].join(', ');
    return [
      '---------- Mensaje reenviado ----------',
      // En lo enviado, `people` son los destinatarios.
      if (!outgoing && people.isNotEmpty) 'De: ${names(people)}',
      // «Hoy» no valdría para quien lo lea otro día.
      'Fecha: ${fullDate(date)}',
      'Asunto: $subject',
      if (to.isNotEmpty) 'Para: ${names(to)}',
      if (cc.isNotEmpty) 'CC: ${names(cc)}',
    ].join('\n');
  }

  String get sender => people.isNotEmpty
      ? people.first.label
      : outgoing
      ? 'Sin destinatario'
      : 'Sin dirección';
  int daysAgo(DateTime now) => _daysAgo(date, now);
  // Título bajo el que va en la lista. La semana empieza el lunes.
  String group(DateTime now) {
    final days = daysAgo(now);
    if (days <= 0) return 'Hoy';
    if (days == 1) return 'Ayer';
    if (days < now.weekday) return 'Esta semana';
    if (date.year == now.year && date.month == now.month) return 'Este mes';
    final month = _months[date.month - 1];
    return date.year == now.year ? month : '$month de ${date.year}';
  }

  static String short(DateTime d) => switch (_daysAgo(d, DateTime.now())) {
    0 => clock(d),
    1 => 'Ayer',
    _ => dayDate(d),
  };
  String get shortDate => short(date);
  String get longDate => switch (daysAgo(DateTime.now())) {
    0 => 'Hoy, ${clock(date)}',
    1 => 'Ayer, ${clock(date)}',
    _ => '${dayDate(date)}, ${clock(date)}',
  };
}

// Carpeta privada de la aplicación en cada sistema, para la copia de los correos.
Future<String> dataFolder() async {
  final env = Platform.environment;
  if (Platform.isAndroid) {
    // Fuera de las copias de seguridad de Google.
    const channel = MethodChannel('buzon/adjuntos');
    return (await channel.invokeMethod<String>('carpeta'))!;
  }
  if (Platform.isWindows) return '${env['LOCALAPPDATA']}\\Buzon';
  final base = env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share';
  return '$base/org.proyectocorreo.buzon';
}

// 32 bytes al azar en hexadecimal.
String _newKey() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 32; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

// Un administrador puede fijar un equipo como compartido creando este archivo: ahí nadie
// puede mantener la sesión. Solo en Linux.
String sharedMark = '/etc/buzon/compartido';
bool get alwaysShared => Platform.isLinux && File(sharedMark).existsSync();

class Account {
  final String user;
  final String _password;
  final bool demo;
  // Clave de la copia de los correos en este equipo. Sin ella solo están en la memoria.
  String? _key;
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
  List<Person> _book = const [];
  List<Person> get book => _book;
  set book(List<Person> all) {
    _book = all;
    names.clear();
    for (final p in all) {
      if (p.label != p.email) names[p.email.toLowerCase()] = p.name;
    }
  }

  // Los grupos de cada borrador, campo por campo, mientras Buzón siga abierto.
  final grouped = <String, List<List<Grouping>>>{};

  // Cómo se llama cada dirección de la agenda. Siempre es el mismo mapa: quien lo tenga
  // ve los cambios.
  final names = <String, String>{};
  // Quien usa la cuenta, si está en la agenda. Es el nombre que verá quien reciba.
  String get name => person(email).label == email ? '' : person(email).name;
  Person person(String email, [String name = '', String origin = '']) =>
      Person(name, email, origin, const [], names);
  List<Person> people(List<Address> all, String origin) => [
    for (final a in all) person(a.email, a.name, origin),
  ];
  bool suggestRecent = true;
  // Última vez que se trajo de la web y último intento.
  DateTime? synced, syncTried;
  // La web ha rechazado la contraseña: no se vuelve a pedir sola.
  bool webRefused = false;
  // Guardada en este equipo: su agenda también se puede guardar.
  bool remembered = false;
  Future<List<Person>> webBook() => downloadBook(user, _password);
  // La firma que se pone al redactar. Es nula mientras no se sepa cuál hay en la web.
  String? sign;
  bool signs = true;
  // Lo que se añade al texto: la raya hace que otros programas sepan que es una firma.
  String get signature =>
      !signs || (sign ?? '').isEmpty ? '' : '\n\n-- \n$sign';
  // La de la web, sin su formato: Buzón escribe texto sencillo.
  Future<String> webSignature() async {
    if (demo) return demoSign;
    final (:text, :html) = await downloadSignature(user, _password);
    return withoutDashes(html.isEmpty ? text : rust.plainText(html: html));
  }

  static const demoSign = 'Usuario de ejemplo\nIES de Ejemplo';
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
    final all = [
      if (raw != null)
        for (final e in jsonDecode(raw) as List)
          Account(e['user'], e['password'])
            .._key = e['key']
            ..remembered = true,
    ];
    if (alwaysShared) {
      await _wipe(all);
      return [];
    }
    // Las guardadas con una versión anterior todavía no tienen clave.
    final old = all.where((a) => a._key == null).toList();
    if (old.isNotEmpty) {
      for (final a in old) {
        a._key = _newKey();
      }
      await _write(all);
    }
    return all;
  }

  // Borra lo que se guardara antes de fijar el equipo como compartido. Primero las
  // contraseñas y las claves: sin ellas, la copia de los correos ya no se puede leer.
  static Future<void> _wipe(List<Account> all) async {
    if ((await _store.readAll()).isNotEmpty) await _store.deleteAll();
    for (final a in all) {
      final copy = await a._copy();
      if (copy == null) continue;
      for (final end in ['', '-wal', '-shm', '-journal']) {
        final file = File('${copy.path}$end');
        if (file.existsSync()) file.deleteSync();
      }
    }
  }

  static Future<void> _write(List<Account> all) => all.isEmpty
      ? _store.delete(key: _savedKey)
      : _store.write(
          key: _savedKey,
          value: jsonEncode([
            for (final a in all)
              {'user': a.user, 'password': a._password, 'key': a._key},
          ]),
        );

  Future<void> save() async {
    final all = await saved();
    final i = all.indexWhere((a) => a.user == user);
    // La copia que ya hubiera en el equipo sigue valiendo.
    _key = i < 0 ? _newKey() : all[i]._key;
    i < 0 ? all.add(this) : all[i] = this;
    await _write(all);
    remembered = true;
    // Si falla, los correos siguen en la memoria y se intenta al volver a abrir Buzón.
    if (await _copy() case final copy?) {
      await _engine?.keep(copy: copy).catchError((_) {});
    }
    await stock();
  }

  Future<void> forget() async {
    final all = await saved();
    final rest = all.where((a) => a.user != user).toList();
    if (rest.length < all.length) await _write(rest);
  }

  // Deja de guardarla sin cerrar la sesión. Primero los correos, que se van de este
  // equipo aunque falle el almacén.
  Future<void> unsave() async {
    final key = _key;
    remembered = false;
    _key = null;
    if (key != null) {
      final engine = await _opening?.then<rust.Engine?>(
        (e) => e,
        onError: (_) => null,
      );
      await engine?.lift(key: key).catchError((_) {});
    }
    await forget();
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
  // El motor de esta cuenta. Se abre la primera vez que hace falta.
  rust.Engine? _engine;
  Future<rust.Engine>? _opening;
  Future<rust.Engine> get engine => _opening ??= _open();
  Future<rust.Engine> _open() async {
    try {
      await start();
      final copy = await _copy();
      Future<rust.Engine> open(rust.LocalCopy? copy) =>
          rust.Engine.open(user: user, password: _password, copy: copy);
      return _engine = copy == null
          ? await open(null)
          // Sin sitio o sin permiso para guardarla, funciona igual desde la memoria.
          : await open(copy).catchError((_) => open(null));
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<rust.LocalCopy?> _copy() async {
    if (_key case final key?) {
      final separator = Platform.isWindows ? r'\' : '/';
      try {
        final path = '${await dataFolder()}$separator$user.db';
        return rust.LocalCopy(path: path, key: key);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  // Avisa de los cambios de la copia y empieza a preguntar por el correo nuevo.
  StreamSubscription<News>? _news;
  Future<void> listen(void Function(News) told) async {
    if (demo) return;
    _news = (await engine).news().listen(told);
  }

  // En un equipo propio se va descargando también el contenido de los mensajes, para leerlos
  // sin red. En el móvil, solo lo más reciente y sin gastar datos.
  Future<void> stock() async {
    if (demo || _engine == null) return;
    final size = !remembered
        ? 0
        : !Platform.isAndroid
        ? 2048
        : await _metered()
        ? 0
        : 300;
    await _engine?.prefetch(mebibytes: size).catchError((_) {});
  }

  static Future<bool> _metered() async {
    try {
      const channel = MethodChannel('buzon/adjuntos');
      return await channel.invokeMethod<bool>('datos') ?? true;
    } catch (_) {
      return true;
    }
  }

  // En segundo plano no hace falta preguntar por el correo.
  void rest(bool resting) => _engine?.rest(resting: resting).ignore();

  // Corta las conexiones y borra la copia de este equipo.
  Future<void> close() => _end(erase: true);
  // Corta las conexiones, pero la cuenta sigue guardada.
  Future<void> leave() => _end(erase: false);
  Future<void> _end({required bool erase}) async {
    _news?.cancel().ignore();
    // Si todavía se estaba abriendo, se espera: si no, la copia quedaría ahí.
    final engine = await _opening?.then<rust.Engine?>(
      (e) => e,
      onError: (_) => null,
    );
    _engine = null;
    await engine?.close(erase: erase);
  }

  // Solo Entrada es segura hasta que el servidor dice qué carpetas hay.
  List<Folder> folders = const [inboxFolder];
  // Mensajes de cada carpeta que se enseñan, por su ruta: los últimos y, al llegar al final
  // de la lista, los anteriores.
  final mail = <String, List<Note>>{};
  static const page = 200;
  final _most = <String, int>{};
  // Carpetas que tienen mensajes más antiguos que los de la lista.
  final older = <String>{};
  // Mensajes que se están moviendo: ya no se enseñan, pero se puede deshacer.
  final hidden = <Note>[];
  List<Note> notes(Folder? f) => _visible(mail[f?.path] ?? const []);
  // Lo encontrado al buscar en el servidor, por carpeta.
  final found = <String, List<Note>>{};
  List<Note> get hits => _visible(found.values.expand((all) => all));
  List<Note> _visible(Iterable<Note> all) {
    final gone = {for (final n in hidden) n.key};
    return [
      for (final n in all)
        if (!gone.contains(n.key)) n,
    ];
  }

  // Los que están sin leer en todas las carpetas (`false`) y los que tienen bandera
  // (`true`), para verlos juntos.
  final gathered = <bool, List<Note>>{};
  List<Note> marked({required bool flagged}) =>
      _visible(gathered[flagged] ?? const []);
  static const _own = {FolderKind.inbox, FolderKind.archive, FolderKind.other};
  // Las carpetas que cuentan en cada una de esas dos listas. El motor hace lo mismo.
  static bool gathers(Folder f, {required bool flagged}) => flagged
      ? f.kind != FolderKind.junk && f.kind != FolderKind.trash
      : _own.contains(f.kind);

  // `keep`: lo que se acaba de leer sigue en la lista hasta que se cambia a otra.
  Future<void> gather({required bool flagged, bool keep = false}) async {
    for (var tries = 0; tries < 3; tries++) {
      final before = _changes;
      final now = await gatherAll(flagged: flagged);
      if (before != _changes) continue;
      final known = {for (final n in now) n.key};
      gathered[flagged] = [
        ...now,
        if (keep)
          for (final n in gathered[flagged] ?? const <Note>[])
            if ((flagged ? !n.flagged : n.seen) && !known.contains(n.key)) n,
      ]..sort((a, b) => b.date.compareTo(a.date));
      return;
    }
  }

  Future<List<Note>> gatherAll({required bool flagged}) async => demo
      ? [
          for (final f in folders)
            if (gathers(f, flagged: flagged))
              for (final n in mail[f.path] ?? const <Note>[])
                if (flagged ? n.flagged : !n.seen) n,
        ]
      : _found(await (await engine).gather(flagged: flagged, most: 500));

  // La conversación de un mensaje, contándolo a él, del más antiguo al más nuevo.
  Future<List<Note>> talk(Note n) async {
    if (!demo) {
      return _found(
        await (await engine).talk(folder: n.folder.path, uid: n.uid),
      );
    }
    final root = n.thread.split(' ').first;
    return [
      for (final all in mail.values)
        for (final m in all)
          if (m == n ||
              root.isNotEmpty &&
                  m.folder.kind != FolderKind.trash &&
                  m.thread.split(' ').first == root)
            m,
    ]..sort((a, b) => a.date.compareTo(b.date));
  }

  List<Note> _found(List<rust.Found> all) => [
    for (final m in all)
      if (folders.where((f) => f.path == m.folder).firstOrNull case final f?)
        _note(f, m.validity, m.item),
  ];

  // Cuántos hay en la copia de cada carpeta, además de los que están en `mail`. Lo de la
  // lista se cuenta en ella, para que los números cambien nada más abrir un mensaje.
  final _rest = <String, ({int all, int unread, int flagged})>{};
  Future<void> count() async {
    for (var tries = 0; tries < 3; tries++) {
      final before = _changes;
      final all = await tally();
      if (before != _changes) continue;
      _rest.clear();
      for (final t in all) {
        final listed = mail[t.folder] ?? const <Note>[];
        _rest[t.folder] = (
          all: t.all - listed.length,
          unread: t.unread - _unread(listed),
          flagged: t.flagged - listed.where((n) => n.flagged).length,
        );
      }
      return;
    }
  }

  // Lo que hay en la copia. En la demo todo está ya en `mail`.
  Future<List<rust.Tally>> tally() async =>
      demo ? const [] : await (await engine).tally();

  int _count(Folder f, int? rest, bool Function(Note) which) {
    final listed = mail[f.path] ?? const <Note>[];
    final own = {for (final n in listed) n.key};
    return (rest ?? 0) +
        _visible(listed).where(which).length -
        hidden
            .where((n) => n.folder.path == f.path && !own.contains(n.key))
            .where(which)
            .length;
  }

  int unreadIn(Folder f) => _count(f, _rest[f.path]?.unread, (n) => !n.seen);
  int flaggedIn(Folder f) =>
      _count(f, _rest[f.path]?.flagged, (n) => n.flagged);
  int messagesIn(Folder f) => _count(f, _rest[f.path]?.all, (n) => true);
  // Lo que dicen «Sin leer» y «Marcados».
  int marks({required bool flagged}) => folders
      .where((f) => gathers(f, flagged: flagged))
      .fold(0, (sum, f) => sum + (flagged ? flaggedIn(f) : unreadIn(f)));

  // Lo que ocupa el buzón en EducaMadrid y lo que cabe. Es nulo si aún no se sabe o no hay
  // límite; `weighed` dice si ya ha contestado.
  rust.Quota? quota;
  bool weighed = false;
  Future<void> weigh() async {
    try {
      quota = await quotaOnServer();
      weighed = true;
    } catch (_) {
      // Solo es un dato: sin red se queda el último.
    }
  }

  Future<rust.Quota?> quotaOnServer() async => demo
      ? rust.Quota(used: (user == 'demo' ? 1340 : 2970) << 20, limit: 5 << 30)
      : await (await engine).quota();

  // Lo que ocupan en este equipo los mensajes guardados enteros, en bytes.
  Future<int> used() async => demo ? 0 : await (await engine).used();

  // Busca en los mensajes enteros de una carpeta, también en los que no se han descargado.
  // El servidor distingue «reunion» de «reunión»: en quién escribe y el asunto se busca
  // además en la copia, sin mirar tildes. Dice también si hay más de los que devuelve.
  Future<(List<Note>, bool)> search(Folder f, String text) async {
    final words = normalize(text).split(' ');
    final all = demo ? mail[f.path] ?? const [] : (await list(f, _all)).$1;
    final near = [
      for (final n in all)
        if (normalize('${n.headline} ${n.sample?.text}') case final own
            when words.every(own.contains))
          n,
    ];
    if (demo) return (near, false);
    final (far, more) = await searchServer(f, text);
    return ([...far, ...near.where((n) => !far.any(n.same))], more);
  }

  Future<(List<Note>, bool)> searchServer(Folder f, String text) async {
    final data = await (await engine).search(folder: f.path, text: text);
    return (_notes(f, data), data.older);
  }

  Folder? folderFor(FolderKind kind) =>
      folders.where((f) => f.kind == kind).firstOrNull;
  Folder? get sentFolder => folderFor(FolderKind.sent);
  Folder get inbox => folderFor(FolderKind.inbox) ?? inboxFolder;

  // Lo más nuevo de Entrada que ya se conocía. El servidor numera los mensajes según
  // llegan, y si cambia `validity` ha empezado a contar de nuevo.
  ({int? validity, int uid})? _top;
  // Da por conocido lo que ya está descargado.
  void known() {
    if (mail[inbox.path] case final all? when all.isNotEmpty) arrived();
  }

  // Lo que ha llegado a Entrada desde la última vez y sigue sin leer.
  List<Note> arrived() {
    final all = mail[inbox.path] ?? const <Note>[], before = _top;
    final last = all.fold(0, (top, n) => n.uid > top ? n.uid : top);
    final validity = all.firstOrNull?.validity;
    final same =
        before != null &&
        (before.validity == null ||
            validity == null ||
            before.validity == validity);
    _top = (
      validity: validity ?? before?.validity,
      uid: same && before.uid > last ? before.uid : last,
    );
    return [
      if (same)
        for (final n in all)
          if (n.uid > before.uid && !n.seen) n,
    ];
  }

  // Los que están sin leer en Entrada.
  int get unread => unreadIn(inbox);
  static int _unread(List<Note> all) => all.where((n) => !n.seen).length;

  List<Note> get outbox => notes(sentFolder);

  // Lo último descargado, sin esperar a la red.
  Future<void> openCopy() async {
    if (demo) return;
    await readFolders();
    for (final f in {inboxFolder, ?sentFolder}) {
      await reload(f);
    }
  }

  // `asked`: lo ha pedido quien usa la aplicación, no la aplicación sola.
  Future<void> loadFolders({bool asked = false}) async {
    if (demo) return;
    await (await engine).syncFolders(asked: asked);
    await readFolders();
  }

  Future<void> readFolders() async {
    final all = await (await engine).folders();
    folders = [
      if (all.every((f) => f.kind != FolderKind.inbox)) inboxFolder,
      ...all,
    ];
  }

  // Cuenta los cambios hechos aquí, para no pisarlos con una lista anterior a ellos.
  int _changes = 0;

  Future<void> refresh(Folder f, {bool asked = true}) async {
    if (demo) return;
    await sync(f, asked: asked);
    await reload(f);
  }

  // Pone al día la copia local de una carpeta.
  Future<void> sync(Folder f, {required bool asked}) async =>
      (await engine).sync_(folder: f.path, asked: asked);

  // Lee la copia local, sin red.
  Future<void> reload(Folder f) async {
    if (demo) return;
    for (var tries = 0; tries < 3; tries++) {
      final before = _changes;
      final (rows, more) = await list(f, _most[f.path] ?? page);
      if (before == _changes) {
        mail[f.path] = rows;
        more ? older.add(f.path) : older.remove(f.path);
        return count();
      }
    }
  }

  // Enseña mensajes más antiguos: los que ya están en la copia o, si no hay más, los
  // siguientes del servidor.
  Future<void> more(Folder f) async {
    if (demo) return;
    final before = mail[f.path]?.length ?? 0;
    _most[f.path] = before + page;
    await reload(f);
    if ((mail[f.path]?.length ?? 0) > before || !older.contains(f.path)) return;
    await fetchOlder(f);
    await reload(f);
  }

  Future<void> fetchOlder(Folder f) async =>
      (await engine).more(folder: f.path);

  static const _all = 1 << 30;
  // Enseña todo lo que hay en la copia, para filtrarlo al escribir en el buscador.
  Future<void> showAll(Folder f) async {
    if (demo || !older.contains(f.path)) return;
    _most[f.path] = _all;
    await reload(f);
  }

  // Los `most` más nuevos de la copia, y si hay más.
  Future<(List<Note>, bool)> list(Folder f, int most) async {
    final data = await (await engine).listing(folder: f.path, most: most);
    return (_notes(f, data), data.older);
  }

  List<Note> _notes(Folder f, rust.Listing data) => [
    for (final m in data.items) _note(f, data.validity, m),
  ];
  Note _note(Folder f, int validity, rust.Summary m) => Note(
    m.uid,
    validity,
    f,
    m.seen,
    m.subject,
    DateTime.fromMillisecondsSinceEpoch(m.time * 1000),
    people(m.people, f.outgoing ? 'Enviados' : 'Remitente'),
    replyTo: people(m.replyTo, 'Remitente'),
    to: people(m.to, 'Para'),
    cc: people(m.cc, 'CC'),
    bcc: people(m.bcc, 'CCO'),
    thread: m.thread,
    answered: m.answered,
    flagged: m.flagged,
    clip: m.clip,
    glimpse: m.glimpse,
  );

  // Leer un mensaje también lo marca como leído. Si ya se había abierto, no hace falta red.
  Future<Content> read(Note n) async {
    final content = demo
        ? n.sample!
        : await (await engine).read(
            folder: n.folder.path,
            uid: n.uid,
            validity: n.validity,
          );
    setSeen([n], true);
    await _counted();
    return content;
  }

  // La copia acaba de cambiar: una lista leída antes ya no vale, y los números tampoco.
  Future<void> _counted() async {
    _changes++;
    await count().catchError((_) {});
  }

  // Lo que se hace con varios mensajes se pide carpeta por carpeta.
  Iterable<List<Note>> _together(List<Note> all) {
    final parts = <(String, int), List<Note>>{};
    for (final n in all) {
      parts.putIfAbsent((n.folder.path, n.validity), () => []).add(n);
    }
    return parts.values;
  }

  // Sin red también vale: el motor se lo dice al servidor cuando puede.
  Future<void> mark(List<Note> all, {required bool seen}) async {
    for (final part in _together([
      for (final n in all)
        if (n.seen != seen) n,
    ])) {
      setSeen(part, seen);
      try {
        await markOnServer(part, seen);
        await _counted();
      } catch (_) {
        setSeen(part, !seen);
        rethrow;
      }
    }
  }

  // Poner o quitar la bandera. También vale sin red.
  Future<void> flag(List<Note> all, {required bool on}) async {
    for (final part in _together([
      for (final n in all)
        if (n.flagged != on) n,
    ])) {
      setFlag(part, on);
      try {
        await flagOnServer(part, on);
        await _counted();
      } catch (_) {
        setFlag(part, !on);
        rethrow;
      }
    }
  }

  Future<void> flagOnServer(List<Note> all, bool on) async {
    if (demo) return;
    await (await engine).flag(
      folder: all.first.folder.path,
      uids: _numbers(all),
      validity: all.first.validity,
      on_: on,
    );
  }

  Future<void> markOnServer(List<Note> all, bool seen) async {
    if (demo) return;
    await (await engine).mark(
      folder: all.first.folder.path,
      uids: _numbers(all),
      validity: all.first.validity,
      seen: seen,
    );
  }

  List<int> _numbers(List<Note> all) => [for (final n in all) n.uid];

  Future<void> move(List<Note> all, Folder to) async {
    for (final part in _together(all)) {
      _changes++;
      await moveOnServer(part, to);
      _changes++;
      _drop(part);
      if (!demo) await _counted();
      if (demo) {
        mail[to.path] = [
          for (final n in part) n.copyTo(to, 1000 + ++_changes),
          ...?mail[to.path],
        ];
      }
    }
  }

  // Los mensajes son todos de la misma carpeta.
  Future<void> moveOnServer(List<Note> all, Folder to) async {
    if (demo) return;
    await (await engine).moveMessages(
      folder: all.first.folder.path,
      uids: _numbers(all),
      validity: all.first.validity,
      to: to.path,
    );
  }

  // Eliminar del todo mensajes de la papelera. No se puede deshacer.
  Future<void> erase(List<Note> all) async {
    for (final part in _together(all)) {
      _changes++;
      await eraseOnServer(part);
      _drop(part);
      await _counted();
    }
  }

  // Vaciar la papelera, hasta el mensaje más nuevo de los que se están viendo: lo que
  // llegue mientras tanto se queda.
  Future<void> emptyTrash(Folder trash) async {
    final seen = mail[trash.path] ?? const <Note>[];
    if (seen.isEmpty) return;
    final last = seen.reduce((a, b) => a.uid > b.uid ? a : b);
    _changes++;
    await emptyOnServer(last);
    _changes++;
    older.remove(trash.path);
    _drop([
      for (final n in seen)
        if (n.uid <= last.uid) n,
    ]);
    await _counted();
  }

  // Quita de la lista unos mensajes de la misma carpeta.
  void _drop(List<Note> gone) {
    final path = gone.first.folder.path, all = {for (final n in gone) n.key};
    List<Note> rest(List<Note> old) => [
      for (final m in old)
        if (!all.contains(m.key)) m,
    ];
    for (final lists in [mail, found]) {
      if (lists[path] case final old?) lists[path] = rest(old);
    }
    gathered.updateAll((_, old) => rest(old));
  }

  Future<void> eraseOnServer(List<Note> all) async {
    if (demo) return;
    await (await engine).erase(
      folder: all.first.folder.path,
      uids: _numbers(all),
      validity: all.first.validity,
    );
  }

  // Elimina ese mensaje y todos los anteriores.
  Future<void> emptyOnServer(Note last) async {
    if (demo) return;
    await (await engine).empty(
      folder: last.folder.path,
      last: last.uid,
      validity: last.validity,
    );
  }

  // Al actualizar llegan objetos nuevos: se cambian también los de la lista.
  void setSeen(List<Note> all, bool seen) => _change(all, (n) => n.seen = seen);
  void setFlag(List<Note> all, bool on) => _change(all, (n) => n.flagged = on);
  void _change(List<Note> all, void Function(Note) set) {
    _changes++;
    all.forEach(set);
    final keys = {for (final n in all) n.key};
    for (final lists in [mail, found, gathered]) {
      lists.values
          .expand((all) => all)
          .where((n) => keys.contains(n.key))
          .forEach(set);
    }
  }

  // Los envíos programados están en la web, no en una carpeta.
  final _planned = <web.Scheduled, Draft>{};
  // Los borradores de la demo, por su número en la carpeta.
  final _kept = <int, OpenDraft>{};

  Future<void> schedule(Draft d, DateTime date, {(String, int)? reply}) async {
    if (!demo) {
      return web.scheduleMessage(user, _password, d, date, reply: reply);
    }
    final m = web.Scheduled(
      '${date.microsecondsSinceEpoch}-${_planned.length}',
      d.subject,
      [
        for (final a in [...d.to, ...d.cc, ...d.bcc]) a.email,
      ].join(', '),
      '${web.two(date.day)}-${web.two(date.month)}-${date.year} ${web.two(date.hour)}:${web.two(date.minute)}',
    );
    _planned[m] = d;
  }

  Future<List<web.Scheduled>> scheduled() async =>
      demo ? [..._planned.keys] : await web.scheduledMessages(user, _password);
  // Lo deja en Borradores, y dice con qué número.
  Future<int> cancelScheduled(String id) async {
    if (!demo) return web.cancelScheduled(user, _password, id);
    final m = _planned.keys.firstWhere((m) => m.id == id);
    await saveDraft(_planned.remove(m)!, id, asked: true);
    return _kept.keys.last;
  }

  // La última lista que ha dado la web, sin los que ya han tenido que salir.
  List<web.Scheduled> _pending = const [];
  DateTime? plannedAt;
  // Los cancelados aquí: una lista que se pidió antes todavía los trae.
  final _gone = <String>{};
  List<web.Scheduled> get planned => [
    for (final m in _pending)
      if (!_gone.contains(m.id) &&
          (m.problem.isNotEmpty || (m.at?.isAfter(DateTime.now()) ?? true)))
        m,
  ];
  Future<void> loadPlanned() async {
    final before = {..._gone};
    final all = await scheduled();
    // Esta lista ya es de después de cancelarlos.
    _gone.removeAll(before);
    _pending = [...all]
      ..sort((a, b) => (a.at ?? DateTime(0)).compareTo(b.at ?? DateTime(0)));
    plannedAt = DateTime.now();
  }

  // Lo cancela y deja de contarlo ya, sin esperar a pedir otra vez la lista a la web.
  Future<int> unschedule(String id) async {
    final uid = await cancelScheduled(id);
    _gone.add(id);
    return uid;
  }

  // Para cambiar un envío programado. La web, al abrirlo, lo quita de los programados y lo
  // deja en Borradores: mientras se cambia no está programado.
  Future<(OpenDraft, Note)> openScheduled(String id) async {
    final uid = await unschedule(id);
    final f = folderFor(FolderKind.drafts);
    if (f != null) await refresh(f);
    final n = notes(f).where((n) => n.uid == uid).firstOrNull;
    if (n == null) {
      throw 'No se ha podido abrir. Ya no está programado: lo tienes en Borradores.';
    }
    return (await openDraft(n), n);
  }

  // Lo que está en la bandeja de salida. Se queda ahí hasta que se entrega.
  List<Outgoing> waiting = const [];
  // Los mensajes de la salida en la demo.
  final _posted = <String, Draft>{};
  // Tiempo para arrepentirse de un envío.
  static const hold = Duration(seconds: 10);

  Future<void> readOutbox() async {
    if (!demo) waiting = await (await engine).outbox();
  }

  // Deja un mensaje en la salida. `id` es el de su borrador, que se quita al entregarlo.
  Future<void> post(Draft d, String id) async => demo
      ? _posted[id] = d
      : await (await engine).post(draft: d, id: id, hold: hold.inSeconds);

  // Saca un mensaje de la salida para seguir escribiéndolo.
  Future<OpenDraft> unpost(String id) async => demo
      ? OpenDraft(id: id, draft: _posted.remove(id)!, formatted: false)
      : await (await engine).unpost(id: id);

  // Entrega un mensaje de la salida. Sin `asked` no repite lo que puede haber salido.
  Future<Sent> flush(String id, {required bool asked}) async {
    if (!demo) return (await engine).flush(id: id, asked: asked);
    final d = _posted.remove(id)!;
    _forget(id);
    final f = sentFolder!;
    mail
        .putIfAbsent(f.path, () => [])
        .insert(0, _written(d, 100 + outbox.length, f));
    // Como en el servidor: el contestado queda señalado.
    for (final n in mail.values.expand((all) => all)) {
      if (!n.outgoing && d.thread.isNotEmpty && n.thread == d.thread) {
        n.answered = true;
      }
    }
    return const Sent(state: SendState.sent, note: '');
  }

  // Guarda un borrador en la carpeta de la cuenta, en lugar de la versión que hubiera con
  // ese `id`. Así se ve también en la web y no queda nada en este equipo.
  Future<void> saveDraft(Draft d, String id, {required bool asked}) async {
    if (!demo) {
      return (await engine).saveDraft(draft: d, id: id, asked: asked);
    }
    final f = folderFor(FolderKind.drafts)!;
    final uid = 1 + _kept.keys.fold<int>(100, max);
    _forget(id);
    _kept[uid] = OpenDraft(id: id, draft: d, formatted: false);
    mail.putIfAbsent(f.path, () => []).insert(0, _written(d, uid, f));
  }

  // Un mensaje escrito en la demo, en Enviados o en Borradores.
  Note _written(Draft d, int uid, Folder f) => Note(
    uid,
    1,
    f,
    true,
    d.subject,
    DateTime.now(),
    people([...d.to, ...d.cc], 'Enviados'),
    to: people(d.to, 'Para'),
    cc: people(d.cc, 'CC'),
    bcc: people(d.bcc, 'CCO'),
    thread: d.thread,
    clip: d.attachments.isNotEmpty,
    glimpse: _glimpse(d.body),
    sample: plainContent(d.body, d.attachments),
  );
  static String _glimpse(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  void _forget(String id) {
    final old = _kept.keys.where((uid) => _kept[uid]!.id == id).toList();
    mail[folderFor(FolderKind.drafts)!.path]?.removeWhere(
      (n) => old.contains(n.uid),
    );
    old.forEach(_kept.remove);
  }

  Future<OpenDraft> openDraft(Note n) async => demo
      ? _kept[n.uid]!
      : await (await engine).openDraft(
          folder: n.folder.path,
          uid: n.uid,
          validity: n.validity,
        );

  // Quita un borrador: a la papelera si se descarta, o del todo si ya se ha enviado.
  Future<void> dropDraft(String id, {required bool trash}) async {
    final to = trash ? folderFor(FolderKind.trash) : null;
    if (trash && to == null) throw 'Tu cuenta no tiene papelera.';
    if (!demo) return (await engine).dropDraft(id: id, to: to?.path);
    final uid = _kept.keys.where((uid) => _kept[uid]!.id == id).firstOrNull;
    final notes = mail[folderFor(FolderKind.drafts)!.path] ?? const <Note>[];
    final n = notes.where((n) => n.uid == uid).firstOrNull;
    if (n != null && to != null) await move([n], to);
    _forget(id);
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
    const drafts = Folder(
      path: 'Drafts',
      name: 'Drafts',
      kind: FolderKind.drafts,
    );
    folders = const [inboxFolder, sent, drafts, archive, course, trash];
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
      String? thread,
      bool answered = false,
      bool flagged = false,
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
                person(
                  '$alias@$domain',
                  name,
                  folder.outgoing ? 'Enviados' : 'Remitente',
                ),
              ],
              replyTo: [if (replyTo != null) Person('', replyTo, 'Remitente')],
              to: to,
              cc: cc,
              thread: thread ?? '<$user-${folder.path}-$i@example.org>',
              answered: answered,
              flagged: flagged,
              clip: files.isNotEmpty,
              glimpse: _glimpse(body),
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
    const calendar = '<calendario@example.org>';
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
      thread: calendar,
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
      answered: true,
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
      flagged: true,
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
      thread: calendar,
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
    // Se guarda en la memoria: no hay que esperar.
    saveDraft(
      const Draft(
        name: '',
        to: [Address(name: '', email: 'biblioteca@example.org')],
        cc: [],
        bcc: [],
        subject: 'Lecturas para el segundo trimestre',
        body: 'Hola:\n\nPara el segundo trimestre propongo ',
        thread: '',
        attachments: [],
      ),
      newDraftId(),
      asked: true,
    ).ignore();
  }
}
