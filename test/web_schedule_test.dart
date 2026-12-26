import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/src/rust/api.dart' show Address, Attachment, Draft;
import 'package:buzon/web_schedule.dart';
import 'package:buzon/webmail.dart';

const _form = '''
<form id="f"><input type="hidden" name="_token" value="dos"><input type="hidden" name="_id" value="borrador7">
<select name="_from"><option value="41">Otra</option><option value="52" selected="selected">Ana</option></select>
<select name="_store_target"><option value="">-</option><option value="INBOX.Sent" selected="selected">Enviados</option></select>
<select name="_xschedule-select"><option value="0">Inmediatamente</option></select><input type="hidden" name="_xschedule-time" value="">
</form><script>rcmail.set_env({"xemail_schedule_blocked_dates":["2099-03-26"]});</script>''';

// Imita el envío programado de la web de EducaMadrid.
class _Web {
  late final HttpServer server;
  late final uri = Uri.parse('http://127.0.0.1:${server.port}/');
  final log = <String>[];
  String form = _form,
      upload = '',
      result = 'parent.rcmail.sent_successfully("confirmation","ok",[],false);';
  String rows = '';
  Map<String, String> sent = {};
  String uploaded = '';
  bool cut = false;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final body = utf8.decode(await r.expand((b) => b).toList());
      final q = r.uri.queryParameters;
      final multi = r.headers.contentType?.mimeType == 'multipart/form-data';
      final f = multi ? <String, String>{} : Uri.splitQueryString(body);
      final step = f['_action'] ?? q['_action'] ?? q['_task'] ?? 'portada';
      log.add([step, ?q['_reply_uid']].join(' '));
      final a = r.response..headers.contentType = ContentType.html;
      switch (step) {
        case 'portada':
          a.write('<form id="login-form"><input name="_token" value="uno">');
        case 'login':
          a.statusCode = 302;
          a.headers.set('location', '/?_task=mail&_token=dos');
        // «Editar» en la web: lo quita de los programados y lo deja en Borradores.
        case 'compose' when q['xesid'] != null:
          final known =
              q['xesid'] == 'abc@example.org' && rows.contains('abc@');
          if (known) rows = '<div class="no-scheduled-messages">No hay</div>';
          a.write(
            '$form<input type="hidden" name="_draft_saveid"${known ? ' value="793"' : ''}>',
          );
        case 'compose' when q['_id'] == null:
          a.statusCode = 302;
          a.headers.set(
            'location',
            '/?_task=mail&_action=compose&_id=borrador7${q['_reply_uid'] == null ? '' : '&_reply=${q['_reply_uid']}'}',
          );
        case 'compose':
          a.write(
            q['_reply'] == '404'
                ? 'rcmail.set_env({"request_token":"dos"});'
                : form,
          );
        case 'upload':
          uploaded = body;
          a.write(upload);
        case 'send':
          sent = f;
          if (cut) {
            (await a.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          a.write(result);
        case 'mail':
          a.write('rcmail.set_env({"request_token":"dos"});');
        case 'logout':
          break;
        // Sin esta cabecera, la web de verdad contesta 404.
        case _ when r.headers.value('X-Roundcube-Request') != 'dos':
          a.statusCode = 404;
        case 'plugin.xemail_schedule_get_scheduled_message_list':
          a.write(
            jsonEncode({
              'callbacks': [
                ['plugin.otro', []],
                [
                  step,
                  {
                    'success': true,
                    'data': {'html': rows},
                  },
                ],
              ],
            }),
          );
      }
      await a.close();
    });
  }
}

Draft _draft({
  List<Attachment> files = const [],
  List<String>? to,
  String name = '',
}) => Draft(
  name: '',
  to: [
    for (final e in to ?? const ['luis@example.org', 'eva@example.org'])
      Address(name: name, email: e),
  ],
  cc: const [],
  bcc: const [Address(name: '', email: 'oculta@example.org')],
  subject: 'Señal & más',
  body: 'Hola €\nAdiós',
  thread: '',
  attachments: files,
);

void main() {
  late _Web web;
  setUp(() => (web = _Web()).start());
  tearDown(() => web.server.close(force: true));
  final date = DateTime.utc(2099, 1, 15, 7, 30).toLocal();

  Future<String> attempt(Draft d, {DateTime? at, (String, int)? reply}) async {
    try {
      await scheduleMessage(
        'ana',
        'x',
        d,
        at ?? date,
        reply: reply,
        web: web.uri,
      );
      return 'bien';
    } catch (e) {
      return '$e';
    }
  }

  test('Programa a la hora elegida, con copia en Enviados', () async {
    web.upload =
        'parent.rcmail.add2attachment_list("rcmfile99",{"name":"ñ.txt"});';
    final file = Attachment(
      name: 'ñ.txt',
      data: Uint8List.fromList(utf8.encode('dentro')),
    );
    expect(await attempt(_draft(files: [file])), 'bien');
    expect(web.sent, containsPair('_xschedule-select', 'X'));
    expect(
      web.sent,
      containsPair('_xschedule-time', 'Thu, 15 Jan 2099 07:30:00 GMT'),
    );
    expect(web.sent, containsPair('_to', 'luis@example.org, eva@example.org'));
    expect(web.sent, containsPair('_bcc', 'oculta@example.org'));
    expect(web.sent, containsPair('_from', '52'));
    expect(web.sent, containsPair('_store_target', 'INBOX.Sent'));
    expect(web.sent, containsPair('_subject', 'Señal & más'));
    expect(web.sent, containsPair('_message', 'Hola €\nAdiós'));
    expect(web.sent, containsPair('_attachments', '99'));
    expect(web.uploaded, contains('filename="ñ.txt"'));
    expect(web.uploaded, contains('\r\n\r\ndentro\r\n--'));
    expect(web.log.last, 'logout');
  });
  test('Los destinatarios van con su nombre si caben', () async {
    const name = 'Ruiz, "Ana" (TIC)';
    expect(await attempt(_draft(to: ['a@example.org'], name: name)), 'bien');
    expect(web.sent, containsPair('_to', '"Ruiz, Ana (TIC)" <a@example.org>'));
    final many = [for (var i = 0; i < 60; i++) 'persona$i@example.org'];
    expect(await attempt(_draft(to: many, name: name)), 'bien');
    expect(web.sent, containsPair('_to', many.join(', ')));
  });
  test('Si la web ya no permite programar, no envía nada', () async {
    web.form = _form.replaceAll('xschedule-select', 'otra-cosa');
    expect(await attempt(_draft()), contains('No se ha enviado nada'));
    expect(web.sent, isEmpty);
  });
  test('Avisa de los días bloqueados y de los adjuntos rechazados', () async {
    expect(
      await attempt(_draft(), at: DateTime(2099, 3, 26, 9)),
      contains('mantenimiento'),
    );
    web.upload = r'parent.rcmail.display_message("El archivo excede el tama\u00f1o","error");';
    final file = Attachment(name: 'a.pdf', data: Uint8List(3));
    expect(
      await attempt(_draft(files: [file])),
      'La web no ha aceptado «a.pdf»: El archivo excede el tamaño. No se ha programado nada.',
    );
    expect(
      await attempt(_draft(to: List.filled(150, 'persona@example.org'))),
      contains('demasiados'),
    );
    expect(
      await attempt(_draft(), at: DateTime(2020)),
      contains('ya ha pasado'),
    );
    expect(web.sent, isEmpty);
  });
  test(
    'Enseña el motivo si la web lo rechaza y, si se corta, no invita a repetir',
    () async {
      web.result =
          'parent.rcmail.display_message("Fecha no v\\u00e1lida","error");';
      expect(
        await attempt(_draft()),
        'La web no lo ha programado: Fecha no válida.',
      );
      web.cut = true;
      expect(
        await attempt(_draft()),
        contains('Míralo en Programados antes de repetirlo'),
      );
    },
  );
  test('Una respuesta sigue en su conversación, si el original está', () async {
    expect(await attempt(_draft(), reply: ('INBOX', 8)), 'bien');
    expect(web.log.where((l) => l.startsWith('compose')), [
      'compose 8',
      'compose',
    ]);
    web.log.clear();
    expect(await attempt(_draft(), reply: ('INBOX', 404)), 'bien');
    expect(web.log.where((l) => l.startsWith('compose')), [
      'compose 404',
      'compose',
      'compose',
      'compose',
    ]);
  });
  test('Lee la lista y, al cancelar, lo deja en Borradores', () async {
    web.rows = '''<div class="no-scheduled-messages">No hay</div><table id="scheduled-table"><tr><th>Asunto</th></tr>
<tr class="smid-1 scheduled-row highlight"><td class="subject">Uno &amp; dos</td><td class="to">luis@example.org,
 eva@example.org</td><td class="from">ana@example.org</td><td class="time">15-01-2027 08:30</td><td class="attempts"></td>
<td class="last buttons"><button onclick="xemailSchedule.edit(&quot;abc@example.org&quot;, this)">Editar</button>
<button onclick="xemailSchedule.remove(&quot;abc@example.org&quot;, 1, this)">Eliminar</button></td></tr></table>''';
    final m = (await scheduledMessages('ana', 'x', web: web.uri)).single;
    expect(
      [m.id, m.subject, m.to, m.time, m.problem],
      [
        'abc@example.org',
        'Uno & dos',
        'luis@example.org, eva@example.org',
        '15-01-2027 08:30',
        '',
      ],
    );
    web.log.clear();
    await cancelScheduled('ana', 'x', m.id, web: web.uri);
    // Borrarlo perdería el texto: se abre para editarlo, y la web lo pasa a Borradores.
    expect(web.log.where((l) => l.contains('delete')), isEmpty);
    // Si ya había salido, no se puede decir que está en Borradores.
    await expectLater(
      cancelScheduled('ana', 'x', m.id, web: web.uri),
      throwsA(contains('ya no está programado')),
    );
    web.form = 'rcmail.set_env({"request_token":"dos"});';
    await expectLater(
      cancelScheduled('ana', 'x', m.id, web: web.uri),
      throwsA(contains(webChanged)),
    );
    expect(await scheduledMessages('ana', 'x', web: web.uri), isEmpty);
    web.rows = '<p>Otra cosa</p>';
    await expectLater(
      scheduledMessages('ana', 'x', web: web.uri),
      throwsA(contains(webChanged)),
    );
  });
}
