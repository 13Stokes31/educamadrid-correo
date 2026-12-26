import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_selector/file_selector.dart';

import 'address_field.dart';
import 'attachments.dart';
import 'contacts.dart';
import 'message.dart';
import 'scheduled.dart';
import 'service.dart';
import 'stamp.dart';
import 'theme.dart';
import 'webmail.dart' show webDenied;

void main() => runApp(const Buzon());

const icons = {
  FolderKind.inbox: Icons.inbox_outlined,
  FolderKind.sent: Icons.send_outlined,
  FolderKind.drafts: Icons.drafts_outlined,
  FolderKind.archive: Icons.archive_outlined,
  FolderKind.other: Icons.folder_outlined,
  FolderKind.junk: Icons.report_outlined,
  FolderKind.trash: Icons.delete_outline,
};
String failure(Object e) => e is String
    ? e
    : 'No se pudo completar la operación. Revisa la conexión y la instalación.';
void toast(
  BuildContext context,
  String msg, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 4),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(msg),
        action: action,
        duration: duration,
        behavior: SnackBarBehavior.floating,
        // En pantallas anchas, sin tapar el botón de responder.
        width: MediaQuery.sizeOf(context).width < 760 ? null : 420,
      ),
    );
}

class ExternalTag extends StatelessWidget {
  const ExternalTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 6),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outline),
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text('Externo', style: TextStyle(fontSize: 12)),
  );
}

// De qué cuenta es algo, cuando hay varias abiertas. El nombre va siempre escrito: el
// color solo ayuda.
class AccountTag extends StatelessWidget {
  final Account a;
  const AccountTag(this.a, {super.key});
  @override
  Widget build(BuildContext context) {
    final inks = stampColors(Theme.of(context).brightness);
    return Container(
      constraints: const BoxConstraints(maxWidth: 130),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: inks[a.tint % inks.length],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        a.label,
        semanticsLabel: 'Cuenta ${a.label}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: stampInk,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// Un mensaje y la cuenta que lo recibió: en dos cuentas puede haber números iguales.
typedef Mail = ({Account a, Note n});

class Buzon extends StatelessWidget {
  const Buzon({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Buzón',
    theme: airmail(Brightness.light),
    darkTheme: airmail(Brightness.dark),
    home: const Start(),
  );
}

// Con cuentas guardadas se entra directamente; si no, se pide una.
class Start extends StatefulWidget {
  const Start({super.key});
  @override
  State<Start> createState() => _Start();
}

class _Start extends State<Start> {
  final saved = Account.saved();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: saved,
    builder: (_, snap) => switch (snap) {
      AsyncSnapshot(hasError: true) => const Login(
        notice: 'No se pudo consultar el almacén seguro del sistema. Escribe tu contraseña.',
      ),
      AsyncSnapshot(data: []) => const Login(),
      AsyncSnapshot(data: final accounts?) => Home(accounts),
      _ => const Scaffold(),
    },
  );
}

class Login extends StatefulWidget {
  // Cuentas ya abiertas, si se entra para añadir otra.
  final List<Account> open;
  final String notice;
  // Se cambia en las pruebas, donde no hay servidor.
  final Account Function(String user, String password) create;
  const Login({
    this.open = const [],
    this.notice = '',
    this.create = Account.new,
    super.key,
  });
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final user = TextEditingController(), pass = TextEditingController();
  bool busy = false, show = false, remember = false;
  bool get adding => widget.open.isNotEmpty;
  late String error = widget.notice;
  @override
  void dispose() {
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> enter(bool demo) async {
    if (busy) return;
    final id = user.text.trim().toLowerCase().replaceFirst(
      RegExp(r'@educa\.madrid\.org$'),
      '',
    );
    if (!demo && (id.isEmpty || pass.text.isEmpty || id.contains('@'))) {
      setState(
        () => error = 'Introduce tu usuario de EducaMadrid y la contraseña.',
      );
      return;
    }
    if (widget.open.any((a) => a.user == id)) {
      setState(() => error = 'Esa cuenta ya está abierta.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final a = demo ? Account.sample() : widget.create(id, pass.text);
    try {
      if (demo) {
        a.fill();
      } else {
        await a.refresh(inboxFolder);
      }
      // El servidor ya la ha aceptado: una contraseña mal escrita no se guarda.
      if (remember && !demo && mounted) {
        try {
          await a.save();
        } catch (_) {
          if (mounted) {
            toast(
              context,
              'No se pudo guardar la contraseña. Tendrás que escribirla la próxima vez.',
            );
          }
        }
      }
      if (!mounted) return;
      pass.clear();
      final nav = Navigator.of(context);
      if (adding) {
        nav.pop(a);
      } else {
        nav.pushReplacement(MaterialPageRoute(builder: (_) => Home([a])));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = failure(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // Con la flecha para volver sin añadir nada.
    appBar: adding ? AppBar() : null,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Container(
            width: 430,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Stripe(),
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Brand(size: 28),
                      const SizedBox(height: 8),
                      Text(
                        'Cliente independiente para EducaMadrid',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 30),
                      TextField(
                        controller: user,
                        enabled: !busy,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Usuario o correo',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: pass,
                        enabled: !busy,
                        obscureText: !show,
                        autocorrect: false,
                        enableSuggestions: false,
                        onSubmitted: (_) => enter(false),
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          suffixIcon: IconButton(
                            tooltip: 'Mostrar u ocultar',
                            icon: Icon(
                              show ? Icons.visibility_off : Icons.visibility,
                            ),
                            onPressed: () => setState(() => show = !show),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Sin recuadro gris al pasar el ratón: la casilla ya reacciona.
                      Theme(
                        data: Theme.of(context)
                            .copyWith(hoverColor: Colors.transparent),
                        child: Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            value: remember,
                            onChanged: busy
                                ? null
                                : (v) => setState(() => remember = v!),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            title: const Text('Recordar en este equipo'),
                          ),
                        ),
                      ),
                      if (error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: busy ? null : () => enter(false),
                        child: Text(
                          busy
                              ? 'Conectando…'
                              : adding
                              ? 'Añadir cuenta'
                              : 'Iniciar sesión',
                        ),
                      ),
                      if (adding)
                        const SizedBox(height: 12)
                      else
                        TextButton(
                          onPressed: busy ? null : () => enter(true),
                          child: const Text('Probar con datos ficticios'),
                        ),
                      Text(
                        // Siempre el mismo texto: si cambiara de largo, la ficha se movería.
                        'Si recuerdas la contraseña, se guarda en el almacén seguro del sistema hasta que uses «Cerrar sesión». Si no, solo hasta que cierres Buzón. No la recuerdes en un equipo compartido.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class Home extends StatefulWidget {
  final List<Account> accounts;
  const Home(this.accounts, {super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  // Ancho del lateral.
  static const side = 188.0;
  late final accounts = [...widget.accounts];
  bool get several => accounts.length > 1;
  bool get demo => accounts.first.demo;
  // Cuenta a la vista. Sin cuenta se ven todas juntas.
  late Account? shown = several ? null : accounts.first;
  bool get joined => shown == null;
  // Carpeta a la vista. Sin carpeta se ven los contactos.
  Folder? current = inboxFolder;
  // Cuentas que esconden sus carpetas en el lateral.
  late final folded = {...accounts.skip(1)};
  Mail? selected;
  Future<Content>? reading;
  final search = TextEditingController();
  bool importing = false;
  // Cuentas cuya agenda se está trayendo de la web.
  final syncing = <Account>{};
  // Carpetas que se están actualizando, y si se enseña el progreso.
  final loading = <(Account, String), bool>{};
  // Último error de cada carpeta.
  final errors = <(Account, String), String>{};
  // Actualización automática: cada tres minutos y al volver a la ventana, salvo que
  // se acabe de actualizar.
  Timer? every, recent;
  // Último mensaje movido, mientras se pueda deshacer.
  ({Account a, Note note, Folder to})? moving;
  Timer? undoTimer;
  // Movimientos enviados al servidor: al cerrar se espera a que terminen.
  Future<void> working = Future.value();
  static const store = FlutterSecureStorage();
  // Do not mix older merged address books with full snapshots.
  String bookKey(Account a) => 'buzon.web.v2.${a.user}';
  String prefKey(Account a) => 'buzon.recent.v1.${a.user}';
  String syncKey(Account a) => 'buzon.sync.v1.${a.user}';
  String nameKey(Account a) => 'buzon.name.v1.${a.user}';
  late final AppLifecycleListener lifecycle;

  // Lo que está a la vista: una carpeta, o la misma en todas las cuentas.
  List<(Account, Folder)> get boxes => switch ((shown, current)) {
    (_, null) => const [],
    (final a?, final f?) => [(a, f)],
    (null, final f?) => [
      for (final a in accounts)
        if (a.folderFor(f.kind) case final own?) (a, own),
    ],
  };
  // Por ruta: el servidor puede llamar a Entrada de otra forma.
  bool visible(Account a, Folder f) =>
      boxes.any((b) => b.$1 == a && b.$2.path == f.path);
  bool get busy => boxes.any((b) => loading[(b.$1, b.$2.path)] ?? false);
  // Con varias cuentas, los avisos dicen de cuál hablan.
  String about(Account a, String msg) => several ? '${a.label} · $msg' : msg;

  @override
  void initState() {
    super.initState();
    every = Timer.periodic(const Duration(minutes: 3), (_) => autoRefresh());
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (!(recent?.isActive ?? false)) autoRefresh();
      },
      // Android puede cerrar después la aplicación sin avisar. En el ordenador esto no
      // ocurre al minimizar, solo se usa lo de abajo.
      onPause: commitMove,
      onExitRequested: () async {
        attachmentFiles.clear();
        commitMove();
        await working.timeout(const Duration(seconds: 10), onTimeout: () {});
        return AppExitResponse.exit;
      },
    );
    for (final (i, a) in accounts.indexed) {
      prepare(a, i);
    }
  }

  void prepare(Account a, int tint) {
    a.tint = tint;
    if (a.demo) {
      a.book = const [
        Person('Biblioteca', 'biblioteca@example.org', 'Libreta'),
        Person('Departamento de Matemáticas', 'mates@example.org', 'Libreta'),
        Person('Inés Soler', 'ines@example.org', 'Libreta', ['ESO1B']),
        Person('María García', 'maria@example.org', 'Libreta', ['ESO1B']),
      ];
    } else {
      a.loaded = loadBook(a);
      // Las cuentas guardadas llegan sin haberse conectado todavía.
      a.mail.isEmpty ? update(a, inboxFolder) : loadRest(a);
    }
  }

  @override
  void dispose() {
    every?.cancel();
    undoTimer?.cancel();
    recent?.cancel();
    lifecycle.dispose();
    attachmentFiles.clear();
    search.dispose();
    super.dispose();
  }

  Future<void> loadBook(Account a) async {
    try {
      final name = await store.read(key: nameKey(a));
      final enabled = await store.read(key: prefKey(a));
      final raw = await store.read(key: bookKey(a));
      final synced = await store.read(key: syncKey(a));
      if (!mounted) return;
      setState(() {
        a.synced = DateTime.tryParse(synced ?? '');
        a.label = name ?? a.label;
        a.suggestRecent = enabled != 'off';
        if (raw != null) {
          a.book = List.unmodifiable(
            (jsonDecode(raw) as List).map((e) => Person.from(e, 'Libreta')),
          );
        }
      });
      syncIfDue(a);
    } catch (_) {
      if (mounted) {
        toast(
          context,
          'No se pudo consultar el almacén seguro. Los ajustes se aplicarán a esta sesión.',
        );
      }
    }
  }

  // Trae la agenda de la web. Nunca escribe en ella.
  Future<void> syncBook(Account a, {bool quiet = false}) async {
    if (a.demo || syncing.contains(a)) return;
    setState(() => syncing.add(a));
    a.syncTried = DateTime.now();
    try {
      final book = await a.webBook();
      // Se puede haber cerrado la sesión mientras tanto.
      if (!mounted || !accounts.contains(a)) return;
      setState(() {
        a.book = book;
        a.synced = DateTime.now();
      });
      if (a.remembered) {
        await remember(a, bookKey(a), jsonEncode(book));
        await remember(a, syncKey(a), a.synced!.toIso8601String());
      }
      if (mounted && !quiet) {
        toast(
          context,
          about(a, 'Contactos al día: ${directions(book.length)}.'),
        );
      }
    } catch (e) {
      if (!mounted || !accounts.contains(a)) return;
      if (e == webDenied) {
        // Insistir solo podría bloquear la cuenta: hasta que se vuelva a pulsar.
        a.synced = null;
        store.delete(key: syncKey(a)).ignore();
      }
      if (!quiet || e == webDenied) {
        toast(context, about(a, 'Contactos · ${failure(e)}'));
      }
    } finally {
      if (mounted) setState(() => syncing.remove(a));
    }
  }

  // Una vez al día y, si falla, no antes de una hora.
  void syncIfDue(Account a) {
    final now = DateTime.now();
    bool within(DateTime? t, Duration d) => t != null && now.difference(t) < d;
    if (a.synced == null ||
        a.denied ||
        within(a.synced, const Duration(days: 1)) ||
        within(a.syncTried, const Duration(hours: 1))) {
      return;
    }
    syncBook(a, quiet: true);
  }

  // Guarda un ajuste de una cuenta. En la demo no se guarda nada.
  Future<void> remember(Account a, String key, String value) async {
    if (a.demo) return;
    try {
      await store.write(key: key, value: value);
    } catch (_) {
      if (mounted) {
        toast(context, 'El ajuste solo se aplicará durante esta sesión.');
      }
    }
  }

  Future<void> preferences(Account a) async {
    await a.loaded;
    if (!mounted) return;
    final value = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Autocompletado'),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              'Al redactar, puedes ver también destinatarios de los últimos 100 correos enviados. No se guardan en Contactos.',
            ),
          ),
          for (final v in [true, false])
            ListTile(
              leading: Icon(
                a.suggestRecent == v
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(
                v ? 'Contactos y enviados recientes' : 'Solo contactos',
              ),
              onTap: () => Navigator.pop(ctx, v),
            ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    setState(() => a.suggestRecent = value);
    await remember(a, prefKey(a), value ? 'on' : 'off');
  }

  Future<void> load(Account a, Folder? f, {bool quiet = false}) async {
    if (f == null) return;
    final box = (a, f.path);
    final running = loading.containsKey(box);
    if (!running || !quiet) setState(() => loading[box] = !quiet);
    if (running) return;
    try {
      await a.refresh(f);
      errors.remove(box);
      a.denied = false;
    } catch (e) {
      final error = errors[box] = failure(e);
      a.denied = error.contains(deniedText);
    }
    loading.remove(box);
    if (!mounted) return;
    recent?.cancel();
    recent = Timer(const Duration(seconds: 30), () {});
    setState(() {});
  }

  void autoRefresh() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (demo || loading.isNotEmpty) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      return;
    }
    accounts.forEach(syncIfDue);
    for (final (a, f) in boxes) {
      if (a.denied) continue;
      load(a, f, quiet: true).then((_) {
        // Si se abrió sin red, faltan por pedir las carpetas.
        final failed = errors.containsKey((a, f.path));
        if (mounted && !failed && a.folders.length < 2) loadRest(a);
      });
    }
  }

  // Las carpetas y Enviados, que hace falta para las sugerencias al redactar.
  Future<void> loadRest(Account a) async {
    try {
      await a.loadFolders();
    } catch (e) {
      final error = failure(e);
      a.denied = error.contains(deniedText);
      if (mounted) toast(context, about(a, 'Carpetas · $error'));
    }
    if (!mounted || a.denied) return;
    setState(() {});
    final sent = a.sentFolder;
    if (sent != null && !visible(a, sent)) await load(a, sent);
  }

  // Todas las cuentas a la vez: una lenta o caída no hace esperar a las demás.
  Future<void> refresh() =>
      Future.wait([for (final (a, f) in boxes) update(a, f)]);

  Future<void> update(Account a, Folder f) async {
    await load(a, f);
    // Con la contraseña rechazada, seguir probando podría bloquear la cuenta.
    if (mounted && !a.denied) await loadRest(a);
  }

  Future<void> readExport(Account a) async {
    if (importing || a.demo) return;
    setState(() => importing = true);
    try {
      await a.loaded;
      if (!mounted) return;
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'vCard',
            extensions: ['vcf', 'vcard'],
            mimeTypes: ['text/vcard', 'text/x-vcard', 'text/directory'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final bytes = await file.length() > 5242880
          ? null
          : await file.readAsBytes();
      AttachmentFiles.forgetCopy(file);
      if (bytes == null) {
        throw const FormatException('El archivo supera los 5 MiB.');
      }
      final snapshot = parseBook(bytes);
      if (!mounted) return;
      final remember = await showDialog<bool>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(directions(snapshot.length)),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Text(
                'Usa la exportación completa de tu libreta web. Se mostrará en modo de solo lectura.',
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Consultar en esta sesión'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Recordar esta copia en mi dispositivo privado',
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );
      if (remember == null || !mounted) return;
      if (remember) {
        try {
          await store.write(key: bookKey(a), value: jsonEncode(snapshot));
        } catch (_) {
          if (mounted) toast(context, 'Solo estará disponible en esta sesión.');
        }
      }
      if (mounted) {
        setState(() {
          a.book = snapshot;
          search.clear();
        });
      }
    } on FormatException catch (e) {
      if (mounted) toast(context, 'VCF · ${e.message}');
    } catch (_) {
      if (mounted) {
        toast(context, 'No se pudo leer la exportación de contactos.');
      }
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  // Se escribe desde la cuenta a la vista o, al responder, desde la que recibió el
  // mensaje. Las demás se pueden elegir en el redactor.
  Future<void> compose({
    Account? from,
    List<String> to = const [],
    List<String> cc = const [],
    String subject = '',
    String thread = '',
    (String, int)? reply,
  }) async {
    await Future.wait([for (final a in accounts) a.loaded]);
    if (!mounted) return;
    final first = from ?? shown ?? accounts.first;
    final sent = await Navigator.push<({Account a, String status})>(
      context,
      MaterialPageRoute(
        builder: (_) => Compose(
          [first, ...accounts.where((a) => a != first)],
          to: to,
          cc: cc,
          subject: subject,
          thread: thread,
          reply: reply,
        ),
      ),
    );
    if (mounted && sent != null) {
      toast(context, sent.status);
      load(sent.a, sent.a.sentFolder);
    }
  }

  Future<Content> open(Account a, Note n) {
    final body = a.read(n);
    // Actualiza el punto de no leído. Si falla, el error ya sale en el mensaje.
    body.then((_) {
      if (mounted) setState(() {});
    }, onError: (_) {});
    return body;
  }

  // El servidor no se toca hasta que pasa el tiempo de deshacer. Así, deshacer no
  // depende de encontrar después el mensaje en la otra carpeta.
  void move(Account a, Note n, Folder to) {
    commitMove();
    setState(() {
      a.hidden.add(n);
      moving = (a: a, note: n, to: to);
    });
    undoTimer = Timer(const Duration(seconds: 6), commitMove);
    toast(
      context,
      switch (to.kind) {
        FolderKind.archive => 'Mensaje archivado.',
        FolderKind.trash => 'Mensaje movido a la papelera.',
        _ => 'Mensaje movido a ${to.label}.',
      },
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'Deshacer', onPressed: undoMove),
    );
  }

  void undoMove() {
    undoTimer?.cancel();
    final m = moving;
    if (m == null) return;
    moving = null;
    setState(() => m.a.hidden.remove(m.note));
  }

  void commitMove() {
    undoTimer?.cancel();
    final m = moving;
    if (m == null) return;
    moving = null;
    // Ya no se puede deshacer: se retira el aviso que lo ofrece.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    working = Future.wait([working, send(m.a, m.note, m.to)]).then((_) {});
  }

  Future<void> send(Account a, Note n, Folder to) async {
    String? error;
    try {
      await a.move(n, to);
    } catch (e) {
      error = failure(e);
    }
    a.hidden.remove(n);
    if (!mounted) return;
    setState(() {});
    if (error != null) {
      toast(context, error);
    } else if (!a.demo && visible(a, to)) {
      load(a, to, quiet: true);
    }
  }

  // En el móvil solo caben los iconos, con su descripción.
  List<Widget> actions(
    Account a,
    Note n,
    Future<Content> future,
    VoidCallback close, {
    required bool compact,
  }) {
    Widget button(IconData icon, String label, VoidCallback? act) {
      final press = act == null
          ? null
          : () {
              close();
              act();
            };
      return compact
          ? IconButton(tooltip: label, icon: Icon(icon), onPressed: press)
          : TextButton.icon(
              icon: Icon(icon, size: 20),
              label: Text(label),
              onPressed: press,
            );
    }

    final kind = n.folder.kind;
    final archive = a.folderFor(FolderKind.archive);
    final trash = a.folderFor(FolderKind.trash);
    return [
      // Hasta que no se ha leído no hay nada que deshacer.
      if (!n.outgoing)
        FutureBuilder<Content>(
          key: ValueKey(future),
          future: future,
          builder: (_, snap) => button(
            Icons.mark_email_unread_outlined,
            'Marcar como no leído',
            snap.hasData ? () => markUnread(a, n) : null,
          ),
        ),
      if (!n.outgoing && kind != FolderKind.archive && archive != null)
        button(Icons.archive_outlined, 'Archivar', () => move(a, n, archive)),
      if (!n.outgoing && kind != FolderKind.inbox)
        button(
          Icons.inbox_outlined,
          'Mover a Entrada',
          () => move(a, n, a.folders.first),
        ),
      if (kind != FolderKind.trash && trash != null)
        button(
          Icons.delete_outline,
          'Mover a la papelera',
          () => move(a, n, trash),
        ),
    ];
  }

  Future<void> markUnread(Account a, Note n) async {
    try {
      final done = a.markUnread(n);
      setState(() {});
      await done;
    } catch (e) {
      if (!mounted) return;
      setState(() {});
      toast(context, failure(e));
    }
  }

  void change(Account? a, Folder? f) {
    setState(() {
      shown = a;
      current = f;
      selected = null;
      search.clear();
    });
    if (demo) return;
    for (final (a, f) in boxes) {
      load(a, f);
    }
  }

  // En el móvil no caben todas en la barra.
  void showScheduled() {
    final first = shown ?? accounts.first;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ScheduledPage([first, ...accounts.where((a) => a != first)]),
      ),
    );
  }

  Future<void> pickFolder() async {
    final go = await showModalBottomSheet<VoidCallback>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final a in accounts) ...[
              if (several)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AccountTag(a),
                  ),
                ),
              for (final f in a.folders)
                ListTile(
                  selected: !joined && visible(a, f),
                  leading: Icon(icons[f.kind]),
                  title: Text(f.label),
                  onTap: () => Navigator.pop(ctx, () => change(a, f)),
                ),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.schedule_send_outlined),
              title: const Text('Programados'),
              onTap: () => Navigator.pop(ctx, showScheduled),
            ),
          ],
        ),
      ),
    );
    if (mounted) go?.call();
  }

  // Con varias cuentas, primero todas juntas y luego las carpetas de cada una.
  List<Widget> folderTiles() => [
    if (several)
      sideTile(
        Icons.all_inbox_outlined,
        'Todas las entradas',
        here: joined,
        onTap: () => change(null, inboxFolder),
      ),
    for (final a in accounts) ...[
      if (several) accountTile(a),
      if (!several || !folded.contains(a))
        for (final f in a.folders)
          sideTile(
            icons[f.kind]!,
            f.label,
            here: !joined && visible(a, f),
            onTap: () => change(a, f),
          ),
    ],
  ];

  Widget accountTile(Account a) {
    final inks = stampColors(Theme.of(context).brightness);
    final closed = folded.contains(a);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Semantics(
        expanded: !closed,
        child: sideTile(
          closed ? Icons.chevron_right : Icons.expand_more,
          a.label,
          // Plegada, señala que la carpeta a la vista está dentro.
          here: closed && shown == a && current != null,
          account: inks[a.tint % inks.length],
          onTap: () => setState(() {
            closed ? folded.remove(a) : folded.add(a);
          }),
        ),
      ),
    );
  }

  Widget sideTile(
    IconData icon,
    String label, {
    required bool here,
    required VoidCallback onTap,
    // Color de la cuenta, si es el título de una.
    Color? account,
  }) {
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: here ? c.surfaceContainerLowest : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            ListTile(
              selected: here,
              minTileHeight: 44,
              selectedColor: c.onSurface,
              iconColor: c.onSurface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              horizontalTitleGap: 10,
              minLeadingWidth: 20,
              leading: account == null
                  ? Icon(icon, size: 20)
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: account,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Icon(icon, size: 20, color: stampInk),
                    ),
              title: Text(
                label,
                maxLines: account == null ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: here || account != null
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
              ),
              onTap: onTap,
            ),
            if (here) Container(width: 3, height: 20, color: c.primary),
          ],
        ),
      ),
    );
  }

  Future<void> addAccount() async {
    final a = demo
        ? (Account.sample('coordinacion')..fill())
        : await Navigator.push<Account>(
            context,
            MaterialPageRoute(builder: (_) => Login(open: accounts)),
          );
    if (a == null || !mounted) return;
    var tint = 0;
    while (accounts.any((x) => x.tint == tint)) {
      tint++;
    }
    setState(() {
      accounts.add(a);
      folded.add(a);
      shown = null;
      current = inboxFolder;
      selected = null;
      search.clear();
    });
    prepare(a, tint);
  }

  void logout(Account a) {
    commitMove();
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    if (!a.demo) {
      Future.wait([
        a.forget(),
        // La agenda traída de la web se va con la cuenta.
        if (a.synced != null) ...[
          store.delete(key: bookKey(a)),
          store.delete(key: syncKey(a)),
        ],
      ]).catchError((_) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo comprobar el almacén seguro. Si habías guardado la contraseña, puede seguir en él.',
            ),
          ),
        );
        return const <void>[];
      });
    }
    if (!several) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const Login()),
      );
      return;
    }
    // Las copias abiertas no dicen de qué cuenta son: se borran todas.
    attachmentFiles.clear();
    setState(() {
      accounts.remove(a);
      folded.remove(a);
      if (selected?.a == a) selected = null;
      if (!several) folded.clear();
      if (shown == a || (joined && !several)) {
        shown = several ? null : accounts.first;
        current = inboxFolder;
      }
    });
  }

  // Lo que se puede hacer con una cuenta cuando hay varias.
  Future<void> settings(Account a) async {
    var name = a.label;
    void save() {
      name = name.trim();
      setState(() => a.label = name.isEmpty ? a.user : name);
      remember(a, nameKey(a), a.label);
    }

    final act = await showDialog<VoidCallback>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(a.email, style: const TextStyle(fontSize: 18)),
        content: TextFormField(
          initialValue: name,
          maxLength: 20,
          decoration: const InputDecoration(labelText: 'Nombre corto'),
          onChanged: (v) => name = v,
          onFieldSubmitted: (_) => Navigator.pop(ctx, save),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, () => logout(a)),
            child: const Text('Cerrar sesión'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, () => preferences(a)),
            child: const Text('Autocompletado'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, save),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (mounted) act?.call();
  }

  // Lo que afecta a las cuentas, bajo el sello del usuario.
  Widget accountMenu({required bool named}) {
    final a = shown ?? accounts.first;
    return PopupMenuButton<VoidCallback>(
      tooltip: several ? 'Cuentas' : 'Cuenta',
      onSelected: (act) => act(),
      itemBuilder: (_) => [
        if (several)
          for (final x in accounts)
            PopupMenuItem(
              value: () => settings(x),
              child: Row(
                children: [
                  Stamp(x.label, size: 32, tint: x.tint),
                  const SizedBox(width: 12),
                  Flexible(child: Text('${x.label}\n${x.email}')),
                ],
              ),
            )
        else ...[
          PopupMenuItem(enabled: false, child: Text(a.email)),
          PopupMenuItem(
            value: () => preferences(a),
            child: const Text('Autocompletado'),
          ),
        ],
        // La demo solo trae dos cuentas.
        if (!demo || !several)
          PopupMenuItem(value: addAccount, child: const Text('Añadir cuenta')),
        if (!several)
          PopupMenuItem(
            value: () => logout(a),
            child: const Text('Cerrar sesión'),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (named)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(
                    joined
                        ? '${accounts.length} cuentas'
                        : several
                        ? a.label
                        : a.user,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            // Con todas juntas, el sello lleva cuántas son.
            if (joined)
              Stamp('${accounts.length}', size: 36, tint: 0)
            else
              Stamp(
                several ? a.label : a.user,
                size: 36,
                tint: several ? a.tint : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget searchBox({required bool compact}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(compact ? 28 : 10),
      borderSide: BorderSide.none,
    );
    return TextField(
      controller: search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: current == null
            ? 'Buscar por nombre, correo o grupo'
            : 'Buscar en la lista',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: compact ? accountMenu(named: false) : null,
        enabledBorder: border,
        isDense: true,
      ),
    );
  }

  Widget heading(
    String title, {
    double size = 26,
    List<Widget> end = const [],
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w800,
                letterSpacing: -.4,
              ),
            ),
          ),
        ),
        if (demo) const Chip(label: Text('Demo')),
        ...end,
      ],
    ),
  );

  Widget list({required bool wide, required bool compact}) {
    final c = Theme.of(context).colorScheme;
    final term = normalize(search.text);
    final notes = <Mail>[
      for (final (a, f) in boxes)
        for (final n in a.notes(f))
          if (normalize(
            '${n.sender} ${n.title} ${n.people.map((p) => p.email).join(' ')}',
          ).contains(term))
            (a: a, n: n),
    ]..sort((x, y) => y.n.date.compareTo(x.n.date));
    // Un título por cada día y, debajo, sus mensajes en fichas pegadas.
    final now = DateTime.now();
    final groups = <String, List<Mail>>{};
    for (final m in notes) {
      groups.putIfAbsent(m.n.group(now), () => []).add(m);
    }
    final rows = [
      for (final MapEntry(key: day, value: items) in groups.entries) ...[
        // De lo más antiguo solo se ha descargado una parte: contarlo engañaría.
        () => dayTitle(day, day == 'Anteriores' ? null : items.length),
        for (final (i, m) in items.indexed)
          () => card(m, wide: wide, top: i == 0, bottom: i == items.length - 1),
      ],
    ];
    return Column(
      children: [
        heading(
          joined && current!.kind == FolderKind.inbox
              ? 'Todas las entradas'
              : current!.label,
          size: compact && !joined ? 30 : 26,
          end: [
            if (several && !joined) AccountTag(shown!),
            IconButton(
              tooltip: 'Actualizar',
              onPressed: loading.containsValue(true) ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    busy ? 'Actualizando…' : 'Sin mensajes en la lista',
                    style: TextStyle(color: c.onSurfaceVariant),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, compact ? 88 : 16),
                  itemCount: rows.length,
                  itemBuilder: (_, i) => rows[i](),
                ),
        ),
      ],
    );
  }

  Widget dayTitle(String day, int? count) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
    child: Text.rich(
      TextSpan(
        text: day,
        children: [
          if (count != null)
            TextSpan(
              text: '  $count',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );

  Widget card(
    Mail mail, {
    required bool wide,
    required bool top,
    required bool bottom,
  }) {
    final c = Theme.of(context).colorScheme;
    final (:a, :n) = mail;
    final picked = wide && a == selected?.a && n.same(selected?.n);
    final soft = picked ? c.onSecondaryContainer : c.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom ? 0 : 3),
      child: Material(
        color: picked ? c.secondaryContainer : c.surfaceContainerLowest,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(top ? 16 : 5),
          bottom: Radius.circular(bottom ? 16 : 5),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          selected: picked,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 12,
          minVerticalPadding: 9,
          leading: Stamp(n.sender),
          title: Row(
            children: [
              if (!n.seen)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.circle,
                    color: c.primary,
                    size: 8,
                    semanticLabel: 'Sin leer',
                  ),
                ),
              Expanded(
                child: Text(
                  n.sender,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: n.seen ? FontWeight.w600 : FontWeight.w800,
                  ),
                ),
              ),
              if (!n.outgoing && n.people.any(a.isExternal))
                const ExternalTag(),
              const SizedBox(width: 6),
              Text(n.shortDate, style: TextStyle(fontSize: 13, color: soft)),
            ],
          ),
          subtitle: Row(
            children: [
              Expanded(
                child: Text(
                  n.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: soft),
                ),
              ),
              if (joined) ...[const SizedBox(width: 6), AccountTag(a)],
            ],
          ),
          onTap: () {
            final body = open(a, n);
            if (wide) {
              setState(() {
                selected = mail;
                reading = body;
              });
            } else {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) {
                    void close() => Navigator.pop(context);
                    return Scaffold(
                      appBar: AppBar(
                        actions: actions(a, n, body, close, compact: true),
                      ),
                      body: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: reader(mail, body),
                        ),
                      ),
                    );
                  },
                ),
              );
            }
          },
        ),
      ),
    );
  }

  // Con `close`, los botones van dentro de la ficha; en el móvil, en la barra.
  Widget reader(Mail mail, Future<Content> future, {VoidCallback? close}) {
    final (:a, :n) = mail;
    final c = Theme.of(context).colorScheme;
    final soft = TextStyle(fontSize: 14, color: c.onSurfaceVariant);
    final target = n.outgoing ? null : n.replyTarget;
    final [first, ...rest] = n.people.isEmpty ? [Person('', '', '')] : n.people;
    return Material(
      color: c.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Stripe(),
          if (close != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Wrap(
                alignment: WrapAlignment.end,
                children: actions(a, n, future, close, compact: false),
              ),
            ),
            const Divider(height: 1),
          ],
          Expanded(
            child: ListView(
              key: ObjectKey(future),
              padding: const EdgeInsets.fromLTRB(28, 26, 28, 20),
              children: [
                // Encima del asunto: junto al remitente parecería que es suya.
                if (several)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AccountTag(a),
                    ),
                  ),
                Text(
                  n.title,
                  style: TextStyle(
                    fontSize: close == null ? 28 : 34,
                    height: 1.15,
                    letterSpacing: -.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Stamp(n.sender, size: 48),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SelectableText(
                                n.sender,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (!n.outgoing && a.isExternal(first))
                                const ExternalTag(),
                            ],
                          ),
                          SelectableText(
                            first.label == first.email || first.email.isEmpty
                                ? n.longDate
                                : '${first.email}  ·  ${n.longDate}',
                            style: soft,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 62),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (label, people) in [
                        ('Para', n.to),
                        ('CC', n.cc),
                        ('CCO', n.bcc),
                      ])
                        // Si solo va a uno, ya se sabe: es la cuenta o sale arriba.
                        if (people.isNotEmpty &&
                            (label != 'Para' || people.length > 1))
                          RecipientLine(label, people),
                    ],
                  ),
                ),
                if (!n.outgoing || n.to.isEmpty)
                  for (final p in rest)
                    Padding(
                      padding: const EdgeInsets.only(left: 62, top: 4),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SelectableText(
                            p.label == p.email
                                ? p.email
                                : '${p.name}  ·  ${p.email}',
                            style: soft,
                          ),
                          if (!n.outgoing && a.isExternal(p))
                            const ExternalTag(),
                        ],
                      ),
                    ),
                const SizedBox(height: 26),
                FutureBuilder<Content>(
                  future: future,
                  builder: (_, snap) {
                    if (snap.hasError) return Text(failure(snap.error!));
                    if (!snap.hasData) return const LinearProgressIndicator();
                    final content = snap.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MessageBody(
                          content,
                          offline: a.demo,
                          write: (email) => compose(from: a, to: [email]),
                          notify: (message) {
                            if (mounted) toast(context, message);
                          },
                        ),
                        if (content.attachments.isNotEmpty)
                          AttachmentList(
                            content.attachments,
                            notify: (message) {
                              if (mounted) toast(context, message);
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          if (target != null) replyBar(a, n, target),
        ],
      ),
    );
  }

  Widget replyBar(Account a, Note n, Person target) {
    final c = Theme.of(context).colorScheme;
    final all = n.replyAll(a.email);
    final others = {
      ...all.to,
      ...all.cc,
    }.any((e) => e.toLowerCase() != target.email.toLowerCase());
    void reply(List<String> to, [List<String> cc = const []]) => compose(
      from: a,
      to: to,
      cc: cc,
      subject: n.subject.toLowerCase().startsWith('re:')
          ? n.subject
          : 'Re: ${n.subject}',
      thread: n.thread,
      reply: switch (boxes.where((b) => b.$1 == a).firstOrNull) {
        (_, final f) => (f.path, n.uid),
        null => null,
      },
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (n.repliesElsewhere)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'La respuesta irá a ${target.email}, no a la dirección del remitente.',
                    style: TextStyle(color: c.error),
                  ),
                  if (a.isExternal(target)) const ExternalTag(),
                ],
              ),
            ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => reply([target.email]),
                icon: const Icon(Icons.reply, size: 20),
                label: const Text('Responder'),
              ),
              if (others)
                OutlinedButton.icon(
                  onPressed: () => reply(all.to, all.cc),
                  icon: const Icon(Icons.reply_all, size: 20),
                  label: const Text('Responder a todos'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget contacts() {
    // Cada cuenta tiene su libreta en la web: no se mezclan.
    final a = shown!;
    final rows = a.book
        .where((p) => p.matches(search.text) || p.inGroup(search.text))
        .toList();
    final c = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Contactos'),
        if (several)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                for (final x in accounts)
                  ChoiceChip(
                    label: Text(x.label),
                    selected: x == a,
                    onSelected: (_) => change(x, null),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 16, 10),
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.lock_outline, size: 17, color: c.primary),
              Text(
                'Solo lectura',
                style: TextStyle(fontWeight: FontWeight.w600, color: c.primary),
              ),
              Text(directions(rows.length)),
              if (!a.demo) ...[
                OutlinedButton.icon(
                  onPressed: syncing.contains(a) ? null : () => syncBook(a),
                  icon: const Icon(Icons.sync),
                  label: Text(
                    syncing.contains(a)
                        ? 'Sincronizando…'
                        : 'Sincronizar con la web',
                  ),
                ),
                TextButton(
                  onPressed: importing ? null : () => readExport(a),
                  child: const Text('Abrir un VCF'),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Text(
            a.demo
                ? 'Libreta de ejemplo. Los destinatarios recientes solo aparecen al redactar.'
                : switch (a.synced) {
                    null => 'Trae los contactos que tienes en la web del correo. Para cambiarlos, usa la web.',
                    final t =>
                      'Al día ${when(t)}. Se repite cada día${a.remembered ? '' : ' mientras Buzón siga abierto'}. Para cambiarlos, usa la web.',
                  },
            style: TextStyle(color: c.onSurfaceVariant, fontSize: 13),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final p = rows[i];
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 3),
                child: Material(
                  color: c.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(5),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: Stamp(p.label),
                    title: Text(p.label),
                    subtitle: Text(p.email),
                    trailing: const Icon(Icons.mail_outline),
                    onTap: () => compose(to: [p.email]),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 760, wide = width >= 970;
    final c = Theme.of(context).colorScheme;
    // En el móvil, Entrada y Enviados juntan todas las cuentas.
    final all = several ? null : accounts.first;
    final sent = accounts.map((a) => a.sentFolder).nonNulls.firstOrNull;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Con sitio propio, para que la pantalla no baje cuando aparece.
        SizedBox(
          height: 4,
          child: busy || importing ? const LinearProgressIndicator() : null,
        ),
        for (final (a, f) in boxes)
          if (errors[(a, f.path)] case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Text(
                about(a, 'Sin actualizar · $error'),
                style: TextStyle(color: c.error),
              ),
            ),
        Expanded(
          child: current == null
              ? contacts()
              : !wide
              ? list(wide: false, compact: !desktop)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: (width * .3).clamp(330, 460),
                      child: list(wide: true, compact: false),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 14, 14),
                        child: selected == null
                            ? Center(
                                child: Text(
                                  'Selecciona un mensaje',
                                  style: TextStyle(color: c.onSurfaceVariant),
                                ),
                              )
                            : reader(
                                selected!,
                                reading!,
                                close: () => setState(() => selected = null),
                              ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: !desktop
            ? Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: searchBox(compact: true),
                  ),
                  Expanded(child: main),
                ],
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: side,
                          child: Padding(
                            padding: EdgeInsets.only(left: 20),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Brand(),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: searchBox(compact: false),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: accountMenu(named: true),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: side,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(44, 52),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: () => compose(),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: const Text('Redactar'),
                                ),
                                const SizedBox(height: 16),
                                Expanded(
                                  child: ListView(children: folderTiles()),
                                ),
                                const Divider(),
                                sideTile(
                                  Icons.schedule_send_outlined,
                                  'Programados',
                                  here: false,
                                  onTap: showScheduled,
                                ),
                                sideTile(
                                  Icons.people_outline,
                                  'Contactos',
                                  here: current == null,
                                  onTap: () =>
                                      change(shown ?? accounts.first, null),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: Material(
                            color: c.surface,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(16),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: main,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      floatingActionButton: desktop
          ? null
          : FloatingActionButton(
              tooltip: 'Redactar',
              onPressed: () => compose(),
              child: const Icon(Icons.edit_outlined),
            ),
      bottomNavigationBar: desktop
          ? null
          : NavigationBar(
              selectedIndex: switch (current?.kind) {
                null => 3,
                FolderKind.inbox => 0,
                FolderKind.sent => 1,
                _ => 2,
              },
              onDestinationSelected: (i) => switch (i) {
                0 => change(all, inboxFolder),
                1 when sent != null => change(all, sent),
                3 => change(shown ?? accounts.first, null),
                _ => pickFolder(),
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.inbox_outlined),
                  label: 'Entrada',
                ),
                NavigationDestination(
                  icon: Icon(Icons.send_outlined),
                  label: 'Enviados',
                ),
                NavigationDestination(
                  icon: Icon(Icons.folder_outlined),
                  label: 'Carpetas',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline),
                  label: 'Contactos',
                ),
              ],
            ),
    );
  }
}

class Compose extends StatefulWidget {
  // Cuentas desde las que se puede enviar. Se empieza con la primera.
  final List<Account> accounts;
  final List<String> to, cc;
  final String subject, thread;
  // Carpeta y número del mensaje al que se responde, en la primera cuenta.
  final (String, int)? reply;
  const Compose(
    this.accounts, {
    this.to = const [],
    this.cc = const [],
    this.subject = '',
    this.thread = '',
    this.reply,
    super.key,
  });
  @override
  State<Compose> createState() => _Compose();
}

class _Compose extends State<Compose> {
  late Account a = widget.accounts.first;
  late List<Person> recent = recentFor(a);
  late final to = Addresses(widget.to);
  late final cc = Addresses(widget.cc);
  final bcc = Addresses(const []);
  late final subject = TextEditingController(text: widget.subject);
  final body = TextEditingController();
  List<Attachment> files = const [];
  late bool copies = widget.cc.isNotEmpty;
  bool sending = false, picking = false;
  @override
  void dispose() {
    for (final field in [to, cc, bcc]) {
      field.dispose();
    }
    subject.dispose();
    body.dispose();
    super.dispose();
  }

  // Las sugerencias son de la cuenta que envía, sin mezclar las de otras.
  List<Person> recentFor(Account a) => a.suggestRecent
      ? recentOnly(a.book, a.outbox.take(100).expand((m) => m.people), a.email)
      : const [];

  // Al responder, destinatarios y asunto ya vienen puestos: no cuentan como texto.
  bool get changed =>
      [to, cc, bcc].any((f) => f.text.text.trim().isNotEmpty) ||
      !listEquals(to.chosen, widget.to) ||
      !listEquals(cc.chosen, widget.cc) ||
      bcc.chosen.isNotEmpty ||
      subject.text != widget.subject ||
      body.text.trim().isNotEmpty ||
      files.isNotEmpty;

  Future<void> leave() async {
    if (sending) return;
    final discard =
        !changed ||
        await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('¿Descartar el mensaje?'),
                content: const Text('No se ha enviado y el texto se perderá.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Descartar'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Seguir escribiendo'),
                  ),
                ],
              ),
            ) ==
            true;
    if (discard && mounted) Navigator.pop(context);
  }

  Future<void> attach() async {
    if (picking || sending) return;
    setState(() => picking = true);
    try {
      final more = await attachmentFiles.pick(
        files.fold(0, (sum, f) => sum + f.data.length),
      );
      if (mounted) setState(() => files = [...files, ...more]);
    } on String catch (message) {
      if (mounted) toast(context, message);
    } catch (_) {
      if (mounted) toast(context, 'No se ha podido leer el archivo.');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  // El mensaje listo para enviar, sin repetir a nadie. Si falta algo, avisa.
  Draft? ready() {
    for (final field in [to, cc, bcc]) {
      field.commit();
      final wrong = field.text.text;
      if (wrong.isNotEmpty) {
        toast(context, '«$wrong» no es una dirección de correo válida.');
        return null;
      }
    }
    final seen = <String>{};
    List<String> once(Addresses field) => [
      for (final e in field.chosen)
        if (seen.add(e.toLowerCase())) e,
    ];
    final draft = Draft(
      to: once(to),
      cc: once(cc),
      bcc: once(bcc),
      subject: subject.text.trim(),
      body: body.text,
      thread: widget.thread,
      attachments: files,
    );
    if (seen.isEmpty ||
        draft.subject.isEmpty ||
        (draft.body.trim().isEmpty && files.isEmpty)) {
      toast(context, 'Indica un destinatario válido, el asunto y el mensaje.');
      return null;
    }
    return draft;
  }

  // Con `later`, pregunta antes cuándo y lo deja programado en la web.
  Future<void> send({bool later = false}) async {
    if (sending || picking) return;
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    final d = draft!;
    final date = later ? await pickMoment(context) : null;
    if (!mounted || later && date == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          date != null
              ? '¿Programar este correo?'
              : a.demo
              ? '¿Simular el envío?'
              : '¿Enviar este correo?',
        ),
        content: Text(
          [
            if (date != null) 'Sale ${momentName(date)}\n',
            if (widget.accounts.length > 1) 'De ${a.email}',
            if (d.to.isNotEmpty) 'Para ${d.to.join(', ')}',
            if (d.cc.isNotEmpty) 'CC ${d.cc.join(', ')}',
            if (d.bcc.isNotEmpty) 'CCO ${d.bcc.join(', ')}',
            '\n${d.subject}',
            if (files.isNotEmpty)
              files.length == 1 ? '1 adjunto' : '${files.length} adjuntos',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              date != null
                  ? 'Programar'
                  : a.demo
                  ? 'Simular'
                  : 'Enviar ahora',
            ),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => sending = true);
    try {
      if (date != null) {
        await a.schedule(
          d,
          date,
          reply: a == widget.accounts.first ? widget.reply : null,
        );
        if (!mounted) return;
        Navigator.pop(context, (
          a: a,
          status:
              '${a.demo ? 'Demo · ' : ''}Programado: sale ${momentName(date)}. Lo tienes en Programados.',
        ));
        return;
      }
      final saved = await a.send(d);
      if (!mounted) return;
      Navigator.pop(context, (
        a: a,
        status: a.demo
            ? 'Demo · No se ha enviado nada.'
            : saved
            ? 'Mensaje enviado.'
            : 'Enviado, pero falta la copia en Enviados. No repitas el envío.',
      ));
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        toast(context, failure(e));
      }
    }
  }

  Widget addressField(String label, Addresses field, {Widget? action}) =>
      AddressField(
        label,
        field,
        key: ValueKey(label),
        contacts: a.book,
        recent: recent,
        enabled: !sending,
        action: action,
      );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          // En estrecho no cabe entero junto a los botones.
          title: MediaQuery.sizeOf(context).width < 600
              ? null
              : const Text('Redactar'),
          actions: [
            if (MediaQuery.sizeOf(context).width < 600)
              IconButton(
                onPressed: sending || picking ? null : attach,
                tooltip: 'Adjuntar archivos',
                icon: const Icon(Icons.attach_file),
              )
            else
              TextButton.icon(
                onPressed: sending || picking ? null : attach,
                icon: const Icon(Icons.attach_file, size: 20),
                label: const Text('Adjuntar'),
              ),
            IconButton(
              onPressed: sending || picking ? null : () => send(later: true),
              tooltip: 'Programar envío',
              icon: const Icon(Icons.schedule_send_outlined),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send_outlined, size: 18),
              label: Text(a.demo ? 'Simular' : 'Enviar'),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (sending) const LinearProgressIndicator(),
                  if (widget.accounts.length == 1)
                    Text(
                      'De  ·  ${a.email}',
                      style: TextStyle(color: c.onSurfaceVariant),
                    )
                  else
                    DropdownButtonFormField<Account>(
                      initialValue: a,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'De'),
                      items: [
                        for (final x in widget.accounts)
                          DropdownMenuItem(
                            value: x,
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    x.email,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AccountTag(x),
                              ],
                            ),
                          ),
                      ],
                      onChanged: sending
                          ? null
                          : (x) => setState(() {
                              a = x!;
                              recent = recentFor(a);
                            }),
                    ),
                  const SizedBox(height: 16),
                  addressField(
                    'Para',
                    to,
                    action: copies
                        ? null
                        : TextButton(
                            onPressed: sending
                                ? null
                                : () => setState(() => copies = true),
                            child: const Text('CC y CCO'),
                          ),
                  ),
                  if (copies) ...[
                    const SizedBox(height: 12),
                    addressField('CC', cc),
                    const SizedBox(height: 12),
                    addressField('CCO (los demás no la ven)', bcc),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    enabled: !sending,
                    controller: subject,
                    decoration: const InputDecoration(labelText: 'Asunto'),
                  ),
                  const SizedBox(height: 12),
                  if (files.isNotEmpty) ...[
                    AttachmentCards(
                      files,
                      action: (f) => IconButton(
                        onPressed: sending
                            ? null
                            : () => setState(
                                () => files = [
                                  for (final x in files)
                                    if (!identical(x, f)) x,
                                ],
                              ),
                        tooltip: 'Quitar',
                        icon: const Icon(Icons.close),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: body,
                    enabled: !sending,
                    minLines: 9,
                    maxLines: null,
                    decoration: const InputDecoration(
                      hintText: 'Escribe tu mensaje…',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
