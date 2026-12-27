import 'package:material_ui/material_ui.dart';

import 'contacts.dart' show normalize;
import 'icons.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// Una ficha de la lista: quién, asunto y cómo empieza. Cada cosa en una línea, con puntos
// suspensivos si no cabe, y todas las fichas igual de anchas.
class MailCard extends StatelessWidget {
  final Widget Function(double size, bool ring) face;
  final String who, title, text, side;
  // Lo que se ha buscado, para resaltarlo.
  final String term;
  // `fresh`: sin leer. `open`: es lo que se está leyendo. `marked`: seleccionada. `aimed`: es
  // la del menú abierto.
  final bool fresh, open, marked, aimed;
  final bool external, clip, answered, flagged;
  // Lo que dice la tercera línea es un problema.
  final bool wrong;
  // De qué cuenta y en qué carpeta está, si hay que decirlo.
  final Account? account;
  final Folder? folder;
  final VoidCallback onTap;
  final VoidCallback? onLongPress, onFace;
  final void Function(Offset at)? onMenu;
  const MailCard({
    required this.face,
    required this.who,
    required this.title,
    required this.text,
    required this.side,
    required this.onTap,
    this.term = '',
    this.fresh = false,
    this.open = false,
    this.marked = false,
    this.aimed = false,
    this.external = false,
    this.clip = false,
    this.answered = false,
    this.flagged = false,
    this.wrong = false,
    this.account,
    this.folder,
    this.onLongPress,
    this.onFace,
    this.onMenu,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final ink = open ? Tones.onSolid : t.ink;
    final soft = open ? Tones.softOnSolid : t.soft;
    final size = big ? 16.0 : 14.0, mark = big ? 18.0 : 16.0;
    final avatar = big ? 42.0 : 36.0;
    Widget line(String text, double size, FontWeight weight, Color color) =>
        Expanded(
          child: Lit(
            text,
            term,
            style: TextStyle(fontSize: size, fontWeight: weight, color: color),
          ),
        );
    final marks = [
      if (answered)
        Ico(
          Glyph.reply,
          size: mark,
          color: soft,
          weight: 1.9,
          label: 'Respondido',
        ),
      if (flagged)
        Ico(
          Glyph.flag,
          size: mark,
          color: open ? ink : t.red,
          weight: 1.9,
          label: 'Con bandera',
        ),
      if (folder case final f?)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Ico(folderIcons[f.kind]!, size: 13, color: soft, weight: 1.8),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  f.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: soft),
                ),
              ),
            ],
          ),
        ),
      if (account case final a?) AccountTag(a, onSolid: open),
    ];
    return Material(
      color: open
          ? t.solid
          : marked
          ? t.picked
          : t.card,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTapUp: onMenu == null
            ? null
            : (d) => onMenu!(d.globalPosition),
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: aimed
                  ? t.blue
                  : open
                  ? t.solid
                  : t.line,
              width: aimed ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              if (fresh)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 6,
                  child: Semantics(
                    label: 'Sin leer',
                    child: ColoredBox(color: open ? Tones.softOnSolid : t.blue),
                  ),
                ),
              Padding(
                padding: big
                    ? const EdgeInsets.fromLTRB(17, 11, 13, 11)
                    : const EdgeInsets.fromLTRB(16, 9, 12, 9),
                child: Row(
                  children: [
                    // El avatar también selecciona.
                    Semantics(
                      button: onFace != null,
                      checked: onFace == null ? null : marked,
                      label: onFace == null ? null : 'Seleccionar',
                      child: GestureDetector(
                        onTap: onFace,
                        child: marked
                            ? Disc(
                                Glyph.check,
                                size: avatar,
                                back: t.blue,
                                ink: t.onBlue,
                                weight: 2.4,
                              )
                            : face(avatar, open),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        spacing: 3,
                        children: [
                          Row(
                            children: [
                              line(
                                who,
                                size,
                                fresh ? FontWeight.w700 : FontWeight.w500,
                                ink,
                              ),
                              if (external)
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: ExternalTag(ink: soft),
                                ),
                              const SizedBox(width: 10),
                              Text(
                                side,
                                style: TextStyle(
                                  fontSize: size - 1,
                                  color: soft,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              line(
                                title,
                                size,
                                fresh ? FontWeight.w600 : FontWeight.w400,
                                ink,
                              ),
                              if (clip)
                                Padding(
                                  padding: const EdgeInsets.only(left: 10),
                                  child: Ico(
                                    Glyph.clip,
                                    size: mark - 1,
                                    color: soft,
                                    weight: 1.8,
                                    label: 'Con adjuntos',
                                  ),
                                ),
                            ],
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 18),
                            child: Row(
                              children: [
                                line(
                                  text,
                                  size - 1,
                                  FontWeight.w400,
                                  wrong && !open ? t.red : soft,
                                ),
                                for (final (i, m) in marks.indexed)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      left: i == 0 ? 10 : 7,
                                    ),
                                    child: m,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Una línea de texto con lo que se ha buscado en amarillo.
class Lit extends StatelessWidget {
  final String text, term;
  final TextStyle style;
  const Lit(this.text, this.term, {required this.style, super.key});
  @override
  Widget build(BuildContext context) {
    final words = {
      for (final w in normalize(term).split(' '))
        if (w.length > 1) w,
    };
    // Sin mirar tildes ni mayúsculas, letra a letra para no perder el sitio.
    final plain = [
      for (final c in text.split('')) c == ' ' ? c : normalize(c).padRight(1),
    ].join();
    final spans = <TextSpan>[];
    var end = 0;
    if (words.isNotEmpty && plain.length == text.length) {
      final found = RegExp(words.map(RegExp.escape).join('|'));
      for (final m in found.allMatches(plain)) {
        spans
          ..add(TextSpan(text: text.substring(end, m.start)))
          ..add(
            TextSpan(
              text: text.substring(m.start, m.end),
              style: TextStyle(
                backgroundColor: Tones.of(context).hit,
                color: Tones.of(context).ink,
              ),
            ),
          );
        end = m.end;
      }
    }
    spans.add(TextSpan(text: text.substring(end)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

// En Android, deslizar a la derecha archiva y a la izquierda manda a la papelera. Debajo va
// apareciendo lo que se va a hacer.
class Swipe extends StatelessWidget {
  final Object id;
  final VoidCallback? archive, trash;
  final Widget child;
  const Swipe({
    required this.id,
    required this.archive,
    required this.trash,
    required this.child,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    Widget under(Glyph glyph, Color color, Alignment side) => ColoredBox(
      color: color,
      child: Align(
        alignment: side,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Ico(glyph, size: 24, color: t.card),
        ),
      ),
    );
    return Dismissible(
      key: ValueKey(id),
      direction: archive == null && trash == null
          ? DismissDirection.none
          : archive == null
          ? DismissDirection.endToStart
          : trash == null
          ? DismissDirection.startToEnd
          : DismissDirection.horizontal,
      movementDuration: Pace.swipe,
      resizeDuration: Pace.shrink,
      background: under(Glyph.archive, t.green, Alignment.centerLeft),
      secondaryBackground: under(Glyph.trash, t.red, Alignment.centerRight),
      onDismissed: (side) =>
          side == DismissDirection.startToEnd ? archive!() : trash!(),
      child: child,
    );
  }
}
