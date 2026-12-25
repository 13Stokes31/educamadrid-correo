import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'contacts.dart';

// La libreta de la web del correo, que funciona con Roundcube. EducaMadrid no ofrece otra
// forma de leerla: se entra como lo haría el navegador, se pide la misma exportación que
// da «Contactos → Exportar» y se cierra la sesión. No se cambia nada en la web.
final webmail = Uri.parse('https://correoweb.educa.madrid.org/');

const webDenied =
    'La web del correo no ha aceptado el usuario o la contraseña.';
const webDown =
    'No se pudo conectar con la web del correo. Comprueba la red e inténtalo más tarde.';
const webSlow =
    'La web del correo está tardando demasiado. Inténtalo más tarde.';
const webChanged =
    'La web del correo no ha respondido como se esperaba. Mientras tanto, puedes abrir un VCF exportado desde ella.';

Future<List<Person>> downloadBook(
  String user,
  String password, {
  Uri? web,
}) async {
  final session = _Session(web ?? webmail);
  try {
    return await session
        .book(user, password)
        .timeout(const Duration(seconds: 60));
  } on TimeoutException {
    throw '$webSlow ${session.where}';
  } on IOException {
    throw '$webDown ${session.where}';
  } on FormatException {
    throw '$webChanged ${session.where}';
  } finally {
    session.client.close(force: true);
  }
}

final _expired = RegExp(r';\s*max-age=(0|-\d+)\s*(;|$)', caseSensitive: false);

class _Session {
  final Uri web;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Mozilla/5.0 (compatible; Buzon)';
  final cookies = <String, String>{};
  // En qué paso va y qué código dio la web, para poder decir dónde ha fallado.
  String step = '';
  int? code;
  String get where => '(Paso: $step${code == null ? '' : ', código $code'}.)';
  _Session(this.web);

  Future<List<Person>> book(String user, String password) async {
    final (_, start) = await ask('portada', {});
    final (status, _) = await ask(
      'entrada',
      {},
      form: {
        '_task': 'login',
        '_action': 'login',
        '_timezone': '_default_',
        '_url': '',
        '_user': user,
        '_pass': password,
        '_token': token(start),
      },
    );
    // Si entra, lleva a otra página; si no, vuelve a enseñar el formulario.
    if (status != HttpStatus.found && status != HttpStatus.seeOther) {
      throw status == HttpStatus.ok || status == HttpStatus.unauthorized
          ? webDenied
          : const FormatException();
    }
    final (_, page) = await ask('contactos', {'_task': 'addressbook'});
    if (page.contains('id="login-form"')) throw const FormatException();
    final key = token(page);
    try {
      final (status, text) = await ask('descarga', {
        '_task': 'addressbook',
        '_action': 'export',
        '_source': '0',
        '_token': key,
      });
      final empty = text.trim().isEmpty;
      if (status != HttpStatus.ok ||
          !(empty || text.trimLeft().startsWith('BEGIN:VCARD'))) {
        throw const FormatException();
      }
      // Una libreta vacía, o sin ningún correo, también es una respuesta buena.
      return text.contains('EMAIL') ? parseBook(utf8.encode(text)) : const [];
    } finally {
      // El aviso debe hablar del paso que falló, no de este.
      final (failed, status) = (step, code);
      try {
        await ask('salida', {
          '_task': 'logout',
          '_token': key,
        }).timeout(const Duration(seconds: 5));
      } catch (_) {
        // La sesión caducará sola.
      }
      step = failed;
      code = status;
    }
  }

  // Código que la web exige en cada petición, para saber que sale de sus páginas.
  String token(String html) =>
      RegExp(r'(?:name="_token" value="|"request_token":")([^"]+)"')
          .firstMatch(html)?[1] ??
      (throw const FormatException());

  // No sigue redirecciones: la contraseña no debe acabar en otro sitio.
  Future<(int, String)> ask(
    String step,
    Map<String, String> query, {
    Map<String, String>? form,
  }) async {
    this.step = step;
    code = null;
    final uri = query.isEmpty ? web : web.replace(queryParameters: query);
    final request = await client.openUrl(form == null ? 'GET' : 'POST', uri)
      ..followRedirects = false;
    if (cookies.isNotEmpty) {
      request.headers.set(
        HttpHeaders.cookieHeader,
        [for (final c in cookies.entries) '${c.key}=${c.value}'].join('; '),
      );
    }
    if (form != null) {
      final body = utf8.encode(Uri(queryParameters: form).query);
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.contentLength = body.length;
      request.add(body);
    }
    final response = await request.close();
    code = response.statusCode;
    // A mano: `response.cookies` falla entero si una sola cookie no le gusta.
    for (final c in response.headers['set-cookie'] ?? const <String>[]) {
      final pair = c.split(';').first, i = pair.indexOf('=');
      if (i < 1) continue;
      final name = pair.substring(0, i).trim();
      if (_expired.hasMatch(c)) {
        cookies.remove(name);
      } else {
        cookies[name] = pair.substring(i + 1).trim();
      }
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > 5 * 1024 * 1024) throw const FormatException();
    }
    return (
      response.statusCode,
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }
}
