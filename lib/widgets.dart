import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'service.dart';
import 'theme.dart';

// Las piezas que comparten todas las pantallas.

const folderIcons = {
  FolderKind.inbox: Glyph.inbox,
  FolderKind.sent: Glyph.send,
  FolderKind.drafts: Glyph.drafts,
  FolderKind.archive: Glyph.archive,
  FolderKind.other: Glyph.folder,
  FolderKind.junk: Glyph.junk,
  FolderKind.trash: Glyph.trash,
};

// Se maneja con el dedo: no hay ratón que pasar por encima ni botón derecho.
bool get touch => defaultTargetPlatform == TargetPlatform.android;
// Por debajo de este ancho solo cabe una columna.
bool narrow(BuildContext context) => MediaQuery.sizeOf(context).width < 760;
// Medidas del móvil: letra y botones más grandes.
bool roomy(BuildContext context) => touch || narrow(context);

String failure(Object e) => e is String
    ? e
    : 'No se pudo completar la operación. Revisa la conexión y la instalación.';

// Todos los avisos salen por aquí, a la misma velocidad: si uno pidiera otra, Flutter dejaría
// a medias el que estuviera cerrándose y no se iría de la pantalla.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> notify(
  ScaffoldMessengerState messenger,
  SnackBar bar,
) => messenger.showSnackBar(bar, snackBarAnimationStyle: Pace.notice);

void toast(
  BuildContext context,
  String msg, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  notify(
    messenger,
    SnackBar(
      content: Text(msg),
      action: action,
      duration: duration,
      // En pantallas anchas, sin tapar el lápiz.
      width: narrow(context) ? null : 440,
    ),
  );
}

// Pregunta antes de algo que no tiene vuelta atrás. Lo contrario de `yes` es `no`.
Future<bool> confirm(
  BuildContext context,
  String title,
  String text,
  String yes, {
  String no = 'Cancelar',
  bool danger = false,
}) async {
  final c = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    animationStyle: Pace.box,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: c.error,
                  foregroundColor: c.onError,
                )
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return ok == true && context.mounted;
}

const _links = {'de', 'del', 'la', 'las', 'los', 'el', 'y', 'e'};

// «Marta Lozano» da ML; «Jefatura de estudios», JE; «Envíos» y «envios@example.org», EN.
String initials(String name) {
  final words = name
      .split('@')
      .first
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((w) => w.isNotEmpty && !_links.contains(w.toLowerCase()))
      .toList();
  if (words.isEmpty) return '?';
  final letters = words.length == 1
      ? words.first.characters.take(2)
      : words.take(2).map((w) => w.characters.first);
  return letters.join().toUpperCase();
}

// Las iniciales de alguien. Cada nombre tiene siempre el mismo color, salvo las cuentas
// propias, que llevan el suyo en `color`.
class Avatar extends StatelessWidget {
  final String name;
  final double size;
  final Color? color;
  // Sobre la ficha del mensaje abierto, un aro lo separa del fondo.
  final bool ring;
  const Avatar(
    this.name, {
    this.size = 36,
    this.color,
    this.ring = false,
    super.key,
  });
  // El de una cuenta, con el nombre de su dueño si se sabe.
  Avatar.account(Account a, {this.size = 36, this.ring = false, super.key})
    : name = a.name.isEmpty ? a.label : a.name,
      color = accountColor(a.tint);
  @override
  Widget build(BuildContext context) {
    final sum = name.toLowerCase().codeUnits.fold(0, (a, b) => a + b);
    // El nombre completo está siempre al lado: leer también las iniciales estorba.
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color ?? faces[sum % faces.length],
          boxShadow: [
            if (ring)
              const BoxShadow(color: Tones.ringOnSolid, spreadRadius: 2),
          ],
        ),
        child: Text(
          initials(name),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: onFace,
            fontSize: (size * .36).roundToDouble(),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

// Un dibujo dentro de un círculo: un grupo, todas las cuentas o un mensaje marcado.
class Disc extends StatelessWidget {
  final Glyph glyph;
  final double size;
  final Color? back, ink;
  final double weight;
  const Disc(
    this.glyph, {
    this.size = 36,
    this.back,
    this.ink,
    this.weight = 1.7,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: back ?? Tones.of(context).picked,
    ),
    child: Ico(
      glyph,
      size: (size * .54).roundToDouble(),
      color: ink ?? Tones.of(context).ink,
      weight: weight,
    ),
  );
}

// Botón redondo con un icono. Su nombre sale al pasar el ratón o mantener pulsado.
class RoundButton extends StatelessWidget {
  final Glyph glyph;
  final String tip;
  final VoidCallback? onTap;
  final Color? color;
  final double size, icon;
  // Tiene algo abierto.
  final bool on;
  const RoundButton(
    this.glyph,
    this.tip,
    this.onTap, {
    this.color,
    this.size = 36,
    this.icon = 19,
    this.on = false,
    super.key,
  });
  // Con las medidas del ordenador o las del móvil.
  RoundButton.of(
    BuildContext context,
    this.glyph,
    this.tip,
    this.onTap, {
    this.color,
    this.on = false,
    super.key,
  }) : size = roomy(context) ? 44 : 36,
       icon = roomy(context) ? 22 : 19;
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: color ?? t.ink,
        backgroundColor: on ? t.picked : null,
      ),
      icon: Ico(glyph, size: icon),
    );
  }
}

// Un botón con texto: el principal, el gris, el que quita algo y el que no lleva fondo.
enum Look { main, soft, danger, plain }

class Pill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Look look;
  final Glyph? glyph;
  const Pill(
    this.label,
    this.onTap, {
    this.look = Look.main,
    this.glyph,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(44, big ? 46 : 38)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: switch (look) {
            Look.main => 23,
            Look.plain => 12,
            _ => 18,
          },
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Geist',
          fontSize: big ? 16 : 14,
          height: 1.3,
          fontWeight: look == Look.plain ? FontWeight.w500 : FontWeight.w600,
        ),
      ),
    );
    final child = glyph == null
        ? Text(label)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Ico(glyph!, size: big ? 19 : 17),
              const SizedBox(width: 8),
              Flexible(child: Text(label)),
            ],
          );
    return switch (look) {
      Look.main => FilledButton(onPressed: onTap, style: style, child: child),
      Look.soft => FilledButton(
        onPressed: onTap,
        style: style.copyWith(
          backgroundColor: WidgetStatePropertyAll(t.shade),
          foregroundColor: WidgetStatePropertyAll(
            onTap == null ? t.soft : t.ink,
          ),
        ),
        child: child,
      ),
      Look.danger => OutlinedButton(
        onPressed: onTap,
        style: style.copyWith(
          foregroundColor: WidgetStatePropertyAll(
            onTap == null ? t.soft : t.red,
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: onTap == null ? t.edge : t.red),
          ),
        ),
        child: child,
      ),
      Look.plain => TextButton(onPressed: onTap, style: style, child: child),
    };
  }
}

// La franja de arriba de cada columna. En el móvil lo pequeño va debajo del título.
class Header extends StatelessWidget {
  final String title, sub;
  final Widget? first;
  // Ocupa el sitio del título.
  final Widget? middle;
  final List<Widget> end;
  final double? size;
  const Header(
    this.title, {
    this.sub = '',
    this.first,
    this.middle,
    this.end = const [],
    this.size,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final name = Semantics(
      header: true,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size ?? (big ? 20 : 17),
          height: big ? 1.2 : 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: big ? -.2 : 0,
        ),
      ),
    );
    final small = Text(
      sub,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: t.soft),
    );
    return Container(
      constraints: BoxConstraints(minHeight: big ? 60 : 50),
      padding: EdgeInsets.fromLTRB(big ? 6 : 12, 2, big ? 8 : 12, 2),
      decoration: BoxDecoration(
        color: t.paper,
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          ?first,
          Expanded(
            child:
                middle ??
                Padding(
                  padding: EdgeInsets.only(left: big ? 4 : 6),
                  child: sub.isEmpty
                      ? name
                      : big
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [name, small],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(child: name),
                            const SizedBox(width: 9),
                            Flexible(child: small),
                          ],
                        ),
                ),
          ),
          ...end,
        ],
      ),
    );
  }
}

// La ficha donde va casi todo. `rim`: con raya alrededor.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final bool rim;
  const Panel({
    required this.child,
    this.padding = EdgeInsets.zero,
    this.rim = false,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    return Material(
      color: t.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: rim ? BorderSide(color: t.line) : BorderSide.none,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

// Una línea de una ficha, con su nombre a la izquierda: «Para», «Asunto»…
class FieldRow extends StatelessWidget {
  final String label;
  final Widget child;
  final Widget? end;
  final bool last;
  const FieldRow(
    this.label,
    this.child, {
    this.end,
    this.last = false,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: roomy(context) ? 52 : 46),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line)),
            ),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(label, style: TextStyle(fontSize: 14, color: t.soft)),
          ),
          Expanded(child: child),
          // El margen de un botón de texto queda fuera de la ficha.
          if (end != null)
            Transform.translate(offset: const Offset(8, 0), child: end),
        ],
      ),
    );
  }
}

// Un campo de texto sin caja propia: la pone la ficha donde va.
InputDecoration bare(String hint) => InputDecoration(
  isCollapsed: true,
  filled: false,
  hintText: hint,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
);

// Un botón de texto pequeño al final de una línea.
class SmallLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const SmallLink(this.label, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: Tones.of(context).blue,
      minimumSize: const Size(44, 32),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Text(label),
  );
}

// Una raya de progreso encima de lo que haya: no mueve nada al salir ni al irse.
class Busy extends StatelessWidget {
  final bool on;
  final Widget child;
  const Busy({required this.on, required this.child, super.key});
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (on)
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 3,
          child: LinearProgressIndicator(),
        ),
    ],
  );
}

// Título de un grupo de fichas: «Hoy», «Ayer», «Septiembre» o la letra de unos contactos.
class GroupTitle extends StatelessWidget {
  final String text;
  const GroupTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(6, roomy(context) ? 9 : 8, 6, 1),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          fontSize: roomy(context) ? 14 : 13,
          fontWeight: FontWeight.w600,
          color: Tones.of(context).soft,
        ),
      ),
    ),
  );
}

class ExternalTag extends StatelessWidget {
  final Color? ink;
  const ExternalTag({this.ink, super.key});
  @override
  Widget build(BuildContext context) {
    final color = ink ?? Tones.of(context).soft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        'Externo',
        maxLines: 1,
        style: TextStyle(fontSize: 12, color: color),
      ),
    );
  }
}

// De qué cuenta es algo, cuando hay varias abiertas. El nombre va siempre escrito: el
// color solo ayuda.
class AccountTag extends StatelessWidget {
  final Account a;
  // Sobre la ficha del mensaje abierto.
  final bool onSolid;
  const AccountTag(this.a, {this.onSolid = false, super.key});
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 130),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    decoration: BoxDecoration(
      color: onSolid
          ? Tones.tagOnSolid
          : accountColor(a.tint).withAlpha(Tones.of(context).tint),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      a.label,
      semanticsLabel: 'Cuenta ${a.label}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: onSolid
            ? Tones.onSolid
            : accountInk(a.tint, Theme.of(context).brightness),
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

// Una acción de un menú. Con `more`, abre otro al lado.
class Act {
  final Glyph glyph;
  final String label, hint;
  final Color? color;
  final VoidCallback? run;
  final List<Act> more;
  // El elegido, en los menús que son una lista de opciones.
  final bool? on;
  // Lo que va en el sitio del icono.
  final Widget? face;
  const Act(
    this.glyph,
    this.label,
    this.run, {
    this.hint = '',
    this.color,
    this.more = const [],
    this.on,
    this.face,
  });
}

double menuWidth(BuildContext context) => roomy(context) ? 290 : 262;

// Los menús, por bloques separados con una raya.
List<Widget> menuRows(
  BuildContext context,
  List<List<Act>> blocks, {
  double? width,
}) {
  final t = Tones.of(context);
  final big = roomy(context);
  final style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(
      Size((width ?? menuWidth(context)) - 12, big ? 48 : 36),
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    shape: const WidgetStatePropertyAll(StadiumBorder()),
    foregroundColor: WidgetStatePropertyAll(t.ink),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    backgroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)
          ? t.picked
          : Colors.transparent,
    ),
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Geist',
        fontSize: big ? 16 : 14,
        height: 1.3,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
  Widget row(Act a) {
    final icon =
        a.face ?? Ico(a.glyph, size: big ? 20 : 18, color: a.color ?? t.soft);
    if (a.more.isNotEmpty) {
      return SubmenuButton(
        style: style,
        leadingIcon: icon,
        submenuIcon: WidgetStatePropertyAll(
          Ico(Glyph.right, size: 16, color: t.soft, weight: 1.9),
        ),
        menuChildren: menuRows(context, [a.more], width: 226),
        child: Text(a.label),
      );
    }
    final hint = Text(
      a.hint,
      style: TextStyle(
        fontSize: 12,
        color: t.soft,
        fontWeight: FontWeight.w400,
      ),
    );
    return Semantics(
      selected: a.on,
      child: MenuItemButton(
        style: style,
        onPressed: a.run,
        leadingIcon: icon,
        trailingIcon: a.on == true
            ? Ico(Glyph.check, size: 16, color: t.blue, weight: 2.1)
            : a.hint.isEmpty
            ? null
            : hint,
        child: Text(
          a.label,
          style: a.on == true
              ? const TextStyle(fontWeight: FontWeight.w600)
              : null,
        ),
      ),
    );
  }

  return [
    for (final (i, block) in blocks.where((b) => b.isNotEmpty).indexed) ...[
      if (i > 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Divider(color: t.line),
        ),
      for (final a in block) row(a),
    ],
  ];
}

// Un botón que abre un menú.
class MenuButton extends StatefulWidget {
  final List<List<Act>> Function() blocks;
  final double? width;
  // Se alinea con el lado derecho del botón.
  final bool right;
  final Widget Function(bool open, VoidCallback press) builder;
  const MenuButton({
    required this.blocks,
    required this.builder,
    this.width,
    this.right = false,
    super.key,
  });

  // «Atrás» en el móvil cierra antes el menú que lo que hay debajo. Dice si había uno.
  static bool close() {
    final open = _open;
    if (open == null || !open.isOpen) return false;
    open.close();
    return true;
  }

  static MenuController? _open;
  @override
  State<MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<MenuButton> {
  final menu = MenuController();
  bool open = false;

  void changed(bool now) {
    if (now) {
      MenuButton._open = menu;
    } else if (MenuButton._open == menu) {
      MenuButton._open = null;
    }
    if (mounted) setState(() => open = now);
  }

  @override
  void dispose() {
    if (MenuButton._open == menu) MenuButton._open = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.width ?? menuWidth(context);
    return PopScope(
      canPop: !open,
      child: MenuAnchor(
        controller: menu,
        onOpen: () => changed(true),
        onClose: () => changed(false),
        style: widget.right
            ? const MenuStyle(alignment: AlignmentDirectional.bottomEnd)
            : null,
        alignmentOffset: Offset(widget.right ? -wide : 0, 4),
        menuChildren: menuRows(context, widget.blocks(), width: wide),
        builder: (_, menu, _) => widget.builder(
          menu.isOpen,
          () => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}

// Una ventana pequeña pegada a lo que se ha pulsado, para lo que no cabe en un menú.
Future<T?> showPop<T>(
  BuildContext anchor, {
  required double width,
  required WidgetBuilder builder,
  EdgeInsets padding = const EdgeInsets.all(6),
  // Se alinea con el lado derecho de lo pulsado.
  bool right = false,
}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(Offset.zero) & box.size;
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: Colors.transparent,
    transitionDuration: Pace.pop,
    transitionBuilder: (_, show, _, child) =>
        FadeTransition(opacity: show, child: child),
    pageBuilder: (context, _, _) {
      final t = Tones.of(context);
      return SafeArea(
        child: CustomSingleChildLayout(
          delegate: _Near(
            at,
            width,
            MediaQuery.viewInsetsOf(context).bottom,
            right: right,
          ),
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            elevation: 8,
            shadowColor: Tones.shadow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: t.edge),
            ),
            child: Padding(padding: padding, child: builder(context)),
          ),
        ),
      );
    },
  );
}

class _Near extends SingleChildLayoutDelegate {
  final Rect at;
  final double width, keyboard;
  final bool right;
  const _Near(this.at, this.width, this.keyboard, {required this.right});
  static const edge = 12.0, gap = 5.0;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(
    minWidth: width.clamp(0, c.maxWidth - 2 * edge),
    maxWidth: width.clamp(0, c.maxWidth - 2 * edge),
    maxHeight: c.maxHeight - keyboard - 2 * edge,
  );
  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = right ? at.right - child.width : at.left;
    final end = size.height - keyboard - edge;
    final y = at.bottom + gap + child.height <= end
        ? at.bottom + gap
        : at.top - gap - child.height;
    return Offset(
      x.clamp(edge, size.width - child.width - edge),
      y.clamp(edge, (end - child.height).clamp(edge, double.infinity)),
    );
  }

  @override
  bool shouldRelayout(_Near old) =>
      old.at != at || old.width != width || old.keyboard != keyboard;
}

// Un mensaje y la cuenta que lo recibió: en dos cuentas puede haber números iguales.
typedef Mail = ({Account a, Note n});
// Para reconocerlo aunque la lista se haya vuelto a leer.
typedef MailKey = (Account, String, int, int);
MailKey keyOf(Mail m) => (m.a, m.n.folder.path, m.n.validity, m.n.uid);
// Mensajes de una cuenta que van a otra de sus carpetas.
typedef Shift = ({Account a, List<Note> notes, Folder to});

// Al ponerse `on`, se asegura de que esté a la vista en la lista.
class Reveal extends StatefulWidget {
  final bool on;
  final Widget child;
  const Reveal({required this.on, required this.child, super.key});
  @override
  State<Reveal> createState() => _Reveal();
}

class _Reveal extends State<Reveal> {
  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (!widget.on || old.on) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Solo se mueve lo justo, y nada si ya se ve entero.
      for (final edge in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: edge);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// Dice si el ratón está encima.
class Hover extends StatefulWidget {
  final Widget Function(bool over) builder;
  const Hover(this.builder, {super.key});
  @override
  State<Hover> createState() => _Hover();
}

class _Hover extends State<Hover> {
  bool over = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => over = true),
    onExit: (_) => setState(() => over = false),
    child: widget.builder(over),
  );
}

// La lupa abierta: ocupa el sitio del título y se cierra con el aspa.
class SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;
  final VoidCallback onClose;
  const SearchBox({
    required this.controller,
    required this.focus,
    required this.hint,
    required this.onChanged,
    required this.onClose,
    this.onSubmitted,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    return Container(
      constraints: BoxConstraints(minHeight: big ? 46 : 34),
      padding: EdgeInsets.fromLTRB(big ? 15 : 11, 0, big ? 4 : 3, 0),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: t.blue, width: 1.5),
      ),
      child: Row(
        spacing: 9,
        children: [
          Ico(Glyph.search, size: big ? 19 : 16, color: t.soft),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: big ? 16 : 14, height: 1.3),
              decoration: bare(hint),
              onChanged: onChanged,
              // Con la lista filtrada se sigue escribiendo.
              onEditingComplete: () {},
              onSubmitted: (_) => onSubmitted?.call(),
            ),
          ),
          RoundButton(
            Glyph.close,
            'Cerrar la búsqueda',
            onClose,
            size: big ? 40 : 28,
            icon: big ? 18 : 15,
            color: t.soft,
          ),
        ],
      ),
    );
  }
}
