import 'dart:convert';

import 'webmail.dart';

// La firma que haya puesta en la web, como texto y con su formato. Se lee de la página de
// redactar, que ya la trae preparada. No se cambia nada allí. Sin firma, están vacíos.
Future<({String text, String html})> downloadSignature(
  String user,
  String password, {
  Uri? web,
}) => WebSession.run(user, password, web: web, (session) async {
  final page = await session.page('firma', {
    '_task': 'mail',
    '_action': 'compose',
  });
  final from = RegExp(
    r'<select[^>]*name="_from".*?</select>',
    dotAll: true,
  ).firstMatch(page)?[0];
  if (from == null) throw const FormatException();
  // Con varias identidades, la que la web usaría.
  final own =
      RegExp(r'value="([^"]+)"[^>]*selected').firstMatch(from)?[1] ??
      RegExp(r'<option[^>]*value="([^"]+)"').firstMatch(from)?[1];
  // Sin ninguna firma, la web manda una lista vacía.
  return switch (_value(page, 'signatures')) {
    final Map all => switch (all[own]) {
      {'text': final String text, 'html': final String html} => (
        text: text,
        html: html,
      ),
      _ => (text: '', html: ''),
    },
    _ => (text: '', html: ''),
  };
});

// Un dato de los que la página deja preparados para su propio programa: `"nombre":valor`.
Object? _value(String page, String name) {
  final start = page.indexOf('"$name":');
  if (start < 0) return null;
  final from = start + name.length + 3;
  var depth = 0, quoted = false;
  for (var i = from; i < page.length; i++) {
    final c = page[i];
    if (quoted) {
      if (c == r'\') i++;
      if (c == '"') quoted = false;
    } else if (c == '"') {
      quoted = true;
    } else if (c == '{' || c == '[') {
      depth++;
    } else if ((c == '}' || c == ']') && --depth == 0) {
      return jsonDecode(page.substring(from, i + 1));
    }
  }
  throw const FormatException();
}

// Sin la raya que la separa del texto: esa la pone quien la use.
String withoutDashes(String sign) =>
    sign.replaceFirst(RegExp(r'^\s*--[- ]?[ \t]*(\r?\n|$)'), '').trim();
