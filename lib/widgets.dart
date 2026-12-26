import 'package:material_ui/material_ui.dart';

import 'service.dart';
import 'theme.dart';

const icons = {
  FolderKind.inbox: Icons.inbox_outlined,
  FolderKind.sent: Icons.send_outlined,
  FolderKind.drafts: Icons.drafts_outlined,
  FolderKind.archive: Icons.archive_outlined,
  FolderKind.other: Icons.folder_outlined,
  FolderKind.junk: Icons.report_outlined,
  FolderKind.trash: Icons.delete_outline,
};
String failure(Object e) => e is String
    ? e
    : 'No se pudo completar la operación. Revisa la conexión y la instalación.';
void toast(
  BuildContext context,
  String msg, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 4),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(msg),
        action: action,
        duration: duration,
        behavior: SnackBarBehavior.floating,
        // En pantallas anchas, sin tapar el botón de responder.
        width: MediaQuery.sizeOf(context).width < 760 ? null : 420,
      ),
    );
}

class ExternalTag extends StatelessWidget {
  const ExternalTag({super.key});
  @override
  Widget build(BuildContext context) => const Tag('Externo');
}

class Tag extends StatelessWidget {
  final String text;
  const Tag(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 6),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outline),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12),
    ),
  );
}

// De qué cuenta es algo, cuando hay varias abiertas. El nombre va siempre escrito: el
// color solo ayuda.
class AccountTag extends StatelessWidget {
  final Account a;
  const AccountTag(this.a, {super.key});
  @override
  Widget build(BuildContext context) {
    final inks = stampColors(Theme.of(context).brightness);
    return Container(
      constraints: const BoxConstraints(maxWidth: 130),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: inks[a.tint % inks.length],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        a.label,
        semanticsLabel: 'Cuenta ${a.label}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: stampInk,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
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
