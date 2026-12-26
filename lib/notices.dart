import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'service.dart';
import 'widgets.dart';

// Avisos de correo nuevo del sistema. Los enseñan linux/runner/my_application.cc y, en
// Android, Notices.kt. En Windows todavía no hay.
const _channel = MethodChannel('buzon/avisos');

typedef Notice = ({String id, String title, String body});

// Cada aviso lleva la cuenta y el número del mensaje, para abrirlo al pulsarlo. Con muchos
// a la vez se da solo uno. `named`: hay varias cuentas y conviene decir de cuál es.
List<Notice> noticesFor(Account a, List<Note> fresh, {required bool named}) {
  final account = named ? '\n${a.label}' : '';
  if (fresh.length > 3) {
    final senders = {for (final n in fresh) n.sender};
    return [
      (
        id: '${a.user}/',
        title: '${fresh.length} correos nuevos',
        body:
            '${senders.take(3).join(', ')}${senders.length > 3 ? '…' : ''}$account',
      ),
    ];
  }
  return [
    for (final n in fresh)
      (
        id: '${a.user}/${n.uid}',
        title: n.people.any(a.isExternal) ? '${n.sender} · Externo' : n.sender,
        body: '${n.title}$account',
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
    await _call<void>('avisar', {'id': n.id, 'title': n.title, 'body': n.body});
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

// El aviso con el que se ha abierto Buzón, si estaba cerrado.
Future<String?> openedNotice() => _call('pulsado');

// `open`: se ha pulsado un aviso. `check`: Android pide que se mire el correo.
void onNotices(
  ({void Function(String id) open, Future<void> Function() check})? act,
) => _channel.setMethodCallHandler(
  act == null
      ? null
      : (call) async => switch (call.method) {
          'abrir' => act.open(call.arguments as String),
          'revisar' => await act.check(),
          _ => null,
        },
);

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
      await a.openCopy();
      a.known();
      await a.refresh(a.inbox, asked: false);
      await showNotices(noticesFor(a, a.arrived(), named: accounts.length > 1));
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
      ),
  ]);
}
