import 'dart:convert';
import 'dart:io';

import 'src/rust/api.dart' show Address, Draft;
import 'webmail.dart';

// Envío programado de la web de EducaMadrid. El mensaje se queda en su servidor, que lo
// envía a su hora aunque Buzón esté cerrado. No se ve por IMAP: solo se puede pedir aquí.
const _select = '_xschedule-select';
const maxAddresses = 2048;

String two(int n) => n.toString().padLeft(2, '0');

// Con `reply`, la carpeta y el número del mensaje al que se responde, para que la web
// ponga las dos cosas en la misma conversación.
Future<void> scheduleMessage(
  String user,
  String password,
  Draft d,
  DateTime date, {
  (String, int)? reply,
  Uri? web,
}) => WebSession.run(user, password, web: web, limit: const Duration(minutes: 4), (
  session,
) async {
  // La web enviaría en el momento un mensaje con la hora pasada.
  if (!date.isAfter(DateTime.now())) {
    throw 'Esa hora ya ha pasado. No se ha enviado nada.';
  }
  final (to, cc, bcc) = (_written(d.to), _written(d.cc), _written(d.bcc));
  if ([to, cc, bcc].any((s) => s.length > maxAddresses)) {
    throw 'Son demasiados destinatarios para un envío programado.';
  }
  Future<String> open((String, int)? reply) => session.page('redactar', {
    '_task': 'mail',
    '_action': 'compose',
    if (reply != null) ...{'_mbox': reply.$1, '_reply_uid': '${reply.$2}'},
  });
  var page = await open(reply);
  // Si el mensaje original ya no está ahí, se programa como uno suelto.
  if (reply != null && !page.contains('name="$_select"')) {
    page = await open(null);
  }
  // Sin este campo la web enviaría el mensaje en el momento.
  if (!page.contains('name="$_select"') ||
      !page.contains('name="_xschedule-time"')) {
    throw 'La web del correo ya no ofrece el envío programado. No se ha enviado nada.';
  }
  final day = '${date.year}-${two(date.month)}-${two(date.day)}';
  final blocked = RegExp(r'"xemail_schedule_blocked_dates":(\[[^\]]*\])')
      .firstMatch(page)?[1];
  if (blocked != null && (jsonDecode(blocked) as List).contains(day)) {
    throw 'EducaMadrid no permite programar envíos para ese día, por mantenimiento.';
  }
  final id = _value(page, '_id');
  final from = RegExp(
    r'<select[^>]*name="_from".*?</select>',
    dotAll: true,
  ).firstMatch(page)?[0];
  final identity =
      _chosen(from ?? '') ??
      RegExp(r'<option value="([^"]+)"').firstMatch(from ?? '')?[1] ??
      _value(page, '_from');
  final sent = _chosen(
    RegExp(
          r'<select[^>]*name="_store_target".*?</select>',
          dotAll: true,
        ).firstMatch(page)?[0] ??
        '',
  );
  final files = <String>[];
  for (final (i, f) in d.attachments.indexed) {
    final answer = await session.ask(
      'adjuntos',
      {
        '_task': 'mail',
        '_action': 'upload',
        '_id': id,
        '_uploadid': 'buzon$i',
        '_token': session.key,
      },
      file: (name: f.name, data: f.data),
    );
    final file = RegExp(r'add2attachment_list\("rcmfile([^"]+)"')
        .firstMatch(answer.text)?[1];
    if (file == null) {
      throw 'La web no ha aceptado «${f.name}»${_reason(answer.text)} No se ha programado nada.';
    }
    files.add(file);
  }
  try {
    final answer = await session.ask(
      'programar',
      {'_task': 'mail'},
      form: {
        '_token': session.key,
        '_task': 'mail',
        '_action': 'send',
        '_id': id,
        '_attachments': files.join(','),
        '_from': identity,
        '_to': to,
        '_cc': cc,
        '_bcc': bcc,
        '_subject': d.subject,
        '_priority': '0',
        '_store_target': sent ?? '',
        '_draft_saveid': '',
        '_draft': '',
        '_is_html': '0',
        '_framed': '1',
        '_message': d.body,
        _select: 'X',
        '_xschedule-input':
            '${two(date.day)}-${two(date.month)}-${date.year} ${two(date.hour)}:${two(date.minute)}',
        '_xschedule-timezone': 'auto',
        '_xschedule-time': HttpDate.format(date),
      },
    );
    if (answer.text.contains('sent_successfully')) return;
    final reason = _reason(answer.text);
    if (reason != '.') throw 'La web no lo ha programado$reason';
    throw const FormatException();
  } on String {
    rethrow;
  } catch (_) {
    throw 'No se sabe si ha quedado programado. Míralo en Programados antes de repetirlo.';
  }
});

// Destinatarios como se escriben en la web, con su nombre si caben de sobra: allí el campo
// tiene un límite.
String _written(List<Address> all) {
  final named = [
    for (final a in all)
      a.name.isEmpty
          ? a.email
          : '"${a.name.replaceAll(RegExp(r'["\\\x00-\x1f]'), '')}" <${a.email}>',
  ].join(', ');
  return named.length <= maxAddresses ~/ 3
      ? named
      : all.map((a) => a.email).join(', ');
}

String _value(String page, String name) {
  final field = RegExp('<input[^>]*name="$name"[^>]*>').firstMatch(page)?[0];
  return RegExp(r'value="([^"]*)"').firstMatch(field ?? '')?[1] ??
      (throw const FormatException());
}

String? _chosen(String select) =>
    RegExp(r'<option[^>]*value="([^"]*)"[^>]*selected').firstMatch(select)?[1];

// Lo que la web diría en pantalla: `display_message("texto","error")`.
String _reason(String text) {
  final said = RegExp(
    r'display_message\(("(?:[^"\\]|\\.)*"),"(?:error|warning)"',
  ).firstMatch(text)?[1];
  if (said == null) return '.';
  final reason = jsonDecode(said) as String;
  return ': $reason${reason.endsWith('.') ? '' : '.'}';
}

// Un envío pendiente, tal como lo enseña la web.
class Scheduled {
  final String id, subject, to, time;
  // Si la web lo ha intentado y no ha podido.
  final String problem;
  const Scheduled(
    this.id,
    this.subject,
    this.to,
    this.time, [
    this.problem = '',
  ]);
  // Cuándo sale. La web escribe «26-12-2026 23:45».
  DateTime? get at {
    final m = RegExp(r'^(\d+)[-/](\d+)[-/](\d{4}) (\d+):(\d+)')
        .firstMatch(time);
    if (m == null) return null;
    final [day, month, year, hour, minute] = [
      for (var i = 1; i <= 5; i++) int.parse(m[i]!),
    ];
    return DateTime(year, month, day, hour, minute);
  }

  // Las direcciones que haya en «Ana <ana@example.org>, luis@example.org».
  List<String> get emails => [
    for (final m in RegExp(r'[^\s<>,;"]+@[^\s<>,;"]+').allMatches(to)) m[0]!,
  ];
}

Future<List<Scheduled>> scheduledMessages(
  String user,
  String password, {
  Uri? web,
}) => WebSession.run(user, password, web: web, (session) async {
  final data = await _plugin(session, 'get_scheduled_message_list', {});
  if (data case {'data': {'html': final String html}}) return _rows(html);
  throw const FormatException();
});

// Lo cancela con el «Editar» de la web, que lo quita de los programados y lo deja entero en
// Borradores. Con su «Eliminar» se perdería el texto. Devuelve el número del borrador.
Future<int> cancelScheduled(
  String user,
  String password,
  String id, {
  Uri? web,
}) => WebSession.run(user, password, web: web, (session) async {
  final page = await session.page('cancelar', {
    '_task': 'mail',
    '_action': 'compose',
    'xesid': id,
  });
  if (!page.contains('name="$_select"')) throw const FormatException();
  // El número de su borrador. Sin él, la web ha abierto un mensaje vacío.
  final draft = RegExp(r'<input[^>]*name="_draft_saveid"[^>]*value="(\d+)')
      .firstMatch(page)?[1];
  if (draft == null) {
    throw 'Ese envío ya no está programado: puede que haya salido. Míralo en Enviados.';
  }
  return int.parse(draft);
});

List<Scheduled> _rows(String html) {
  final rows = RegExp(
    r'<tr class="[^"]*scheduled-row.*?</tr>',
    dotAll: true,
  ).allMatches(html);
  // Una lista vacía lo dice; otra cosa es que la web ha cambiado.
  if (rows.isEmpty && !html.contains('no-scheduled-messages')) {
    throw const FormatException();
  }
  return [
    for (final m in rows)
      Scheduled(
        RegExp(r'\.remove\("([^"]+)"').firstMatch(_plain(m[0]!))?[1] ??
            (throw const FormatException()),
        _cell(m[0]!, 'subject'),
        _cell(m[0]!, 'to'),
        _cell(m[0]!, 'time'),
        _cell(m[0]!, 'attempts'),
      ),
  ];
}

String _cell(String row, String name) => _plain(
  (RegExp(
            '<td class="$name[^"]*">(.*?)</td>',
            dotAll: true,
          ).firstMatch(row)?[1] ??
          '')
      .replaceAll(RegExp(r'<[^>]*>'), ' '),
).replaceAll(RegExp(r'\s+'), ' ').trim();

String _plain(String html) => html.replaceAllMapped(
  RegExp(r'&(?:#(\d+)|(quot|lt|gt|nbsp|amp|apos));'),
  (m) => m[1] != null
      ? String.fromCharCode(int.parse(m[1]!))
      : const {
          'quot': '"',
          'lt': '<',
          'gt': '>',
          'nbsp': ' ',
          'amp': '&',
          'apos': "'",
        }[m[2]]!,
);

Future<Map> _plugin(
  WebSession session,
  String action,
  Map<String, String> form,
) async {
  await session.page('correo', {'_task': 'mail'});
  final name = 'plugin.xemail_schedule_$action';
  final answer = await session.ask(
    'programados',
    {'_task': 'mail', '_action': name},
    form: {
      ...form,
      'x_request_id': 'buzon',
      '_remote': '1',
      '_token': session.key,
    },
    ajax: true,
  );
  if (jsonDecode(answer.text) case {'callbacks': final List calls}) {
    for (final c in calls) {
      if (c case [final String n, final Map data]
          when n == name && data['success'] == true) {
        return data;
      }
    }
  }
  throw const FormatException();
}
