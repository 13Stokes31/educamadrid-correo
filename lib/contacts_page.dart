import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import 'contacts.dart';
import 'icons.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// Lo que se ha elegido en los contactos: alguien o un grupo entero.
class ContactPick {
  final String name;
  final List<Person> people;
  final bool group;
  const ContactPick.person(this.name, this.people) : group = false;
  const ContactPick.group(this.name, this.people) : group = true;
}

// Los grupos de una libreta, con su gente, por orden alfabético.
List<ContactPick> groupsOf(List<Person> book) {
  final all = <String, List<Person>>{};
  for (final p in book) {
    for (final g in p.groups) {
      all.putIfAbsent(g, () => []).add(p);
    }
  }
  return [for (final e in all.entries) ContactPick.group(e.key, e.value)]
    ..sort((a, b) => normalize(a.name).compareTo(normalize(b.name)));
}

// La lista de los contactos, que vienen de la web del correo y aquí solo se leen.
class ContactsList extends StatefulWidget {
  final Account account;
  final bool syncing;
  final VoidCallback? onSync, onFile;
  final ContactPick? chosen;
  final void Function(ContactPick card) onPick;
  final VoidCallback? back;
  final Widget? first;
  const ContactsList({
    required this.account,
    required this.syncing,
    required this.onSync,
    required this.onFile,
    required this.chosen,
    required this.onPick,
    this.back,
    this.first,
    super.key,
  });
  @override
  State<ContactsList> createState() => ContactsListState();
}

class ContactsListState extends State<ContactsList> {
  bool teams = false, seeking = false;
  final search = TextEditingController();
  final focus = FocusNode();
  @override
  void dispose() {
    search.dispose();
    focus.dispose();
    super.dispose();
  }

  void seek() {
    setState(() => seeking = true);
    focus.requestFocus();
  }

  // Dice si había algo que cerrar.
  bool forget() {
    if (!seeking) return false;
    setState(() {
      seeking = false;
      search.clear();
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final a = widget.account;
    final term = search.text.trim();
    final people = [
      for (final p in a.book)
        if (term.isEmpty || p.matches(term) || p.inGroup(term)) p,
    ];
    final groups = groupsOf(a.book)
        .where((g) => normalize(g.name).contains(normalize(term)))
        .toList();
    final rows = <Widget Function()>[];
    if (teams) {
      for (final g in groups) {
        rows.add(
          () => _entry(
            g,
            (on) => Disc(
              Glyph.people,
              size: big ? 42 : 34,
              back: on ? Tones.tagOnSolid : null,
              ink: on ? Tones.onSolid : null,
            ),
            directions(g.people.length),
          ),
        );
      }
    } else {
      var last = '';
      for (final p in people) {
        final plain = normalize(p.label);
        final letter = plain.isEmpty ? '#' : plain[0].toUpperCase();
        if (letter != last) rows.add(() => GroupTitle(letter));
        last = letter;
        rows.add(
          () => _entry(
            ContactPick.person(p.label, [p]),
            (on) => Avatar(p.label, size: big ? 42 : 34, ring: on),
            p.label == p.email ? '' : p.email,
          ),
        );
      }
    }
    return ColoredBox(
      color: t.list,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Header(
            'Contactos',
            first: seeking
                ? null
                : widget.back == null
                ? widget.first
                : RoundButton(
                    Glyph.back,
                    'Volver',
                    widget.back,
                    size: 46,
                    icon: 22,
                  ),
            middle: seeking
                ? SearchBox(
                    controller: search,
                    focus: focus,
                    hint: 'Nombre, dirección o grupo',
                    onChanged: (_) => setState(() {}),
                    onClose: forget,
                  )
                : null,
            end: [
              if (!seeking) ...[
                if (widget.onFile != null)
                  MenuButton(
                    right: true,
                    blocks: () => [
                      [
                        Act(
                          Glyph.download,
                          'Abrir un archivo VCF',
                          widget.onFile,
                        ),
                      ],
                    ],
                    builder: (open, press) => RoundButton.of(
                      context,
                      Glyph.more,
                      'Más',
                      press,
                      on: open,
                    ),
                  ),
                RoundButton.of(
                  context,
                  Glyph.search,
                  'Buscar en los contactos',
                  seek,
                ),
              ],
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              big ? 10 : 12,
              big ? 10 : 9,
              big ? 10 : 12,
              4,
            ),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.light
                    ? t.read
                    : t.shade,
                borderRadius: BorderRadius.circular(25),
              ),
              child: Row(
                spacing: 2,
                children: [
                  _tab('Personas', people.length, false),
                  _tab('Grupos', groups.length, true),
                ],
              ),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        term.isNotEmpty
                            ? 'Nada con «$term».'
                            : widget.syncing
                            ? 'Trayendo los contactos de la web…'
                            : teams
                            ? 'No hay grupos en la web del correo.'
                            : 'No hay contactos.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: t.soft),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      big ? 10 : 12,
                      big ? 3 : 2,
                      big ? 10 : 12,
                      12,
                    ),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => SizedBox(height: big ? 7 : 6),
                    itemBuilder: (_, i) => rows[i](),
                  ),
          ),
          _foot(),
        ],
      ),
    );
  }

  Widget _tab(String label, int count, bool teams) {
    final t = Tones.of(context);
    final big = roomy(context);
    final on = teams == this.teams;
    final light = Theme.of(context).brightness == Brightness.light;
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        child: Material(
          color: !on
              ? Colors.transparent
              : light
              ? t.paper
              : t.edge,
          elevation: on ? 1 : 0,
          shadowColor: Tones.shadow,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => this.teams = teams),
            child: SizedBox(
              height: big ? 42 : 32,
              child: Center(
                child: Text.rich(
                  TextSpan(
                    text: label,
                    children: [
                      TextSpan(
                        text: '  $count',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: t.soft,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: big ? 15 : 14,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(ContactPick card, Widget Function(bool on) face, String sub) {
    final t = Tones.of(context);
    final big = roomy(context);
    final now = widget.chosen;
    final on =
        now != null &&
        now.group == card.group &&
        now.name == card.name &&
        now.people.first.email == card.people.first.email;
    return Material(
      color: on ? t.solid : t.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: on ? t.solid : t.line),
      ),
      child: InkWell(
        onTap: () => widget.onPick(card),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: big ? 60 : 50),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: big ? 14 : 12,
              vertical: 6,
            ),
            child: Row(
              children: [
                face(on),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        card.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: big ? 16 : 14,
                          fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                          color: on ? Tones.onSolid : t.ink,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: big ? 14 : 13,
                            color: on ? Tones.softOnSolid : t.soft,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _foot() {
    final t = Tones.of(context);
    final big = roomy(context);
    final a = widget.account;
    final says = a.demo
        ? 'Contactos de ejemplo'
        : widget.syncing
        ? 'Actualizando…'
        : switch (a.synced) {
            final at? => 'Actualizados ${when(at)}',
            null when a.syncTried == null => 'Aún no se han traído',
            null => 'No se han podido traer',
          };
    return Container(
      constraints: BoxConstraints(minHeight: big ? 60 : 51),
      padding: EdgeInsets.fromLTRB(18, 4, big ? 10 : 8, 4),
      decoration: BoxDecoration(
        color: t.paper,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 1,
              children: [
                Text(
                  says,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  'Se cambian en la web del correo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.soft),
                ),
              ],
            ),
          ),
          if (!a.demo)
            RoundButton(
              Glyph.refresh,
              'Actualizar los contactos',
              widget.syncing ? null : widget.onSync,
              size: big ? 44 : 34,
              color: t.soft,
            ),
        ],
      ),
    );
  }
}

// La ficha de una persona o de un grupo.
class ContactCard extends StatelessWidget {
  final ContactPick card;
  final void Function(ContactPick card) write;
  // Enseña otra ficha: alguien de un grupo, o un grupo de alguien.
  final void Function(ContactPick card) go;
  final List<ContactPick> groups;
  final VoidCallback? back;
  const ContactCard(
    this.card, {
    required this.write,
    required this.go,
    required this.groups,
    this.back,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    return ColoredBox(
      color: t.read,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Header(
            card.group ? 'Grupo' : 'Contacto',
            size: big ? null : 15,
            first: back == null
                ? null
                : RoundButton(Glyph.back, 'Volver', back, size: 46, icon: 22),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(big ? 10 : 12),
              children: [
                Panel(
                  padding: big
                      ? const EdgeInsets.symmetric(horizontal: 18, vertical: 16)
                      : const EdgeInsets.fromLTRB(14, 16, 14, 12),
                  child: card.group ? _group(context) : _person(context),
                ),
                SizedBox(height: big ? 80 : 90),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _name = TextStyle(
    fontSize: 22,
    height: 1.3,
    letterSpacing: -.33,
    fontWeight: FontWeight.w600,
  );

  Widget _group(BuildContext context) {
    final t = Tones.of(context);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(card.name, style: _name),
        Text(directions(card.people.length), style: TextStyle(color: t.soft)),
      ],
    );
    final act = Pill('Escribir al grupo', () => write(card));
    return LayoutBuilder(
      builder: (_, box) {
        final wide = box.maxWidth >= 460;
        final width = wide ? (box.maxWidth - 14) / 2 : box.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 14),
              child: Row(
                spacing: 16,
                children: [
                  const Disc(Glyph.people, size: 52),
                  Expanded(child: title),
                  if (wide) act,
                ],
              ),
            ),
            if (!wide)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
                child: act,
              ),
            Divider(color: t.line, indent: 8, endIndent: 8),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 2,
              children: [
                for (final p in card.people)
                  SizedBox(
                    width: width,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(25),
                      onTap: () => go(ContactPick.person(p.label, [p])),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          spacing: 12,
                          children: [
                            Avatar(p.label, size: 34),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 1,
                                children: [
                                  Text(
                                    p.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if (p.label != p.email)
                                    Text(
                                      p.email,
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
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _person(BuildContext context) {
    final t = Tones.of(context);
    final p = card.people.single;
    final mine = [
      for (final g in groups)
        if (p.groups.contains(g.name)) g,
    ];
    Widget line(String name, Widget child) => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(name, style: TextStyle(color: t.soft)),
          child,
        ],
      ),
    );
    return Column(
      children: [
        const SizedBox(height: 12),
        Avatar(p.label, size: 76),
        const SizedBox(height: 14),
        SelectableText(p.label, textAlign: TextAlign.center, style: _name),
        const SizedBox(height: 12),
        Pill('Escribir', () => write(card)),
        const SizedBox(height: 20),
        line(
          'Dirección',
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  p.email,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              SmallLink('Copiar', () {
                Clipboard.setData(ClipboardData(text: p.email));
                toast(context, 'Dirección copiada.');
              }),
            ],
          ),
        ),
        if (mine.isNotEmpty)
          line(
            'Grupos',
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in mine)
                  ActionChip(
                    avatar: Ico(
                      Glyph.people,
                      size: 16,
                      color: Tones.of(context).ink,
                    ),
                    label: Text(g.name),
                    onPressed: () => go(g),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
