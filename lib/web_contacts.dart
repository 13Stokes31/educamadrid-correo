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
    throw webDown;
  } on IOException {
    throw webDown;
  } on FormatException {
    throw webChanged;
  } finally {
    session.client.close(force: true);
  }
}

class _Session {
  final Uri web;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Mozilla/5.0 (compatible; Buzon)';
  final cookies = <String, String>{};
  _Session(this.web);

  Future<List<Person>> book(String user, String password) async {
    final (_, start) = await ask({});
    final (status, _) = await ask(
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
          : webChanged;
    }
    final (_, page) = await ask({'_task': 'addressbook'});
    if (page.contains('id="login-form"')) throw webChanged;
    final key = token(page);
    try {
      final (status, text) = await ask({
        '_task': 'addressbook',
        '_action': 'export',
        '_source': '0',
        '_token': key,
      });
      final empty = text.trim().isEmpty;
      if (status != HttpStatus.ok ||
          !(empty || text.trimLeft().startsWith('BEGIN:VCARD'))) {
        throw webChanged;
      }
      // Una libreta vacía, o sin ningún correo, también es una respuesta buena.
      return text.contains('EMAIL') ? parseBook(utf8.encode(text)) : const [];
    } finally {
      try {
        await ask({'_task': 'logout', '_token': key})
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // La sesión caducará sola.
      }
    }
  }

  // Código que la web exige en cada petición, para saber que sale de sus páginas.
  String token(String html) =>
      RegExp(r'(?:name="_token" value="|"request_token":")([^"]+)"')
          .firstMatch(html)?[1] ??
      (throw webChanged);

  // No sigue redirecciones: la contraseña no debe acabar en otro sitio.
  Future<(int, String)> ask(
    Map<String, String> query, {
    Map<String, String>? form,
  }) async {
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
    for (final c in response.cookies) {
      cookies[c.name] = c.value;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > 5 * 1024 * 1024) throw webChanged;
    }
    return (
      response.statusCode,
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }
}
