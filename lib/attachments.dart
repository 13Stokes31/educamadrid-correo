import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';

import 'src/rust/api.dart' show Attachment, Content;
import 'theme.dart';

// Tipos que se abren con un toque. Lo demás solo se guarda: un programa o una
// página web que se hagan pasar por documento no deben ponerse en marcha solos.
const _documents = {
  'pdf', 'txt', 'csv', 'rtf', 'epub', 'zip', 'ics', //
  'odt', 'ods', 'odp', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'mp3', 'ogg', 'wav', 'mp4', 'webm',
};

// El servidor admite 15 MB por mensaje, y al enviarlos los adjuntos ocupan un tercio más.
const maxAttachments = 10 * 1024 * 1024;

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes bytes';
  final kb = bytes / 1024;
  return kb < 1024
      ? '${kb.round()} kB'
      : '${(kb / 1024).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

extension AttachmentInfo on Attachment {
  bool get damaged => data.isEmpty;
  // La extensión decide con qué se abre: se enseña siempre, aunque el nombre no quepa.
  String get extension =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';
  // Dibujo y tinta de `stampColors`, para distinguirlos de un vistazo.
  (IconData, int) get look => switch (extension) {
    'pdf' => (Icons.picture_as_pdf_outlined, 3),
    'doc' ||
    'docx' ||
    'odt' ||
    'rtf' ||
    'txt' => (Icons.description_outlined, 0),
    'xls' || 'xlsx' || 'ods' || 'csv' => (Icons.table_chart_outlined, 1),
    'ppt' || 'pptx' || 'odp' => (Icons.slideshow_outlined, 2),
    'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' => (Icons.image_outlined, 1),
    'mp3' || 'ogg' || 'wav' => (Icons.audiotrack_outlined, 2),
    'mp4' || 'webm' => (Icons.movie_outlined, 2),
    'zip' => (Icons.folder_zip_outlined, 4),
    _ => (Icons.insert_drive_file_outlined, 5),
  };
  bool get canOpen =>
      (Platform.isLinux || Platform.isAndroid) &&
      !damaged &&
      _documents.contains(extension);
  String get size => damaged ? 'vacío o dañado' : fileSize(data.length);
}

// Lo que hay que adjuntar para reenviar un mensaje. Las imágenes que iban dentro del texto
// también, porque el texto se reenvía sin formato.
List<Attachment> forwardedFiles(Content content) => [
  ...content.attachments,
  for (final (i, p) in content.pictures.indexed)
    Attachment(name: 'imagen-${i + 1}.${_imageKind(p.data)}', data: p.data),
];

String _imageKind(List<int> data) => switch (data) {
  [0x89, 0x50, ...] => 'png',
  [0x47, 0x49, ...] => 'gif',
  [0x52, 0x49, ...] => 'webp',
  _ => 'jpg',
};

// Los adjuntos abiertos viven en una carpeta temporal privada, que se borra al
// cerrar la sesión o la aplicación.
class AttachmentFiles {
  // Se cambian en las pruebas, donde no hay diálogos ni programas que abrir.
  Future<String?> Function(String name) askPath = (name) async =>
      (await getSaveLocation(suggestedName: name))?.path;
  Future<void> Function(String path) launch = (path) =>
      Process.start('xdg-open', [path], mode: ProcessStartMode.detached);

  Future<List<XFile>> Function() askFiles = openFiles;

  // Archivos elegidos para enviar. `used` es lo que ya ocupan los demás.
  Future<List<Attachment>> pick(int used) async {
    final files = await askFiles();
    try {
      for (final f in files) {
        final size = await f.length();
        if (size == 0) throw 'El archivo «${f.name}» está vacío.';
        used += size;
      }
      if (used > maxAttachments) {
        throw 'Los adjuntos no pueden pasar de ${fileSize(maxAttachments)} en total.';
      }
      return [
        for (final f in files)
          Attachment(name: f.name, data: await f.readAsBytes()),
      ];
    } finally {
      files.forEach(forgetCopy);
    }
  }

  // Android entrega una copia del archivo elegido y la deja en la aplicación.
  static void forgetCopy(XFile file) {
    if (!Platform.isAndroid) return;
    try {
      File(file.path).deleteSync();
    } on FileSystemException {
      // Ya no está.
    }
  }

  // En Android lo hace MainActivity.kt, que también tiene su propia carpeta temporal.
  static const _android = MethodChannel('buzon/adjuntos');
  Future<bool> saveOnAndroid(Attachment a) async =>
      await _android.invokeMethod('guardar', {'name': a.name, 'data': a.data});

  Directory? _dir;

  Future<void> open(Attachment a) async {
    if (Platform.isAndroid) {
      await _android.invokeMethod('abrir', {'name': a.name, 'data': a.data});
      return;
    }
    final dir = _dir ??= await Directory.systemTemp.createTemp('buzon-');
    final file = File('${(await dir.createTemp()).path}/${a.name}');
    await file.writeAsBytes(a.data);
    // Solo lectura: lo que se escribiera en esta copia se perdería al cerrar.
    await Process.run('chmod', ['400', file.path]);
    await launch(file.path);
  }

  void clear() {
    if (Platform.isAndroid) _android.invokeMethod('limpiar').ignore();
    try {
      _dir?.deleteSync(recursive: true);
    } on FileSystemException {
      // Ya no está: no queda nada que limpiar.
    }
    _dir = null;
  }
}

final attachmentFiles = AttachmentFiles();

class AttachmentList extends StatelessWidget {
  final List<Attachment> files;
  final void Function(String message) notify;
  const AttachmentList(this.files, {required this.notify, super.key});

  Future<void> _open(Attachment a) async {
    try {
      await attachmentFiles.open(a);
    } catch (_) {
      notify('No se ha podido abrir. Guárdalo y ábrelo desde tu carpeta.');
    }
  }

  Future<void> _save(BuildContext context, Attachment a) async {
    try {
      // Allí el propio diálogo evita pisar otro archivo: le cambia el nombre al nuevo.
      if (Platform.isAndroid) {
        if (await attachmentFiles.saveOnAndroid(a)) notify('Adjunto guardado.');
        return;
      }
      final path = await attachmentFiles.askPath(a.name);
      if (path == null || !context.mounted) return;
      if (File(path).existsSync()) {
        // El diálogo del sistema no siempre avisa de que ya existe.
        final replace = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Reemplazar el archivo?'),
            content: Text('Ya existe $path'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Reemplazar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
        if (replace != true) return;
      }
      File(path).writeAsBytesSync(a.data);
      notify('Guardado en $path');
    } catch (_) {
      notify('No se ha podido guardar. Prueba en otra carpeta.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 28),
      const Divider(height: 1),
      const SizedBox(height: 18),
      AttachmentCards(
        files,
        onTap: (a) => a.damaged
            ? null
            : a.canOpen
            ? (tip: 'Abrir', run: () => _open(a))
            : (tip: 'Guardar', run: () => _save(context, a)),
        action: (a) => a.damaged
            ? null
            : IconButton(
                onPressed: () => _save(context, a),
                tooltip: 'Guardar',
                icon: const Icon(Icons.download_outlined),
              ),
      ),
    ],
  );
}

// Los adjuntos como fichas, al leer y al redactar. En estrecho ocupan todo el ancho.
class AttachmentCards extends StatelessWidget {
  final List<Attachment> files;
  final ({String tip, VoidCallback run})? Function(Attachment a)? onTap;
  final Widget? Function(Attachment a) action;
  const AttachmentCards(
    this.files, {
    this.onTap,
    required this.action,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final total = files.fold(0, (sum, a) => sum + a.data.length);
    final c = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          files.length == 1
              ? '1 adjunto'
              : '${files.length} adjuntos  ·  ${fileSize(total)}',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: c.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final a in files)
                SizedBox(
                  width: box.maxWidth < 560 ? box.maxWidth : 270,
                  child: _card(context, a),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, Attachment a) {
    final c = Theme.of(context).colorScheme;
    final (icon, ink) = a.look;
    final tap = onTap?.call(a);
    final body = InkWell(
      onTap: tap?.run,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: stampColors(Theme.of(context).brightness)[ink],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: stampInk, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (a.extension.isNotEmpty) a.extension.toUpperCase(),
                      a.size,
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            ?action(a),
          ],
        ),
      ),
    );
    return Material(
      color: c.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.outlineVariant),
      ),
      child: tap == null ? body : Tooltip(message: tap.tip, child: body),
    );
  }
}
