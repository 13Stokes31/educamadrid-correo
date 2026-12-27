import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'contacts.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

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

// Campo de destinatarios: cada persona es una ficha que se puede quitar, y cada grupo, una
// sola. Las sugerencias salen encima de lo de abajo, sin moverlo.
class AddressField extends StatefulWidget {
  final String label;
  final Addresses addresses;
  final List<Person> contacts, recent;
  final bool enabled;
  final Widget? action;
  final String hint;
  const AddressField(
    this.label,
    this.addresses, {
    required this.contacts,
    required this.recent,
    this.enabled = true,
    this.action,
    this.hint = '',
    super.key,
  });
  @override
  State<AddressField> createState() => _AddressField();
}

// Una sugerencia: su dibujo, título, detalle y lo que añade.
typedef _Offer = ({Widget face, String name, String detail, VoidCallback add});

class _AddressField extends State<AddressField> {
  Addresses get at => widget.addresses;
  // Con muchas direcciones, como al responder a todos, se enseñan unas pocas.
  static const few = 6;
  bool all = false;
  bool get folded => !all && at.chosen.length > few + 2;
  final below = OverlayPortalController()..show();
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

  // Quién hay en un grupo, para quitar a quien no se quiera.
  void inside(BuildContext chip, String group) => showPop<void>(
    chip,
    width: 290,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, again) {
        final e = at.chosen.where((e) => e.group == group).firstOrNull;
        if (e == null) return const SizedBox.shrink();
        final t = Tones.of(ctx);
        final big = roomy(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: Text.rich(
                TextSpan(
                  text: group,
                  children: [
                    TextSpan(
                      text: '  ${directions(e.people.length)}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: t.soft,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  fontSize: big ? 17 : 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: big ? 345 : 270),
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (final p in e.people)
                      Tooltip(
                        message: p.email,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 3, 4, 3),
                          child: Row(
                            children: [
                              Avatar(p.label, size: big ? 32 : 26),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  p.brief,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: big ? 16 : 14),
                                ),
                              ),
                              RoundButton(
                                Glyph.close,
                                'Quitar a ${p.label}',
                                () {
                                  setState(() => at.remove(p));
                                  at.chosen.any((e) => e.group == group)
                                      ? again(() {})
                                      : Navigator.pop(ctx);
                                },
                                size: big ? 40 : 30,
                                icon: big ? 17 : 14,
                                color: t.soft,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget chip(Entry e) {
    final t = Tones.of(context);
    final big = roomy(context);
    final group = e.group.isNotEmpty;
    final body = Builder(
      builder: (chip) => InputChip(
        avatar: group ? Ico(Glyph.people, size: 16, color: t.ink) : null,
        label: Text(e.label),
        labelStyle: TextStyle(
          fontFamily: 'Geist',
          fontSize: big ? 15 : 14,
          height: 1.3,
          color: t.ink,
          fontWeight: group ? FontWeight.w600 : FontWeight.w500,
        ),
        backgroundColor: t.chip,
        disabledColor: t.chip,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: big ? 8 : 3),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        tooltip: group ? 'Ver quién hay en el grupo' : null,
        onPressed: group && widget.enabled ? () => inside(chip, e.group) : null,
        deleteIcon: Ico(Glyph.close, size: 13, color: t.soft, weight: 2),
        deleteButtonTooltipMessage: group ? 'Quitar el grupo' : 'Quitar',
        onDeleted: widget.enabled
            ? () => setState(
                () => group ? at.chosen.remove(e) : at.remove(e.people.single),
              )
            : null,
      ),
    );
    if (group) return body;
    return Tooltip(
      message: e.people.single.email,
      // Con el dedo basta con tocar la ficha; con el ratón, ponerse encima.
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      child: body,
    );
  }

  List<(String, List<_Offer>)> offers() {
    if (!at.focus.hasFocus || at.text.text.trim().isEmpty) return const [];
    final size = roomy(context) ? 32.0 : 26.0;
    List<_Offer> one(List<Person> people) => [
      for (final p in people)
        (
          face: Avatar(p.label, size: size),
          name: p.label,
          detail: p.label == p.email ? '' : p.email,
          add: () => at.add(p),
        ),
    ];
    return [
      for (final (title, rows) in [
        ('Contactos', one(found(widget.contacts, 5))),
        // Detrás de las personas: Intro elige lo primero y un grupo son muchas.
        (
          'Grupos',
          [
            for (final (name, people) in findGroups(
              widget.contacts,
              at.text.text,
            ).take(6))
              (
                face: Disc(Glyph.people, size: size),
                name: name,
                detail: directions(people.length),
                add: () => at.addGroup(name, people),
              ),
          ],
        ),
        ('Enviados recientes', one(found(widget.recent, 4))),
      ])
        if (rows.isNotEmpty) (title, rows),
    ];
  }

  Widget offered(OverlayChildLayoutInfo info) {
    final sections = offers();
    if (sections.isEmpty) return const SizedBox.shrink();
    final t = Tones.of(context);
    final big = roomy(context);
    final spot = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset(0, info.childSize.height),
    );
    // El teclado del móvil tapa la parte de abajo.
    final keyboard = MediaQueryData.fromView(View.of(context));
    final room =
        info.overlaySize.height - keyboard.viewInsets.bottom - spot.dy - 12;
    return Positioned(
      left: spot.dx + (big ? 0 : 48),
      top: spot.dy + 2,
      width: big ? info.childSize.width : 340,
      // Pulsar una sugerencia no cuenta como salir del campo.
      child: TextFieldTapRegion(
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          elevation: 8,
          shadowColor: Tones.shadow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: t.edge),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: room.clamp(120, 420)),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(6),
              children: [
                for (final (i, (title, rows)) in sections.indexed) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(10, i == 0 ? 5 : 11, 10, 4),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: t.soft,
                      ),
                    ),
                  ),
                  for (final (j, o) in rows.indexed)
                    InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => pick(o.add),
                      child: Ink(
                        // Lo que elige Intro.
                        decoration: BoxDecoration(
                          color: i == 0 && j == 0 ? t.chip : null,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: big ? 7 : 5,
                        ),
                        child: Row(
                          children: [
                            o.face,
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    o.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: big ? 15 : 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if (o.detail.isNotEmpty)
                                    Text(
                                      o.detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: t.soft,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final big = roomy(context);
    final empty = at.chosen.isEmpty && at.text.text.isEmpty;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: below,
      overlayChildBuilder: (_, info) => offered(info),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? at.focus.requestFocus : null,
        child: Semantics(
          container: true,
          label: widget.label,
          child: FieldRow(
            widget.label,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final e in at.chosen.take(folded ? few : at.chosen.length))
                  chip(e),
                if (folded)
                  SmallLink(
                    'y ${at.chosen.length - few} más',
                    () => setState(() => all = true),
                  ),
                IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: empty && widget.hint.isNotEmpty ? 200 : 60,
                      minHeight: big ? 36 : 30,
                    ),
                    child: Center(
                      child: TextField(
                        controller: at.text,
                        focusNode: at.focus,
                        enabled: widget.enabled,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        style: TextStyle(fontSize: big ? 16 : 14, height: 1.3),
                        decoration: bare(empty ? widget.hint : ''),
                        onChanged: typed,
                        // Intro pone la dirección o, si no está completa, la primera
                        // sugerencia.
                        onSubmitted: (value) {
                          final first = offers()
                              .expand((s) => s.$2)
                              .firstOrNull;
                          if (!isAddress(value.trim()) && first != null) {
                            pick(first.add);
                          } else {
                            setState(at.commit);
                            at.focus.requestFocus();
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            end: widget.action,
          ),
        ),
      ),
    );
  }
}
