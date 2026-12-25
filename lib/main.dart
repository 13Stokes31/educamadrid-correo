import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_selector/file_selector.dart';

import 'attachments.dart';
import 'contacts.dart';
import 'service.dart';

void main() => runApp(const Buzon());

const ink = Color(0xff162e48),
    accent = Color(0xff006b65),
    frost = Color(0xffedf5f5);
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
void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

class ExternalTag extends StatelessWidget {
  const ExternalTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 6),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: ink),
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text('Externo', style: TextStyle(fontSize: 12, color: ink)),
  );
}

class Buzon extends StatelessWidget {
  const Buzon({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Buzón',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        primary: accent,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: Colors.white,
      dividerColor: const Color(0xffe1e9ed),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xfff1f5f7),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: ink,
        scrolledUnderElevation: 0,
      ),
    ),
    home: const Login(),
  );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final user = TextEditingController(), pass = TextEditingController();
  bool busy = false, show = false;
  String error = '';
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
    setState(() {
      busy = true;
      error = '';
    });
    final a = demo ? Account.sample() : Account(id, pass.text);
    try {
      if (demo) {
        a.fill();
      } else {
        await a.refresh(inboxFolder);
      }
      if (!mounted) return;
      pass.clear();
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute(builder: (_) => Home(a)));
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
    backgroundColor: frost,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Container(
            width: 430,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.mark_email_unread_rounded,
                      color: accent,
                      size: 34,
                    ),
                    SizedBox(width: 12),
                    Text(
                      'Buzón',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Cliente independiente para EducaMadrid',
                  style: TextStyle(color: Colors.blueGrey),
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
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: busy ? null : () => enter(false),
                  child: Text(busy ? 'Conectando…' : 'Iniciar sesión'),
                ),
                TextButton(
                  onPressed: busy ? null : () => enter(true),
                  child: const Text('Probar con datos ficticios'),
                ),
                const Text(
                  'La contraseña solo se usa durante la sesión. La demo funciona sin conexión.',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey),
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
  final Account a;
  const Home(this.a, {super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  Account get a => widget.a;
  // Carpeta a la vista. Sin carpeta se ven los contactos.
  Folder? current = inboxFolder;
  Note? selected;
  Future<Content>? reading;
  List<Person> book = const [];
  final search = TextEditingController();
  bool importing = false, suggestRecent = true;
  // Carpetas que se están actualizando, y si se enseña el progreso.
  final loading = <String, bool>{};
  // Último error de cada carpeta.
  final errors = <String, String>{};
  // Actualización automática: cada tres minutos y al volver a la ventana, salvo que
  // se acabe de actualizar.
  Timer? every, recent;
  // Último mensaje movido, mientras se pueda deshacer.
  ({Note note, Folder to})? moving;
  Timer? undoTimer;
  // Movimientos enviados al servidor: al cerrar se espera a que terminen.
  Future<void> working = Future.value();
  bool denied = false;
  static const store = FlutterSecureStorage();
  // Do not mix older merged address books with full snapshots.
  String get key => 'buzon.web.v2.${a.user}';
  String get prefKey => 'buzon.recent.v1.${a.user}';
  late final Future<void> loaded;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    every = Timer.periodic(const Duration(minutes: 3), (_) => autoRefresh());
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (!(recent?.isActive ?? false)) autoRefresh();
      },
      onExitRequested: () async {
        attachmentFiles.clear();
        commitMove();
        await working.timeout(const Duration(seconds: 10), onTimeout: () {});
        return AppExitResponse.exit;
      },
    );
    if (a.demo) {
      book = const [
        Person('Biblioteca', 'biblioteca@example.org', 'Libreta'),
        Person('Departamento de Matemáticas', 'mates@example.org', 'Libreta'),
        Person('Inés Soler', 'ines@example.org', 'Libreta'),
        Person('María García', 'maria@example.org', 'Libreta'),
      ];
      loaded = Future.value();
    } else {
      loaded = loadBook();
      loadRest();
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

  Future<void> loadBook() async {
    try {
      final enabled = await store.read(key: prefKey);
      if (mounted) setState(() => suggestRecent = enabled != 'off');
      final raw = await store.read(key: key);
      if (raw != null && mounted) {
        final entries = jsonDecode(raw) as List;
        setState(
          () => book = List.unmodifiable(
            entries.map((e) => Person.from(e, 'Libreta')),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        toast(
          context,
          'No se pudo consultar el almacén seguro. Los ajustes se aplicarán a esta sesión.',
        );
      }
    }
  }

  Future<void> preferences() async {
    await loaded;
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
                suggestRecent == v
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: accent,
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
    setState(() => suggestRecent = value);
    if (!a.demo) {
      try {
        await store.write(key: prefKey, value: value ? 'on' : 'off');
      } catch (_) {
        if (mounted) {
          toast(context, 'El ajuste solo se aplicará durante esta sesión.');
        }
      }
    }
  }

  // Por ruta: el servidor puede llamar a Entrada de otra forma.
  bool showing(Folder? f) => f?.path == current?.path;

  Future<void> load(Folder? f, {bool quiet = false}) async {
    if (f == null) return;
    final running = loading.containsKey(f.path);
    if (!running || !quiet) setState(() => loading[f.path] = !quiet);
    if (running) return;
    try {
      await a.refresh(f);
      errors.remove(f.path);
      denied = false;
    } catch (e) {
      final error = errors[f.path] = failure(e);
      denied = error.contains(deniedText);
    }
    loading.remove(f.path);
    if (!mounted) return;
    recent?.cancel();
    recent = Timer(const Duration(seconds: 30), () {});
    setState(() {});
  }

  void autoRefresh() {
    final state = WidgetsBinding.instance.lifecycleState;
    // Repetir una contraseña rechazada podría bloquear la cuenta.
    if (a.demo || denied || loading.isNotEmpty) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      return;
    }
    load(current, quiet: true);
  }

  // Las carpetas y Enviados, que hace falta para las sugerencias al redactar.
  Future<void> loadRest() async {
    try {
      await a.loadFolders();
    } catch (e) {
      final error = failure(e);
      denied = error.contains(deniedText);
      if (mounted) toast(context, 'Carpetas · $error');
    }
    if (!mounted || denied) return;
    setState(() {});
    if (current?.kind != FolderKind.sent) await load(a.sentFolder);
  }

  Future<void> refresh() async {
    await load(current);
    // Con la contraseña rechazada, seguir probando podría bloquear la cuenta.
    if (mounted && !denied) await loadRest();
  }

  Future<void> readExport() async {
    if (importing || a.demo) return;
    setState(() => importing = true);
    try {
      await loaded;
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
      if (await file.length() > 5242880) {
        throw const FormatException('El archivo supera los 5 MiB.');
      }
      final snapshot = parseBook(await file.readAsBytes());
      if (!mounted) return;
      final remember = await showDialog<bool>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('${snapshot.length} direcciones'),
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
          await store.write(key: key, value: jsonEncode(snapshot));
        } catch (_) {
          if (mounted) toast(context, 'Solo estará disponible en esta sesión.');
        }
      }
      if (mounted) {
        setState(() {
          book = snapshot;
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

  Future<void> compose({
    String to = '',
    String subject = '',
    String thread = '',
  }) async {
    await loaded;
    if (!mounted) return;
    final recent = suggestRecent
        ? recentOnly(book, a.outbox.take(100).expand((m) => m.people), a.email)
        : const <Person>[];
    final status = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            Compose(a, book, to, subject, thread: thread, recent: recent),
      ),
    );
    if (mounted && status != null) {
      toast(context, status);
      load(a.sentFolder);
    }
  }

  Future<Content> open(Note n) {
    final body = a.read(n);
    // Actualiza el punto de no leído. Si falla, el error ya sale en el mensaje.
    body.then((_) {
      if (mounted) setState(() {});
    }, onError: (_) {});
    return body;
  }

  // El servidor no se toca hasta que pasa el tiempo de deshacer. Así, deshacer no
  // depende de encontrar después el mensaje en la otra carpeta.
  void move(Note n, Folder to) {
    commitMove();
    setState(() {
      a.hidden.add(n);
      moving = (note: n, to: to);
    });
    undoTimer = Timer(const Duration(seconds: 6), commitMove);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(switch (to.kind) {
            FolderKind.archive => 'Mensaje archivado.',
            FolderKind.trash => 'Mensaje movido a la papelera.',
            _ => 'Mensaje movido a ${to.label}.',
          }),
          action: SnackBarAction(label: 'Deshacer', onPressed: undoMove),
        ),
      );
  }

  void undoMove() {
    undoTimer?.cancel();
    final m = moving;
    if (m == null) return;
    moving = null;
    setState(() => a.hidden.remove(m.note));
  }

  void commitMove() {
    undoTimer?.cancel();
    final m = moving;
    if (m == null) return;
    moving = null;
    // Ya no se puede deshacer: se retira el aviso que lo ofrece.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    working = Future.wait([working, send(m.note, m.to)]).then((_) {});
  }

  Future<void> send(Note n, Folder to) async {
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
    } else if (!a.demo && showing(to)) {
      load(current, quiet: true);
    }
  }

  Widget moveButtons(Note n, VoidCallback close) {
    Widget button(IconData icon, String label, Folder to) => TextButton.icon(
      icon: Icon(icon),
      label: Text(label),
      onPressed: () {
        close();
        move(n, to);
      },
    );
    final kind = n.folder.kind;
    final archive = a.folderFor(FolderKind.archive);
    final trash = a.folderFor(FolderKind.trash);
    return Wrap(
      children: [
        if (!n.outgoing && kind != FolderKind.archive && archive != null)
          button(Icons.archive_outlined, 'Archivar', archive),
        if (!n.outgoing && kind != FolderKind.inbox)
          button(Icons.inbox_outlined, 'Mover a Entrada', a.folders.first),
        if (kind != FolderKind.trash && trash != null)
          button(Icons.delete_outline, 'Mover a la papelera', trash),
      ],
    );
  }

  Future<void> markUnread(Note n) async {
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

  void change(Folder? f) {
    setState(() {
      current = f;
      selected = null;
      search.clear();
    });
    if (!a.demo) load(f);
  }

  // En el móvil no caben todas en la barra.
  Future<void> pickFolder() async {
    final f = await showModalBottomSheet<Folder>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final f in a.folders)
              ListTile(
                selected: showing(f),
                leading: Icon(icons[f.kind]),
                title: Text(f.label),
                onTap: () => Navigator.pop(ctx, f),
              ),
          ],
        ),
      ),
    );
    if (f != null && mounted) change(f);
  }

  Widget sideTile(IconData icon, String label, Folder? f) => ListTile(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    selected: showing(f),
    selectedColor: const Color(0xff9aeee0),
    textColor: Colors.white,
    iconColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
    horizontalTitleGap: 8,
    leading: Icon(icon, size: 20),
    title: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
    onTap: () => change(f),
  );

  void logout() {
    commitMove();
    ScaffoldMessenger.of(context).clearSnackBars();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const Login()),
    );
  }

  Widget searchBox() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
    child: TextField(
      controller: search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: current == null
            ? 'Buscar por nombre o correo'
            : 'Buscar en la lista',
        prefixIcon: const Icon(Icons.search),
        isDense: true,
      ),
    ),
  );
  Widget list(bool wide) {
    final term = normalize(search.text);
    final rows = a
        .notes(current)
        .where(
          (n) => normalize(
            '${n.sender} ${n.title} ${n.people.map((p) => p.email).join(' ')}',
          ).contains(term),
        )
        .toList();
    return Column(
      children: [
        searchBox(),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    (loading[current?.path] ?? false)
                        ? 'Actualizando…'
                        : 'Sin mensajes en la lista',
                  ),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (ctx, i) {
                    final n = rows[i];
                    return ListTile(
                      selected: n.same(selected),
                      selectedTileColor: frost,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 7,
                      ),
                      title: Row(
                        children: [
                          if (!n.seen)
                            const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: Icon(Icons.circle, color: accent, size: 8),
                            ),
                          Expanded(
                            child: Text(
                              n.sender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontWeight: n.seen
                                    ? FontWeight.w500
                                    : FontWeight.w800,
                              ),
                            ),
                          ),
                          if (!n.outgoing && n.people.any(a.isExternal))
                            const ExternalTag(),
                          Text(
                            n.shortDate,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.blueGrey,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        n.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        final body = open(n);
                        if (wide) {
                          setState(() {
                            selected = n;
                            reading = body;
                          });
                        } else {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: Text(n.folder.label)),
                                body: SafeArea(
                                  child: reader(
                                    n,
                                    body,
                                    close: () => Navigator.pop(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget reader(
    Note n,
    Future<Content> future, {
    required VoidCallback close,
  }) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        n.title,
        style: const TextStyle(
          fontSize: 23,
          color: ink,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 20),
      for (final p in n.people)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SelectableText(
              p.label == p.email ? p.email : '${p.name}  ·  ${p.email}',
            ),
            if (!n.outgoing && a.isExternal(p)) const ExternalTag(),
          ],
        ),
      const SizedBox(height: 8),
      moveButtons(n, close),
      const Divider(height: 28),
      FutureBuilder<Content>(
        key: ObjectKey(future),
        future: future,
        builder: (_, snap) {
          if (snap.hasError) return Text(failure(snap.error!));
          if (!snap.hasData) return const LinearProgressIndicator();
          final Content(:text, :attachments) = snap.data!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                text.isEmpty ? 'Este mensaje no tiene texto.' : text,
                style: const TextStyle(height: 1.55, fontSize: 16),
              ),
              if (attachments.isNotEmpty)
                AttachmentList(
                  attachments,
                  notify: (message) {
                    if (mounted) toast(context, message);
                  },
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
      if (!n.outgoing && n.repliesElsewhere)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'La respuesta irá a ${n.replyTarget!.email}, no a la dirección del remitente.',
              ),
              if (a.isExternal(n.replyTarget!)) const ExternalTag(),
            ],
          ),
        ),
      if (!n.outgoing && n.replyTarget != null)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.reply),
            onPressed: () => compose(
              to: n.replyTarget!.email,
              subject: n.subject.toLowerCase().startsWith('re:')
                  ? n.subject
                  : 'Re: ${n.subject}',
              thread: n.thread,
            ),
            label: const Text('Responder'),
          ),
        ),
      // Hasta que no se ha leído no hay nada que deshacer.
      if (!n.outgoing)
        FutureBuilder<Content>(
          key: ValueKey(future),
          future: future,
          builder: (_, snap) => !snap.hasData
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.mark_email_unread_outlined),
                    onPressed: () {
                      close();
                      markUnread(n);
                    },
                    label: const Text('Marcar como no leído'),
                  ),
                ),
        ),
    ],
  );
  Widget contacts() {
    final rows = book.where((p) => p.matches(search.text)).toList();
    return Column(
      children: [
        searchBox(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 17, color: accent),
              const Text(
                'Solo lectura',
                style: TextStyle(fontWeight: FontWeight.w600, color: accent),
              ),
              Text('${rows.length} direcciones'),
              if (!a.demo)
                OutlinedButton.icon(
                  onPressed: importing ? null : readExport,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Abrir VCF de la web'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            a.demo
                ? 'Libreta de ejemplo. Los destinatarios recientes solo aparecen al redactar.'
                : 'Para actualizar esta vista, abre la última exportación completa de Contactos del correo web.',
            style: const TextStyle(color: Colors.blueGrey, fontSize: 13),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final p = rows[i];
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: frost,
                  foregroundColor: accent,
                  child: Text(p.label.characters.first.toUpperCase()),
                ),
                title: Text(p.label),
                subtitle: Text(p.email),
                trailing: const Icon(Icons.mail_outline),
                onTap: () => compose(to: p.email),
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
    return Scaffold(
      appBar: AppBar(
        title: Text(
          current?.label ?? 'Contactos',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (a.demo) const Chip(label: Text('Demo')),
          IconButton(
            tooltip: 'Autocompletado',
            onPressed: preferences,
            icon: const Icon(Icons.tune),
          ),
          if (current != null)
            IconButton(
              tooltip: 'Actualizar',
              onPressed: loading.containsValue(true) ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Con sitio propio, para que la pantalla no baje cuando aparece.
            SizedBox(
              height: 4,
              child: (loading[current?.path] ?? false) || importing
                  ? const LinearProgressIndicator()
                  : null,
            ),
            if (errors[current?.path] case final error?)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text('Sin actualizar · $error'),
              ),
            Expanded(
              child: Row(
                children: [
                  if (desktop)
                    Ink(
                      width: 188,
                      color: ink,
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 14),
                          const Text(
                            '  Buzón',
                            style: TextStyle(
                              fontSize: 24,
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 22),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xff9aeee0),
                              foregroundColor: ink,
                            ),
                            onPressed: () => compose(),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Redactar'),
                          ),
                          const SizedBox(height: 24),
                          Expanded(
                            child: Material(
                              color: Colors.transparent,
                              child: ListView(
                                children: [
                                  for (final f in a.folders)
                                    sideTile(icons[f.kind]!, f.label, f),
                                ],
                              ),
                            ),
                          ),
                          const Divider(color: Colors.white24),
                          sideTile(Icons.people_outline, 'Contactos', null),
                          const SizedBox(height: 10),
                          Text(
                            a.user,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (current == null)
                    Expanded(child: contacts())
                  else if (wide) ...[
                    SizedBox(width: 344, child: list(true)),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? const Center(
                              child: Text(
                                'Selecciona un mensaje',
                                style: TextStyle(color: Colors.blueGrey),
                              ),
                            )
                          : reader(
                              selected!,
                              reading!,
                              close: () => setState(() => selected = null),
                            ),
                    ),
                  ] else
                    Expanded(child: list(false)),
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
                0 => change(a.folders.first),
                1 when a.sentFolder != null => change(a.sentFolder),
                3 => change(null),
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
  final Account a;
  final List<Person> people;
  final String to, subject, thread;
  final List<Person> recent;
  const Compose(
    this.a,
    this.people,
    this.to,
    this.subject, {
    this.thread = '',
    this.recent = const [],
    super.key,
  });
  @override
  State<Compose> createState() => _Compose();
}

class _Compose extends State<Compose> {
  late final dest = TextEditingController(text: widget.to);
  late final subject = TextEditingController(text: widget.subject);
  final body = TextEditingController();
  bool sending = false, editing = false;
  @override
  void dispose() {
    dest.dispose();
    subject.dispose();
    body.dispose();
    super.dispose();
  }

  // Al responder, destinatario y asunto ya vienen puestos: no cuentan como texto.
  bool get changed =>
      dest.text != widget.to ||
      subject.text != widget.subject ||
      body.text.trim().isNotEmpty;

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

  Future<void> send() async {
    final email = dest.text.trim();
    if (sending) return;
    if (merge([Person('', email, '')]).isEmpty ||
        subject.text.trim().isEmpty ||
        body.text.trim().isEmpty) {
      toast(context, 'Indica un destinatario válido, el asunto y el mensaje.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.a.demo ? '¿Simular el envío?' : '¿Enviar este correo?',
        ),
        content: Text('Para $email\n\n${subject.text}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(widget.a.demo ? 'Simular' : 'Enviar ahora'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => sending = true);
    try {
      final saved = await widget.a.send(
        email,
        subject.text.trim(),
        body.text,
        thread: widget.thread,
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        widget.a.demo
            ? 'Demo · No se ha enviado nada.'
            : saved
            ? 'Mensaje enviado.'
            : 'Enviado, pero falta la copia en Enviados. No repitas el envío.',
      );
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        toast(context, failure(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = widget.people
        .where((p) => p.matches(dest.text))
        .take(5)
        .toList();
    final history = widget.recent
        .where((p) => p.matches(dest.text))
        .take(4)
        .toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Redactar'),
          actions: [
            TextButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send_outlined),
              label: Text(widget.a.demo ? 'Simular' : 'Enviar'),
            ),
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
                  Text(
                    'De  ·  ${widget.a.email}',
                    style: const TextStyle(color: Colors.blueGrey),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    enabled: !sending,
                    controller: dest,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    onChanged: (_) => setState(() => editing = true),
                    onTap: () => setState(() => editing = true),
                    decoration: const InputDecoration(labelText: 'Para'),
                  ),
                  if (editing && dest.text.trim().isNotEmpty)
                    for (final group in [
                      ('Contactos', Icons.contacts_outlined, contacts),
                      ('Enviados recientes', Icons.history, history),
                    ])
                      if (group.$3.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                          child: Row(
                            children: [
                              Icon(group.$2, size: 17, color: accent),
                              const SizedBox(width: 8),
                              Text(
                                group.$1,
                                style: const TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final p in group.$3)
                          ListTile(
                            title: Text(p.label),
                            subtitle: p.name.isEmpty ? null : Text(p.email),
                            onTap: () => setState(() {
                              dest.text = p.email;
                              editing = false;
                            }),
                          ),
                      ],
                  const SizedBox(height: 12),
                  TextField(
                    enabled: !sending,
                    controller: subject,
                    onTap: () => setState(() => editing = false),
                    decoration: const InputDecoration(labelText: 'Asunto'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: body,
                    enabled: !sending,
                    onTap: () => setState(() => editing = false),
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
