import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/web_contacts.dart';

const _card =
    'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Íñigo Núñez\r\nEMAIL;TYPE=INTERNET:inigo@example.org\r\nCATEGORIES:Claustro\r\nEND:VCARD\r\n';
const _password = 'fict1cia &=+ñ';

// Imita la web del correo: mismas direcciones, códigos y cookies que Roundcube 1.6.
class _Web {
  late final HttpServer server;
  final log = <String>[];
  String book = _card;
  // Lo que falla: portada, entrada, exportar o salir.
  String? broken;
  late final uri = Uri.parse('http://127.0.0.1:${server.port}/');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final body = String.fromCharCodes(await r.expand((b) => b).toList());
      final form = Uri.splitQueryString(body);
      final q = r.uri.queryParameters;
      final step = form['_action'] ?? q['_action'] ?? q['_task'] ?? 'portada';
      log.add('${r.method} $step');
      final sent = {for (final c in r.cookies) c.name: c.value};
      final inside =
          sent['roundcube_sessid'] == 'dentro' &&
          sent['roundcube_sessauth'] == 'auto';
      final answer = r.response;
      answer.headers.contentType = ContentType.html;
      if (broken == step) {
        answer.statusCode = 500;
      } else if (step == 'portada') {
        answer.cookies.add(Cookie('roundcube_sessid', 'fuera'));
        answer.write(
          '<form id="login-form"><input type="hidden" name="_token" value="uno"></form>',
        );
      } else if (step == 'login') {
        if (form['_token'] == 'uno' &&
            sent['roundcube_sessid'] == 'fuera' &&
            form['_user'] == 'ficticia' &&
            form['_pass'] == _password) {
          answer.statusCode = 302;
          // A otro servidor: no se debe seguir.
          answer.headers.set('location', 'http://127.0.0.1:1/?_task=mail');
          answer.cookies.addAll([
            Cookie('roundcube_sessid', 'dentro'),
            Cookie('roundcube_sessauth', 'auto'),
          ]);
        } else {
          answer.statusCode = 401;
          answer.write('<form id="login-form"></form>');
        }
      } else if (!inside) {
        answer.write('<form id="login-form"></form>');
      } else if (step == 'export' && q['_token'] == 'dos') {
        answer.headers.contentType = ContentType(
          'text',
          'vcard',
          charset: 'utf-8',
        );
        answer.write(book);
      } else if (step == 'addressbook') {
        answer.write(
          'rcmail.set_env({"task":"addressbook","request_token":"dos"});',
        );
      } else if (step != 'logout') {
        answer.statusCode = 403;
      }
      await answer.close();
    });
  }
}

void main() {
  late _Web web;
  setUp(() => (web = _Web()).start());
  tearDown(() => web.server.close(force: true));

  Future<Object> attempt([String password = _password]) async {
    try {
      return await downloadBook('ficticia', password, web: web.uri);
    } catch (e) {
      return e;
    }
  }

  test('Descarga la libreta, solo leyendo, y cierra la sesión', () async {
    final book = await downloadBook('ficticia', _password, web: web.uri);
    expect(book.single.name, 'Íñigo Núñez');
    expect(book.single.email, 'inigo@example.org');
    expect(web.log, [
      'GET portada',
      'POST login',
      'GET addressbook',
      'GET export',
      'GET logout',
    ]);
  });
  test('Una contraseña rechazada se prueba una sola vez', () async {
    expect(await attempt('otra'), webDenied);
    expect(web.log, ['GET portada', 'POST login']);
  });
  test('Una libreta vacía no es un error', () async {
    web.book = '';
    expect(await attempt(), isEmpty);
  });
  test('Si la web cambia, se dice y no se da por buena la respuesta', () async {
    web.book = '<html>Mantenimiento</html>';
    expect(await attempt(), webChanged);
    expect(web.log.last, 'GET logout');
    for (final step in ['portada', 'login', 'addressbook', 'export']) {
      web.broken = step;
      expect(await attempt(), webChanged, reason: step);
    }
    web
      ..broken = 'logout'
      ..book = _card;
    expect(await attempt(), hasLength(1));
  });
  test('Sin red habla de la conexión y no de la contraseña', () async {
    web.uri;
    await web.server.close(force: true);
    expect(await attempt(), webDown);
  });
}
