import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'contacts.dart';

// Lo que se ha puesto en un campo: una persona o, con nombre, un grupo y su gente.
class Entry {
  final String group;
  final int total;
  final List<Person> people;
  Entry(this.people, [this.group = '', int? total])
    : total = total ?? people.length;
  // Si se ha quitado a alguien del grupo, también lo dice.
  String get label => group.isEmpty
      ? people.single.brief
      : people.length == total
      ? '$group · $total'
      : '$group · ${people.length} de $total';
}

String _key(Person p) => p.email.toLowerCase();

// Direcciones de un campo: las ya puestas y lo que se está escribiendo.
class Addresses {
  final List<Entry> chosen;
  // Los de la libreta de la cuenta que envía, para quien se escribe a mano.
  Map<String, String> names;
  final text = TextEditingController();
  final focus = FocusNode();
  Addresses(Iterable<Person> initial, [this.names = const {}])
    : chosen = [
        for (final p in initial) Entry([p]),
      ];

  bool has(Person p) =>
      chosen.any((e) => e.people.any((x) => _key(x) == _key(p)));
  void add(Person p) => has(p) ? null : chosen.add(Entry([p]));
  // Entra entero aunque alguien ya esté puesto: si se quita lo otro, no falta nadie. Al
  // enviar no se repite ninguna dirección.
  void addGroup(String name, List<Person> people) {
    final i = chosen.indexWhere((e) => e.group == name);
    final entry = Entry([...people], name);
    i < 0 ? chosen.add(entry) : chosen[i] = entry;
  }

  // A quien se quita no le debe llegar: también sale de los otros grupos del campo.
  void remove(Person p) {
    for (final e in chosen) {
      e.people.removeWhere((x) => _key(x) == _key(p));
    }
    chosen.removeWhere((e) => e.people.isEmpty);
  }

  List<Grouping> get groups => [
    for (final e in chosen)
      if (e.group.isNotEmpty)
        (name: e.group, total: e.total, emails: {...e.people.map(_key)}),
  ];
  // Junta otra vez los grupos de un mensaje que se vuelve a abrir.
  void regroup(List<Grouping> groups) {
    final all = this.all;
    for (final g in groups) {
      final people = [...all.where((p) => g.emails.contains(_key(p)))];
      if (people.isEmpty) continue;
      chosen
        ..removeWhere(
          (e) => e.group.isEmpty && g.emails.contains(_key(e.people.single)),
        )
        ..add(Entry(people, g.name, g.total));
    }
  }

  // Las direcciones completas del texto y lo que no lo es.
  (List<Person>, List<String>) get _written {
    final good = <Person>[], rest = <String>[];
    for (final piece in text.text.split(RegExp(r'[,;\n]'))) {
      // «Ana <ana@example.org>», como lo copian otros programas.
      final both = RegExp('^(.*)<([^<>]*)>').firstMatch(piece);
      final email = (both?[2] ?? piece).trim();
      final name = (both?[1] ?? '').replaceAll('"', '').trim();
      isAddress(email)
          ? good.add(Person(name, email, '', const [], names))
          : rest.add(piece.trim());
    }
    return (good, rest);
  }

  // Todas las direcciones sin repetir, también las que se acaban de escribir.
  List<Person> get all => [
    ...{
      for (final p in [...chosen.expand((e) => e.people), ..._written.$1])
        _key(p): p,
    }.values,
  ];

  // Pasa a la lista las direcciones completas del texto. Lo que no lo sea se queda.
  void commit() {
    final (good, rest) = _written;
    good.forEach(add);
    text.text = rest.where((r) => r.isNotEmpty).join(', ');
  }

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

// Campo de destinatarios: cada dirección es una ficha que se puede quitar.
class AddressField extends StatefulWidget {
  final String label;
  final Addresses addresses;
  final List<Person> contacts, recent;
  final bool enabled;
  final Widget? action;
  const AddressField(
    this.label,
    this.addresses, {
    required this.contacts,
    required this.recent,
    this.enabled = true,
    this.action,
    super.key,
  });
  @override
  State<AddressField> createState() => _AddressField();
}

class _AddressField extends State<AddressField> {
  Addresses get at => widget.addresses;
  // Con muchas direcciones, como al responder a todos, se enseñan unas pocas.
  static const few = 6;
  bool all = false;
  // Grupos desplegados.
  final open = <String>{};
  bool get folded => !all && at.chosen.length > few + 2;
  @override
  void initState() {
    super.initState();
    at.focus.addListener(focused);
    at.focus.onKeyEvent = (_, event) {
      // Borrar con el campo vacío quita la última dirección.
      if (event is! KeyDownEvent ||
          event.logicalKey != LogicalKeyboardKey.backspace ||
          at.text.text.isNotEmpty ||
          at.chosen.isEmpty) {
        return KeyEventResult.ignored;
      }
      // Las que no se ven no se borran: primero se enseñan.
      setState(() => folded ? all = true : at.chosen.removeLast());
      return KeyEventResult.handled;
    };
  }

  @override
  void dispose() {
    at.focus.removeListener(focused);
    super.dispose();
  }

  void focused() => setState(() {
    if (!at.focus.hasFocus) at.commit();
  });

  void typed(String value) => setState(() {
    if (value.contains(RegExp(r'[,;\n]')) ||
        (value.endsWith(' ') && isAddress(value.trim()))) {
      at.commit();
    }
  });

  void pick(VoidCallback add) => setState(() {
    add();
    at.text.clear();
    at.focus.requestFocus();
  });

  List<Person> found(List<Person> people, int limit) => people
      .where((p) => p.matches(at.text.text) && !at.has(p))
      .take(limit)
      .toList();

  // Un grupo es una ficha. Al pulsarla se ve quién hay dentro, y se puede quitar a alguien.
  List<Widget> group(Entry e) {
    final c = Theme.of(context).colorScheme;
    final shown = open.contains(e.group);
    return [
      InputChip(
        avatar: Icon(
          shown ? Icons.expand_less : Icons.expand_more,
          color: c.onSecondaryContainer,
        ),
        label: Text(e.label),
        labelStyle: TextStyle(
          color: c.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
        backgroundColor: c.secondaryContainer,
        side: BorderSide.none,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        tooltip: shown ? 'Plegar' : 'Ver quién hay en el grupo',
        onPressed: () =>
            setState(() => shown ? open.remove(e.group) : open.add(e.group)),
        deleteButtonTooltipMessage: 'Quitar el grupo',
        onDeleted: widget.enabled
            ? () => setState(() => at.chosen.remove(e))
            : null,
      ),
      if (shown)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: c.secondaryContainer, width: 3),
            ),
          ),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final p in e.people) chip(p)],
          ),
        ),
    ];
  }

  Widget chip(Person p) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: p.email,
      // Con el dedo basta con tocar la ficha; con el ratón, ponerse encima.
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      child: InputChip(
        label: Text(p.brief),
        labelStyle: TextStyle(color: c.onSecondaryContainer),
        backgroundColor: c.secondaryContainer,
        side: BorderSide.none,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        deleteButtonTooltipMessage: 'Quitar',
        onDeleted: widget.enabled ? () => setState(() => at.remove(p)) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final searching = at.focus.hasFocus && at.text.text.trim().isNotEmpty;
    // Cada sugerencia: título, detalle y qué añade.
    List<(String, String, VoidCallback)> one(List<Person> people) => [
      for (final p in people)
        (p.label, p.name.isEmpty ? '' : p.email, () => at.add(p)),
    ];
    final sections = [
      if (searching) ...[
        ('Contactos', Icons.contacts_outlined, one(found(widget.contacts, 5))),
        // Detrás de las personas: Intro elige lo primero y un grupo son muchas.
        (
          'Grupos',
          Icons.groups_outlined,
          [
            for (final (name, people) in findGroups(
              widget.contacts,
              at.text.text,
            ).take(6))
              (
                name,
                directions(people.length),
                () => at.addGroup(name, people),
              ),
          ],
        ),
        ('Enviados recientes', Icons.history, one(found(widget.recent, 4))),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: widget.enabled ? at.focus.requestFocus : null,
          child: InputDecorator(
            isFocused: at.focus.hasFocus,
            isEmpty: at.chosen.isEmpty && at.text.text.isEmpty,
            decoration: InputDecoration(
              labelText: widget.label,
              suffixIcon: widget.action,
              enabled: widget.enabled,
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final e in at.chosen.take(folded ? few : at.chosen.length))
                  if (e.group.isEmpty) chip(e.people.single) else ...group(e),
                if (folded)
                  ActionChip(
                    label: Text('y ${at.chosen.length - few} más'),
                    tooltip: 'Ver todas',
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onPressed: () => setState(() => all = true),
                  ),
                IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 90),
                    child: TextField(
                      controller: at.text,
                      focusNode: at.focus,
                      enabled: widget.enabled,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      // El borde es el del campo entero.
                      decoration: const InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                      ),
                      onChanged: typed,
                      // Intro pone la dirección o, si no está completa, la primera sugerencia.
                      onSubmitted: (value) {
                        final first = sections.expand((s) => s.$3).firstOrNull;
                        if (!isAddress(value.trim()) && first != null) {
                          pick(first.$3);
                        } else {
                          setState(at.commit);
                          at.focus.requestFocus();
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Pulsar una sugerencia no cuenta como salir del campo.
        TextFieldTapRegion(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (title, icon, rows) in sections)
                if (rows.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                    child: Row(
                      children: [
                        Icon(icon, size: 17, color: c.primary),
                        const SizedBox(width: 8),
                        Text(
                          title,
                          style: TextStyle(
                            color: c.primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final (name, detail, add) in rows)
                    ListTile(
                      title: Text(name),
                      subtitle: detail.isEmpty ? null : Text(detail),
                      onTap: () => pick(add),
                    ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

// A quién más iba un mensaje. Se enseñan unos pocos y, al pulsar, todos.
class RecipientLine extends StatefulWidget {
  final String label;
  final List<Person> people;
  const RecipientLine(this.label, this.people, {super.key});
  @override
  State<RecipientLine> createState() => _RecipientLine();
}

class _RecipientLine extends State<RecipientLine> {
  bool all = false;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final soft = TextStyle(fontSize: 14, color: c.onSurfaceVariant);
    final short = widget.people.take(3).map((p) => p.label).join(', ');
    final more = widget.people.length - 3;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: all
          ? SelectableText(
              '${widget.label}:\n${widget.people.map((p) => p.full).join('\n')}',
              style: soft,
            )
          : InkWell(
              onTap: () => setState(() => all = true),
              borderRadius: BorderRadius.circular(6),
              child: Text(
                '${widget.label}: $short${more > 0 ? ' y $more más' : ''}',
                style: soft,
              ),
            ),
    );
  }
}
