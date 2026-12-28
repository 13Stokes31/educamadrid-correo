import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';

import 'file_icons.dart';
import 'icons.dart';
import 'src/rust/api.dart' show Attachment, Content;
import 'theme.dart';
import 'widgets.dart';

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
  if (kb < 1024) return '${kb.round()} kB';
  String one(double n) => n.toStringAsFixed(1).replaceAll('.', ',');
  final mb = kb / 1024;
  return mb < 1024 ? '${one(mb)} MB' : '${one(mb / 1024)} GB';
}

// Lo mismo, para el buzón entero: sin decimales que no digan nada.
String roomSize(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb.round() < 1000
      ? '${mb.round()} MB'
      : fileSize(bytes < 1 << 30 ? 1 << 30 : bytes).replaceFirst(',0', '');
}

extension AttachmentInfo on Attachment {
  bool get damaged => data.isEmpty;
  // La extensión decide con qué se abre: se enseña siempre, aunque el nombre no quepa.
  String get extension =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';
  bool get canOpen => !damaged && _documents.contains(extension);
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

// Windows guarda junto al archivo que viene de internet, como hacen los navegadores: así
// Word y Excel lo abren protegido, sin ejecutar lo que lleve dentro.
Future<void> markForeign(String path) async {
  if (!Platform.isWindows) return;
  try {
    await File('$path:Zone.Identifier')
        .writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n');
  } on FileSystemException {
    // Una memoria USB no suele admitirlo.
  }
}

// Los adjuntos abiertos viven en una carpeta temporal privada, que se borra al
// cerrar la sesión o la aplicación.
class AttachmentFiles {
  // Se cambian en las pruebas, donde no hay diálogos ni programas que abrir.
  Future<String?> Function(String name) askPath = (name) async =>
      (await getSaveLocation(
        suggestedName: name,
        confirmButtonText: 'Guardar',
      ))?.path;
  // Si el diálogo de guardar pregunta él mismo antes de reemplazar. El de Windows y el del
  // escritorio sí; el de GTK, no. Lo decide linux/runner/my_application.cc al arrancar.
  bool asksToReplace =
      Platform.isWindows || Platform.environment['GTK_USE_PORTAL'] == '1';
  // En Windows lo hace windows/runner/flutter_window.cpp.
  Future<void> Function(String path) launch = (path) => Platform.isWindows
      ? _system.invokeMethod('abrir', {'path': path})
      : Process.start('xdg-open', [path], mode: ProcessStartMode.detached);

  Future<List<XFile>> Function() askFiles = () =>
      openFiles(confirmButtonText: 'Adjuntar');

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
  static const _system = MethodChannel('buzon/adjuntos');
  Future<bool> saveOnAndroid(Attachment a) async =>
      await _system.invokeMethod('guardar', {'name': a.name, 'data': a.data});

  Future<String?> Function() askFolder = () =>
      getDirectoryPath(confirmButtonText: 'Guardar aquí');

  // Guarda varios en una carpeta, sin pisar nada de lo que haya. Dice cuál, si se sabe, o
  // nulo si se ha dejado sin elegir.
  Future<String?> saveAll(List<Attachment> all) async {
    if (Platform.isAndroid) {
      // Va a Descargas sin preguntar. Antes de Android 10 no se puede, y se elige una carpeta.
      return switch (await _system.invokeMethod<Object>('guardarTodo', {
        'names': [for (final a in all) a.name],
        'data': [for (final a in all) a.data],
      })) {
        final String where => where,
        true => '',
        _ => null,
      };
    }
    final folder = await askFolder();
    if (folder == null) return null;
    for (final a in all) {
      final end = a.name.contains('.') ? '.${a.name.split('.').last}' : '';
      final start = a.name.substring(0, a.name.length - end.length);
      final slash = Platform.pathSeparator;
      var file = File('$folder$slash${a.name}');
      for (var i = 2; file.existsSync(); i++) {
        file = File('$folder$slash$start ($i)$end');
      }
      await file.writeAsBytes(a.data);
      await markForeign(file.path);
    }
    return folder;
  }

  Directory? _dir;

  Future<void> open(Attachment a) async {
    if (Platform.isAndroid) {
      await _system.invokeMethod('abrir', {'name': a.name, 'data': a.data});
      return;
    }
    final dir = _dir ??= await Directory.systemTemp.createTemp('buzon-');
    final file = File(
      '${(await dir.createTemp()).path}${Platform.pathSeparator}${a.name}',
    );
    await file.writeAsBytes(a.data);
    await markForeign(file.path);
    // Solo lectura: lo que se escribiera en esta copia se perdería al cerrar.
    if (Platform.isWindows) {
      await Process.run('attrib', ['+R', file.path]);
    } else {
      await Process.run('chmod', ['400', file.path]);
    }
    await launch(file.path);
  }

  void clear() {
    if (Platform.isAndroid) _system.invokeMethod('limpiar').ignore();
    final dir = _dir;
    if (dir != null && _erase(dir)) _dir = null;
  }

  // Dice si ya no queda nada. Windows no deja borrar lo que otro programa tenga abierto: se
  // quita lo demás, y eso, la próxima vez.
  static bool _erase(Directory dir) {
    try {
      for (final part in [...dir.listSync(), dir]) {
        try {
          part.deleteSync(recursive: true);
        } on FileSystemException {
          // Sigue abierto.
        }
      }
    } on FileSystemException {
      // Ya no está.
    }
    return !dir.existsSync();
  }

  // Lo que no se pudo borrar al cerrar Buzón la última vez.
  void clearOld() {
    if (!Platform.isWindows) return;
    for (final old in Directory.systemTemp.listSync()) {
      final name = old.path.split(Platform.pathSeparator).last;
      if (old is Directory && name.startsWith('buzon-')) _erase(old);
    }
  }
}

final attachmentFiles = AttachmentFiles();

// Adjuntos de un mensaje: al leer, se abren y se guardan; al redactar, se quitan y se añaden.
class AttachmentStrip extends StatelessWidget {
  final List<Attachment> files;
  final void Function(String message) notify;
  // Al redactar.
  final void Function(Attachment a)? onRemove;
  final VoidCallback? onAdd;
  final bool editing;
  // Dentro de la ficha de un mensaje, sin fondo propio.
  final bool inside;
  // Sitio libre a la derecha, para que el lápiz no tape nada.
  final double free;
  const AttachmentStrip(
    this.files, {
    required this.notify,
    this.editing = false,
    this.onRemove,
    this.onAdd,
    this.inside = false,
    this.free = 0,
    super.key,
  });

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
      if (!attachmentFiles.asksToReplace &&
          File(path).existsSync() &&
          !await confirm(
            context,
            '¿Reemplazar el archivo?',
            'Ya existe $path',
            'Reemplazar',
          )) {
        return;
      }
      File(path).writeAsBytesSync(a.data);
      await markForeign(path);
      notify('Guardado en $path');
    } catch (_) {
      notify('No se ha podido guardar. Prueba en otra carpeta.');
    }
  }

  Future<void> _saveAll(List<Attachment> good) async {
    try {
      final where = await attachmentFiles.saveAll(good);
      if (where == null) return;
      final what = '${good.length} adjuntos guardados';
      notify(where.isEmpty ? '$what.' : '$what en $where');
    } catch (_) {
      notify('No se han podido guardar todos. Prueba en otra carpeta.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final good = [
      for (final a in files)
        if (!a.damaged) a,
    ];
    return Container(
      padding: inside
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(big ? 16 : 20, 12, big ? 16 : 20, 13),
      decoration: inside
          ? null
          : BoxDecoration(
              color: t.read,
              border: Border(top: BorderSide(color: t.line)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Ico(Glyph.clip, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  files.length == 1 ? '1 adjunto' : '${files.length} adjuntos',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (editing)
                _Small('Añadir', onAdd)
              else if (good.isNotEmpty)
                good.length == 1
                    ? _Small('Guardar', () => _save(context, good.single))
                    : _Small('Guardar todo', () => _saveAll(good)),
            ],
          ),
          const SizedBox(height: 10),
          // Con muchos, dos filas y el resto se desplaza.
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 236),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: 5, right: editing ? 0 : free),
              child: Transform.translate(
                offset: const Offset(-10, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 10,
                  children: [for (final a in files) _tile(context, a)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, Attachment a) {
    final t = Tones.of(context);
    final kind = FileKind.of(a.extension);
    final face = _picture.contains(a.extension) && !a.damaged
        ? ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Image.memory(
              a.data,
              width: 56,
              height: 56,
              cacheWidth: 168,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => FileIcon(kind),
            ),
          )
        : FileIcon(kind);
    final act = editing || a.damaged
        ? null
        : a.canOpen
        ? (tip: 'Abrir ${a.name}', run: () => _open(a))
        : (tip: 'Guardar ${a.name}', run: () => _save(context, a));
    // Con el botón derecho o al mantener pulsado también se guarda uno solo.
    void menu(BuildContext tile) => showPop<VoidCallback>(
      tile,
      width: 200,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: menuRows(ctx, [
          [
            if (a.canOpen)
              Act(
                Glyph.read,
                'Abrir',
                () => Navigator.pop(ctx, () => _open(a)),
              ),
            Act(
              Glyph.download,
              'Guardar',
              () => Navigator.pop(ctx, () => _save(context, a)),
            ),
          ],
        ], width: 200),
      ),
    ).then((run) => run?.call());
    return SizedBox(
      width: 118,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Builder(
            builder: (tile) => Tooltip(
              message: act?.tip ?? a.name,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: act?.run,
                onLongPress: act == null ? null : () => menu(tile),
                onSecondaryTap: act == null ? null : () => menu(tile),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      SizedBox(height: 56, child: face),
                      const SizedBox(height: 4),
                      _name(a),
                      Text(
                        a.size,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: t.soft),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (editing)
            Positioned(
              top: -5,
              right: 22,
              child: Tooltip(
                message: 'Quitar ${a.name}',
                child: Material(
                  color: t.ink,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onRemove == null ? null : () => onRemove!(a),
                    child: SizedBox.square(
                      dimension: big(context) ? 26 : 20,
                      child: Center(
                        child: Ico(
                          Glyph.close,
                          size: 12,
                          weight: 2.4,
                          color: t.paper,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static bool big(BuildContext context) => roomy(context);

  // Si no cabe se corta por en medio: la extensión dice qué es y se ve siempre.
  Widget _name(Attachment a) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w500);
    final end = a.extension.isEmpty ? '' : '.${a.name.split('.').last}';
    return Semantics(
      label: a.name,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              a.name.substring(0, a.name.length - end.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          Text(end, maxLines: 1, style: style),
        ],
      ),
    );
  }
}

const _picture = {'png', 'jpg', 'jpeg', 'gif', 'webp'};

class _Small extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _Small(this.label, this.onTap);
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: t.shade,
        foregroundColor: t.ink,
        minimumSize: Size(44, roomy(context) ? 40 : 32),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: 'Geist',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}
