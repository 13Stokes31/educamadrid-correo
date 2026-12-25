import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// Sesión en la web del correo de EducaMadrid, que funciona con Roundcube 1.7. Sirve para lo
// que IMAP y SMTP no dan: la libreta y los envíos programados. Se entra como lo haría el
// navegador, se hace una sola cosa y se cierra la sesión.
final webmail = Uri.parse('https://correoweb.educa.madrid.org/');

const webDenied =
    'La web del correo no ha aceptado el usuario o la contraseña.';
const webDown =
    'No se pudo conectar con la web del correo. Comprueba la red e inténtalo más tarde.';
const webSlow =
    'La web del correo está tardando demasiado. Inténtalo más tarde.';
const webChanged = 'La web del correo no ha respondido como se esperaba.';

final _expired = RegExp(r';\s*max-age=(0|-\d+)\s*(;|$)', caseSensitive: false);

class WebSession {
  final Uri web;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Mozilla/5.0 (compatible; Buzon)';
  final _cookies = <String, String>{};
  // Código que la web exige en cada petición, para saber que sale de sus páginas.
  String key = '';
  // En qué paso va y qué código dio la web, para poder decir dónde ha fallado.
  String step = '';
  int? code;
  String get where => '(Paso: $step${code == null ? '' : ', código $code'}.)';
  WebSession._(this.web);

  static Future<T> run<T>(
    String user,
    String password,
    Future<T> Function(WebSession) task, {
    Uri? web,
    Duration limit = const Duration(seconds: 60),
  }) async {
    final session = WebSession._(web ?? webmail);
    try {
      return await session._whole(user, password, task).timeout(limit);
    } on TimeoutException {
      throw '$webSlow ${session.where}';
    } on IOException {
      throw '$webDown ${session.where}';
    } on FormatException {
      throw '$webChanged ${session.where}';
    } finally {
      session._client.close(force: true);
    }
  }

  Future<T> _whole<T>(
    String user,
    String password,
    Future<T> Function(WebSession) task,
  ) async {
    final start = await ask('portada', {});
    final entry = await ask(
      'entrada',
      {},
      form: {
        '_task': 'login',
        '_action': 'login',
        '_timezone': '_default_',
        '_url': '',
        '_user': user,
        '_pass': password,
        '_token': token(start.text),
      },
    );
    // Si entra, lleva a otra página; si no, vuelve a enseñar el formulario.
    if (entry.next == null) {
      throw entry.code == HttpStatus.ok || entry.code == HttpStatus.unauthorized
          ? webDenied
          : const FormatException();
    }
    try {
      return await task(this);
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

  // Abre una página de la web y se queda con su código.
  Future<String> page(String step, Map<String, String> query) async {
    var answer = await ask(step, query);
    // Solo se siguen las direcciones de la propia web.
    if (answer.next case final next? when next.host == web.host) {
      answer = await ask(step, next.queryParameters);
    }
    if (answer.code != HttpStatus.ok ||
        answer.text.contains('id="login-form"')) {
      throw const FormatException();
    }
    key = token(answer.text);
    return answer.text;
  }

  String token(String html) =>
      RegExp(r'(?:name="_token" value="|"request_token":")([^"]+)"')
          .firstMatch(html)?[1] ??
      (throw const FormatException());

  // Con `ajax` la web contesta en JSON y, sin él, con una página: igual que al navegador.
  // No sigue redirecciones: la contraseña no debe acabar en otro sitio.
  Future<({int code, String text, Uri? next})> ask(
    String step,
    Map<String, String> query, {
    Map<String, String>? form,
    ({String name, Uint8List data})? file,
    bool ajax = false,
  }) async {
    this.step = step;
    code = null;
    final uri = query.isEmpty ? web : web.replace(queryParameters: query);
    final post = form != null || file != null;
    final request = await _client.openUrl(post ? 'POST' : 'GET', uri)
      ..followRedirects = false;
    if (_cookies.isNotEmpty) {
      request.headers.set(
        HttpHeaders.cookieHeader,
        [for (final c in _cookies.entries) '${c.key}=${c.value}'].join('; '),
      );
    }
    if (post) {
      if (ajax) request.headers.set('X-Roundcube-Request', key);
      final (type, body) = file == null
          ? (
              'application/x-www-form-urlencoded',
              utf8.encode(Uri(queryParameters: form).query),
            )
          : _upload(file.name, file.data);
      request.headers.set(HttpHeaders.contentTypeHeader, type);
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
        _cookies.remove(name);
      } else {
        _cookies[name] = pair.substring(i + 1).trim();
      }
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > 5 * 1024 * 1024) throw const FormatException();
    }
    final to = response.isRedirect || response.statusCode == HttpStatus.found
        ? response.headers.value(HttpHeaders.locationHeader)
        : null;
    return (
      code: response.statusCode,
      text: utf8.decode(bytes.takeBytes(), allowMalformed: true),
      next: to == null ? null : web.resolve(to),
    );
  }

  static (String, Uint8List) _upload(String name, Uint8List data) {
    final mark = 'buzon-${DateTime.now().microsecondsSinceEpoch}';
    final safe = name.replaceAll(RegExp(r'[\r\n"\\]'), '_');
    return (
      'multipart/form-data; boundary=$mark',
      (BytesBuilder(copy: false)
            ..add(
              utf8.encode(
                '--$mark\r\nContent-Disposition: form-data; name="_attachments[]"; '
                'filename="$safe"\r\nContent-Type: application/octet-stream\r\n\r\n',
              ),
            )
            ..add(data)
            ..add(utf8.encode('\r\n--$mark--\r\n')))
          .takeBytes(),
    );
  }
}
