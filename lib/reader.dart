import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import 'attachments.dart';
import 'contacts.dart';
import 'icons.dart';
import 'message.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// El mensaje abierto, con los demás de su conversación plegados en una línea.
class Reader extends StatefulWidget {
  final Mail mail;
  final Future<Content> Function(Note n) read;
  // Avisa de que una carpeta vuelve a actualizarse después de un fallo.
  final Listenable back;
  // Se ven varias cuentas juntas: hay que decir de cuál es.
  final bool tagged;
  // Lo que se puede hacer con él, para la barra y para los tres puntos de su ficha.
  final List<Widget> bar;
  final List<List<Act>> Function(Mail m) menu;
  final void Function(Person p) write;
  // Sitio libre abajo a la derecha, para que el lápiz no tape nada.
  final double free;
  const Reader(
    this.mail, {
    required this.read,
    required this.back,
    required this.tagged,
    required this.bar,
    required this.menu,
    required this.write,
    this.free = 0,
    super.key,
  });
  @override
  State<Reader> createState() => _Reader();
}

class _Reader extends State<Reader> {
  Account get a => widget.mail.a;
  // Del más antiguo al más nuevo. Mientras se busca, solo el abierto.
  late List<Note> talk = [widget.mail.n];
  // Lo que se ha leído de cada uno, y los que no se pudieron traer.
  final bodies = <(String, int, int), Future<Content>>{};
  final failed = <(String, int, int)>{};
  late final open = {widget.mail.n.key};
  bool all = false;

  @override
  void initState() {
    super.initState();
    read(widget.mail.n);
    widget.back.addListener(again);
    a.talk(widget.mail.n).then((found) {
      if (mounted && found.any(widget.mail.n.same)) {
        setState(() => talk = found);
      }
    }).ignore();
  }

  @override
  void dispose() {
    widget.back.removeListener(again);
    super.dispose();
  }

  void read(Note n) {
    failed.remove(n.key);
    final body = bodies[n.key] = widget.read(n);
    body.then(
      (_) {
        // Los adjuntos salen abajo.
        if (mounted) setState(() {});
      },
      onError: (_) {
        failed.add(n.key);
      },
    );
  }

  // Ha vuelto la red: se pide otra vez lo que faltó.
  void again() {
    if (failed.isEmpty) return;
    setState(() {
      for (final n in talk) {
        if (failed.contains(n.key)) read(n);
      }
    });
  }

  void toggle(Note n) => setState(() {
    if (open.remove(n.key)) return;
    open.add(n.key);
    if (!bodies.containsKey(n.key)) read(n);
  });

  void say(String message) {
    if (mounted) toast(context, message);
  }

  // Con muchos mensajes, los más antiguos se juntan en una línea.
  static const few = 3;

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final n = widget.mail.n;
    final at = talk.indexWhere(n.same);
    final early = !all && at > few ? at - 1 : 0;
    return ColoredBox(
      color: t.read,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.paper,
            constraints: BoxConstraints(minHeight: big ? 56 : 50),
            padding: EdgeInsets.symmetric(horizontal: big ? 6 : 12),
            child: Row(spacing: big ? 0 : 3, children: widget.bar),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Container(
                  padding: EdgeInsets.fromLTRB(
                    big ? 16 : 20,
                    4,
                    big ? 16 : 20,
                    14,
                  ),
                  decoration: BoxDecoration(
                    color: t.paper,
                    border: Border(bottom: BorderSide(color: t.line)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 7,
                    children: [
                      if (widget.tagged) AccountTag(a),
                      Semantics(
                        header: true,
                        child: SelectableText(
                          n.title,
                          style: TextStyle(
                            fontSize: big ? 23 : 22,
                            height: 1.3,
                            letterSpacing: -.33,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    big ? 10 : 12,
                    big ? 10 : 12,
                    big ? 10 : 12,
                    big ? 10 : 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      if (early > 0) _bundle(early),
                      for (final m in talk.skip(early))
                        open.contains(m.key) ? _whole(m) : _folded(m),
                    ],
                  ),
                ),
                SizedBox(height: widget.free),
              ],
            ),
          ),
          FutureBuilder<Content>(
            future: bodies[n.key],
            builder: (_, snap) => switch (snap.data?.attachments) {
              final files? when files.isNotEmpty => AttachmentStrip(
                files,
                notify: say,
                free: widget.free,
              ),
              _ => const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }

  Widget _face(Note m, double size) =>
      m.outgoing ? Avatar.account(a, size: size) : Avatar(m.sender, size: size);
  String _who(Note m) => m.outgoing ? 'Tú' : m.sender;

  Widget _bundle(int count) {
    final t = Tones.of(context);
    return OutlinedButton(
      onPressed: () => setState(() => all = true),
      style: OutlinedButton.styleFrom(
        foregroundColor: t.soft,
        side: BorderSide(color: t.edge),
        minimumSize: Size(44, roomy(context) ? 44 : 38),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontFamily: 'Geist',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Row(
        children: [
          Ico(Glyph.down, size: 15, color: t.soft),
          const SizedBox(width: 10),
          Flexible(child: Text('$count mensajes anteriores')),
        ],
      ),
    );
  }

  Widget _folded(Note m) {
    final t = Tones.of(context);
    return Panel(
      child: InkWell(
        onTap: () => toggle(m),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              spacing: 10,
              children: [
                _face(m, 26),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    _who(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: m.seen ? FontWeight.w600 : FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    m.glimpse,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.soft),
                  ),
                ),
                Text(
                  m.shortDate,
                  style: TextStyle(fontSize: 13, color: t.soft),
                ),
                Ico(Glyph.down, size: 15, color: t.soft, label: 'Desplegar'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _whole(Note m) {
    final t = Tones.of(context);
    final big = roomy(context);
    final soft = TextStyle(fontSize: 13, color: t.soft);
    final main = m.same(widget.mail.n);
    final first = m.people.firstOrNull;
    final external = !m.outgoing && first != null && a.isExternal(first);
    final target = m.outgoing ? null : m.replyTarget;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Los demás de la conversación se vuelven a plegar.
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _face(m, 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 1,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                _who(m),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (external) const ExternalTag(),
                              _To(a, m),
                            ],
                          ),
                          // De quien no es del centro se ve siempre la dirección: el nombre lo
                          // ha elegido él.
                          SelectableText(
                            external && first.label != first.email
                                ? '${first.email}  ·  ${m.longDate}'
                                : m.longDate,
                            style: soft,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!main)
                RoundButton(
                  Glyph.down,
                  'Plegar',
                  () => toggle(m),
                  color: t.soft,
                  size: big ? 44 : 34,
                )
              else if (!big)
                MenuButton(
                  right: true,
                  blocks: () => widget.menu((a: a, n: m)),
                  builder: (open, press) => RoundButton(
                    Glyph.more,
                    'Más sobre este mensaje',
                    press,
                    color: t.soft,
                    size: 34,
                    on: open,
                  ),
                ),
            ],
          ),
          if (target != null && m.repliesElsewhere)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'La respuesta irá a ${target.email}, no a la dirección del remitente.',
                    style: TextStyle(fontSize: 13, color: t.red),
                  ),
                  if (a.isExternal(target)) const ExternalTag(),
                ],
              ),
            ),
          const SizedBox(height: 14),
          FutureBuilder<Content>(
            key: ValueKey(m.key),
            future: bodies[m.key],
            builder: (_, snap) {
              if (snap.hasError) return Text(failure(snap.error!));
              if (!snap.hasData) return const LinearProgressIndicator();
              final content = snap.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MessageBody(
                    content,
                    offline: a.demo,
                    write: (email) => widget.write(a.person(email)),
                    notify: say,
                  ),
                  // Los del mensaje abierto van abajo del todo.
                  if (!main && content.attachments.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: AttachmentStrip(
                        content.attachments,
                        notify: say,
                        inside: true,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// «para ti y 6 más». Al pulsarlo salen todos, con su dirección.
class _To extends StatelessWidget {
  final Account a;
  final Note n;
  const _To(this.a, this.n);
  bool mine(Person p) => p.email.toLowerCase() == a.email.toLowerCase();

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    // En lo enviado, quien no viene en Para ni CC es porque no se sabe más.
    final listed = [...n.to, ...n.cc, ...n.bcc];
    final all = listed.isEmpty && n.outgoing ? n.people : listed;
    final others = [
      for (final p in all)
        if (!mine(p)) p,
    ];
    final me = others.length < all.length;
    final rest = me ? others.length : others.length - 1;
    final text = all.isEmpty
        ? 'ver la dirección'
        : 'para ${me ? 'ti' : others.first.label}${rest > 0 ? ' y $rest más' : ''}';
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => showPop<void>(
        context,
        width: roomy(context) ? 360 : 330,
        builder: (ctx) => _Everyone(a, n, all, mine),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, color: t.soft),
      ),
    );
  }
}

class _Everyone extends StatelessWidget {
  final Account a;
  final Note n;
  final List<Person> all;
  final bool Function(Person p) mine;
  const _Everyone(this.a, this.n, this.all, this.mine);
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final parts = [
      ('De', n.outgoing ? [a.person(a.email)] : n.people),
      if (n.to.isEmpty && n.cc.isEmpty && n.bcc.isEmpty && n.outgoing)
        ('Para', all),
      ('Para', n.to),
      ('CC', n.cc),
      ('CCO', n.bcc),
    ];
    Widget row(String tag, Person p) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: big ? 48 : 42),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: big ? 44 : 40,
              child: Text(tag, style: TextStyle(fontSize: 13, color: t.soft)),
            ),
            const SizedBox(width: 11),
            mine(p)
                ? Avatar.account(a, size: big ? 30 : 26)
                : Avatar(p.label, size: big ? 30 : 26),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mine(p) ? 'Tú' : p.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: big ? 15 : 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (mine(p) || p.label != p.email)
                    Text(
                      p.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.soft),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final (tag, people) in parts)
                for (final (i, p) in people.indexed) row(i == 0 ? tag : '', p),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Divider(color: t.line),
        ),
        Pill('Copiar las direcciones', look: Look.plain, () {
          Clipboard.setData(
            ClipboardData(
              text: [
                for (final (_, people) in parts)
                  for (final p in people) p.email,
              ].join(', '),
            ),
          );
          Navigator.pop(context);
          toast(context, 'Direcciones copiadas.');
        }),
      ],
    );
  }
}
