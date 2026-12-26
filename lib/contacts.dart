import 'dart:convert';

class Person {
  final String _name;
  final String email, origin;
  // Los de la web del correo: ESO1B, Claustro, Dpto.MAT…
  final List<String> groups;
  // Nombres de la libreta de su cuenta, por dirección. Se miran al enseñarlos, porque la
  // libreta puede llegar después que los mensajes.
  final Map<String, String> names;
  const Person(
    this._name,
    this.email,
    this.origin, [
    this.groups = const [],
    this.names = const {},
  ]);
  // Quien no trae nombre, o en su lugar trae el usuario, se llama como en la libreta.
  String get name {
    final own = _name.toLowerCase(), address = email.toLowerCase();
    final plain = own.isEmpty || own == address || own == address.split('@')[0];
    return plain ? names[address] ?? _name : _name;
  }

  // El nombre lo elige quien escribe. Si contiene otra dirección, se enseña la real.
  String get label {
    final rest = name.toLowerCase().replaceAll(email.toLowerCase(), '');
    return name.isEmpty || rest.contains(RegExp('[@＠﹫]')) ? email : name;
  }

  // Con su dirección, si se sabe cómo se llama.
  String get full => label == email ? email : '$name  ·  $email';
  // A quien está en la libreta le basta el nombre. De los demás se ve también la dirección,
  // porque el nombre lo ha elegido quien escribe.
  String get brief =>
      names[email.toLowerCase()] ?? (origin == 'Libreta' ? label : full);
  String get domain => email.split('@').last.toLowerCase();
  Map<String, Object> toJson() => {
    'name': name,
    'email': email,
    if (groups.isNotEmpty) 'groups': groups,
  };
  factory Person.from(Map data, String source) => Person(
    (data['name'] as String).trim(),
    (data['email'] as String).trim(),
    source,
    [...?data['groups'] as List?],
  );
  bool matches(String term) =>
      normalize('$name $email').contains(normalize(term));
  bool inGroup(String term) =>
      _short(term).length > 1 &&
      groups.any((g) => _short(g).contains(_short(term)));
}

// «ESO 1ºB», «eso1b» y «ESO1B» son el mismo grupo.
String _short(String text) =>
    normalize(text).replaceAll(RegExp('[^a-z0-9]'), '');

// Un grupo puesto en un mensaje. En el mensaje solo van las direcciones: con esto se vuelve
// a juntar al abrirlo otra vez. `total`: cuántos eran al elegirlo.
typedef Grouping = ({String name, int total, Set<String> emails});

String directions(int n) => n == 1 ? '1 dirección' : '$n direcciones';

// Grupos que coinciden, con su gente. Primero el que coincide entero.
List<(String, List<Person>)> findGroups(List<Person> book, String term) {
  final all = <String, List<Person>>{};
  for (final p in book.where((p) => p.inGroup(term))) {
    for (final g in p.groups.where((g) => _short(g).contains(_short(term)))) {
      all.putIfAbsent(g, () => []).add(p);
    }
  }
  int rank(String g) => _short(g) == _short(term)
      ? 0
      : _short(g).startsWith(_short(term))
      ? 1
      : 2;
  return [for (final e in all.entries) (e.key, e.value)]..sort((a, b) {
    final first = rank(a.$1).compareTo(rank(b.$1));
    return first != 0 ? first : normalize(a.$1).compareTo(normalize(b.$1));
  });
}

// La libreta guardada en el equipo.
List<Person> storedBook(String raw) => List.unmodifiable([
  for (final e in jsonDecode(raw) as List) Person.from(e, 'Libreta'),
]);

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
    if (old != null && old.groups.isNotEmpty && old.origin == p.origin) {
      final best = result[key]!;
      result[key] = Person(best.name, best.email, best.origin, [
        ...{...old.groups, ...p.groups},
      ]);
    }
  }
  return result.values.toList()
    ..sort((a, b) => normalize(a.label).compareTo(normalize(b.label)));
}

// vCard 3/4. Keep only the name, email and group fields, ignoring notes and photos.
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
  var groups = <String>[];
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
      groups = [];
      continue;
    }
    if (!active) continue;
    if (line.toUpperCase() == 'END:VCARD') {
      for (final address in addresses) {
        out.add(
          Person(fn.isNotEmpty ? fn : fallback, address, 'Libreta', groups),
        );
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
    if (field == 'CATEGORIES') {
      groups.addAll(
        value.split(RegExp(r'(?<!\\),')).map(clean).where((g) => g != ''),
      );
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
