import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'address_field.dart';
import 'attachments.dart';
import 'compose.dart';
import 'contacts.dart';
import 'idle.dart';
import 'login.dart';
import 'message.dart';
import 'notices.dart';
import 'outbox.dart';
import 'scheduled.dart';
import 'service.dart';
import 'stamp.dart';
import 'theme.dart';
import 'tray.dart';
import 'webmail.dart' show webDenied;
import 'widgets.dart';

class Home extends StatefulWidget {
  final List<Account> accounts;
  // Se cambia en las pruebas.
  final DateTime Function() now;
  const Home(this.accounts, {this.now = DateTime.now, super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  // Ancho del lateral.
  static const side = 188.0;
  // Desde este ancho, el mensaje cabe al lado de la lista.
  static const _wide = 970.0;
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
  // Los mensajes de la lista, en su orden, y cuáles están marcados para hacer algo con todos.
  List<Mail> showing = const [];
  final chosen = <MailKey>{};
  // El último que se tocó: con Mayús se marca desde él.
  MailKey? anchor;
  // Sitio en la lista del último que se abrió, y si se llegó a él con las flechas.
  int spot = 0;
  bool stepping = false;
  final searchFocus = FocusNode();
  bool get mobile => defaultTargetPlatform == TargetPlatform.android;
  // Cambia cada vez que se abre un mensaje, aunque sea el mismo.
  Key opening = UniqueKey();
  // Avisa de que una carpeta vuelve a actualizarse después de un fallo.
  final back = ValueNotifier(0);
  final search = TextEditingController();
  // Lo que se ha buscado en el servidor. Si es nulo, lo escrito solo filtra la lista.
  String? sought;
  // Cada búsqueda deja sin efecto a la anterior. `partial`: no se enseña todo lo que hay.
  int turn = 0;
  bool searching = false, partial = false;
  bool importing = false;
  // Cuentas cuya agenda se está trayendo de la web.
  // Se están trayendo los contactos de la web.
  bool syncing = false;
  // Carpetas que se están actualizando, y si se enseña el progreso.
  final loading = <(Account, String), bool>{};
  // Último error de cada carpeta.
  final errors = <(Account, String), String>{};
  // Actualización automática: cada tres minutos y al volver a la ventana, salvo que
  // se acabe de actualizar.
  Timer? every, recent;
  // Últimos mensajes movidos, mientras se pueda deshacer.
  List<Shift>? moving;
  Timer? undoTimer;
  // Último mensaje enviado, mientras se pueda deshacer.
  ({Account a, String id})? leaving;
  Timer? sendTimer;
  // Cuándo se vuelve a probar lo que no ha podido salir, y las veces que van.
  final again = <Account, Timer>{};
  final tried = <Account, int>{};
  // Los que se están entregando.
  final delivering = <String>{};
  // Movimientos y envíos que se están haciendo: al cerrar se espera a que terminen.
  Future<void> working = Future.value();
  // Lo que se esté escribiendo.
  final writing = GlobalKey<ComposeState>();
  bool resuming = false, asking = false;
  // Se están trayendo mensajes anteriores, y si la última vez no se pudo.
  bool earlying = false, stuck = false;
  // Avisos de correo nuevo. Es nulo si aquí no los hay.
  bool? notices;
  static const noticesKey = 'buzon.notices.v1';
  NoticeDetail detail = NoticeDetail.all;
  static const store = FlutterSecureStorage();
  // Do not mix older merged address books with full snapshots.
  String bookKey(Account a) => 'buzon.web.v2.${a.user}';
  String prefKey(Account a) => 'buzon.recent.v1.${a.user}';
  String syncKey(Account a) => 'buzon.sync.v1.${a.user}';
  String nameKey(Account a) => 'buzon.name.v1.${a.user}';
  late final AppLifecycleListener lifecycle;
  // Cuentas que este equipo no mantiene: se cierran con la ventana o sin uso.
  List<Account> get guests => [
    for (final a in accounts)
      if (!a.remembered && !a.demo) a,
  ];
  late final Idle idle;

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
    FocusManager.instance.addEarlyKeyEventHandler(shortcut);
    every = Timer.periodic(const Duration(minutes: 3), (_) => autoRefresh());
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? warning;
    idle = Idle(
      now: widget.now,
      soon: () {
        if (guests.isEmpty) return;
        warning = ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Idle.notice,
            content: Text(
              'La sesión se cerrará en un minuto por no usarse.${writing.currentState == null ? '' : ' Lo que estés escribiendo se guardará en Borradores.'}',
            ),
          ),
        );
      },
      again: () {
        warning?.close();
        warning = null;
      },
      over: () => closeGuests(
        'Se ha cerrado la sesión tras ${Idle.limit.inMinutes} minutos sin usar Buzón.',
      ),
    );
    onQuit(() async {
      if (!await mayClose()) return;
      await settle();
      await WidgetsBinding.instance.exitApplication(AppExitType.required);
    });
    lifecycle = AppLifecycleListener(
      onResume: () {
        // En segundo plano el móvil puede haber parado la cuenta.
        idle.check();
        if (!mounted) return;
        clearNotices();
        for (final a in accounts) {
          a.rest(false);
        }
        if (!(recent?.isActive ?? false)) autoRefresh();
      },
      // Android puede cerrar después la aplicación sin avisar. En el ordenador esto no
      // ocurre al minimizar, solo se usa lo de abajo.
      onPause: () {
        commitMove();
        commitSend();
        keepWriting();
        for (final a in accounts) {
          a.rest(true);
        }
      },
      onExitRequested: () async {
        // En un equipo propio sigue en segundo plano, solo con las cuentas que mantiene.
        final stays = accounts.any((a) => a.remembered);
        if (stays && guests.isEmpty && await hideWindow()) {
          keepWriting();
          settle().ignore();
          return AppExitResponse.cancel;
        }
        if (!await mayClose()) return AppExitResponse.cancel;
        if (stays && guests.isNotEmpty && await hideWindow()) {
          closeGuests();
          settle().ignore();
          return AppExitResponse.cancel;
        }
        await settle();
        return AppExitResponse.exit;
      },
    );
    for (final (i, a) in accounts.indexed) {
      prepare(a, i);
    }
    onNotices((open: openNotice, check: checkInboxes));
    startNotices();
    openedNotice().then((id) {
      if (id != null && mounted) openNotice(id);
    });
  }

  // Todo lo que cambia los mensajes pasa por aquí: abrir uno, moverlo o que llegue otro.
  int _told = 0;
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final unread = accounts.fold(0, (all, a) => all + a.unread);
    if (unread == _told) return;
    _told = unread;
    showUnread(unread).ignore();
  }

  // Solo se avisa en un equipo propio: en uno compartido, el aviso enseñaría a otros quién
  // escribe. La primera vez, Android pregunta si se quieren.
  Future<void> startNotices() async {
    if (!accounts.any((a) => a.remembered)) return;
    try {
      final saved = await store.read(key: noticesKey);
      detail = await NoticeDetail.saved();
      final allowed = await allowNotices(ask: saved == null);
      if (allowed == null || !mounted) return;
      if (saved == null) {
        await store.write(key: noticesKey, value: allowed ? 'on' : 'off');
      }
      if (!mounted) return;
      setState(() => notices = allowed && saved != 'off');
      await watchMail(notices!);
    } catch (_) {
      // Sin el almacén seguro no hay cuentas que mantener.
    }
  }

  // Al dejar de mantener cuentas ya no hay de qué avisar.
  Future<void> stopNotices() async {
    clearNotices();
    if (notices == null || accounts.any((a) => a.remembered)) return;
    notices = null;
    await watchMail(false);
    detail = NoticeDetail.all;
    await store.delete(key: noticesKey);
    await store.delete(key: NoticeDetail.key);
  }

  Future<void> noticeSettings() async {
    // Encenderlos o apagarlos, o qué enseñan.
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Avisos'),
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: const Text('Avisar del correo nuevo'),
            subtitle: Text(
              Platform.isAndroid
                  ? 'Mira el correo cada 15 minutos, también con Buzón cerrado. Con el móvil en reposo o con poca batería puede tardar más.'
                  : 'Al momento, mientras Buzón esté abierto o en segundo plano.',
            ),
            value: notices!,
            onChanged: (v) => Navigator.pop(ctx, v),
          ),
          if (notices!) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text('Qué enseña cada aviso'),
            ),
            for (final v in NoticeDetail.values)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: Icon(
                  v == detail
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(v.label),
                onTap: () => Navigator.pop(ctx, v),
              ),
          ],
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice is NoticeDetail) {
      detail = choice;
      return saveNotices(NoticeDetail.key, choice.name);
    }
    final on = choice as bool;
    if (on && await allowNotices(ask: true) != true) {
      if (mounted) {
        toast(
          context,
          'El sistema no deja avisar a Buzón. Permítelo en los ajustes de notificaciones.',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => notices = on);
    await watchMail(on);
    await saveNotices(noticesKey, on ? 'on' : 'off');
  }

  Future<void> saveNotices(String key, String value) async {
    try {
      await store.write(key: key, value: value);
    } catch (_) {
      if (mounted) {
        toast(context, 'El ajuste solo se aplicará durante esta sesión.');
      }
    }
  }

  // Con Buzón delante no hace falta avisar: el mensaje aparece en la lista.
  Future<void> announce(Account a) async {
    final fresh = a.arrived();
    if (fresh.isEmpty || notices != true || !a.remembered) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    await showNotices(noticesFor(a, fresh, named: several, detail: detail));
  }

  // Android lo pide cada cierto tiempo mientras Buzón está en segundo plano.
  Future<void> checkInboxes() async {
    for (final a in [...accounts]) {
      if (!a.remembered || a.denied) continue;
      try {
        await a.refresh(a.inbox, asked: false);
        if (mounted && accounts.contains(a)) await announce(a);
        // Lo que se quedó sin salir por falta de red.
        if (mounted && accounts.contains(a)) await sendWaiting(a);
      } catch (e) {
        // Con la contraseña rechazada no se insiste: podría bloquear la cuenta.
        a.denied = failure(e).contains(deniedText);
      }
    }
    if (mounted) setState(() {});
  }

  // Al pulsar un aviso se abre su mensaje. Si se está escribiendo, solo se vuelve a Buzón.
  Future<void> openNotice(String id) async {
    clearNotices();
    final [user, uid] = id.split('/');
    final a = accounts.where((a) => a.user == user).firstOrNull;
    if (a == null || writing.currentState != null) return;
    if (!a.mail.containsKey(a.inbox.path)) {
      // Recién abierto, todavía no se ha leído ni la copia.
      try {
        await a.openCopy();
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    Navigator.popUntil(context, (route) => route.isFirst);
    change(a, a.inbox);
    final n = a.notes(a.inbox).where((n) => '${n.uid}' == uid).firstOrNull;
    if (n == null) return;
    pick((a: a, n: n), wide: MediaQuery.sizeOf(context).width >= _wide);
  }

  // Borra las copias abiertas y termina lo que se estuviera moviendo.
  Future<void> settle() {
    attachmentFiles.clear();
    commitMove();
    commitSend();
    return working.timeout(const Duration(seconds: 10), onTimeout: () {});
  }

  // Guarda lo que se esté escribiendo. Como los movimientos, se espera antes de cerrar.
  void keepWriting() {
    final saving = writing.currentState?.save();
    if (saving == null) return;
    final messenger = ScaffoldMessenger.of(context);
    Future<void> tell() async {
      if (await saving == null) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se ha podido guardar el borrador que escribías.'),
        ),
      );
    }

    working = Future.wait([working, tell()]).then((_) {});
  }

  // Antes de cerrar la aplicación, guarda lo que se esté escribiendo y entrega lo enviado. Si
  // no puede, pregunta.
  Future<bool> mayClose() async {
    if (asking) return false;
    final error = await writing.currentState?.save();
    if (error != null &&
        !await closing(
          'No se ha podido guardar el borrador',
          '$error\n\nSi cierras Buzón, se perderá lo que no se haya guardado.',
          'Seguir escribiendo',
        )) {
      return false;
    }
    await settle();
    final left = unsent.length;
    if (left == 0) return true;
    return closing(
      left == 1 ? 'Hay un mensaje sin enviar' : 'Hay $left mensajes sin enviar',
      lostIfClosed(accounts)
          ? 'Si cierras Buzón, se perderá.'
          : 'Saldrá cuando vuelvas a abrir Buzón y haya conexión.',
      'Seguir aquí',
    );
  }

  // Lo de una cuenta que este equipo no mantiene solo está en la memoria.
  bool lostIfClosed(List<Account> all) =>
      all.any((a) => !a.remembered && a.waiting.isNotEmpty);

  Future<bool> closing(String title, String text, String stay) async {
    if (!mounted) return true;
    asking = true;
    await showWindow();
    if (!mounted) return true;
    final close = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar igualmente'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(stay),
          ),
        ],
      ),
    );
    asking = false;
    return close == true;
  }

  void closeGuests([String notice = '']) {
    final leaving = guests;
    if (leaving.isEmpty) return;
    keepWriting();
    // Lo que hubiera encima, como un mensaje a medias, también es de esas cuentas.
    Navigator.popUntil(context, (route) => route.isFirst);
    for (final a in leaving) {
      logout(a, notice: notice);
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
      a.known();
      a.loaded = loadBook(a);
      // Las cuentas guardadas llegan sin haberse conectado todavía.
      a.mail.isEmpty ? reopen(a) : loadRest(a, asked: true);
      // Si el motor no se abre, ya lo dice la lista.
      a.listen((news) => hear(a, news)).then((_) => a.stock()).ignore();
      sendWaiting(a).ignore();
    }
  }

  // Primero lo último descargado, que está aquí aunque no haya red, y luego lo nuevo.
  Future<void> reopen(Account a) async {
    setState(() => loading[(a, inboxFolder.path)] = true);
    try {
      await a.openCopy();
      a.known();
    } catch (_) {
      // Sin copia se empieza de cero.
    }
    loading.remove((a, inboxFolder.path));
    if (mounted) await update(a, inboxFolder);
  }

  // El motor avisa de que ha cambiado la copia, la conexión o la contraseña.
  Future<void> hear(Account a, News news) async {
    if (!mounted || !accounts.contains(a)) return;
    switch (news.kind) {
      case NewsKind.mail:
        final f = a.folders.where((f) => f.path == news.folder).firstOrNull;
        // Las que no se han abierto se leerán al abrirlas.
        if (f != null && a.mail.containsKey(f.path)) await a.reload(f);
        if (f?.kind == FolderKind.inbox && mounted) announce(a).ignore();
      case NewsKind.folders:
        await a.readFolders();
      case NewsKind.denied:
        a.denied = true;
      case NewsKind.online || NewsKind.offline:
        // Al volver la red se pone al día. Al perderla, la lista pasa a decirlo.
        for (final (b, f) in boxes) {
          if (b == a) await load(a, f, quiet: true);
        }
        if (news.kind == NewsKind.online) {
          await loadRest(a);
          await sendWaiting(a);
        }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(shortcut);
    searchFocus.dispose();
    idle.dispose();
    onQuit(null);
    if (_told > 0) showUnread(0).ignore();
    every?.cancel();
    undoTimer?.cancel();
    sendTimer?.cancel();
    for (final t in again.values) {
      t.cancel();
    }
    recent?.cancel();
    lifecycle.dispose();
    attachmentFiles.clear();
    search.dispose();
    back.dispose();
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
      syncBooks();
    } catch (_) {
      if (mounted) {
        toast(
          context,
          'No se pudo consultar el almacén seguro. Los ajustes se aplicarán a esta sesión.',
        );
      }
    }
  }

  // Trae la agenda de la web. Nunca escribe en ella. En el centro todas las cuentas tienen
  // la misma, así que vale la primera que responda. Se hace sola al iniciar sesión, porque
  // todavía no hay ninguna, y después una vez al día; si falla, no antes de una hora.
  // `asked`: se ha pedido desde los contactos de esa cuenta.
  Future<void> syncBooks({Account? asked}) async {
    await Future.wait([for (final a in accounts) a.loaded]);
    if (!mounted || syncing) return;
    final now = DateTime.now();
    bool within(DateTime? t, Duration d) => t != null && now.difference(t) < d;
    bool fresh(Account a) => within(a.synced, const Duration(days: 1));
    final real = [
      for (final a in accounts)
        if (!a.demo) a,
    ];
    if (asked == null) {
      final due = real.where((a) => !fresh(a)).toList();
      final good = real.where((a) => fresh(a) && a.book.isNotEmpty).firstOrNull;
      if (due.isEmpty) return;
      if (good != null) return share(good.book, good.synced!, due);
    }
    // Con la contraseña rechazada, insistir solo podría bloquear la cuenta: hasta que se
    // vuelva a pulsar.
    final order = [
      ?asked,
      for (final a in real)
        if (a != asked &&
            !a.denied &&
            !a.webRefused &&
            (asked != null || !fresh(a)) &&
            !within(a.syncTried, const Duration(hours: 1)))
          a,
    ];
    if (order.isEmpty) return;
    setState(() => syncing = true);
    int? got;
    String? wrong;
    var refused = false;
    for (final a in order) {
      if (!accounts.contains(a)) continue;
      a.syncTried = DateTime.now();
      a.webRefused = false;
      try {
        final book = await a.webBook();
        if (!mounted) return;
        got = book.length;
        // Vacía solo vale para ella: las demás pueden tener la suya.
        await share(book, DateTime.now(), book.isEmpty ? [a] : real);
        if (book.isNotEmpty) break;
      } catch (e) {
        if (!mounted) return;
        a.webRefused = e == webDenied;
        final why = about(a, 'Contactos · ${failure(e)}');
        wrong ??= why;
        // Aunque otra cuenta los traiga, hay que saberlo.
        if (e == webDenied && accounts.contains(a)) {
          refused = true;
          toast(context, why);
        }
      }
    }
    if (!mounted) return;
    setState(() => syncing = false);
    if (asked == null || refused) return;
    if (got == null) {
      toast(context, wrong!);
    } else {
      toast(context, 'Contactos al día: ${directions(got)}.');
    }
  }

  Future<void> share(List<Person> book, DateTime at, List<Account> to) async {
    // Se puede haber cerrado alguna sesión mientras tanto.
    final open = to.where(accounts.contains).toList();
    setState(() {
      for (final a in open) {
        a.book = book;
        a.synced = at;
      }
    });
    for (final a in open) {
      await remember(a, bookKey(a), jsonEncode(book));
      await remember(a, syncKey(a), at.toIso8601String());
    }
  }

  // Guarda un ajuste de una cuenta, si este equipo la mantiene.
  Future<void> remember(Account a, String key, String value) async {
    if (!a.remembered) return;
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

  // Quien usa Buzón dice si el equipo es suyo. La marca es de este equipo: no viaja a
  // los demás.
  Future<void> device() async {
    final kept = accounts.where((a) => a.remembered).length;
    final before = switch (kept) {
      0 => false,
      _ when kept == accounts.length => true,
      _ => null,
    };
    final mine = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Este equipo'),
        children: [
          for (final v in [true, false])
            ListTile(
              leading: Icon(
                before == v
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(v ? 'Es mío' : 'Es compartido'),
              subtitle: Text(
                !v
                    ? 'La sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo. No queda nada guardado.'
                    : Platform.isLinux
                    ? 'La sesión se mantiene. Al cerrar la ventana, Buzón sigue en segundo plano, con su icono junto al reloj.'
                    : 'La sesión se mantiene al cerrar Buzón.',
              ),
              onTap: () => Navigator.pop(ctx, v),
            ),
        ],
      ),
    );
    if (mine == null || mine == before || !mounted) return;
    var done = true;
    // De una en una: todas se apuntan en la misma ficha del almacén.
    for (final a in [...accounts]) {
      try {
        if (mine != a.remembered) await (mine ? keep(a) : unkeep(a));
      } catch (_) {
        done = false;
      }
    }
    if (!mounted) return;
    setState(() {});
    (mine ? startNotices() : stopNotices()).ignore();
    toast(context, switch ((mine, done)) {
      (true, true) => 'Este equipo mantendrá la sesión.',
      (false, true) => 'Este equipo ya no guarda nada de Buzón.',
      (true, false) => 'No se pudo usar el almacén seguro. La sesión se cerrará al cerrar Buzón.',
      (false, false) => 'No se pudo comprobar el almacén seguro. La contraseña puede seguir en él.',
    });
  }

  Future<void> keep(Account a) async {
    await a.save();
    await remember(a, nameKey(a), a.label);
    await remember(a, prefKey(a), a.suggestRecent ? 'on' : 'off');
    if (a.synced case final t?) {
      await remember(a, bookKey(a), jsonEncode(a.book));
      await remember(a, syncKey(a), t.toIso8601String());
    }
  }

  Future<void> unkeep(Account a) =>
      Future.wait([a.unsave(), ...forgetSettings(a)]);

  // Su agenda y sus ajustes, que llevan su usuario.
  List<Future<void>> forgetSettings(Account a) => [
    for (final key in [bookKey(a), syncKey(a), nameKey(a), prefKey(a)])
      store.delete(key: key),
  ];

  Future<void> load(Account a, Folder? f, {bool quiet = false}) async {
    if (f == null) return;
    final box = (a, f.path);
    final running = loading.containsKey(box);
    if (!running || !quiet) setState(() => loading[box] = !quiet);
    if (running) return;
    try {
      if (!a.mail.containsKey(f.path)) {
        // Lo que ya estaba descargado se ve sin esperar.
        await a.reload(f);
        if (mounted) setState(() {});
      }
      await a.refresh(f, asked: !quiet);
      if (f.path == a.inbox.path && mounted) announce(a).ignore();
      if (errors.remove(box) != null) back.value++;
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
    syncBooks();
    for (final a in accounts) {
      if (!a.denied) sendWaiting(a).ignore();
      // El móvil puede haber cambiado de wifi a datos, o al revés.
      a.stock();
    }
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
  Future<void> loadRest(Account a, {bool asked = false}) async {
    try {
      await a.loadFolders(asked: asked);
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
    if (mounted && !a.denied) await loadRest(a, asked: true);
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
            if (a.remembered)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Recordar esta copia en este equipo'),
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
    String body = '',
    List<Attachment> files = const [],
    (String, int)? reply,
    (OpenDraft, Note?)? draft,
  }) async {
    // El aviso para deshacer el envío anterior no se vería mientras se escribe.
    commitSend();
    await Future.wait([for (final a in accounts) a.loaded]);
    if (!mounted) return;
    final first = from ?? shown ?? accounts.first;
    final end =
        await Navigator.push<({Account a, String status, String? sent})>(
          context,
          MaterialPageRoute(
            builder: (_) => Compose(
              key: writing,
              [first, ...accounts.where((a) => a != first)],
              to: to,
              cc: cc,
              subject: subject,
              thread: thread,
              body: body,
              files: files,
              reply: reply,
              draft: draft,
            ),
          ),
        );
    if (!mounted || end == null) return;
    // Los borradores pueden haber cambiado.
    setState(() {});
    if (end.sent case final id?) {
      sending(end.a, id, end.status);
    } else if (end.status.isNotEmpty) {
      toast(context, end.status);
    }
  }

  // El mensaje ya está en la bandeja de salida. No se entrega hasta que pasa el tiempo de
  // deshacer.
  void sending(Account a, String id, String status) {
    commitMove();
    commitSend();
    leaving = (a: a, id: id);
    sendTimer = Timer(Account.hold, commitSend);
    toast(
      context,
      about(a, status),
      duration: Account.hold,
      action: SnackBarAction(label: 'Deshacer', onPressed: undoSend),
    );
  }

  void undoSend() {
    sendTimer?.cancel();
    final m = leaving;
    if (m == null) return;
    leaving = null;
    rewrite(m.a, m.id);
  }

  void commitSend() {
    sendTimer?.cancel();
    final m = leaving;
    if (m == null) return;
    leaving = null;
    // Ya no se puede deshacer: se retira el aviso que lo ofrece, si es el que se ve.
    if (moving == null) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    working = Future.wait([working, deliver(m.a, m.id, asked: true)])
        .then((_) {});
  }

  // Saca un mensaje de la salida y lo abre en el redactor.
  Future<void> rewrite(Account a, String id) async {
    try {
      final draft = await a.unpost(id);
      if (!mounted) return;
      a.readOutbox().ignore();
      await compose(from: a, draft: (draft, null));
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  // Entrega un mensaje de la salida y cuenta cómo ha ido.
  Future<void> deliver(Account a, String id, {required bool asked}) async {
    String? text;
    var sent = false;
    if (asked) tried.remove(a);
    delivering.add(id);
    try {
      final end = await a.flush(id, asked: asked);
      sent = end.state == SendState.sent;
      if (sent) tried.remove(a);
      if (end.state == SendState.waiting && mounted) insist(a);
      text = switch (end.state) {
        SendState.sent when a.demo => 'Demo · No se ha enviado nada.',
        SendState.sent when end.note.isEmpty => 'Mensaje enviado.',
        SendState.waiting when asked =>
          '${end.note} El mensaje saldrá solo en cuanto se pueda.',
        // Ya se ha dicho, o lo está enviando otra ventana.
        SendState.waiting || SendState.sending => null,
        _ => end.note,
      };
    } catch (e) {
      if (asked) text = failure(e);
    }
    await a.readOutbox().catchError((_) {});
    delivering.remove(id);
    if (!mounted) return;
    setState(() {});
    // Que haya ido bien no merece quitar el aviso de deshacer otra cosa.
    if (text != null && !(sent && moving != null)) {
      toast(context, about(a, text));
    }
    if (sent) await load(a, a.sentFolder, quiet: true);
  }

  // Tras un corte breve el motor puede no notar que la red se fue y ha vuelto. Se prueba a
  // los 5 segundos, luego a los 10, a los 15… Pasados unos minutos deja de insistir: queda
  // la actualización de siempre y el aviso del motor.
  void insist(Account a) {
    final n = tried[a] = (tried[a] ?? 0) + 1;
    again[a]?.cancel();
    if (n > 10 || a.demo) return;
    again[a] = Timer(Duration(seconds: 5 * n), () {
      if (mounted && accounts.contains(a) && !a.denied) sendWaiting(a);
    });
  }

  // Lo que se quedó sin salir, por ejemplo porque no había red.
  Future<void> sendWaiting(Account a) async {
    if (a.demo) return;
    await a.readOutbox();
    for (final m in a.waiting) {
      if (m.state != SendState.waiting ||
          m.id == leaving?.id ||
          delivering.contains(m.id)) {
        continue;
      }
      await deliver(a, m.id, asked: false);
    }
    if (mounted) setState(() {});
  }

  // Lo que no ha podido salir y hay que enseñar.
  List<Outgoing> get unsent => [
    for (final a in accounts)
      for (final m in a.waiting)
        if (m.id != leaving?.id &&
            m.state != SendState.sending &&
            !delivering.contains(m.id))
          m,
  ];

  void showOutbox() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => OutboxPage(
        accounts,
        send: (a, id) => deliver(a, id, asked: true),
        edit: rewrite,
      ),
    ),
  ).then((_) => mounted ? setState(() {}) : null);

  // Un borrador no se lee: se sigue escribiendo.
  Future<void> resume(Account a, Note n) async {
    if (resuming) return;
    setState(() => resuming = true);
    try {
      final draft = await a.openDraft(n);
      if (!mounted) return;
      setState(() => resuming = false);
      await compose(from: a, draft: (draft, n));
    } catch (e) {
      if (!mounted) return;
      setState(() => resuming = false);
      toast(context, failure(e));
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

  void move(Account a, Note n, Folder to) => moveAll([
    (a: a, notes: [n], to: to),
  ]);

  // El servidor no se toca hasta que pasa el tiempo de deshacer. Así, deshacer no
  // depende de encontrar después el mensaje en la otra carpeta.
  void moveAll(List<Shift> all) {
    if (all.isEmpty) return;
    commitMove();
    final gone = {
      for (final s in all)
        for (final n in s.notes) keyOf((a: s.a, n: n)),
    };
    setState(() {
      for (final s in all) {
        s.a.hidden.addAll(s.notes);
      }
      if (selected case final m? when gone.contains(keyOf(m))) selected = null;
      chosen.clear();
      moving = all;
    });
    undoTimer = Timer(const Duration(seconds: 6), commitMove);
    final to = all.first.to;
    final (what, ending) = gone.length == 1
        ? ('Mensaje', '')
        : ('${gone.length} mensajes', 's');
    toast(
      context,
      switch (to.kind) {
        FolderKind.archive => '$what archivado$ending.',
        FolderKind.trash => '$what movido$ending a la papelera.',
        _ => '$what movido$ending a ${to.label}.',
      },
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'Deshacer', onPressed: undoMove),
    );
  }

  void undoMove() {
    undoTimer?.cancel();
    final all = moving;
    if (all == null) return;
    moving = null;
    setState(() {
      for (final s in all) {
        s.notes.forEach(s.a.hidden.remove);
      }
    });
  }

  void commitMove() {
    undoTimer?.cancel();
    final all = moving;
    if (all == null) return;
    moving = null;
    // Ya no se puede deshacer: se retira el aviso que lo ofrece.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    working = Future.wait([working, for (final s in all) shift(s)])
        .then((_) {});
  }

  Future<void> shift(Shift s) async {
    final (:a, :notes, :to) = s;
    String? error;
    try {
      await a.move(notes, to);
    } catch (e) {
      error = failure(e);
    }
    notes.forEach(a.hidden.remove);
    if (!mounted) return;
    setState(() {});
    if (error != null) {
      toast(context, about(a, error));
    } else if (!a.demo && visible(a, to)) {
      load(a, to, quiet: true);
    }
  }

  // Adónde va un mensaje al archivarlo o al borrarlo. Es nulo si no se puede.
  Folder? archiveFor(Account a, Note n) =>
      n.outgoing || n.folder.kind == FolderKind.archive
      ? null
      : a.folderFor(FolderKind.archive);
  Folder? trashFor(Account a, Note n) =>
      n.folder.kind == FolderKind.trash ? null : a.folderFor(FolderKind.trash);

  // Si un mensaje puede ir a esa carpeta. Un borrador solo se puede tirar, en Borradores no
  // entra nada que no lo sea y a Enviados solo vuelve lo que escribió la cuenta.
  bool fits(Mail m, Account a, Folder to) =>
      m.a == a &&
      m.n.folder.path != to.path &&
      to.kind != FolderKind.drafts &&
      (to.kind != FolderKind.sent ||
          m.n.people.any((p) => p.email.toLowerCase() == a.email)) &&
      (m.n.folder.kind != FolderKind.drafts || to.kind == FolderKind.trash);

  // Lo que hay que mover para llevar cada mensaje adonde diga `place`.
  List<Shift> shifts(List<Mail> all, Folder? Function(Account, Note) place) {
    final parts = <(Account, String), Shift>{};
    for (final (:a, :n) in all) {
      if (place(a, n) case final to?) {
        parts
            .putIfAbsent((a, to.path), () => (a: a, notes: [], to: to))
            .notes
            .add(n);
      }
    }
    return [...parts.values];
  }

  // Lleva unos mensajes de una misma cuenta a la carpeta que se elija.
  Future<List<Shift>> askPlace(List<Mail> all) async {
    final a = all.first.a;
    final to = await showDialog<Folder>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Mover a…'),
        children: [
          for (final f in a.folders)
            if (all.any((m) => fits(m, a, f)))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: Icon(icons[f.kind]),
                title: Text(f.label),
                onTap: () => Navigator.pop(ctx, f),
              ),
        ],
      ),
    );
    if (to == null || !mounted) return const [];
    return shifts(all, (a, n) => fits((a: a, n: n), a, to) ? to : null);
  }

  // Aquello con lo que se está trabajando: lo marcado o, si no hay nada, lo abierto.
  List<Mail> get aimed => chosen.isEmpty
      ? [?selected]
      : [
          for (final m in showing)
            if (chosen.contains(keyOf(m))) m,
        ];

  // Las teclas sueltas solo valen si no se está escribiendo ni hay nada abierto encima.
  KeyEventResult shortcut(KeyEvent event) {
    if (mobile ||
        event is! KeyDownEvent ||
        !mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isMetaPressed) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus?.context;
    final field = focus?.widget is EditableText
        ? focus!.widget as EditableText
        : focus?.findAncestorWidgetOfExactType<EditableText>();
    final typing = field != null && !field.readOnly;
    // En el texto de un mensaje, Ctrl+A es para el texto.
    final reading =
        field != null ||
        focus?.findAncestorStateOfType<SelectableRegionState>() != null;
    final act = _action(
      event,
      control: keys.isControlPressed,
      shift: keys.isShiftPressed,
      typing: typing,
      reading: reading,
    );
    if (act == null) return KeyEventResult.ignored;
    act();
    return KeyEventResult.handled;
  }

  VoidCallback? _action(
    KeyEvent event, {
    required bool control,
    required bool shift,
    required bool typing,
    required bool reading,
  }) {
    final key = event.logicalKey, inMail = current != null;
    if (key == LogicalKeyboardKey.f1) return showShortcuts;
    if (key == LogicalKeyboardKey.f5) {
      if (!inMail || loading.containsValue(true)) return null;
      return sought == null ? refresh : searchAll;
    }
    if (key == LogicalKeyboardKey.escape) return escape;
    if (control) {
      return switch (key) {
        LogicalKeyboardKey.keyN => compose,
        LogicalKeyboardKey.keyF => searchFocus.requestFocus,
        LogicalKeyboardKey.keyA when inMail && !reading => () => setState(
          () => chosen.addAll(showing.map(keyOf)),
        ),
        _ => null,
      };
    }
    if (typing) return null;
    if (event.character == '?') return showShortcuts;
    if (event.character == '/') return searchFocus.requestFocus;
    if (!inMail) return null;
    final all = aimed;
    final one = chosen.isEmpty ? selected : null;
    final target = one == null ? null : targetOf(one.n);
    return switch (key) {
      LogicalKeyboardKey.arrowDown when !shift => () => step(1),
      LogicalKeyboardKey.arrowUp when !shift => () => step(-1),
      LogicalKeyboardKey.keyR when target != null => () => reply(
        one!,
        all: shift && manyIn(one, target),
      ),
      LogicalKeyboardKey.keyF when one != null => () => forward(one),
      LogicalKeyboardKey.keyA when all.isNotEmpty => () => moveAll(
        shifts(all, archiveFor),
      ),
      LogicalKeyboardKey.delete when all.isNotEmpty =>
        all.every((m) => m.n.folder.kind == FolderKind.trash)
            ? () => eraseAll(all)
            : () => moveAll(shifts(all, trashFor)),
      LogicalKeyboardKey.keyU when all.any((m) => !m.n.seen) => () => markAll(
        all,
        seen: true,
      ),
      LogicalKeyboardKey.keyU when all.any((m) => !m.n.outgoing) => () {
        // Abierto volvería a contar como leído.
        setState(() => selected = null);
        markAll(all, seen: false);
      },
      _ => null,
    };
  }

  // Quita lo último que se haya hecho: la selección, la búsqueda o el mensaje abierto.
  void escape() {
    if (chosen.isNotEmpty) return setState(chosen.clear);
    if (search.text.isNotEmpty || searchFocus.hasFocus) {
      searchFocus.unfocus();
      return setState(() {
        forgetSearch();
        search.clear();
      });
    }
    setState(() => selected = null);
  }

  // Abre el mensaje de al lado en la lista. Si el abierto ya no está, el que quedó en su sitio.
  void step(int by) {
    if (showing.isEmpty || MediaQuery.sizeOf(context).width < _wide) return;
    final at = selected == null
        ? -1
        : showing.indexWhere((m) => keyOf(m) == keyOf(selected!));
    final to = (at < 0 ? spot : at + by).clamp(0, showing.length - 1);
    if (to == at || showing[to].n.folder.kind == FolderKind.drafts) return;
    if (chosen.isNotEmpty) setState(chosen.clear);
    pick(showing[to], wide: true, byKey: true);
  }

  void showShortcuts() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Atajos de teclado'),
        content: Column(
          children: [
            for (final (keys, does) in const [
              ('Ctrl+N', 'Redactar'),
              ('Ctrl+Intro', 'Enviar lo que se está escribiendo'),
              ('R', 'Responder'),
              ('Mayús+R', 'Responder a todos'),
              ('F', 'Reenviar'),
              ('A', 'Archivar'),
              ('Supr', 'Mover a la papelera'),
              ('U', 'Marcar como leído o no leído'),
              ('↑ ↓', 'Mensaje anterior o siguiente'),
              ('Ctrl+clic', 'Seleccionar varios'),
              ('Mayús+clic', 'Seleccionar hasta ese'),
              ('Ctrl+A', 'Seleccionar todos'),
              ('Esc', 'Quitar la selección o la búsqueda'),
              ('Ctrl+F', 'Buscar'),
              ('F5', 'Actualizar'),
              ('F1', 'Ver esta ayuda'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(
                        keys,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Expanded(child: Text(does)),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  // Marca o desmarca un mensaje. Con `range`, desde el último que se tocó hasta él.
  void choose(Mail m, {bool range = false}) {
    int at(MailKey? key) => showing.indexWhere((x) => keyOf(x) == key);
    final key = keyOf(m), from = at(anchor), to = at(key);
    setState(() {
      if (range && from >= 0 && to >= 0) {
        for (var i = min(from, to); i <= max(from, to); i++) {
          chosen.add(keyOf(showing[i]));
        }
        return;
      }
      if (!chosen.remove(key)) chosen.add(key);
      anchor = key;
    });
  }

  void tap(Mail m, {required bool wide}) {
    final keys = HardwareKeyboard.instance;
    final add = keys.isControlPressed || keys.isMetaPressed;
    if (keys.isShiftPressed || add) {
      // El que está abierto al lado ya cuenta como marcado.
      if (selected case final open?
          when chosen.isEmpty && wide && keyOf(open) != keyOf(m)) {
        chosen.add(anchor = keyOf(open));
      }
      return choose(m, range: keys.isShiftPressed);
    }
    if (mobile && chosen.isNotEmpty) return choose(m);
    if (chosen.isNotEmpty) setState(chosen.clear);
    pick(m, wide: wide);
  }

  Future<void> markAll(List<Mail> all, {required bool seen}) async {
    final parts = <Account, List<Note>>{};
    for (final (:a, :n) in all) {
      parts.putIfAbsent(a, () => []).add(n);
    }
    final done = [
      for (final MapEntry(key: a, value: notes) in parts.entries)
        a.mark(notes, seen: seen),
    ];
    setState(chosen.clear);
    try {
      await Future.wait(done);
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
    if (mounted) setState(() {});
  }

  Future<void> eraseAll(List<Mail> all) async {
    final many = all.length > 1;
    if (!await sure(
      many ? '¿Eliminar ${all.length} mensajes?' : '¿Eliminar este mensaje?',
      '${many ? 'Se eliminarán' : '«${all.single.n.title}» se eliminará'} del todo, también en la web. No se puede deshacer.',
      'Eliminar',
    )) {
      return;
    }
    final parts = <Account, List<Note>>{};
    for (final (:a, :n) in all) {
      parts.putIfAbsent(a, () => []).add(n);
    }
    setState(() {
      if (all.any((m) => selected != null && keyOf(m) == keyOf(selected!))) {
        selected = null;
      }
      chosen.clear();
    });
    for (final MapEntry(key: a, value: notes) in parts.entries) {
      await erasing(
        a,
        notes,
        () => a.erase(notes),
        many ? '${notes.length} mensajes eliminados.' : 'Mensaje eliminado.',
      );
    }
  }

  // Ocupa el sitio del título mientras hay mensajes marcados.
  Widget chosenBar(List<Mail> all) {
    final one = all.every((m) => m.a == all.first.a);
    final trash = all.every((m) => m.n.folder.kind == FolderKind.trash);
    final archived = shifts(all, archiveFor);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Quitar la selección',
            onPressed: () => setState(chosen.clear),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Text(
              '${all.length}',
              semanticsLabel: '${all.length} seleccionados',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
          if (archived.isNotEmpty)
            IconButton(
              tooltip: 'Archivar',
              onPressed: () => moveAll(archived),
              icon: const Icon(Icons.archive_outlined),
            ),
          // Las carpetas de una cuenta no son las de otra.
          if (one && all.any((m) => m.n.folder.kind != FolderKind.drafts))
            IconButton(
              tooltip: 'Mover a…',
              onPressed: () async => moveAll(await askPlace(all)),
              icon: const Icon(Icons.drive_file_move_outlined),
            ),
          if (trash)
            IconButton(
              tooltip: 'Eliminar',
              onPressed: () => eraseAll(all),
              icon: const Icon(Icons.delete_forever_outlined),
            )
          else
            IconButton(
              tooltip: 'Mover a la papelera',
              onPressed: () => moveAll(shifts(all, trashFor)),
              icon: const Icon(Icons.delete_outline),
            ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Más',
            onSelected: (act) => act(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => setState(() => chosen.addAll(showing.map(keyOf))),
                child: const Text('Seleccionar todos'),
              ),
              if (all.any((m) => !m.n.seen))
                PopupMenuItem(
                  value: () => markAll(all, seen: true),
                  child: const Text('Marcar como leídos'),
                ),
              if (all.any((m) => m.n.seen && !m.n.outgoing))
                PopupMenuItem(
                  value: () => markAll(all, seen: false),
                  child: const Text('Marcar como no leídos'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // En el móvil solo caben los iconos, con su descripción.
  List<Widget> actions(
    Account a,
    Note n,
    Future<Content> future,
    VoidCallback close, {
    required bool compact,
  }) {
    // Con `ask`, antes de cerrar el mensaje hay que confirmarlo.
    Widget button(
      IconData icon,
      String label,
      VoidCallback? act, {
      Future<bool> Function()? ask,
    }) {
      final press = act == null
          ? null
          : () async {
              if (ask != null && !await ask()) return;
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
    final archive = archiveFor(a, n), trash = trashFor(a, n);
    var place = const <Shift>[];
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
      if (archive != null)
        button(Icons.archive_outlined, 'Archivar', () => move(a, n, archive)),
      if (!n.outgoing && kind != FolderKind.inbox)
        button(
          Icons.inbox_outlined,
          'Mover a Entrada',
          () => move(a, n, a.folders.first),
        ),
      if (trash != null)
        button(
          Icons.delete_outline,
          'Mover a la papelera',
          () => move(a, n, trash),
        ),
      if (kind == FolderKind.trash)
        button(
          Icons.delete_forever_outlined,
          'Eliminar',
          () => erasing(a, [n], () => a.erase([n]), 'Mensaje eliminado.'),
          ask: () => sure(
            '¿Eliminar este mensaje?',
            '«${n.title}» se eliminará del todo, también en la web. No se puede deshacer.',
            'Eliminar',
          ),
        ),
      button(
        Icons.drive_file_move_outlined,
        'Mover a…',
        () => moveAll(place),
        ask: () async => (place = await askPlace([(a: a, n: n)])).isNotEmpty,
      ),
    ];
  }

  // Eliminar del todo no se puede deshacer: se pregunta siempre.
  Future<bool> sure(String title, String text, String yes) async {
    final c = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.error,
              foregroundColor: c.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> emptyTrash(Account a, Folder trash) async {
    // Lo que se acaba de sacar de la papelera tiene que haber salido antes de vaciarla. Si
    // no ha podido, ya se ha dicho y no se sigue.
    final gone = [...?moving?.expand((s) => s.notes)];
    commitMove();
    await working;
    if (!mounted ||
        a.notes(trash).any((n) => gone.any(n.same)) ||
        !await sure(
          '¿Vaciar la papelera?',
          'Se eliminarán del todo los mensajes de la papelera${several ? ' de ${a.label}' : ''}, también los antiguos que no salen en la lista. En la web también desaparecen y no se puede deshacer.',
          'Vaciar',
        )) {
      return;
    }
    setState(() => selected = null);
    await erasing(
      a,
      a.notes(trash),
      () => a.emptyTrash(trash),
      'Papelera vacía.',
    );
  }

  Future<void> erasing(
    Account a,
    List<Note> gone,
    Future<void> Function() act,
    String done,
  ) async {
    setState(() => a.hidden.addAll(gone));
    String? error;
    try {
      await act();
    } catch (e) {
      error = failure(e);
    }
    gone.forEach(a.hidden.remove);
    if (!mounted) return;
    setState(() {});
    toast(context, about(a, error ?? done));
  }

  Future<void> markUnread(Account a, Note n) async {
    try {
      final done = a.mark([n], seen: false);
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
      chosen.clear();
      stuck = false;
      forgetSearch();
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
          // Aquí se pueden soltar mensajes arrastrados desde la lista.
          DragTarget<List<Mail>>(
            onWillAcceptWithDetails: (d) =>
                d.data.every((m) => m.a == a) &&
                d.data.any((m) => fits(m, a, f)),
            onAcceptWithDetails: (d) => moveAll(
              shifts(d.data, (a, n) => fits((a: a, n: n), a, f) ? f : null),
            ),
            builder: (_, over, _) => sideTile(
              icons[f.kind]!,
              f.label,
              here: !joined && visible(a, f),
              over: over.isNotEmpty,
              onTap: () => change(a, f),
            ),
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
        child: DragTarget<List<Mail>>(
          // Al pasar por encima arrastrando un mensaje, enseña sus carpetas.
          onWillAcceptWithDetails: (d) {
            if (closed && d.data.every((m) => m.a == a)) {
              setState(() => folded.remove(a));
            }
            return false;
          },
          builder: (_, _, _) => sideTile(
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
      ),
    );
  }

  Widget sideTile(
    IconData icon,
    String label, {
    required bool here,
    required VoidCallback onTap,
    // Se está arrastrando algo encima.
    bool over = false,
    // Color de la cuenta, si es el título de una.
    Color? account,
  }) {
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: over
            ? c.secondaryContainer
            : here
            ? c.surfaceContainerLowest
            : Colors.transparent,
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
      chosen.clear();
      forgetSearch();
      search.clear();
    });
    prepare(a, tint);
  }

  // Cerrar la sesión desde el menú. Con algo por enviar, pregunta.
  Future<void> signOut(Account a) async {
    commitSend();
    await working;
    if (!mounted ||
        a.waiting.isNotEmpty &&
            !await sure(
              'Hay mensajes sin enviar',
              'Si cierras la sesión, se perderán.',
              'Cerrar sesión',
            )) {
      return;
    }
    logout(a);
  }

  void logout(Account a, {String notice = ''}) {
    commitMove();
    commitSend();
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    if (!a.demo) {
      // Lo que aún se estuviera trayendo ya no se guarda.
      a.remembered = false;
      stopNotices().ignore();
      Future.wait([
        // Sus correos se van de este equipo aunque falle el almacén. Antes tiene que
        // llegar al servidor lo que se estuviera moviendo.
        working.then((_) => a.close()),
        a.forget(),
        ...forgetSettings(a),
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
        MaterialPageRoute(builder: (_) => Login(notice: notice)),
      );
      return;
    }
    if (notice.isNotEmpty) toast(context, about(a, notice));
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
            onPressed: () => Navigator.pop(ctx, () => signOut(a)),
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
        if (!demo && !alwaysShared)
          PopupMenuItem(value: device, child: const Text('Este equipo')),
        if (!mobile)
          PopupMenuItem(
            value: showShortcuts,
            child: const Text('Atajos de teclado'),
          ),
        if (notices != null)
          PopupMenuItem(value: noticeSettings, child: const Text('Avisos')),
        if (!several)
          PopupMenuItem(
            value: () => signOut(a),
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
      focusNode: searchFocus,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => searchAll(),
      onChanged: (_) {
        setState(forgetSearch);
        filterAll();
      },
      decoration: InputDecoration(
        hintText: current == null
            ? 'Buscar por nombre, correo o grupo'
            : 'Buscar en la lista',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (search.text.isNotEmpty)
              IconButton(
                tooltip: 'Borrar la búsqueda',
                onPressed: () => setState(() {
                  forgetSearch();
                  search.clear();
                }),
                icon: const Icon(Icons.close, size: 20),
              ),
            if (compact) accountMenu(named: false),
          ],
        ),
        enabledBorder: border,
        isDense: true,
      ),
    );
  }

  void forgetSearch() {
    turn++;
    sought = null;
    searching = partial = false;
    for (final a in accounts) {
      a.found.clear();
    }
  }

  // Busca en todas las carpetas, y va enseñando lo que encuentra.
  Future<void> searchAll() async {
    final text = search.text.trim();
    if (text.isEmpty || current == null) return;
    setState(() {
      forgetSearch();
      sought = text;
      searching = true;
      selected = null;
      chosen.clear();
    });
    final own = turn;
    String? error;
    Future<void> look(Account a) async {
      // Primero donde es más fácil que esté.
      const order = [
        FolderKind.inbox,
        FolderKind.archive,
        FolderKind.sent,
        FolderKind.other,
        FolderKind.drafts,
        FolderKind.junk,
        FolderKind.trash,
      ];
      final all = [...a.folders]
        ..sort((x, y) => order.indexOf(x.kind) - order.indexOf(y.kind));
      for (final f in all) {
        final List<Note> rows;
        final bool more;
        try {
          (rows, more) = await a.search(f, text);
        } catch (e) {
          // Sin conexión, en las demás carpetas pasaría lo mismo.
          error ??= about(a, 'Búsqueda sin terminar · ${failure(e)}');
          return;
        }
        if (!mounted || own != turn) return;
        setState(() {
          a.found[f.path] = rows;
          partial |= more;
        });
      }
    }

    await Future.wait([
      for (final a in shown == null ? accounts : [shown!]) look(a),
    ]);
    if (!mounted || own != turn) return;
    setState(() => searching = false);
    if (error != null) toast(context, error!);
  }

  // Lo que se escribe filtra todo lo descargado, no solo lo que se había enseñado.
  Future<void> filterAll() async {
    if (search.text.trim().isEmpty) return;
    await Future.wait([for (final (a, f) in boxes) a.showAll(f)]);
    if (mounted) setState(() {});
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
    final notes =
        <Mail>[
          if (sought != null)
            for (final a in accounts)
              for (final n in a.hits) (a: a, n: n)
          else
            for (final (a, f) in boxes)
              for (final n in a.notes(f))
                if (normalize(n.headline).contains(term)) (a: a, n: n),
        ]..sort((x, y) {
          // Los de un mismo segundo, siempre en el mismo orden.
          final late = y.n.date.compareTo(x.n.date);
          return late != 0 ? late : y.n.uid - x.n.uid;
        });
    showing = notes;
    // Lo que ya no se ve no sigue marcado.
    chosen.retainAll({for (final m in notes) keyOf(m)});
    final marked = [
      for (final m in notes)
        if (chosen.contains(keyOf(m))) m,
    ];
    // Un título por cada día y, debajo, sus mensajes en fichas pegadas.
    final now = DateTime.now();
    final more =
        term.isEmpty && boxes.any((b) => b.$1.older.contains(b.$2.path));
    final groups = <String, List<Mail>>{};
    for (final m in notes) {
      groups.putIfAbsent(m.n.group(now), () => []).add(m);
    }
    final rows = [
      for (final MapEntry(key: day, value: items) in groups.entries) ...[
        // Si falta parte por descargar, contarlo engañaría.
        () => dayTitle(day, more && day == 'Anteriores' ? null : items.length),
        for (final (i, m) in items.indexed)
          () => card(
            m,
            marked: marked,
            wide: wide,
            top: i == 0,
            bottom: i == items.length - 1,
          ),
      ],
      if (more) earlier,
      if (term.isNotEmpty) () => searchEnd(notes.length),
    ];
    return Column(
      children: [
        if (marked.isNotEmpty)
          chosenBar(marked)
        else
          heading(
            sought != null
                ? 'Resultados'
                : joined && current!.kind == FolderKind.inbox
                ? 'Todas las entradas'
                : current!.label,
            size: compact && !joined ? 30 : 26,
            end: [
              if (several && !joined) AccountTag(shown!),
              for (final (a, f) in boxes)
                if (sought == null &&
                    f.kind == FolderKind.trash &&
                    a.notes(f).isNotEmpty)
                  TextButton(
                    onPressed: () => emptyTrash(a, f),
                    child: const Text('Vaciar'),
                  ),
              IconButton(
                tooltip: 'Actualizar',
                onPressed: sought != null
                    ? (searching ? null : searchAll)
                    : loading.containsValue(true)
                    ? null
                    : refresh,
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

  // Lo que va debajo de lo filtrado o de lo encontrado.
  Widget searchEnd(int count) {
    final c = Theme.of(context).colorScheme;
    final says = sought == null
        ? 'Aquí solo se mira quién escribe y el asunto, en esta carpeta.'
        : searching
        ? 'Buscando en las demás carpetas…'
        : partial
        ? 'Hay más: de cada carpeta salen los 100 más nuevos. Añade otra palabra para acotar.'
        : count == 0
        ? 'Nada con «$sought» en ninguna carpeta.'
        : 'No hay más resultados.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      child: Column(
        children: [
          Text(
            says,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.onSurfaceVariant),
          ),
          if (sought == null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: searchAll,
              icon: const Icon(Icons.manage_search),
              label: const Text('Buscar en todo el correo'),
            ),
          ],
        ],
      ),
    );
  }

  // Al llegar al final de la lista se traen los anteriores, sin tener que pedirlos.
  Widget earlier() {
    if (stuck) {
      return Center(
        child: TextButton(
          onPressed: loadEarlier,
          child: const Text('Cargar mensajes anteriores'),
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => loadEarlier());
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Center(child: Text('Cargando mensajes anteriores…')),
    );
  }

  Future<void> loadEarlier() async {
    if (earlying || !mounted) return;
    earlying = true;
    var failed = false;
    await Future.wait([
      for (final (a, f) in boxes)
        if (a.older.contains(f.path))
          a.more(f).catchError((_) {
            failed = true;
          }),
    ]);
    earlying = false;
    if (mounted) setState(() => stuck = failed);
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
    required List<Mail> marked,
    required bool wide,
    required bool top,
    required bool bottom,
  }) {
    final c = Theme.of(context).colorScheme;
    final (:a, :n) = mail;
    final mark = chosen.contains(keyOf(mail));
    final picked = mark || wide && a == selected?.a && n.same(selected?.n);
    final soft = picked ? c.onSecondaryContainer : c.onSurfaceVariant;
    final shape = BorderRadius.vertical(
      top: Radius.circular(top ? 16 : 5),
      bottom: Radius.circular(bottom ? 16 : 5),
    );
    return Reveal(
      on: picked && !mark && stepping,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom ? 0 : 3),
        // Las esquinas se redondean por fuera: al deslizar, la ficha y el color de debajo se
        // tocan sin dejar hueco.
        child: ClipRRect(
          borderRadius: shape,
          child: hands(
            mail,
            marked: mark ? marked : [mail],
            Material(
              color: picked ? c.secondaryContainer : c.surfaceContainerLowest,
              child: ListTile(
                selected: picked,
                hoverColor: Colors.transparent,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                horizontalTitleGap: 12,
                minVerticalPadding: 9,
                // El sello también marca el mensaje.
                leading: Semantics(
                  button: true,
                  checked: mark,
                  label: 'Seleccionar',
                  child: GestureDetector(
                    onTap: () => choose(mail),
                    child: mark
                        ? Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c.primary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.check, color: c.onPrimary),
                          )
                        : Stamp(n.sender),
                  ),
                ),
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
                          fontWeight: n.seen
                              ? FontWeight.w600
                              : FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!n.outgoing && n.people.any(a.isExternal))
                      const ExternalTag(),
                    const SizedBox(width: 6),
                    Text(
                      n.shortDate,
                      style: TextStyle(fontSize: 13, color: soft),
                    ),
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
                    // Lo encontrado puede ser de cualquier carpeta.
                    if (sought != null) Tag(n.folder.label),
                    if (joined) ...[const SizedBox(width: 6), AccountTag(a)],
                  ],
                ),
                onTap: () => tap(mail, wide: wide),
                onLongPress: mobile ? () => choose(mail) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Lo que se puede hacer con un mensaje sin abrirlo: deslizarlo en Android y, en el
  // ordenador, arrastrarlo a una carpeta o usar los iconos que salen al pasar el ratón.
  Widget hands(Mail mail, Widget child, {required List<Mail> marked}) {
    if (mobile) return swipe(mail, child);
    final (:a, :n) = mail;
    final c = Theme.of(context).colorScheme;
    final archive = archiveFor(a, n), trash = trashFor(a, n);
    final ground = Color.alphaBlend(
      Theme.of(context).hoverColor,
      (child as Material).color!,
    );
    Widget quick(IconData icon, String label, Folder to) => IconButton(
      tooltip: label,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 20),
      onPressed: () => move(a, n, to),
    );
    return Draggable<List<Mail>>(
      data: marked,
      // Las carpetas están a la izquierda: hacia arriba y abajo no se arrastra.
      affinity: Axis.horizontal,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: c.secondaryContainer,
        elevation: 4,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              marked.length == 1 ? n.title : '${marked.length} mensajes',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.onSecondaryContainer),
            ),
          ),
        ),
      ),
      child: Hover(
        (over) => Stack(
          children: [
            child,
            // Toda la ficha a la vez, también con el ratón en los iconos.
            if (over)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(color: Theme.of(context).hoverColor),
                ),
              ),
            // Encima de la fecha, para que nada se mueva.
            if (over && chosen.isEmpty && (archive ?? trash) != null)
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                child: DecoratedBox(
                  // Del color de la ficha, y tapa la fecha poco a poco.
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [ground.withValues(alpha: 0), ground],
                      stops: const [0, .3],
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 34),
                      if (archive != null)
                        quick(Icons.archive_outlined, 'Archivar', archive),
                      if (trash != null)
                        quick(
                          Icons.delete_outline,
                          'Mover a la papelera',
                          trash,
                        ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // En Android, deslizar un mensaje a la derecha lo archiva y a la izquierda lo manda a la
  // papelera. Debajo va apareciendo lo que se va a hacer.
  Widget swipe(Mail mail, Widget child) {
    final (:a, :n) = mail;
    final archive = archiveFor(a, n), trash = trashFor(a, n);
    if (archive == null && trash == null) return child;
    final c = Theme.of(context).colorScheme;
    Widget under(IconData icon, Color color, Color on, Alignment side) =>
        ColoredBox(
          color: color,
          child: Align(
            alignment: side,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Icon(icon, color: on),
            ),
          ),
        );
    return Dismissible(
      key: ValueKey((a.user, n.folder.path, n.validity, n.uid)),
      direction: chosen.isNotEmpty
          ? DismissDirection.none
          : archive == null
          ? DismissDirection.endToStart
          : trash == null
          ? DismissDirection.startToEnd
          : DismissDirection.horizontal,
      background: under(
        Icons.archive_outlined,
        c.tertiary,
        c.onTertiary,
        Alignment.centerLeft,
      ),
      secondaryBackground: under(
        Icons.delete_outline,
        c.error,
        c.onError,
        Alignment.centerRight,
      ),
      onDismissed: (side) =>
          move(a, n, side == DismissDirection.startToEnd ? archive! : trash!),
      child: child,
    );
  }

  // Abre un mensaje: al lado de la lista si cabe y, si no, en su propia pantalla.
  void pick(Mail mail, {required bool wide, bool byKey = false}) {
    final (:a, :n) = mail;
    anchor = keyOf(mail);
    if (n.folder.kind == FolderKind.drafts) {
      resume(a, n);
    } else if (wide) {
      setState(() {
        selected = mail;
        stepping = byKey;
        spot = showing.indexWhere((m) => keyOf(m) == anchor);
        opening = UniqueKey();
      });
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => Opened(
            read: () => open(a, n),
            back: back,
            builder: (body) => Scaffold(
              appBar: AppBar(
                actions: actions(
                  a,
                  n,
                  body,
                  () => Navigator.pop(context),
                  compact: true,
                ),
              ),
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: reader(mail, body),
                ),
              ),
            ),
          ),
        ),
      );
    }
  }

  // Con `close`, los botones van dentro de la ficha; en el móvil, en la barra.
  Widget reader(Mail mail, Future<Content> future, {VoidCallback? close}) {
    final (:a, :n) = mail;
    final c = Theme.of(context).colorScheme;
    final soft = TextStyle(fontSize: 14, color: c.onSurfaceVariant);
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
          replyBar(mail),
        ],
      ),
    );
  }

  void reply(Mail mail, {required bool all}) {
    final (:a, :n) = mail;
    final others = n.replyAll(a.email);
    compose(
      from: a,
      to: all ? others.to : [n.replyTarget!.email],
      cc: all ? others.cc : const [],
      subject: n.subject.toLowerCase().startsWith('re:')
          ? n.subject
          : 'Re: ${n.subject}',
      thread: n.thread,
      reply: (n.folder.path, n.uid),
    );
  }

  // Lleva el texto y los adjuntos a un mensaje nuevo, sin destinatario.
  Future<void> forward(Mail mail) async {
    final (:a, :n) = mail;
    try {
      final content = await a.read(n);
      if (!mounted) return;
      await compose(
        from: a,
        subject:
            RegExp(r'^(fwd?|rv):', caseSensitive: false).hasMatch(n.subject)
            ? n.subject
            : 'Fwd: ${n.subject}',
        body: '\n\n${n.forwarded}\n\n${content.text}',
        files: forwardedFiles(content),
      );
    } catch (e) {
      if (mounted) toast(context, about(a, failure(e)));
    }
  }

  // A quién se puede responder. En lo enviado, a nadie.
  Person? targetOf(Note n) => n.outgoing ? null : n.replyTarget;
  // Si «Responder a todos» añade a alguien.
  bool manyIn(Mail m, Person target) {
    final all = m.n.replyAll(m.a.email);
    return {
      ...all.to,
      ...all.cc,
    }.any((e) => e.toLowerCase() != target.email.toLowerCase());
  }

  Widget replyBar(Mail mail) {
    final (:a, :n) = mail;
    final c = Theme.of(context).colorScheme;
    final target = targetOf(n);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (target != null && n.repliesElsewhere)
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
              if (target != null)
                FilledButton.icon(
                  onPressed: () => reply(mail, all: false),
                  icon: const Icon(Icons.reply, size: 20),
                  label: const Text('Responder'),
                ),
              // En estrecho, «Reenviar» cabe al lado del primero y se ahorra una fila.
              for (final all in narrow ? [false, true] : [true, false])
                if (!all)
                  OutlinedButton.icon(
                    onPressed: () => forward(mail),
                    icon: const Icon(Icons.forward, size: 20),
                    label: const Text('Reenviar'),
                  )
                else if (target != null && manyIn(mail, target))
                  OutlinedButton.icon(
                    onPressed: () => reply(mail, all: true),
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
                  onPressed: syncing ? null : () => syncBooks(asked: a),
                  icon: const Icon(Icons.sync),
                  label: Text(
                    syncing ? 'Sincronizando…' : 'Sincronizar con la web',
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
                    null when syncing || a.syncTried == null =>
                      'Los contactos se traen solos de la web del correo.',
                    null => 'No se han podido traer los contactos de la web del correo. Puedes probar con «Sincronizar con la web».',
                    final t =>
                      'Al día ${when(t)}. Se actualizan solos ${a.remembered ? '' : 'al iniciar sesión y '}una vez al día. Para cambiarlos, usa la web.',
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
    final desktop = width >= 760, wide = width >= _wide;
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
          child: busy || searching || importing || resuming
              ? const LinearProgressIndicator()
              : null,
        ),
        if (unsent case final all when all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 8, 0),
            child: Row(
              children: [
                Icon(Icons.outbox_outlined, size: 20, color: c.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    all.length == 1
                        ? 'Un mensaje sin enviar'
                        : '${all.length} mensajes sin enviar',
                    style: TextStyle(color: c.error),
                  ),
                ),
                TextButton(onPressed: showOutbox, child: const Text('Ver')),
              ],
            ),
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
                                  current?.kind == FolderKind.drafts
                                      ? 'Elige un borrador para seguir escribiéndolo'
                                      : 'Selecciona un mensaje',
                                  style: TextStyle(color: c.onSurfaceVariant),
                                ),
                              )
                            : Opened(
                                key: opening,
                                read: () => open(selected!.a, selected!.n),
                                back: back,
                                builder: (body) => reader(
                                  selected!,
                                  body,
                                  close: () => setState(() => selected = null),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
    return PopScope(
      // En el móvil, «Atrás» quita primero la selección.
      canPop: chosen.isEmpty,
      onPopInvokedWithResult: (done, _) {
        if (!done) setState(chosen.clear);
      },
      child: Scaffold(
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
                                constraints: const BoxConstraints(
                                  maxWidth: 560,
                                ),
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
      ),
    );
  }
}

// Un mensaje abierto. Si no se pudo traer, lo pide otra vez cuando vuelve la red.
class Opened extends StatefulWidget {
  final Future<Content> Function() read;
  final Listenable back;
  final Widget Function(Future<Content> body) builder;
  const Opened({
    super.key,
    required this.read,
    required this.back,
    required this.builder,
  });
  @override
  State<Opened> createState() => _Opened();
}

class _Opened extends State<Opened> {
  late Future<Content> body;
  bool failed = false;

  void read() {
    failed = false;
    body = widget.read();
    body.then(
      (_) {},
      onError: (_) {
        failed = true;
      },
    );
  }

  void again() {
    if (failed) setState(read);
  }

  @override
  void initState() {
    super.initState();
    read();
    widget.back.addListener(again);
  }

  @override
  void dispose() {
    widget.back.removeListener(again);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(body);
}
