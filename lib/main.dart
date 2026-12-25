import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_selector/file_selector.dart';

import 'attachments.dart';
import 'contacts.dart';
import 'service.dart';
import 'stamp.dart';
import 'theme.dart';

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

class Buzon extends StatelessWidget {
  const Buzon({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Buzón',
    theme: airmail(Brightness.light),
    darkTheme: airmail(Brightness.dark),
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
                        child: Text(busy ? 'Conectando…' : 'Iniciar sesión'),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => enter(true),
                        child: const Text('Probar con datos ficticios'),
                      ),
                      Text(
                        'La contraseña solo se usa durante la sesión. La demo funciona sin conexión.',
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
  final Account a;
  const Home(this.a, {super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  // Ancho del lateral.
  static const side = 188.0;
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

  // En el móvil solo caben los iconos, con su descripción.
  List<Widget> actions(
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
            snap.hasData ? () => markUnread(n) : null,
          ),
        ),
      if (!n.outgoing && kind != FolderKind.archive && archive != null)
        button(Icons.archive_outlined, 'Archivar', () => move(n, archive)),
      if (!n.outgoing && kind != FolderKind.inbox)
        button(
          Icons.inbox_outlined,
          'Mover a Entrada',
          () => move(n, a.folders.first),
        ),
      if (kind != FolderKind.trash && trash != null)
        button(
          Icons.delete_outline,
          'Mover a la papelera',
          () => move(n, trash),
        ),
    ];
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

  Widget sideTile(IconData icon, String label, Folder? f) {
    final c = Theme.of(context).colorScheme;
    final here = showing(f);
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
              leading: Icon(icon, size: 20),
              title: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: here ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
              onTap: () => change(f),
            ),
            if (here) Container(width: 3, height: 20, color: c.primary),
          ],
        ),
      ),
    );
  }

  void logout() {
    commitMove();
    ScaffoldMessenger.of(context).clearSnackBars();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const Login()),
    );
  }

  // Lo que afecta a la cuenta, bajo el sello del usuario.
  Widget accountMenu({required bool named}) => PopupMenuButton<VoidCallback>(
    tooltip: 'Cuenta',
    onSelected: (act) => act(),
    itemBuilder: (_) => [
      PopupMenuItem(enabled: false, child: Text(a.email)),
      PopupMenuItem(value: preferences, child: const Text('Autocompletado')),
      PopupMenuItem(value: logout, child: const Text('Cerrar sesión')),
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
                  a.user,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Stamp(a.user, size: 36),
        ],
      ),
    ),
  );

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
            ? 'Buscar por nombre o correo'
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
        if (a.demo) const Chip(label: Text('Demo')),
        ...end,
      ],
    ),
  );

  Widget list({required bool wide, required bool compact}) {
    final c = Theme.of(context).colorScheme;
    final term = normalize(search.text);
    final notes =
        a
            .notes(current)
            .where(
              (n) => normalize(
                '${n.sender} ${n.title} ${n.people.map((p) => p.email).join(' ')}',
              ).contains(term),
            )
            .toList()
          ..sort((x, y) => y.date.compareTo(x.date));
    // Un título por cada día y, debajo, sus mensajes en fichas pegadas.
    final now = DateTime.now();
    final groups = <String, List<Note>>{};
    for (final n in notes) {
      groups.putIfAbsent(n.group(now), () => []).add(n);
    }
    final rows = [
      for (final MapEntry(key: day, value: items) in groups.entries) ...[
        // De lo más antiguo solo se ha descargado una parte: contarlo engañaría.
        () => dayTitle(day, day == 'Anteriores' ? null : items.length),
        for (final (i, n) in items.indexed)
          () => card(n, wide: wide, top: i == 0, bottom: i == items.length - 1),
      ],
    ];
    return Column(
      children: [
        heading(
          current!.label,
          size: compact ? 30 : 26,
          end: [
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
                    (loading[current?.path] ?? false)
                        ? 'Actualizando…'
                        : 'Sin mensajes en la lista',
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
    Note n, {
    required bool wide,
    required bool top,
    required bool bottom,
  }) {
    final c = Theme.of(context).colorScheme;
    final picked = wide && n.same(selected);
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
          subtitle: Text(
            n.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: soft),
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
                  builder: (context) {
                    void close() => Navigator.pop(context);
                    return Scaffold(
                      appBar: AppBar(
                        actions: actions(n, body, close, compact: true),
                      ),
                      body: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: reader(n, body),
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
  Widget reader(Note n, Future<Content> future, {VoidCallback? close}) {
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
                children: actions(n, future, close, compact: false),
              ),
            ),
            const Divider(height: 1),
          ],
          Expanded(
            child: ListView(
              key: ObjectKey(future),
              padding: const EdgeInsets.fromLTRB(28, 26, 28, 20),
              children: [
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
                        if (!n.outgoing && a.isExternal(p)) const ExternalTag(),
                      ],
                    ),
                  ),
                const SizedBox(height: 26),
                FutureBuilder<Content>(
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
                          style: const TextStyle(height: 1.55, fontSize: 17),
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
              ],
            ),
          ),
          if (target != null) replyBar(n, target),
        ],
      ),
    );
  }

  // Parece un campo para invitar a responder; abre el redactor de siempre.
  Widget replyBar(Note n, Person target) {
    final c = Theme.of(context).colorScheme;
    void reply() => compose(
      to: target.email,
      subject: n.subject.toLowerCase().startsWith('re:')
          ? n.subject
          : 'Re: ${n.subject}',
      thread: n.thread,
    );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (n.repliesElsewhere)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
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
          Material(
            color: c.surfaceDim,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: reply,
              // Con el teclado se llega por el botón, que hace lo mismo.
              canRequestFocus: false,
              excludeFromSemantics: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(
                          'Responder a ${target.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.onSurfaceVariant),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: reply,
                      icon: const Icon(Icons.send_outlined, size: 18),
                      label: const Text('Responder'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget contacts() {
    final rows = book.where((p) => p.matches(search.text)).toList();
    final c = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Contactos'),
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
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Text(
            a.demo
                ? 'Libreta de ejemplo. Los destinatarios recientes solo aparecen al redactar.'
                : 'Para actualizar esta vista, abre la última exportación completa de Contactos del correo web.',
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
                    onTap: () => compose(to: p.email),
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
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: Text(
              'Sin actualizar · $error',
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
                                  child: ListView(
                                    children: [
                                      for (final f in a.folders)
                                        sideTile(icons[f.kind]!, f.label, f),
                                    ],
                                  ),
                                ),
                                const Divider(),
                                sideTile(
                                  Icons.people_outline,
                                  'Contactos',
                                  null,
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
    final c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Redactar'),
          actions: [
            FilledButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send_outlined, size: 18),
              label: Text(widget.a.demo ? 'Simular' : 'Enviar'),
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
                  Text(
                    'De  ·  ${widget.a.email}',
                    style: TextStyle(color: c.onSurfaceVariant),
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
                              Icon(group.$2, size: 17, color: c.primary),
                              const SizedBox(width: 8),
                              Text(
                                group.$1,
                                style: TextStyle(
                                  color: c.primary,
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
