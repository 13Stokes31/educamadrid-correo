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
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 6),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outline),
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text('Externo', style: TextStyle(fontSize: 12)),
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
