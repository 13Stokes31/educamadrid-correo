import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';

import 'src/rust/api.dart' show Attachment;

// Tipos que se abren con un toque. Lo demás solo se guarda: un programa o una
// página web que se hagan pasar por documento no deben ponerse en marcha solos.
const _documents = {
  'pdf', 'txt', 'csv', 'rtf', 'epub', 'zip', 'ics', //
  'odt', 'ods', 'odp', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'mp3', 'ogg', 'wav', 'mp4', 'webm',
};

extension AttachmentInfo on Attachment {
  bool get damaged => data.isEmpty;
  bool get canOpen =>
      (Platform.isLinux || Platform.isAndroid) &&
      !damaged &&
      name.contains('.') &&
      _documents.contains(name.split('.').last.toLowerCase());
  String get size {
    if (damaged) return 'vacío o dañado';
    if (data.length < 1024) return '${data.length} bytes';
    final kb = data.length / 1024;
    return kb < 1024
        ? '${kb.round()} kB'
        : '${(kb / 1024).toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
}

// Los adjuntos abiertos viven en una carpeta temporal privada, que se borra al
// cerrar la sesión o la aplicación.
class AttachmentFiles {
  // Se cambian en las pruebas, donde no hay diálogos ni programas que abrir.
  Future<String?> Function(String name) askPath = (name) async =>
      (await getSaveLocation(suggestedName: name))?.path;
  Future<void> Function(String path) launch = (path) =>
      Process.start('xdg-open', [path], mode: ProcessStartMode.detached);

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
      const SizedBox(height: 20),
      Text(
        files.length == 1 ? '1 adjunto' : '${files.length} adjuntos',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      for (final a in files)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              const Icon(Icons.attach_file, size: 18),
              Text(
                '${a.name}  ·  ${a.size}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (a.canOpen)
                TextButton(
                  onPressed: () => _open(a),
                  child: const Text('Abrir'),
                ),
              if (!a.damaged)
                TextButton(
                  onPressed: () => _save(context, a),
                  child: const Text('Guardar'),
                ),
            ],
          ),
        ),
    ],
  );
}
