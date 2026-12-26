import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'contacts.dart';

// Direcciones de un campo: las ya puestas y lo que se está escribiendo.
class Addresses {
  final List<Person> chosen;
  // Los de la libreta de la cuenta que envía, para quien se escribe a mano.
  Map<String, String> names;
  final text = TextEditingController();
  final focus = FocusNode();
  Addresses(Iterable<Person> initial, [this.names = const {}])
    : chosen = [...initial];

  bool has(Person p) =>
      chosen.any((x) => x.email.toLowerCase() == p.email.toLowerCase());
  void add(Person p) => has(p) ? null : chosen.add(p);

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

  // Todas las direcciones, también las que se acaban de escribir.
  List<Person> get all => [...chosen, ..._written.$1];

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
  // Con muchas direcciones, como al elegir un grupo, se enseñan unas pocas.
  static const few = 6;
  bool all = false;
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

  void pick(List<Person> people) => setState(() {
    people.forEach(at.add);
    at.text.clear();
    at.focus.requestFocus();
  });

  List<Person> found(List<Person> people, int limit) => people
      .where((p) => p.matches(at.text.text) && !at.has(p))
      .take(limit)
      .toList();

  Widget chip(Person p, VoidCallback remove) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: p.email,
      // Con el dedo basta con tocar la ficha; con el ratón, ponerse encima.
      triggerMode: TooltipTriggerMode.tap,
      child: InputChip(
        label: Text(p.brief),
        labelStyle: TextStyle(color: c.onSecondaryContainer),
        backgroundColor: c.secondaryContainer,
        side: BorderSide.none,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        deleteButtonTooltipMessage: 'Quitar',
        onDeleted: widget.enabled ? () => setState(remove) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final searching = at.focus.hasFocus && at.text.text.trim().isNotEmpty;
    // Cada sugerencia: título, detalle y a quién añade.
    List<(String, String, List<Person>)> one(List<Person> people) => [
      for (final p in people) (p.label, p.name.isEmpty ? '' : p.email, [p]),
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
              (name, directions(people.length), people),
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
                for (final p in at.chosen.take(folded ? few : at.chosen.length))
                  chip(p, () => at.chosen.remove(p)),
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
                  for (final (name, detail, people) in rows)
                    ListTile(
                      title: Text(name),
                      subtitle: detail.isEmpty ? null : Text(detail),
                      onTap: () => pick(people),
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
