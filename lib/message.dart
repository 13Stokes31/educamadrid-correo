import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';

import 'mail_layout.dart';
import 'src/rust/api.dart' show Content;
import 'theme.dart';
import 'widgets.dart' show roomy;

// Imágenes que habría que pedir a internet para verlas.
final _remote = RegExp(
  r'''<img[^>]+src\s*=\s*["']?\s*(https?:)?//|(url\(|background\s*=)\s*["']?\s*(https?:)?//''',
  caseSensitive: false,
);
// Mensaje que elige sus colores: se dibuja sobre papel blanco, también en modo oscuro.
final _painted = RegExp('color|background', caseSensitive: false);

final _links = RegExp(
  r'''https?://[^\s<>"']*[^\s<>"'.,;:!?)\]»]''',
  caseSensitive: false,
);

// Saltos de línea que siguen a otro: líneas en blanco.
final _blank = RegExp(r'(?<=\n)[ \t\r]*\n');

// Los enlaces de la Comunidad de Madrid se abren directamente. Con los demás se enseña
// antes a dónde llevan: el texto de un enlace lo escribe quien envía el mensaje.
bool isTrusted(Uri link) =>
    link.scheme == 'https' &&
    link.userInfo.isEmpty &&
    [
      'madrid.org',
      'comunidad.madrid',
    ].any((d) => link.host == d || link.host.endsWith('.$d'));

// Se cambia en las pruebas.
Future<void> Function(String url) launchLink = (url) async {
  if (Platform.isAndroid) {
    const channel = MethodChannel('buzon/adjuntos');
    await channel.invokeMethod('enlace', {'url': url});
  } else {
    await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
  }
};

// Texto de un mensaje: con su formato, si lo trae, o como texto normal.
class MessageBody extends StatefulWidget {
  final Content content;
  // En la demo no se pide nada a internet.
  final bool offline;
  final void Function(String message) notify;
  final void Function(String email) write;
  const MessageBody(
    this.content, {
    required this.notify,
    required this.write,
    this.offline = false,
    super.key,
  });
  @override
  State<MessageBody> createState() => _MessageBody();
}

class _MessageBody extends State<MessageBody> {
  bool images = false;
  final taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    clearTaps();
    super.dispose();
  }

  void clearTaps() {
    for (final t in taps) {
      t.dispose();
    }
    taps.clear();
  }

  Future<bool> open(String url) async {
    final link = Uri.tryParse(url.trim());
    if (link?.scheme == 'mailto') {
      widget.write(Uri.decodeComponent(link!.path));
      return true;
    }
    if (link == null ||
        !['http', 'https'].contains(link.scheme) ||
        link.host.isEmpty) {
      widget.notify('Este enlace no lleva a una página web.');
      return true;
    }
    if (!isTrusted(link) && await confirm(link) != true) return true;
    try {
      await launchLink(link.toString());
    } catch (_) {
      widget.notify('No se ha podido abrir el enlace.');
    }
    return true;
  }

  Future<bool?> confirm(Uri link) => showDialog<bool>(
    context: context,
    animationStyle: Pace.box,
    builder: (dialog) => AlertDialog(
      title: Text('¿Abrir ${link.host}?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 200),
        child: SingleChildScrollView(child: SelectableText('$link')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: '$link'));
            Navigator.pop(dialog);
          },
          child: const Text('Copiar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Abrir'),
        ),
      ],
    ),
  );

  Widget plain(String text) {
    clearTaps();
    final spans = <TextSpan>[];
    var end = 0;
    for (final m in _links.allMatches(text)) {
      final tap = TapGestureRecognizer()..onTap = () => open(m[0]!);
      taps.add(tap);
      spans
        ..add(TextSpan(text: text.substring(end, m.start)))
        ..add(
          TextSpan(
            text: m[0],
            recognizer: tap,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      end = m.end;
    }
    spans.add(TextSpan(text: text.substring(end)));
    return SelectableText.rich(
      TextSpan(children: [for (final s in spans) ..._tight(s)]),
      style: TextStyle(height: 1.55, fontSize: roomy(context) ? 16 : 15),
      // Sin esto, ninguna línea bajaría de la altura normal.
      strutStyle: const StrutStyle(fontSize: 1, height: 1),
    );
  }

  // Una línea en blanco entre párrafos ocupa la mitad que una con texto.
  static List<TextSpan> _tight(TextSpan span) {
    if (span.recognizer != null) return [span];
    final text = span.text!;
    final parts = <TextSpan>[];
    var end = 0;
    for (final m in _blank.allMatches(text)) {
      parts
        ..add(TextSpan(text: text.substring(end, m.start)))
        ..add(TextSpan(text: m[0], style: const TextStyle(fontSize: 8)));
      end = m.end;
    }
    return parts..add(TextSpan(text: text.substring(end)));
  }

  Widget html(String source) => SelectionArea(
    child: HtmlWidget(
      source,
      // Al pedir las imágenes se vuelve a montar entero.
      key: ValueKey(images),
      factoryBuilder: () => _Factory({
        for (final p in widget.content.pictures) p.id: p.data,
      }, images),
      onTapUrl: open,
      onLoadingBuilder: (_, _, _) => const LinearProgressIndicator(),
      // Si algo no se puede dibujar, vale más el texto que un hueco.
      onErrorBuilder: (_, _, _) => Text(widget.content.text),
      textStyle: const TextStyle(fontSize: 16, height: 1.35),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final Content(:text, html: source) = widget.content;
    if (source.isEmpty) {
      return plain(text.isEmpty ? 'Este mensaje no tiene texto.' : text);
    }
    final c = Theme.of(context).colorScheme;
    final paper = buzonTheme(Brightness.light);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!images && _remote.hasMatch(source))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Imágenes de internet sin cargar',
                  style: TextStyle(fontSize: 14, color: c.onSurfaceVariant),
                ),
                Tooltip(
                  message: 'Al cargarlas, el remitente puede saber que lo has abierto',
                  child: TextButton(
                    onPressed: () => widget.offline
                        ? widget.notify('La demo no descarga imágenes.')
                        : setState(() => images = true),
                    child: const Text('Mostrar imágenes'),
                  ),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: c.brightness == Brightness.dark && _painted.hasMatch(source)
                ? Theme(
                    data: paper,
                    child: Material(
                      color: paper.colorScheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: html(source),
                      ),
                    ),
                  )
                : html(source),
          ),
        ),
      ],
    );
  }
}

// Decide de dónde puede salir una imagen: del propio mensaje o, si se ha pedido, de
// internet. Nunca de los archivos del equipo.
class _Factory extends WidgetFactory with MailLayout {
  final Map<String, Uint8List> pictures;
  final bool remote;
  _Factory(this.pictures, this.remote);

  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    if (url.startsWith('cid:')) {
      final id = url.substring(4);
      final data = pictures[id] ?? pictures[id.replaceAll('%40', '@')];
      return data == null || data.isEmpty ? null : MemoryImage(data);
    }
    if (!remote) return null;
    final link = Uri.tryParse(url.startsWith('//') ? 'https:$url' : url);
    return link != null && ['http', 'https'].contains(link.scheme)
        ? NetworkImage('$link')
        : null;
  }

  @override
  ImageProvider? imageProviderFromFileUri(String url) => null;
  @override
  ImageProvider? imageProviderFromAsset(String url) => null;
}
