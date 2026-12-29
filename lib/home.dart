import 'dart:async';
import 'dart:convert';
import 'dart:math' show max, min;
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'attachments.dart';
import 'compose.dart';
import 'contacts.dart';
import 'contacts_page.dart';
import 'icons.dart';
import 'layers.dart';
import 'idle.dart';
import 'login.dart';
import 'mail_card.dart';
import 'notices.dart';
import 'outbox.dart';
import 'reader.dart';
import 'scheduled.dart';
import 'service.dart';
import 'settings.dart';
import 'side_drawer.dart';
import 'sidebar.dart';
import 'theme.dart';
import 'tray.dart';
import 'web_schedule.dart' show Scheduled;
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
  // Ancho de las carpetas y de la lista.
  static const side = 232.0, column = 366.0;
  // Desde este ancho, las carpetas caben fijas al lado.
  static const _fixed = 1000.0;
  late final accounts = [...widget.accounts];
  bool get several => accounts.length > 1;
  bool get demo => accounts.first.demo;
  // Cuenta a la vista. Sin cuenta se ven todas juntas.
  late Account? shown = several ? null : accounts.first;
  bool get joined => shown == null;
  List<Account> get seen => joined ? accounts : [shown!];
  // La carpeta elegida y lo que hay delante, que puede ser otra cosa. `before`: lo que había
  // antes de entrar en los ajustes o en los contactos.
  Folder current = inboxFolder;
  Place place = Place.folder, before = Place.folder;
  bool get inMail =>
      const {Place.folder, Place.unread, Place.flagged}.contains(place);
  // Se han escondido las carpetas.
  bool tucked = false;
  final drawer = GlobalKey<SideDrawerState>();
  final book = GlobalKey<ContactsListState>();
  // Lo elegido en la lista: un mensaje, un envío programado, uno sin enviar o un contacto.
  Mail? selected;
  (Account, String)? due, held;
  ContactPick? card;
  bool get picked =>
      selected != null || due != null || held != null || card != null;
  // Lo que se está escribiendo, en el sitio de la lectura.
  Compose? editor;
  // El mensaje del menú que se ha abierto con el botón derecho.
  Mail? pointed;
  final menu = MenuController();
  final listing = GlobalKey();
  // Los mensajes de la lista, en su orden, y cuáles están marcados para hacer algo con todos.
  List<Mail> showing = const [];
  final chosen = <MailKey>{};
  // El último que se tocó: con Mayús se marca desde él.
  MailKey? anchor;
  // Sitio en la lista del último que se abrió, y si se llegó a él con las flechas.
  int spot = 0;
  bool stepping = false;
  // Cambia cada vez que se abre un mensaje, aunque sea el mismo. `ready`: el último que ha
  // terminado de leerse.
  Key opening = GlobalKey();
  Key? ready;
  // Avisa de que una carpeta vuelve a actualizarse después de un fallo.
  final back = ValueNotifier(0);
  // El buscador ocupa el título mientras se usa.
  bool seeking = false;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  // Lo que se ha buscado en el servidor. Si es nulo, lo escrito solo filtra la lista.
  String? sought;
  // Cada búsqueda deja sin efecto a la anterior. `partial`: no se enseña todo lo que hay.
  int turn = 0;
  bool searching = false, partial = false;
  bool importing = false;
  // Se están trayendo los contactos de la web.
  bool syncing = false;
  // Carpetas que se están actualizando, y si se enseña el progreso.
  final loading = <(Account, String), bool>{};
  // Último error de cada carpeta.
  final errors = <(Account, String), String>{};
  // Cuentas cuyos envíos programados se están pidiendo a la web, y su último error.
  final fetching = <Account>{};
  // Hay que volver a pedirlo en cuanto acabe.
  final dueAgain = <Account>{};
  final dueErrors = <Account, String>{};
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
  // Lo que se esté escribiendo. Cada vez es otro.
  var writing = GlobalKey<ComposeState>();
  bool resuming = false, asking = false;
  // Se están trayendo mensajes anteriores, y si la última vez no se pudo.
  bool earlying = false, stuck = false;
  // Avisos de correo nuevo. Es nulo si aquí no los hay.
  bool? notices;
  static const noticesKey = 'buzon.notices.v1';
  NoticeDetail noticeDetail = NoticeDetail.all;
  static const store = FlutterSecureStorage();
  // Do not mix older merged address books with full snapshots.
  String bookKey(Account a) => 'buzon.web.v2.${a.user}';
  String prefKey(Account a) => 'buzon.recent.v1.${a.user}';
  String syncKey(Account a) => 'buzon.sync.v1.${a.user}';
  String signKey(Account a) => 'buzon.sign.v1.${a.user}';
  String nameKey(Account a) => 'buzon.name.v1.${a.user}';
  late final AppLifecycleListener lifecycle;
  // Cuentas que este equipo no mantiene: se cierran con la ventana o sin uso.
  List<Account> get guests => [
    for (final a in accounts)
      if (!a.remembered && !a.demo) a,
  ];
  late final Idle idle;

  // Las carpetas que hay que tener al día: la elegida en cada cuenta a la vista. En los demás
  // sitios, la entrada.
  List<(Account, Folder)> get boxes {
    final f = place == Place.folder ? current : inboxFolder;
    return [
      for (final a in seen)
        if (sameFolder(a, f) case final own?) (a, own),
    ];
  }

  // Por ruta: el servidor puede llamar a Entrada de otra forma.
  bool visible(Account a, Folder f) =>
      boxes.any((b) => b.$1 == a && b.$2.path == f.path);
  bool get busy =>
      searching ||
      importing ||
      resuming ||
      place == Place.scheduled && fetching.isNotEmpty ||
      boxes.any((b) => loading[(b.$1, b.$2.path)] ?? false);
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
        warning = notify(
          ScaffoldMessenger.of(context),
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
    attachmentFiles.clearOld();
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
    onNotices((press: pressNotice, check: checkInboxes));
    startNotices();
    openedNotice().then((opened) {
      if (opened case (final what, final id) when mounted) {
        pressNotice(what, id);
      }
    });
  }

  // Todo lo que cambia los mensajes pasa por aquí: abrir uno, moverlo o que llegue otro.
  int _told = 0;
  @override
  void setState(VoidCallback fn) {
    super.setState(() {
      fn();
      // La bandeja de salida solo está mientras quede algo en ella.
      if (place == Place.outbox &&
          !accounts.any((a) => a.waiting.any((m) => m.id != leaving?.id))) {
        place = Place.folder;
        held = null;
      }
    });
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
      noticeDetail = await NoticeDetail.saved();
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
    noticeDetail = NoticeDetail.all;
    await store.delete(key: noticesKey);
    await store.delete(key: NoticeDetail.key);
  }

  Future<void> setNotices(bool on) async {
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

  void setDetail(NoticeDetail next) {
    setState(() => noticeDetail = next);
    saveNotices(NoticeDetail.key, next.name).ignore();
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
    await showNotices(
      noticesFor(a, fresh, named: several, detail: noticeDetail),
    );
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

  // Al pulsar un aviso se abre su mensaje y, con «Responder», también la respuesta. Si se
  // está escribiendo, solo se vuelve a Buzón. «Eliminar» no enseña la ventana.
  Future<void> pressNotice(Press what, String id) async {
    if (what != Press.trash) clearNotices();
    final [user, uid] = id.split('/');
    final a = accounts.where((a) => a.user == user).firstOrNull;
    if (a == null || (what != Press.trash && editor != null)) return;
    if (!a.mail.containsKey(a.inbox.path)) {
      // Recién abierto, todavía no se ha leído ni la copia.
      try {
        await a.openCopy();
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    final n = a.notes(a.inbox).where((n) => '${n.uid}' == uid).firstOrNull;
    if (what == Press.trash) {
      if (n != null) await trashNoticed(a, n, id);
      return;
    }
    Navigator.popUntil(context, (route) => route.isFirst);
    change(a, a.inbox);
    if (n == null) return;
    await pick((a: a, n: n));
    if (what == Press.reply && mounted && targetOf(n) != null) {
      reply((a: a, n: n), all: false);
    }
  }

  // Sin tiempo para deshacer: con la ventana escondida no se vería. Queda en la papelera.
  Future<void> trashNoticed(Account a, Note n, String id) async {
    final to = trashFor(a, n);
    if (to == null) return trashFailed(id, noTrash);
    setState(() {
      a.hidden.add(n);
      if (selected case final m? when m.a == a && m.n.same(n)) selected = null;
    });
    Future<void> send() async {
      try {
        await a.move([n], to);
      } catch (e) {
        await trashFailed(id, failure(e));
      }
      a.hidden.remove(n);
      if (mounted) setState(() {});
    }

    // Antes de cerrar Buzón se espera a que termine.
    final sending = send();
    working = Future.wait([working, sending]).then((_) {});
    await sending;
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
      notify(
        messenger,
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
    final close = await confirm(
      context,
      title,
      text,
      'Cerrar igualmente',
      no: stay,
      danger: true,
    );
    asking = false;
    return close;
  }

  void closeGuests([String notice = '']) {
    final leaving = guests;
    if (leaving.isEmpty) return;
    keepWriting();
    // Lo que hubiera delante, como un mensaje a medias, también es de esas cuentas.
    editor = null;
    chosen.clear();
    Navigator.popUntil(context, (route) => route.isFirst);
    for (final a in leaving) {
      logout(a, notice: notice);
    }
  }

  void prepare(Account a, int tint) {
    a.tint = tint;
    if (a.demo) {
      weigh(a);
      a.sign = Account.demoSign;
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
      // Esto lo da la web. De una en una: con la contraseña mal, un solo intento.
      a.loaded
          .then((_) => syncBooks())
          .then((_) => fetchSign(a))
          .then((_) => loadDue(a))
          .ignore();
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

  // Si Buzón se ha abierto con el equipo no hay ventana, y no se sabría que hace falta la
  // contraseña.
  Future<void> showIfDenied(Account a) async {
    if (a.denied && await stillHidden()) await showWindow();
  }

  // El motor avisa de que ha cambiado la copia, la conexión o la contraseña.
  Future<void> hear(Account a, News news) async {
    if (!mounted || !accounts.contains(a)) return;
    switch (news.kind) {
      case NewsKind.mail:
        final f = a.folders.where((f) => f.path == news.folder).firstOrNull;
        // Las que no se han abierto se leerán al abrirlas, pero sus números ya se ven.
        if (f != null) {
          await (a.mail.containsKey(f.path) ? a.reload(f) : a.count());
        }
        if (f?.kind == FolderKind.inbox && mounted) announce(a).ignore();
      case NewsKind.folders:
        await a.readFolders();
      case NewsKind.denied:
        a.denied = true;
        errors[(a, a.inbox.path)] = 'El servidor $deniedText.';
        showIfDenied(a).ignore();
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
    await regather();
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
      final sign = await store.read(key: signKey(a));
      if (!mounted) return;
      setState(() {
        a.synced = DateTime.tryParse(synced ?? '');
        a.label = name ?? a.label;
        a.suggestRecent = enabled != 'off';
        if (raw != null) a.book = storedBook(raw);
        if (sign != null) {
          final {'on': bool on, 'text': String text} = jsonDecode(sign) as Map;
          a.signs = on;
          a.sign = text;
        }
      });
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

  // La primera vez, la firma es la de la web. Después manda la de aquí.
  Future<void> fetchSign(Account a) async {
    if (a.sign != null || a.denied || a.webRefused) return;
    final String sign;
    try {
      sign = await a.webSignature();
    } catch (e) {
      // Se volverá a mirar al abrir Buzón, y en Ajustes se puede pedir o escribir.
      if (e == webDenied) a.webRefused = true;
      return;
    }
    // Se puede haber escrito otra mientras tanto.
    if (!mounted || a.sign != null || !accounts.contains(a)) return;
    setState(() => a.sign = sign);
    await rememberSign(a);
  }

  Future<void> rememberSign(Account a) =>
      remember(a, signKey(a), jsonEncode({'on': a.signs, 'text': a.sign}));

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

  // Las sugerencias son las mismas en todas las cuentas.
  Future<void> setRecent(bool on) async {
    await Future.wait([for (final a in accounts) a.loaded]);
    if (!mounted) return;
    setState(() {
      for (final a in accounts) {
        a.suggestRecent = on;
      }
    });
    for (final a in [...accounts]) {
      await remember(a, prefKey(a), on ? 'on' : 'off');
    }
  }

  // Claro, oscuro o como el sistema. Es de este equipo, no de una cuenta.
  void setMode(ThemeMode mode) {
    themeMode.value = mode;
    if (!accounts.any((a) => a.remembered)) return;
    store.write(key: modeKey, value: mode.name).ignore();
  }

  // Quien usa Buzón dice si el equipo es suyo. La marca es de este equipo: no viaja a
  // los demás.
  Future<void> setMine(bool mine) async {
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
    if (mine) {
      setMode(themeMode.value);
    } else {
      store.delete(key: modeKey).ignore();
      // Solo se abriría para pedir la contraseña.
      openAtLogin(false).ignore();
    }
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
    if (a.sign != null) await rememberSign(a);
    if (a.synced case final t?) {
      await remember(a, bookKey(a), jsonEncode(a.book));
      await remember(a, syncKey(a), t.toIso8601String());
    }
  }

  Future<void> unkeep(Account a) =>
      Future.wait([a.unsave(), ...forgetSettings(a)]);

  // Su agenda y sus ajustes, que llevan su usuario.
  List<Future<void>> forgetSettings(Account a) => [
    for (final key in [
      bookKey(a),
      syncKey(a),
      nameKey(a),
      prefKey(a),
      signKey(a),
    ])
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
      showIfDenied(a).ignore();
    }
    loading.remove(box);
    if (!mounted) return;
    regather().ignore();
    recent?.cancel();
    recent = Timer(const Duration(seconds: 30), () {});
    setState(() {});
  }

  // «Sin leer» y «Marcados» juntan varias carpetas: se rehacen cuando cambia alguna. Lo que
  // se acaba de leer no se va de la lista hasta cambiar a otra.
  Future<void> regather({bool keep = true}) async {
    if (place != Place.unread && place != Place.flagged) return;
    final flagged = place == Place.flagged;
    await Future.wait([
      for (final a in seen)
        a.gather(flagged: flagged, keep: keep).catchError((_) {}),
    ]);
    if (mounted) setState(() {});
  }

  // Los envíos programados los guarda la web. Se piden al entrar, al abrirlos y, si no, cada
  // media hora. Con la contraseña rechazada, solo cuando se piden.
  Future<void> loadDue(Account a, {bool asked = false}) async {
    if (!mounted || !accounts.contains(a)) return;
    final last = a.plannedAt;
    if (!asked &&
        (a.denied ||
            a.webRefused ||
            last != null &&
                DateTime.now().difference(last) <
                    const Duration(minutes: 30))) {
      return;
    }
    if (!fetching.add(a)) {
      // La lista que está llegando puede ser de antes del cambio.
      if (asked) dueAgain.add(a);
      return;
    }
    setState(() {});
    try {
      await a.loadPlanned();
      a.webRefused = false;
      dueErrors.remove(a);
    } catch (e) {
      a.webRefused = e == webDenied;
      dueErrors[a] = failure(e);
    }
    fetching.remove(a);
    if (mounted) setState(() {});
    if (dueAgain.remove(a)) await loadDue(a, asked: true);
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
      loadDue(a).ignore();
      if (!a.denied) weigh(a);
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

  // Cuánto sitio queda en el buzón.
  void weigh(Account a) => a.weigh().then((_) {
    if (mounted) setState(() {});
  });

  // Las carpetas y Enviados, que hace falta para las sugerencias al redactar.
  Future<void> loadRest(Account a, {bool asked = false}) async {
    try {
      await a.loadFolders(asked: asked);
    } catch (e) {
      final error = failure(e);
      a.denied = error.contains(deniedText);
      if (mounted) toast(context, about(a, 'Carpetas · $error'));
      showIfDenied(a).ignore();
    }
    if (!mounted || a.denied) return;
    setState(() {});
    weigh(a);
    final sent = a.sentFolder;
    if (sent != null && !visible(a, sent)) await load(a, sent);
  }

  // Todas las cuentas a la vez: una lenta o caída no hace esperar a las demás.
  Future<void> refresh() => Future.wait([
    for (final (a, f) in boxes)
      if (!a.demo) update(a, f),
    if (place == Place.scheduled)
      for (final a in seen) loadDue(a, asked: true),
  ]);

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
        animationStyle: Pace.box,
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
        setState(() => a.book = snapshot);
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
  // mensaje. Las demás se pueden elegir en el redactor. Con `group`, `to` es toda su gente.
  Future<void> compose({
    Account? from,
    List<Person> to = const [],
    List<Person> cc = const [],
    String group = '',
    String subject = '',
    String thread = '',
    List<Attachment> files = const [],
    (String, int)? reply,
    (OpenDraft, Note?)? draft,
    String title = 'Mensaje nuevo',
    Original? original,
    DateTime? at,
  }) async {
    if (!await putAway()) return;
    // El aviso para deshacer el envío anterior no se vería mientras se escribe.
    commitSend();
    await Future.wait([for (final a in accounts) a.loaded]);
    if (!mounted || editor != null) return;
    final first = from ?? shown ?? accounts.first;
    setState(() {
      if (place == Place.settings) place = Place.folder;
      chosen.clear();
      writing = GlobalKey();
      editor = Compose(
        key: writing,
        [first, ...accounts.where((a) => a != first)],
        title: title,
        to: to,
        group: group,
        cc: cc,
        subject: subject,
        thread: thread,
        files: files,
        reply: reply,
        draft: draft,
        original: original,
        at: at,
        done: written,
      );
    });
  }

  // Guarda y cierra lo que se esté escribiendo, para poder enseñar otra cosa. Dice si se ha
  // cerrado: si no se puede guardar, quizá se quiera seguir.
  Future<bool> putAway() async {
    if (editor == null) return true;
    await writing.currentState?.leave();
    return mounted && editor == null;
  }

  void written(Ending end) {
    if (!mounted) return;
    setState(() {
      editor = null;
      // El que se cierra tarda un momento en irse: ya no es el que se está escribiendo.
      writing = GlobalKey();
    });
    if (end.planned) loadDue(end.a, asked: true).ignore();
    if (end.sent case final id?) {
      sending(end.a, id, end.status);
    } else if (end.status.isNotEmpty) {
      toast(
        context,
        end.planned ? about(end.a, end.status) : end.status,
        action: end.planned && place != Place.scheduled
            ? SnackBarAction(
                label: 'Ver',
                onPressed: () => go(shown, current, Place.scheduled),
              )
            : null,
      );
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
      await a.readOutbox().catchError((_) {});
      if (!mounted) return;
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

  // Un borrador no se lee: se sigue escribiendo.
  Future<void> resume(Account a, Note n) async {
    if (resuming || !await putAway()) return;
    // Al guardar lo que se escribía puede haber cambiado de número.
    if (!mounted || !a.notes(n.folder).any(n.same)) return;
    setState(() => resuming = true);
    try {
      final draft = await a.openDraft(n);
      if (!mounted) return;
      setState(() => resuming = false);
      await compose(from: a, draft: (draft, n), title: 'Borrador');
    } catch (e) {
      if (!mounted) return;
      setState(() => resuming = false);
      toast(context, failure(e));
    }
  }

  Future<Content> open(Account a, Note n) {
    final key = opening, body = a.read(n);
    // Actualiza lo que está sin leer. Si falla, el error ya sale en el mensaje.
    body.then((_) {
      if (selected != null && n.same(selected!.n)) ready = key;
      if (mounted) setState(() {});
    }, onError: (_) {});
    return body;
  }

  void move(Account a, Note n, Folder to) => moveAll([
    (a: a, notes: [n], to: to),
  ]);

  // El servidor no se toca hasta que pasa el tiempo de deshacer. Así, deshacer no
  // depende de encontrar después el mensaje en la otra carpeta.
  // `left`: los que se quedan donde están, y por qué.
  void moveAll(List<Shift> all, {List<Mail> left = const [], String why = ''}) {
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
      pointed = null;
      chosen
        ..clear()
        ..addAll(left.map(keyOf));
      moving = all;
    });
    undoTimer = Timer(const Duration(seconds: 6), commitMove);
    final to = all.first.to;
    final (what, ending) = gone.length == 1
        ? ('Mensaje', '')
        : ('${gone.length} mensajes', 's');
    final done = switch (to.kind) {
      FolderKind.archive => '$what archivado$ending.',
      FolderKind.trash => '$what movido$ending a la papelera.',
      _ => '$what movido$ending a ${to.label}.',
    };
    toast(
      context,
      left.isEmpty ? done : '$done $why',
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

  // Lo recibido que ya no está en la entrada se puede devolver a ella.
  Folder? inboxFor(Account a, Note n) =>
      n.outgoing || n.folder.kind == FolderKind.inbox ? null : a.inbox;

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

  // Las carpetas adonde pueden ir todos: con mensajes de varias cuentas, las que tienen todas.
  List<Folder> placesFor(List<Mail> all) => [
    if (all.isNotEmpty)
      for (final f in all.first.a.folders)
        if (all.every((m) => sameFolder(m.a, f) != null) &&
            all.any((m) => placeOf(m, f) != null))
          f,
  ];

  // Lleva cada mensaje a esa carpeta de su cuenta. Si la suya no la tiene, se queda donde
  // está, sigue marcado y se dice por qué.
  void moveTo(List<Mail> all, Folder to) {
    final left = [
      for (final m in all)
        if (sameFolder(m.a, to) == null) m,
    ];
    final able = shifts(all, (a, n) => placeOf((a: a, n: n), to));
    if (left.isEmpty) return moveAll(able);
    String named(Iterable<Account> some) =>
        some.map((a) => a.label).join(' y ');
    final owners = named(accounts.where((a) => sameFolder(a, to) != null));
    if (able.isEmpty) {
      final one = left.length == 1;
      toast(
        context,
        '${one ? 'No se ha movido' : 'No se han movido'}: «${to.label}» es de la cuenta $owners, y ${one ? 'este mensaje' : 'los mensajes'}, de ${named({for (final m in left) m.a})}.',
      );
      return;
    }
    final stay = left.length > 1
        ? 'Los otros ${left.length} se quedan'
        : all.length == 2
        ? 'El otro se queda'
        : 'El que falta se queda';
    moveAll(
      able,
      left: left,
      why: '$stay: esa carpeta es de la cuenta $owners.',
    );
  }

  Future<void> askPlace(List<Mail> all) async {
    final to = await showDialog<Folder>(
      context: context,
      animationStyle: Pace.box,
      builder: (ctx) => SimpleDialog(
        title: const Text('Mover a'),
        children: [
          for (final f in placesFor(all))
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Ico(folderIcons[f.kind]!, size: 20),
              title: Text(f.label),
              onTap: () => Navigator.pop(ctx, f),
            ),
        ],
      ),
    );
    if (to != null && mounted) moveTo(all, to);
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
    if (touch ||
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
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f1) return showShortcuts;
    if (key == LogicalKeyboardKey.f5) {
      if (sought != null) return searching ? null : searchAll;
      return loading.containsValue(true) ? null : refresh;
    }
    if (control && key == LogicalKeyboardKey.keyN) return compose;
    // Mientras se escribe, lo demás es del mensaje.
    if (editor != null) return null;
    if (key == LogicalKeyboardKey.escape) return escape;
    if (control) {
      return switch (key) {
        LogicalKeyboardKey.keyF => seek,
        LogicalKeyboardKey.keyA when inMail && !reading => () => setState(
          () => chosen.addAll(showing.map(keyOf)),
        ),
        _ => null,
      };
    }
    if (typing) return null;
    if (event.character == '?') return showShortcuts;
    if (event.character == '/') return seek;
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
      LogicalKeyboardKey.keyU when all.any((m) => !m.n.outgoing) =>
        () => markAll(all, seen: false),
      _ => null,
    };
  }

  // Quita lo último que se haya hecho: la selección, la búsqueda o lo abierto.
  void escape() {
    if (MenuButton.close()) return;
    if (menu.isOpen) return menu.close();
    if (chosen.isNotEmpty) return setState(chosen.clear);
    if (book.currentState?.forget() ?? false) return;
    setState(() => seeking ? forgetSearch() : unpick());
  }

  void unpick() {
    selected = null;
    due = held = null;
    card = null;
  }

  // Lo que hace «Atrás» en el móvil. Es nulo si no queda nada que cerrar en Buzón.
  VoidCallback? get backwards {
    if (editor != null) return () => writing.currentState?.leave();
    if (chosen.isNotEmpty) return () => setState(chosen.clear);
    if (picked && narrow(context)) return () => setState(unpick);
    if (seeking) return () => setState(forgetSearch);
    if (place == Place.settings || place == Place.contacts) return leave;
    if (narrow(context) &&
        (place != Place.folder || current.kind != FolderKind.inbox)) {
      return () => go(shown, inboxFolder);
    }
    return null;
  }

  // Vuelve de los ajustes o de los contactos a lo que había.
  void leave() => go(shown, current, before);

  // Abre el mensaje de al lado en la lista. Si el abierto ya no está, el que quedó en su sitio.
  void step(int by) {
    if (showing.isEmpty || narrow(context)) return;
    final at = selected == null
        ? -1
        : showing.indexWhere((m) => keyOf(m) == keyOf(selected!));
    final to = (at < 0 ? spot : at + by).clamp(0, showing.length - 1);
    if (to == at || showing[to].n.folder.kind == FolderKind.drafts) return;
    if (chosen.isNotEmpty) setState(chosen.clear);
    pick(showing[to], byKey: true);
  }

  void showShortcuts() {
    showDialog<void>(
      context: context,
      animationStyle: Pace.box,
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
              ('Botón derecho', 'Ver todo lo que se puede hacer'),
              ('U', 'Marcar como leído o no leído'),
              ('↑ ↓', 'Mensaje anterior o siguiente'),
              ('Ctrl+clic', 'Seleccionar varios'),
              ('Mayús+clic', 'Seleccionar hasta ese'),
              ('Ctrl+A', 'Seleccionar todos'),
              ('Esc', 'Quitar la selección o la búsqueda'),
              ('Ctrl+F', 'Buscar'),
              ('Intro', 'Al buscar: mirar en todo el correo'),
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
                        style: const TextStyle(fontWeight: FontWeight.w600),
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

  void tap(Mail m) {
    final keys = HardwareKeyboard.instance;
    final add = keys.isControlPressed || keys.isMetaPressed;
    if (keys.isShiftPressed || add) {
      // El que está abierto al lado ya cuenta como marcado.
      if (selected case final open?
          when chosen.isEmpty && keyOf(open) != keyOf(m)) {
        chosen.add(anchor = keyOf(open));
      }
      return choose(m, range: keys.isShiftPressed);
    }
    if (touch && chosen.isNotEmpty) return choose(m);
    if (chosen.isNotEmpty) setState(chosen.clear);
    pick(m);
  }

  Map<Account, List<Note>> byAccount(List<Mail> all) {
    final parts = <Account, List<Note>>{};
    for (final (:a, :n) in all) {
      parts.putIfAbsent(a, () => []).add(n);
    }
    return parts;
  }

  bool isOpen(Mail m) => selected != null && keyOf(m) == keyOf(selected!);

  Future<void> markAll(List<Mail> all, {required bool seen}) => alter(all, [
    for (final MapEntry(key: a, value: notes) in byAccount(all).entries)
      a.mark(notes, seen: seen),
    // Abierto volvería a contar como leído.
  ], close: !seen);

  Future<void> flagAll(List<Mail> all, {required bool on}) => alter(all, [
    for (final MapEntry(key: a, value: notes) in byAccount(all).entries)
      a.flag(notes, on: on),
  ]);

  // La lista cambia ya, sin esperar al servidor. Si falla, vuelve a como estaba.
  Future<void> alter(
    List<Mail> all,
    List<Future<void>> done, {
    bool close = false,
  }) async {
    setState(() {
      if (close && all.any(isOpen)) selected = null;
      chosen.clear();
    });
    try {
      await Future.wait(done);
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
    await regather();
    if (mounted) setState(() {});
  }

  // Eliminar del todo no se puede deshacer: se pregunta siempre.
  Future<void> eraseAll(List<Mail> all) async {
    final many = all.length > 1;
    if (!await confirm(
          context,
          many
              ? '¿Eliminar ${all.length} mensajes?'
              : '¿Eliminar este mensaje?',
          '${many ? 'Se eliminarán' : '«${all.single.n.title}» se eliminará'} del todo, también en la web. No se puede deshacer.',
          'Eliminar',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      if (all.any(isOpen)) selected = null;
      chosen.clear();
    });
    for (final MapEntry(key: a, value: notes) in byAccount(all).entries) {
      await erasing(
        a,
        notes,
        () => a.erase(notes),
        many ? '${notes.length} mensajes eliminados.' : 'Mensaje eliminado.',
      );
    }
  }

  // Lo que se puede hacer con unos mensajes, en grupos: contestar, marcarlos y llevarlos a
  // otro sitio. `short`: sin lo que ya tiene su botón al lado.
  List<List<Act>> deeds(
    List<Mail> all, {
    bool answers = true,
    bool short = false,
  }) {
    if (all.isEmpty) return const [];
    final t = Tones.of(context);
    final one = all.length == 1 ? all.single : null;
    bool every(FolderKind k) => all.every((m) => m.n.folder.kind == k);
    // Las teclas actúan sobre lo marcado o lo abierto, y en el móvil no hay.
    String key(String k) => touch ? '' : k;
    if (every(FolderKind.drafts)) {
      return [
        [
          if (one != null && answers)
            Act(Glyph.drafts, 'Seguir escribiendo', () => pick(one)),
          if (!short)
            Act(
              Glyph.trash,
              'Descartar',
              () => moveAll(shifts(all, trashFor)),
              hint: key('Supr'),
              color: t.red,
            ),
        ],
      ];
    }
    final trash = every(FolderKind.trash), junk = every(FolderKind.junk);
    final target = one == null ? null : targetOf(one.n);
    final archive = trash || junk ? const <Shift>[] : shifts(all, archiveFor);
    final home = shifts(all, inboxFor);
    final bin = shifts(all, trashFor);
    final fresh = all.any((m) => !m.n.seen);
    final flagged = all.every((m) => m.n.flagged);
    final places = placesFor(all);
    final plural = one == null ? 's' : '';
    return [
      if (one != null && answers && !trash && !junk)
        [
          if (target != null)
            Act(
              Glyph.reply,
              'Responder',
              () => reply(one, all: false),
              hint: key('R'),
            ),
          if (target != null && manyIn(one, target))
            Act(
              Glyph.replyAll,
              'Responder a todos',
              () => reply(one, all: true),
              hint: key('Mayús+R'),
            ),
          Act(Glyph.forward, 'Reenviar', () => forward(one), hint: key('F')),
        ],
      if (!trash && !junk)
        [
          if (fresh)
            Act(
              Glyph.read,
              'Marcar como leído$plural',
              () => markAll(all, seen: true),
              hint: key('U'),
            )
          else if (all.any((m) => !m.n.outgoing))
            Act(
              Glyph.unread,
              'Marcar como no leído$plural',
              () => markAll(all, seen: false),
              hint: key('U'),
            ),
          flagged
              ? Act(
                  Glyph.unflag,
                  'Quitar la bandera',
                  () => flagAll(all, on: false),
                )
              : Act(
                  Glyph.flag,
                  'Marcar con bandera',
                  () => flagAll(all, on: true),
                ),
        ],
      [
        if ((trash || junk || archive.isEmpty) && home.isNotEmpty)
          Act(Glyph.inbox, 'Devolver a Entrada', () => moveAll(home)),
        if (places.isNotEmpty)
          touch
              ? Act(Glyph.move, 'Mover a…', () => askPlace(all))
              : Act(Glyph.move, 'Mover a', null, more: placeActs(all)),
        if (archive.isNotEmpty && !short)
          Act(
            Glyph.archive,
            'Archivar',
            () => moveAll(archive),
            hint: key('A'),
            color: t.green,
          ),
        if (!short)
          trash
              ? Act(
                  Glyph.erase,
                  'Eliminar del todo',
                  () => eraseAll(all),
                  hint: key('Supr'),
                  color: t.red,
                )
              : Act(
                  Glyph.trash,
                  'Papelera',
                  () => moveAll(bin),
                  hint: key('Supr'),
                  color: t.red,
                ),
      ],
    ];
  }

  List<Act> placeActs(List<Mail> all) => [
    for (final f in placesFor(all))
      Act(folderIcons[f.kind]!, f.label, () => moveTo(all, f)),
  ];

  // Archivar y la papelera, que en cada carpeta son otra cosa.
  List<Widget> outs(List<Mail> all) {
    final t = Tones.of(context);
    final trash = all.every((m) => m.n.folder.kind == FolderKind.trash);
    final archive = shifts(all, archiveFor), home = shifts(all, inboxFor);
    return [
      if (!trash && archive.isNotEmpty)
        RoundButton.of(
          context,
          Glyph.archive,
          'Archivar',
          () => moveAll(archive),
          color: t.green,
        )
      else
        RoundButton.of(
          context,
          Glyph.inbox,
          'Devolver a Entrada',
          home.isEmpty ? null : () => moveAll(home),
        ),
      if (trash)
        RoundButton.of(
          context,
          Glyph.erase,
          'Eliminar del todo',
          () => eraseAll(all),
          color: t.red,
        )
      else
        RoundButton.of(
          context,
          Glyph.trash,
          'Mover a la papelera',
          () => moveAll(shifts(all, trashFor)),
          color: t.red,
        ),
    ];
  }

  Future<void> emptyTrash(List<(Account, Folder)> all) async {
    // Lo que se acaba de sacar de la papelera tiene que haber salido antes de vaciarla. Si
    // no ha podido, ya se ha dicho y no se sigue.
    final gone = [...?moving?.expand((s) => s.notes)];
    commitMove();
    await working;
    if (!mounted ||
        all.any((b) => b.$1.notes(b.$2).any((n) => gone.any(n.same))) ||
        !await confirm(
          context,
          '¿Vaciar la papelera?',
          'Se eliminarán del todo los mensajes de la papelera${!several
              ? ''
              : all.length > 1
              ? ' de todas las cuentas'
              : ' de ${all.single.$1.label}'}, también los antiguos que no salen en la lista. En la web también desaparecen y no se puede deshacer.',
          'Vaciar',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() => selected = null);
    for (final (a, f) in all) {
      await erasing(a, a.notes(f), () => a.emptyTrash(f), 'Papelera vacía.');
    }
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
    regather().ignore();
    weigh(a);
    setState(() {});
    toast(context, about(a, error ?? done));
  }

  // Cambia lo que hay delante. Lo que se esté escribiendo se guarda antes.
  Future<void> go(Account? a, Folder f, [Place to = Place.folder]) async {
    if (drawer.currentState?.isOpen ?? false) drawer.currentState!.close();
    if (await putAway()) change(a, f, to);
  }

  void change(Account? a, Folder f, [Place to = Place.folder]) {
    bool apart(Place p) => p == Place.settings || p == Place.contacts;
    setState(() {
      if (apart(to) && !apart(place)) before = place;
      shown = a;
      current = f;
      place = to;
      unpick();
      chosen.clear();
      stuck = false;
      forgetSearch();
    });
    if (to == Place.scheduled) {
      for (final a in seen) {
        loadDue(a, asked: true);
      }
    }
    regather(keep: false).ignore();
    if (demo) return;
    for (final (a, f) in boxes) {
      load(a, f, quiet: to != Place.folder);
    }
  }

  // Cambiar de cuenta no cambia de sitio, si en la otra también existe.
  void turnTo(Account? a) => go(
    a,
    a == null || sameFolder(a, current) != null ? current : inboxFolder,
    place == Place.settings || place == Place.contacts ? Place.folder : place,
  );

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
      shown = null;
      current = inboxFolder;
      place = Place.folder;
      unpick();
      chosen.clear();
      forgetSearch();
    });
    prepare(a, tint);
  }

  // Cerrar la sesión desde el menú. Con algo por enviar, pregunta.
  Future<void> signOut(Account a) async {
    commitSend();
    await working;
    if (!mounted ||
        a.waiting.isNotEmpty &&
            !await confirm(
              context,
              'Hay mensajes sin enviar',
              'Si cierras la sesión, se perderán.',
              'Cerrar sesión',
              danger: true,
            )) {
      return;
    }
    if (mounted) logout(a);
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
        if (!accounts.any((a) => a.remembered)) store.delete(key: modeKey),
      ]).catchError((_) {
        notify(
          messenger,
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
      unpick();
      if (shown == a || (joined && !several)) {
        shown = several ? null : accounts.first;
        current = inboxFolder;
      }
    });
  }

  Future<void> account(Account a) async {
    final choice = await showAccount(context, a);
    if (choice == null || !mounted) return;
    if (choice.leave) return signOut(a);
    final name = choice.name!.trim();
    setState(() => a.label = name.isEmpty ? a.user : name);
    await remember(a, nameKey(a), a.label);
  }

  void seek() {
    if (place == Place.contacts) return book.currentState?.seek();
    if (place == Place.settings) return;
    setState(() {
      if (narrow(context)) unpick();
      chosen.clear();
      seeking = true;
    });
    searchFocus.requestFocus();
  }

  // Cierra el buscador y olvida lo encontrado.
  void forgetSearch() {
    dropSearch();
    seeking = false;
    search.clear();
  }

  void dropSearch() {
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
    if (text.isEmpty || !inMail) return;
    setState(() {
      dropSearch();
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
    if (search.text.trim().isEmpty || place != Place.folder) return;
    await Future.wait([for (final (a, f) in boxes) a.showAll(f)]);
    if (mounted) setState(() {});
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

  // Abre un mensaje: al lado de la lista si cabe y, si no, encima.
  Future<void> pick(Mail mail, {bool byKey = false}) async {
    if (!await putAway()) return;
    anchor = keyOf(mail);
    if (mail.n.folder.kind == FolderKind.drafts) {
      return resume(mail.a, mail.n);
    }
    setState(() {
      unpick();
      selected = mail;
      stepping = byKey;
      spot = showing.indexWhere((m) => keyOf(m) == anchor);
      opening = GlobalKey();
    });
  }

  // Lo mismo, con otra cosa de la lista.
  Future<void> choosing(VoidCallback set) async {
    if (!await putAway()) return;
    setState(() {
      unpick();
      set();
    });
  }

  // Al actualizar llegan objetos nuevos del mismo mensaje: el abierto puede ser uno viejo.
  Mail live(Mail m) => (
    a: m.a,
    n:
        [
          m.a.notes(m.n.folder),
          ...m.a.gathered.values,
          m.a.hits,
        ].expand((all) => all).where(m.n.same).firstOrNull ??
        m.n,
  );

  void reply(Mail mail, {required bool all}) {
    final (:a, :n) = mail;
    final others = n.replyAll(a.email);
    compose(
      from: a,
      title: all ? 'Responder a todos' : 'Responder',
      to: all ? others.to : [n.replyTarget!],
      cc: all ? others.cc : const [],
      subject: n.subject.toLowerCase().startsWith('re:')
          ? n.subject
          : 'Re: ${n.subject}',
      thread: n.thread,
      reply: (n.folder.path, n.uid),
      original: (a: a, n: n, quote: ''),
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
        title: 'Reenviar',
        subject:
            RegExp(r'^(fwd?|rv):', caseSensitive: false).hasMatch(n.subject)
            ? n.subject
            : 'Fwd: ${n.subject}',
        original: (a: a, n: n, quote: '${n.forwarded}\n\n${content.text}'),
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
    }.any((p) => p.email.toLowerCase() != target.email.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final wide = !narrow(context);
    final room = MediaQuery.sizeOf(context).width >= _fixed;
    final fixed = room && !tucked;
    // Enseña las carpetas: en su sitio o, si no caben, encima.
    final opener = fixed
        ? null
        : RoundButton(
            Glyph.panel,
            'Carpetas',
            () => room
                ? setState(() => tucked = false)
                : drawer.currentState!.open(),
            size: wide ? 36 : 46,
            icon: wide ? 18 : 22,
          );
    final reading = detail(wide: wide);
    final list = Arrive(
      key: ValueKey(switch (place) {
        Place.settings || Place.contacts => place,
        _ => null,
      }),
      child: switch (place) {
        Place.settings => settings(wide ? opener : null, wide: wide),
        Place.contacts => contacts(wide ? opener : null, wide: wide),
        _ => mails(opener, wide: wide),
      },
    );
    final sidebar = Sidebar(
      accounts: accounts,
      shown: shown,
      place: place,
      current: current,
      mode: themeMode.value,
      hide: fixed ? () => setState(() => tucked = true) : null,
      onAccount: turnTo,
      onFolder: (f) => go(shown, f),
      onPlace: (p) => go(shown, current, p),
      onMode: (mode) => setState(() => setMode(mode)),
      accepts: (all, f) => all.any((m) => placeOf(m, f) != null),
      onDrop: moveTo,
    );
    // En el móvil, el lápiz solo va con las listas de correo.
    final pencil =
        editor == null &&
        place != Place.settings &&
        (wide || !picked && chosen.isEmpty && place != Place.contacts);
    final out = backwards;
    return PopScope(
      canPop: out == null,
      onPopInvokedWithResult: (done, _) {
        if (done || MenuButton.close()) return;
        if (drawer.currentState?.isOpen ?? false) {
          return drawer.currentState!.close();
        }
        backwards?.call();
      },
      child: SideDrawer(
        key: drawer,
        drawer: fixed ? null : sidebar,
        child: Scaffold(
          backgroundColor: t.paper,
          // Las barras del móvil no tapan nada, y detrás de cada una sigue el color de lo que
          // tiene al lado.
          body: ColoredBox(
            key: const ValueKey('franja'),
            color: wide
                ? t.paper
                : place == Place.settings || reading != null
                ? t.read
                : t.list,
            child: SafeArea(
              top: false,
              child: ColoredBox(
                color: t.paper,
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (fixed) SizedBox(width: side, child: sidebar),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (place == Place.settings)
                              list
                            else if (wide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    width: column,
                                    decoration: BoxDecoration(
                                      color: t.list,
                                      border: Border(
                                        right: BorderSide(color: t.line),
                                      ),
                                    ),
                                    child: list,
                                  ),
                                  Expanded(
                                    child: Layers(
                                      under: nothing(),
                                      top: reading,
                                      way: Way.fade,
                                    ),
                                  ),
                                ],
                              )
                            else
                              Layers(
                                under: list,
                                top: reading,
                                way: editor == null ? Way.side : Way.up,
                              ),
                            if (pencil)
                              Positioned(
                                right: wide ? 28 : 18,
                                bottom: wide ? 28 : 22,
                                child: Pencil(compose),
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
        ),
      ),
    );
  }

  // Adónde iría un mensaje al soltarlo en una carpeta del lateral, que puede ser la misma en
  // varias cuentas.
  Folder? placeOf(Mail m, Folder f) => switch (sameFolder(m.a, f)) {
    final to? when fits(m, m.a, to) => to,
    _ => null,
  };

  // La columna de la lectura cuando no hay nada elegido.
  Widget nothing() {
    final t = Tones.of(context);
    return ColoredBox(
      color: t.read,
      child: Center(
        child: Text(switch (place) {
          Place.scheduled => 'Selecciona un envío',
          Place.outbox => 'Selecciona un mensaje sin enviar',
          Place.contacts => 'Selecciona un contacto',
          Place.folder when current.kind == FolderKind.drafts =>
            'Elige un borrador para seguir escribiéndolo',
          _ => 'Selecciona un mensaje',
        }, style: TextStyle(color: t.soft)),
      ),
    );
  }

  Future<void> signing(Account a) async {
    final choice = await showSignature(context, a);
    if (choice == null || !mounted) return;
    setState(() {
      a.sign = choice.text.trim();
      a.signs = choice.on;
    });
    await rememberSign(a);
  }

  Widget settings(Widget? first, {required bool wide}) => SettingsPage(
    accounts: accounts,
    onAccount: account,
    onSign: signing,
    // La demo solo trae dos cuentas.
    onAdd: !demo || !several ? addAccount : null,
    mine: demo || alwaysShared ? null : accounts.every((a) => a.remembered),
    onMine: setMine,
    notices: notices,
    detail: noticeDetail,
    onNotices: setNotices,
    onDetail: setDetail,
    recent: accounts.first.suggestRecent,
    onRecent: setRecent,
    onShortcuts: showShortcuts,
    back: wide ? null : leave,
    first: first,
  );

  // La libreta es la misma en todas las cuentas: vale la primera que la tenga.
  Account get booked =>
      shown ??
      accounts.where((a) => a.book.isNotEmpty).firstOrNull ??
      accounts.first;

  Widget contacts(Widget? first, {required bool wide}) => ContactsList(
    key: book,
    account: booked,
    syncing: syncing,
    onSync: () => syncBooks(asked: booked),
    onFile: demo || importing ? null : () => readExport(booked),
    chosen: card,
    onPick: (c) => choosing(() => card = c),
    back: wide ? null : leave,
    first: first,
  );

  // Lo que ocupa la tercera columna o, en el móvil, toda la pantalla.
  Widget? detail({required bool wide}) {
    if (editor != null) return editor;
    final back = wide ? null : () => setState(unpick);
    if (selected != null) return reader(selected!, back);
    if (due case (final a, final id)?) {
      if (a.planned.where((m) => m.id == id).firstOrNull case final m?) {
        return KeyedSubtree(key: ValueKey(due), child: dueTicket(a, m, back));
      }
    }
    if (held case (final a, final id)?) {
      if (a.waiting.where((m) => m.id == id).firstOrNull case final m?) {
        return KeyedSubtree(key: ValueKey(held), child: heldTicket(a, m, back));
      }
    }
    if (card case final c?) {
      return ContactCard(
        c,
        key: ValueKey(c),
        groups: groupsOf(booked.book),
        go: (c) => setState(() => card = c),
        write: (c) => compose(to: c.people, group: c.group ? c.name : ''),
        back: back,
      );
    }
    return null;
  }

  Widget reader(Mail opened, VoidCallback? back) {
    final t = Tones.of(context);
    final mail = live(opened);
    final n = mail.n;
    final target = targetOf(n);
    final wide = back == null;
    RoundButton button(
      Glyph glyph,
      String tip,
      VoidCallback? act, {
      Color? color,
      bool on = false,
    }) => RoundButton.of(context, glyph, tip, act, color: color, on: on);
    final rule = Container(
      width: 1,
      height: 20,
      margin: EdgeInsets.symmetric(horizontal: wide ? 7 : 3),
      color: t.edge,
    );
    return Reader(
      opened,
      key: opening,
      read: (n) => open(opened.a, n),
      back: this.back,
      tagged: joined,
      // Siempre los mismos botones y en el mismo sitio: los que no valen se apagan.
      bar: [
        if (!wide) ...[button(Glyph.back, 'Volver', back), const Spacer()],
        button(
          Glyph.reply,
          'Responder',
          target == null ? null : () => reply(mail, all: false),
        ),
        button(
          Glyph.replyAll,
          'Responder a todos',
          target == null || !manyIn(mail, target)
              ? null
              : () => reply(mail, all: true),
        ),
        button(Glyph.forward, 'Reenviar', () => forward(mail)),
        rule,
        ...outs([mail]),
        if (wide) ...[
          MenuButton(
            width: 226,
            blocks: () => [
              placeActs([mail]),
            ],
            builder: (open, press) =>
                button(Glyph.move, 'Mover a…', press, on: open),
          ),
          button(
            Glyph.unread,
            'Marcar como no leído',
            // Hasta que no se ha leído no hay nada que deshacer.
            n.outgoing || ready != opening
                ? null
                : () => markAll([mail], seen: false),
          ),
          n.flagged
              ? button(
                  Glyph.unflag,
                  'Quitar la bandera',
                  () => flagAll([mail], on: false),
                  color: t.red,
                )
              : button(
                  Glyph.flag,
                  'Marcar con bandera',
                  () => flagAll([mail], on: true),
                ),
        ] else
          MenuButton(
            right: true,
            blocks: () => deeds([mail], answers: false, short: true),
            builder: (open, press) =>
                button(Glyph.more, 'Más acciones', press, on: open),
          ),
      ],
      menu: (m) => deeds([m]),
      write: (p) => compose(from: opened.a, to: [p]),
      free: wide ? 74 : 0,
    );
  }

  Widget dueTicket(Account a, Scheduled m, VoidCallback? back) {
    final wrong = m.problem.isNotEmpty;
    final at = m.at;
    return Ticket(
      title: 'Envío programado',
      glyph: Glyph.clock,
      headline: wrong
          ? 'No ha podido salir'
          : at == null
          ? 'Sale el ${m.time}'
          : 'Sale ${momentName(at, widget.now())}',
      detail: at == null ? '' : weekDay(at),
      account: a,
      to: peopleOf(a, m),
      subject: m.subject,
      note: wrong
          ? '${m.problem} Puedes cambiarlo o cancelarlo: si lo cancelas, vuelve a Borradores.'
          : 'Lo envía EducaMadrid a su hora, aunque Buzón esté cerrado o el equipo, apagado. Si lo cancelas, vuelve a Borradores.',
      wrong: wrong,
      busy: resuming,
      back: back,
      actions: [
        Pill('Editar', resuming ? null : () => editDue(a, m)),
        Pill(
          'Cancelar el envío',
          look: Look.danger,
          resuming ? null : () => cancelDue(a, m),
        ),
      ],
    );
  }

  List<Person> peopleOf(Account a, Scheduled m) => m.emails.isEmpty
      ? [Person(m.to, m.to, '')]
      : [for (final e in m.emails) a.person(e)];

  Future<void> cancelDue(Account a, Scheduled m) async {
    if (!await confirm(
          context,
          '¿Cancelar el envío?',
          '«${titled(m.subject)}» no se enviará. Vuelve a Borradores.',
          'Cancelar el envío',
          no: 'Dejarlo programado',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    await withDue(a, () async {
      await a.unschedule(m.id);
      if (mounted) {
        due = null;
        toast(context, about(a, 'Envío cancelado. Lo tienes en Borradores.'));
      }
    });
    if (a.folderFor(FolderKind.drafts) case final f? when !a.demo && mounted) {
      load(a, f, quiet: true);
    }
  }

  // La web lo quita de los programados al abrirlo: mientras se cambia no lo está.
  Future<void> editDue(Account a, Scheduled m) async {
    final soon = DateTime.now().add(const Duration(minutes: 5));
    await withDue(a, () async {
      final draft = await a.openScheduled(m.id);
      if (!mounted) return;
      due = null;
      await compose(
        from: a,
        draft: draft,
        title: 'Editar el envío',
        // Si no pudo salir, su hora ya ha pasado.
        at: switch (m.at) {
          final at? when at.isAfter(soon) => at,
          _ => soon,
        },
      );
    });
  }

  Future<void> withDue(Account a, Future<void> Function() work) async {
    setState(() => resuming = true);
    try {
      await work();
    } catch (e) {
      if (mounted) toast(context, about(a, failure(e)));
    }
    if (!mounted) return;
    setState(() => resuming = false);
    await loadDue(a, asked: true);
  }

  Widget heldTicket(Account a, Outgoing m, VoidCallback? back) {
    final waits = m.state == SendState.waiting;
    final busy = resuming || delivering.contains(m.id);
    final written = DateTime.fromMillisecondsSinceEpoch(m.time * 1000);
    return Ticket(
      title: 'Sin enviar',
      glyph: Glyph.offline,
      headline: switch (m.state) {
        SendState.waiting || SendState.sending => 'Esperando a la conexión',
        SendState.unsure => 'Puede que haya salido',
        _ => 'No se ha podido enviar',
      },
      detail: 'Escrito ${when(written)}',
      account: a,
      to: a.people(m.people, ''),
      subject: m.subject,
      note: waits
          ? 'Saldrá solo en cuanto vuelva la red, sin que hagas nada.'
          : m.note,
      wrong: !waits,
      busy: busy,
      back: back,
      actions: [
        Pill('Editar', busy ? null : () => editHeld(a, m)),
        if (!waits)
          Pill(
            'Enviar otra vez',
            look: Look.soft,
            busy ? null : () => sendAgain(a, m),
          ),
        Pill('Descartar', look: Look.danger, busy ? null : () => discard(a, m)),
      ],
    );
  }

  void editHeld(Account a, Outgoing m) {
    setState(() => held = null);
    rewrite(a, m.id);
  }

  Future<void> sendAgain(Account a, Outgoing m) async {
    // Si puede que ya saliera, repetirlo es decisión de quien lo escribió.
    if (m.state == SendState.unsure &&
        !await confirm(
          context,
          '¿Enviarlo otra vez?',
          'Mira antes si está en Enviados: puede que ya haya llegado y lo reciban dos veces.',
          'Enviar otra vez',
        )) {
      return;
    }
    if (mounted) await deliver(a, m.id, asked: true);
  }

  Future<void> discard(Account a, Outgoing m) async {
    if (!await confirm(
          context,
          '¿Descartar este mensaje?',
          '«${titled(m.subject)}» no se enviará. Irá a la papelera.',
          'Descartar',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() => resuming = true);
    try {
      final open = await a.unpost(m.id);
      try {
        // En la papelera se puede recuperar. Si no se puede, vuelve a la salida.
        await a.saveDraft(open.draft, m.id, asked: true);
        await a.dropDraft(m.id, trash: true);
      } catch (_) {
        await a.post(open.draft, m.id);
        rethrow;
      }
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
    await a.readOutbox().catchError((_) {});
    if (mounted) setState(() => resuming = false);
  }

  // La lista de lo que haya delante, con su título o el buscador.
  Widget mails(Widget? opener, {required bool wide}) {
    final t = Tones.of(context);
    final rows = switch (place) {
      Place.scheduled => dueRows(wide: wide),
      Place.outbox => heldRows(wide: wide),
      _ => mailRows(wide: wide),
    };
    final marked = [
      for (final m in showing)
        if (chosen.contains(keyOf(m))) m,
    ];
    final body = Arrive(
      // Cada lista empieza por arriba.
      key: ValueKey((shown, place, current.path, sought)),
      child: ListView.separated(
        physics: touch ? const AlwaysScrollableScrollPhysics() : null,
        padding: EdgeInsets.fromLTRB(wide ? 12 : 10, 1, wide ? 12 : 10, 92),
        itemCount: rows.length,
        separatorBuilder: (_, _) => SizedBox(height: roomy(context) ? 7 : 6),
        itemBuilder: (_, i) => rows[i](),
      ),
    );
    final empty = rows.isNotEmpty
        ? null
        : busy
        ? 'Actualizando…'
        : switch (place) {
            Place.scheduled => 'No hay envíos programados.',
            Place.outbox => 'No queda nada por enviar.',
            Place.unread => 'No hay nada sin leer.',
            Place.flagged => 'No hay mensajes con bandera.',
            _ => 'Sin mensajes en la lista',
          };
    final alert = place == Place.outbox || seeking ? null : strip(wide: wide);
    return ColoredBox(
      color: t.list,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          marked.isEmpty ? heading(opener) : chosenBar(marked),
          Expanded(
            child: Busy(
              on: busy,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  touch
                      ? RefreshIndicator(onRefresh: refresh, child: body)
                      : body,
                  // Aparte de la lista: si la envolviera, pulsar en ella contaría como
                  // pulsar en el menú y no lo cerraría.
                  MenuAnchor(
                    key: listing,
                    controller: menu,
                    // Pulsar fuera solo lo cierra: no abre lo que haya debajo.
                    consumeOutsideTap: true,
                    menuChildren: menuRows(context, switch (pointed) {
                      null => const [],
                      final m when chosen.contains(keyOf(m)) => deeds(marked),
                      final m => deeds([live(m)]),
                    }),
                    onClose: () =>
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && !menu.isOpen && pointed != null) {
                            setState(() => pointed = null);
                          }
                        }),
                    child: const IgnorePointer(child: SizedBox.expand()),
                  ),
                  if (empty != null)
                    IgnorePointer(
                      child: Center(
                        child: Text(empty, style: TextStyle(color: t.soft)),
                      ),
                    ),
                  ?alert,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String get placeName => switch (place) {
    Place.unread => 'Sin leer',
    Place.flagged => 'Marcados',
    Place.scheduled => 'Programados',
    Place.outbox => 'Bandeja de salida',
    _ => current.label,
  };

  Widget heading(Widget? opener) {
    final trash = [
      if (place == Place.folder && current.kind == FolderKind.trash)
        for (final (a, f) in boxes)
          if (a.notes(f).isNotEmpty) (a, f),
    ];
    return Header(
      placeName,
      sub: !several
          ? ''
          : joined
          ? 'todas las cuentas'
          : shown!.label,
      first: opener,
      middle: !seeking
          ? null
          : Padding(
              padding: EdgeInsets.symmetric(horizontal: opener == null ? 0 : 4),
              child: SearchBox(
                controller: search,
                focus: searchFocus,
                hint: inMail ? 'Buscar en el correo' : 'Buscar en la lista',
                onChanged: (_) {
                  setState(dropSearch);
                  filterAll();
                },
                onSubmitted: searchAll,
                onClose: () => setState(forgetSearch),
              ),
            ),
      end: [
        if (demo && !seeking && place == Place.folder)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              'Demo',
              style: TextStyle(fontSize: 13, color: Tones.of(context).soft),
            ),
          ),
        if (trash.isNotEmpty && !seeking)
          SmallLink('Vaciar', () => emptyTrash(trash)),
        if (!seeking) RoundButton.of(context, Glyph.search, 'Buscar', seek),
        if (several && narrow(context)) accountButton(),
      ],
    );
  }

  // En el móvil se cambia de cuenta con un toque, sin abrir las carpetas.
  Widget accountButton() => MenuButton(
    right: true,
    width: 250,
    blocks: () => [
      [
        Act(
          Glyph.all,
          'Todas',
          () => turnTo(null),
          on: joined ? true : null,
          face: const Disc(Glyph.all, size: 28),
        ),
        for (final a in accounts)
          Act(
            Glyph.people,
            a.label,
            () => turnTo(a),
            on: a == shown ? true : null,
            face: Avatar.account(a, size: 28),
          ),
      ],
    ],
    builder: (_, press) => IconButton(
      tooltip: 'Cambiar de cuenta',
      onPressed: press,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(46),
        padding: EdgeInsets.zero,
      ),
      icon: joined
          ? const Disc(Glyph.all, size: 32)
          : Avatar.account(shown!, size: 32),
    ),
  );

  // Ocupa el sitio del título mientras hay mensajes marcados.
  Widget chosenBar(List<Mail> all) => Header(
    all.length == 1 ? '1 seleccionado' : '${all.length} seleccionados',
    size: roomy(context) ? 18 : 15,
    first: RoundButton(
      Glyph.close,
      'Quitar la selección',
      () => setState(chosen.clear),
      size: roomy(context) ? 46 : 36,
      icon: roomy(context) ? 22 : 19,
    ),
    end: [
      ...outs(all),
      MenuButton(
        right: true,
        blocks: () => [
          ...deeds(all, short: true),
          if (all.length < showing.length)
            [
              Act(
                Glyph.check,
                'Seleccionar todos',
                () => setState(() => chosen.addAll(showing.map(keyOf))),
                hint: touch ? '' : 'Ctrl+A',
              ),
            ],
        ],
        builder: (open, press) => RoundButton.of(
          context,
          Glyph.more,
          'Más acciones',
          press,
          on: open,
        ),
      ),
    ],
  );

  // Por qué no se ha podido actualizar, encima de la lista.
  List<Widget Function()> troubles(Iterable<(Account, String)> all) => [
    for (final (a, error) in all)
      () => Padding(
        padding: const EdgeInsets.fromLTRB(6, 9, 6, 2),
        child: Text(
          about(a, 'Sin actualizar · $error'),
          style: TextStyle(fontSize: 13, color: Tones.of(context).red),
        ),
      ),
  ];

  List<Widget Function()> mailRows({required bool wide}) {
    final term = normalize(search.text);
    final notes =
        <Mail>[
          if (sought != null)
            for (final a in accounts)
              for (final n in a.hits) (a: a, n: n)
          else if (place == Place.folder)
            for (final (a, f) in boxes)
              for (final n in a.notes(f)) (a: a, n: n)
          else
            for (final a in seen)
              for (final n in a.marked(flagged: place == Place.flagged))
                (a: a, n: n),
        ]..sort((x, y) {
          // Los de un mismo segundo, siempre en el mismo orden.
          final late = y.n.date.compareTo(x.n.date);
          return late != 0 ? late : y.n.uid - x.n.uid;
        });
    if (sought == null && term.isNotEmpty) {
      notes.removeWhere((m) => !normalize(m.n.headline).contains(term));
    }
    showing = notes;
    // Lo que ya no se ve no sigue marcado.
    chosen.retainAll({for (final m in notes) keyOf(m)});
    final marked = [
      for (final m in notes)
        if (chosen.contains(keyOf(m))) m,
    ];
    final now = widget.now();
    final more =
        place == Place.folder &&
        term.isEmpty &&
        boxes.any((b) => b.$1.older.contains(b.$2.path));
    // Un título por cada día. Lo encontrado va seguido, con uno solo.
    var last = '';
    final rows = <Widget Function()>[
      ...troubles([
        for (final (a, f) in boxes)
          if (errors[(a, f.path)] case final error?) (a, error),
      ]),
      if (sought != null)
        () => GroupTitle(
          searching && notes.isEmpty
              ? 'Buscando en todo el correo…'
              : notes.length == 1
              ? '1 resultado en todo el correo'
              : '${notes.length} resultados en todo el correo',
        ),
    ];
    for (final m in notes) {
      final day = m.n.group(now);
      if (sought == null && day != last) rows.add(() => GroupTitle(day));
      last = day;
      rows.add(() => mailCard(m, marked: marked, wide: wide));
    }
    return [
      ...rows,
      if (more) earlier,
      if (term.isNotEmpty) () => searchEnd(notes.length),
    ];
  }

  Widget mailCard(Mail mail, {required List<Mail> marked, required bool wide}) {
    final (:a, :n) = mail;
    final mark = chosen.contains(keyOf(mail));
    final open = wide && !mark && chosen.isEmpty && isOpen(mail);
    final away =
        sought != null ||
        place != Place.folder && n.folder.kind != FolderKind.inbox;
    return Reveal(
      on: open && stepping,
      child: _cut(
        hands(
          mail,
          marked: mark ? marked : [mail],
          plain: open,
          MailCard(
            face: (size, ring) => Avatar(n.sender, size: size, ring: ring),
            who: n.outgoing && n.people.isNotEmpty
                ? 'Para: ${n.people.map((p) => p.brief).join(', ')}'
                : n.sender,
            title: n.title,
            text: n.glimpse,
            side: n.shortDate,
            term: search.text,
            fresh: !n.seen,
            open: open,
            marked: mark,
            aimed: pointed != null && keyOf(pointed!) == keyOf(mail),
            external: !n.outgoing && n.people.any(a.isExternal),
            clip: n.clip,
            answered: n.answered,
            flagged: n.flagged,
            account: joined ? a : null,
            folder: away ? n.folder : null,
            onTap: () => tap(mail),
            onFace: () => choose(mail),
            onLongPress: touch ? () => choose(mail) : null,
            onMenu: touch ? null : (at) => point(mail, at),
          ),
        ),
      ),
    );
  }

  // Recorta las esquinas de una fila entera: al deslizar la ficha, lo de debajo llega
  // hasta ella sin dejar huecos.
  Widget _cut(Widget row) =>
      ClipRRect(borderRadius: BorderRadius.circular(12), child: row);

  // Abre el menú del botón derecho donde está el ratón. No abre el mensaje.
  void point(Mail mail, Offset at) {
    menu.close();
    setState(() => pointed = mail);
    // El menú se hace con el mensaje señalado: hay que esperar a que se dibuje.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = listing.currentContext?.findRenderObject() as RenderBox?;
      if (mounted && box != null) {
        menu.open(position: box.globalToLocal(at));
      }
    });
  }

  // Lo que se puede hacer con un mensaje sin abrirlo: deslizarlo en Android y, en el
  // ordenador, arrastrarlo a una carpeta o usar los iconos que salen al pasar el ratón.
  // `plain`: es el abierto, que ya los tiene al lado.
  Widget hands(
    Mail mail,
    Widget child, {
    required List<Mail> marked,
    required bool plain,
  }) {
    final (:a, :n) = mail;
    final archive = archiveFor(a, n), trash = trashFor(a, n);
    if (touch) {
      return Swipe(
        id: (a.user, n.key),
        archive: archive == null || chosen.isNotEmpty
            ? null
            : () => move(a, n, archive),
        trash: trash == null || chosen.isNotEmpty
            ? null
            : () => move(a, n, trash),
        child: child,
      );
    }
    final t = Tones.of(context);
    return Draggable<List<Mail>>(
      data: marked,
      // Las carpetas están a la izquierda: hacia arriba y abajo no se arrastra.
      affinity: Axis.horizontal,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: t.solid,
        elevation: 4,
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              marked.length == 1 ? n.title : '${marked.length} mensajes',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Tones.onSolid),
            ),
          ),
        ),
      ),
      child: Hover(
        (over) => Stack(
          children: [
            child,
            // Encima de la fecha, para que nada se mueva.
            if (over && !plain && chosen.isEmpty && (archive ?? trash) != null)
              Positioned(
                top: 1,
                bottom: 1,
                right: 1,
                child: DecoratedBox(
                  // Del color de la ficha, y tapa la fecha poco a poco.
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(11),
                    ),
                    gradient: LinearGradient(
                      colors: [t.card.withValues(alpha: 0), t.card],
                      stops: const [0, .3],
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 38),
                      if (archive != null)
                        RoundButton(
                          Glyph.archive,
                          'Archivar',
                          () => move(a, n, archive),
                          color: t.green,
                        ),
                      if (trash != null)
                        RoundButton(
                          Glyph.trash,
                          'Mover a la papelera',
                          () => move(a, n, trash),
                          color: t.red,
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

  bool finds(String text) => normalize(text).contains(normalize(search.text));

  List<Widget Function()> dueRows({required bool wide}) {
    final now = widget.now();
    final all = [
      for (final a in seen)
        for (final m in a.planned) (a, m),
    ]..sort((x, y) => (x.$2.at ?? now).compareTo(y.$2.at ?? now));
    final rows = troubles([
      for (final a in seen)
        if (dueErrors[a] case final error?) (a, error),
    ]);
    var last = '';
    for (final (a, m) in all) {
      final to = peopleOf(a, m);
      final who = 'Para: ${to.map((p) => p.brief).join(', ')}';
      if (!finds('$who ${m.subject}')) continue;
      final at = m.at, wrong = m.problem.isNotEmpty;
      final day = wrong
          ? 'No han podido salir'
          : at == null
          ? 'Más adelante'
          : dueGroup(at, now);
      if (day != last) rows.add(() => GroupTitle(day));
      last = day;
      rows.add(
        () => _cut(
          MailCard(
            face: (size, ring) =>
                Avatar(to.first.label, size: size, ring: ring),
            who: who,
            title: titled(m.subject),
            text: wrong
                ? m.problem
                : at == null
                ? m.time
                : 'Sale ${momentName(at, now)}',
            side: at == null ? '' : dayDate(at),
            term: search.text,
            wrong: wrong,
            open: wide && due == (a, m.id),
            account: joined ? a : null,
            onTap: () => choosing(() => due = (a, m.id)),
          ),
        ),
      );
    }
    return rows;
  }

  List<Widget Function()> heldRows({required bool wide}) => [
    // Un hueco, como el del título de un día.
    if (unsent.isNotEmpty) () => const SizedBox(height: 4),
    for (final a in seen)
      for (final m in a.waiting)
        if (m.id != leaving?.id &&
            finds('${a.people(m.people, '').join(' ')} ${m.subject}'))
          () {
            final to = a.people(m.people, '');
            return _cut(
              MailCard(
                face: (size, ring) => Avatar(
                  to.isEmpty ? '' : to.first.label,
                  size: size,
                  ring: ring,
                ),
                who: 'Para: ${to.map((p) => p.brief).join(', ')}',
                title: titled(m.subject),
                text: switch (m.state) {
                  SendState.waiting => 'Saldrá al volver la conexión',
                  SendState.sending => 'Enviando…',
                  _ => m.note,
                },
                side: Note.short(
                  DateTime.fromMillisecondsSinceEpoch(m.time * 1000),
                ),
                term: search.text,
                wrong:
                    m.state == SendState.refused || m.state == SendState.unsure,
                open: wide && held == (a, m.id),
                account: joined ? a : null,
                onTap: () => choosing(() => held = (a, m.id)),
              ),
            );
          },
  ];

  // Hay mensajes que no han podido salir. Va encima de la lista: no mueve nada.
  Widget? strip({required bool wide}) {
    final all = unsent;
    if (all.isEmpty) return null;
    final many = all.length > 1;
    final bad = all.where((m) => m.state != SendState.waiting).length;
    return Positioned(
      left: wide ? 12 : 10,
      right: wide ? 12 : 92,
      bottom: wide ? 12 : 22,
      child: Material(
        color: Tones.notice,
        elevation: 6,
        shadowColor: Tones.shadow,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: roomy(context) ? 58 : 52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
            child: Row(
              children: [
                Ico(
                  Glyph.offline,
                  size: roomy(context) ? 22 : 19,
                  color: Tones.onNotice,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      Text(
                        bad > 0 ? 'Sin enviar' : 'Sin conexión',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Tones.onNotice,
                        ),
                      ),
                      Text(
                        bad > 0
                            ? '$bad ${bad == 1 ? 'mensaje necesita' : 'mensajes necesitan'} que lo mires'
                            : '${all.length} ${many ? 'mensajes saldrán' : 'mensaje saldrá'} al volver',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Tones.softOnNotice,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Tones.noticeAct),
                  onPressed: () => go(shown, current, Place.outbox),
                  child: const Text('Ver'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Lo que va debajo de lo filtrado o de lo encontrado.
  Widget searchEnd(int count) {
    final says = sought == null
        ? 'Aquí solo se mira quién escribe y el asunto, en esta lista.'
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
        spacing: 12,
        children: [
          Text(
            says,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Tones.of(context).soft),
          ),
          if (sought == null)
            Pill(
              'Buscar en todo el correo',
              look: Look.soft,
              glyph: Glyph.search,
              searchAll,
            ),
        ],
      ),
    );
  }

  // Al llegar al final de la lista se traen los anteriores, sin tener que pedirlos.
  Widget earlier() {
    if (stuck) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: Pill(
            'Cargar mensajes anteriores',
            look: Look.soft,
            loadEarlier,
          ),
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => loadEarlier());
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Text(
          'Cargando mensajes anteriores…',
          style: TextStyle(fontSize: 13, color: Tones.of(context).soft),
        ),
      ),
    );
  }
}

// El lápiz, para escribir un mensaje nuevo.
class Pencil extends StatelessWidget {
  final VoidCallback onTap;
  const Pencil(this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => FloatingActionButton(
    tooltip: 'Redactar',
    onPressed: onTap,
    child: const Ico(Glyph.pencil, size: 24),
  );
}
