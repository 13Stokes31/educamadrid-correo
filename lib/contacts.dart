import 'dart:convert';

class Person {
  final String name, email, origin;
  const Person(this.name, this.email, this.origin);
  // El nombre lo elige quien escribe. Si contiene otra dirección, se enseña la real.
  String get label {
    final rest = name.toLowerCase().replaceAll(email.toLowerCase(), '');
    return name.isEmpty || rest.contains(RegExp('[@＠﹫]')) ? email : name;
  }

  String get domain => email.split('@').last.toLowerCase();
  Map<String, String> toJson() => {'name': name, 'email': email};
  factory Person.from(Map data, String source) => Person(
    (data['name'] as String).trim(),
    (data['email'] as String).trim(),
    source,
  );
  bool matches(String term) =>
      normalize('$name $email').contains(normalize(term));
}

String normalize(String text) {
  const accents = 'áéíóúüñàèìòù';
  const base = 'aeiouunaeiou';
  var value = text.toLowerCase().trim();
  for (int i = 0; i < accents.length; i++) {
    value = value.replaceAll(accents[i], base[i]);
  }
  return value;
}

bool isAddress(String text) =>
    RegExp(r'^[^<>@\s,;]+@[^<>@\s,;]+\.[^<>@\s,;]+$').hasMatch(text);

List<Person> merge(Iterable<Person> entries, {String self = ''}) {
  final result = <String, Person>{};
  for (final p in entries) {
    final key = p.email.toLowerCase();
    if (key == self.toLowerCase() || !isAddress(key)) continue;
    final old = result[key];
    if (old == null ||
        (p.origin == 'Libreta' && old.origin != 'Libreta') ||
        (old.origin == p.origin &&
            p.name.isNotEmpty &&
            (old.name.isEmpty || p.origin == 'Libreta'))) {
      result[key] = p;
    }
  }
  return result.values.toList()
    ..sort((a, b) => normalize(a.label).compareTo(normalize(b.label)));
}

// vCard 3/4. Keep only the name and the email fields, ignoring notes and photos.
List<Person> parseBook(List<int> bytes) {
  if (bytes.length > 5 * 1024 * 1024) {
    throw const FormatException('El archivo supera los 5 MiB.');
  }
  final text = utf8
      .decode(bytes)
      .replaceAll(RegExp(r'\r?\n[ \t]'), '')
      // Roundcube exporta algunas fichas con el final pegado a la línea anterior.
      .replaceAll(
        RegExp(r'END:VCARD[ \t]*$', multiLine: true, caseSensitive: false),
        '\nEND:VCARD',
      );
  final out = <Person>[];
  var active = false;
  String fn = '', fallback = '';
  final addresses = <String>[];
  String clean(String s) => s
      .replaceAll(RegExp(r'\\[nN]'), ' ')
      .replaceAllMapped(RegExp(r'\\([,;\\])'), (m) => m[1]!)
      .trim();
  for (final line in const LineSplitter().convert(text)) {
    if (line.toUpperCase() == 'BEGIN:VCARD') {
      if (active) throw const FormatException('Hay una ficha incompleta.');
      active = true;
      fn = '';
      fallback = '';
      addresses.clear();
      continue;
    }
    if (!active) continue;
    if (line.toUpperCase() == 'END:VCARD') {
      for (final address in addresses) {
        out.add(Person(fn.isNotEmpty ? fn : fallback, address, 'Libreta'));
      }
      active = false;
      continue;
    }
    final pos = line.indexOf(':');
    if (pos < 1) continue;
    final meta = line.substring(0, pos).toUpperCase();
    if (meta.contains('ENCODING=')) continue;
    final field = meta.split(';').first.split('.').last;
    final value = line.substring(pos + 1);
    if (field == 'FN') fn = clean(value);
    if (field == 'N') {
      final parts = value.split(';');
      fallback = clean([if (parts.length > 1) parts[1], parts.first].join(' '));
    }
    if (field == 'EMAIL') {
      addresses.add(
        clean(value).replaceFirst(RegExp('^mailto:', caseSensitive: false), ''),
      );
    }
  }
  if (active) throw const FormatException('La última ficha está incompleta.');
  final book = merge(out);
  if (book.isEmpty) {
    throw const FormatException('No hay correos válidos en esta libreta VCF.');
  }
  return List.unmodifiable(book);
}

// Only compose uses these suggestions. Keep the order supplied by IMAP.
List<Person> recentOnly(List<Person> book, Iterable<Person> sent, String self) {
  final seen = {
    self.toLowerCase(),
    for (final p in book) p.email.toLowerCase(),
  };
  return List.unmodifiable([
    for (final p in sent)
      if (p.email.isNotEmpty && seen.add(p.email.toLowerCase())) p,
  ]);
}
