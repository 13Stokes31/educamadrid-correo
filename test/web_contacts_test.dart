import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/web_contacts.dart';
import 'package:buzon/web_signature.dart';
import 'package:buzon/webmail.dart';

const _card =
    'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Íñigo Núñez\r\nEMAIL;TYPE=INTERNET:inigo@example.org\r\nCATEGORIES:Claustro\r\nEND:VCARD\r\n';
const _password = 'fict1cia &=+ñ';

// Imita la web del correo: mismas direcciones, códigos y cookies que Roundcube 1.6.
class _Web {
  late final HttpServer server;
  final log = <String>[];
  String book = _card;
  // La página de redactar.
  String page = '';
  bool odd = false;
  // Cookies de la última petición.
  String last = '';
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
      last = r.headers.value('cookie') ?? '';
      final sent = {
        for (final c in last.split('; '))
          c.split('=').first: c.split('=').skip(1).join('='),
      };
      final inside =
          sent['roundcube_sessid'] == 'dentro' &&
          sent['roundcube_sessauth'] == 'auto';
      final answer = r.response;
      answer.headers.contentType = ContentType.html;
      if (broken == step) {
        answer.statusCode = 500;
      } else if (step == 'portada') {
        if (odd) answer.headers.add('set-cookie', 'caducada=x; path=/');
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
          if (odd) {
            for (final c in [
              ..._odd,
              'caducada=-del-; expires=Thu, 25 Dec 2025 18:00:00 GMT; Max-Age=0; path=/',
            ]) {
              answer.headers.add('set-cookie', c);
            }
          }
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
      } else if (step == 'compose') {
        answer.write(page);
      } else if (step != 'logout') {
        answer.statusCode = 403;
      }
      await answer.close();
    });
  }
}

// Cookies válidas para un navegador que la biblioteca de Dart no admite.
const _odd = [
  'ajustes={"vista":1,"orden":2}; path=/',
  'aviso=uno dos; path=/',
  'tema=claro; path=/; SameSite=',
  'viejo=x; expires=0',
];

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

  test('La firma es la de la identidad que usaría la web', () async {
    Future<({String text, String html})> ask(String options, String all) {
      web.page =
          '<select name="_from" id="_from">$options</select>'
          'rcmail.set_env({"task":"mail","request_token":"dos","signatures":$all,"show_sig":true});';
      return downloadSignature('ficticia', _password, web: web.uri);
    }

    const all =
        r'{"3":{"text":"-- \nAna {1}","html":"<p>Ana \"{1}\"<\/p>"},'
        r'"8":{"text":"Otra","html":""}}';
    const three = '<option value="3">a</option>';
    final own = await ask('$three<option value="8" selected>b</option>', all);
    expect(own, (text: 'Otra', html: ''));
    expect(web.log.sublist(2), ['GET compose', 'GET logout']);
    // Sin ninguna elegida, la primera.
    final first = await ask(three, all);
    expect(first, (text: '-- \nAna {1}', html: '<p>Ana "{1}"</p>'));
    expect(withoutDashes(first.text), 'Ana {1}');
    expect(withoutDashes('--\n\nAna\n-- \nRuiz\n'), 'Ana\n-- \nRuiz');
    // Sin firma en esa identidad, o en ninguna.
    expect(await ask('<option value="5">a</option>', all), (
      text: '',
      html: '',
    ));
    expect(await ask(three, '[]'), (text: '', html: ''));
    // Si no es la página de redactar, no se da por hecho que no haya firma.
    web.page = 'Mantenimiento';
    expect(
      downloadSignature('ficticia', _password, web: web.uri),
      throwsA(isA<String>()),
    );
  });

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
  test(
    'Una cookie rara no estropea la entrada y las borradas no vuelven',
    () async {
      web.odd = true;
      expect(await attempt(), hasLength(1));
      expect(web.last, contains('ajustes={"vista":1,"orden":2}'));
      expect(web.last, isNot(contains('caducada')));
    },
  );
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
    expect(await attempt(), '$webChanged (Paso: descarga, código 200.)');
    expect(web.log.last, 'GET logout');
    for (final step in ['portada', 'login', 'addressbook', 'export']) {
      web.broken = step;
      expect(
        await attempt(),
        '$webChanged (Paso: ${switch (step) {
          'login' => 'entrada',
          'addressbook' => 'contactos',
          'export' => 'descarga',
          _ => step,
        }}, código 500.)',
      );
    }
    web
      ..broken = 'logout'
      ..book = _card;
    expect(await attempt(), hasLength(1));
  });
  test('Sin red habla de la conexión y no de la contraseña', () async {
    web.uri;
    await web.server.close(force: true);
    expect(await attempt(), '$webDown (Paso: portada.)');
  });
}
