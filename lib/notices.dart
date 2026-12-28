import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'contacts.dart' show storedBook;
import 'service.dart';
import 'widgets.dart';

// Avisos de correo nuevo del sistema. Los enseñan linux/runner/my_application.cc,
// windows/runner/notices.cpp y, en Android, Notices.kt.
const _channel = MethodChannel('buzon/avisos');

// `count`: de cuántos correos habla. Con uno solo, el aviso lleva los botones de `Press`.
typedef Notice = ({String id, String title, String body, int count});

// Lo que se ha pulsado: el aviso, «Responder» o «Eliminar». Los nombres son los del canal.
enum Press {
  open('abrir'),
  reply('responder'),
  trash('eliminar');

  const Press(this.method);
  final String method;
  static Press? of(String method) =>
      values.where((p) => p.method == method).firstOrNull;
}

// Lo que enseña cada aviso.
enum NoticeDetail {
  all('Nombre y asunto'),
  sender('Solo el nombre'),
  none('Solo «Correo nuevo»');

  const NoticeDetail(this.label);
  final String label;

  static const key = 'buzon.notices.detail.v1';
  static Future<NoticeDetail> saved() async {
    final name = await const FlutterSecureStorage().read(key: key);
    return values.asNameMap()[name] ?? all;
  }
}

// Cada aviso lleva la cuenta y el número del mensaje, para abrirlo al pulsarlo. Con muchos
// a la vez se da solo uno. `named`: hay varias cuentas y conviene decir de cuál es.
List<Notice> noticesFor(
  Account a,
  List<Note> fresh, {
  required bool named,
  required NoticeDetail detail,
}) {
  String body(String? text) => [?text, if (named) a.label].join('\n');
  final secret = detail == NoticeDetail.none;
  if (fresh.length > 3) {
    final senders = {for (final n in fresh) n.sender};
    return [
      (
        id: '${a.user}/',
        title: '${fresh.length} correos nuevos',
        body: body(
          secret
              ? null
              : '${senders.take(3).join(', ')}${senders.length > 3 ? '…' : ''}',
        ),
        count: fresh.length,
      ),
    ];
  }
  return [
    for (final n in fresh)
      (
        id: '${a.user}/${n.uid}',
        title: secret
            ? 'Correo nuevo'
            : n.people.any(a.isExternal)
            ? '${n.sender} · Externo'
            : n.sender,
        body: body(detail == NoticeDetail.all ? n.title : null),
        count: 1,
      ),
  ];
}

// Los que están a la vista, para poder retirarlos.
final _shown = <String>{};

Future<T?> _call<T>(String method, [Object? data]) async {
  try {
    return await _channel.invokeMethod<T>(method, data);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

Future<void> showNotices(List<Notice> all) async {
  for (final n in all) {
    _shown.add(n.id);
    await _call<void>('avisar', {
      'id': n.id,
      'title': n.title,
      'body': n.body,
      'count': n.count,
    });
  }
}

Future<void> clearNotices() async {
  final ids = [..._shown];
  _shown.clear();
  await _call<void>('quitar', ids);
}

// Si el sistema deja avisar. Con `ask`, Android se lo pregunta a quien lo usa. Es nulo si
// en este sistema no hay avisos.
Future<bool?> allowNotices({required bool ask}) => _call('permiso', ask);

// En Android, mirar el correo cada cierto tiempo aunque Buzón esté cerrado.
Future<void> watchMail(bool on) => _call<void>('vigilar', on);

// El aviso con el que se ha abierto Buzón, si estaba cerrado, y qué se pulsó en él.
Future<(Press, String)?> openedNotice() async =>
    switch (await _call<List<Object?>>('pulsado')) {
      [final String method, final String id] => (Press.of(method)!, id),
      _ => null,
    };

// `press`: se ha pulsado un aviso. `check`: Android pide que se mire el correo.
void onNotices(
  ({
    Future<void> Function(Press what, String id) press,
    Future<void> Function() check,
  })?
  act,
) => _channel.setMethodCallHandler(
  act == null
      ? null
      : (call) async {
          if (call.method == 'revisar') return act.check();
          if (Press.of(call.method) case final what?) {
            return act.press(what, call.arguments as String);
          }
        },
);

// No se ha podido eliminar. Como la ventana puede estar escondida, se dice con otro aviso,
// que permite intentarlo de nuevo.
Future<void> trashFailed(String id, String why) => showNotices([
  (
    id: id,
    title: 'No se ha podido eliminar el mensaje',
    body: 'Sigue en Entrada. $why',
    count: 1,
  ),
]);

const noTrash = 'La cuenta no tiene papelera.';

// «Eliminar» en un aviso de Android con Buzón cerrado, sin pantalla (MailJob.kt).
@pragma('vm:entry-point')
Future<void> trashMail(List<String> ids) async {
  WidgetsFlutterBinding.ensureInitialized();
  for (final id in ids) {
    try {
      await trashClosed(await Account.saved(), id);
    } catch (_) {
      await trashFailed(id, 'Abre Buzón para intentarlo de nuevo.');
    }
  }
  await _call<void>('listo');
}

Future<void> trashClosed(List<Account> accounts, String id) async {
  final [user, uid] = id.split('/');
  final a = accounts.where((a) => a.user == user).firstOrNull;
  if (a == null) return;
  try {
    await a.openCopy();
    final n = a.notes(a.inbox).where((n) => '${n.uid}' == uid).firstOrNull;
    final to = a.folderFor(FolderKind.trash);
    if (to == null) throw noTrash;
    // Si ya no está en Entrada, se ha movido desde otro sitio.
    if (n != null) await a.move([n], to);
  } catch (e) {
    await trashFailed(id, failure(e));
  }
  await a.leave();
}

// Lo que hace Android cada cierto tiempo con Buzón cerrado, sin pantalla (MailJob.kt).
@pragma('vm:entry-point')
Future<void> checkMail() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await checkAccounts(await Account.saved());
  } catch (_) {
    // Sin el almacén seguro no hay cuentas que mirar. Se intentará la próxima vez.
  }
  await _call<void>('listo');
}

Future<void> checkAccounts(List<Account> accounts) async {
  const store = FlutterSecureStorage();
  final refused = <Account>[];
  for (final a in accounts) {
    try {
      a.label = await store.read(key: 'buzon.name.v1.${a.user}') ?? a.label;
      // Para decir cómo se llama quien escribe.
      final book = await store.read(key: 'buzon.web.v2.${a.user}');
      if (book != null) a.book = storedBook(book);
      await a.openCopy();
      a.known();
      await a.refresh(a.inbox, asked: false);
      // Lo que se quedó sin salir por falta de red.
      await a.readOutbox();
      for (final m in a.waiting) {
        if (m.state == SendState.waiting) await a.flush(m.id, asked: false);
      }
      await showNotices(
        noticesFor(
          a,
          a.arrived(),
          named: accounts.length > 1,
          detail: await NoticeDetail.saved(),
        ),
      );
    } catch (e) {
      if (failure(e).contains(deniedText)) refused.add(a);
    }
    await a.leave();
  }
  if (refused.isEmpty) return;
  // Insistir cada cuarto de hora podría bloquear la cuenta: se para hasta que se abra.
  await watchMail(false);
  await showNotices([
    for (final a in refused)
      (
        id: '${a.user}/',
        title: 'Buzón no puede entrar en ${a.label}',
        body: 'EducaMadrid rechaza la contraseña guardada. Abre Buzón para revisarla.',
        count: 0,
      ),
  ]);
}
