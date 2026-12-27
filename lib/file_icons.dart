import 'package:material_ui/material_ui.dart';

import 'drawing.dart';

// Una hoja con la esquina doblada, donde va lo de cada tipo: en los dibujos es «@».
const _sheet =
    '<path d="M8 2h23l11 11v39a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z" fill="#fff" stroke="#bcc5d0" stroke-width="1.3"/><path d="M31 2v9a2 2 0 0 0 2 2h9z" fill="#e3e8ee" stroke="#bcc5d0" stroke-width="1.3" stroke-linejoin="round"/>';

// Los tipos de archivo, con dibujos propios y sin logotipos ajenos. Los colores son del
// dibujo: valen igual en claro y en oscuro.
enum FileKind {
  pdf(
    '@<path d="M12 18H36" stroke="#d9dee5" stroke-width="2" stroke-linecap="round"/><path d="M12 49H36" stroke="#d9dee5" stroke-width="2" stroke-linecap="round"/><rect x="1" y="25" width="33" height="22" rx="4" fill="#c8372d"/><text x="17.5" y="40.3" font-size="13" fill="#fff">PDF</text>',
    {'pdf'},
  ),
  text(
    '@<path d="M12 18H36" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><path d="M12 49H36" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><path d="M30 28H37" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><path d="M30 34H37" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><path d="M30 40H37" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><path d="M30 46H37" stroke="#8fb0e0" stroke-width="2" stroke-linecap="round"/><rect x="1" y="25" width="25" height="22" rx="4" fill="#2b5eb0"/><text x="13.5" y="41.6" font-size="16" fill="#fff">W</text>',
    {'doc', 'docx', 'odt', 'rtf'},
  ),
  sheet(
    '@<path d="M14 18h23v31H14zM14 25.7h23M14 33.5h23M14 41.2h23M29.5 18v31" fill="none" stroke="#86c29f" stroke-width="1.6"/><rect x="1" y="25" width="25" height="22" rx="4" fill="#1f7a45"/><text x="13.5" y="41.6" font-size="16" fill="#fff">X</text>',
    {'xls', 'xlsx', 'ods', 'csv'},
  ),
  slides(
    '@<circle cx="28" cy="27" r="9.5" fill="#f3c9b3"/><path d="M28 27V17.5A9.5 9.5 0 0 1 37.5 27z" fill="#dd6b35"/><path d="M30 42H37" stroke="#f0b79b" stroke-width="2" stroke-linecap="round"/><path d="M30 47H37" stroke="#f0b79b" stroke-width="2" stroke-linecap="round"/><rect x="1" y="25" width="25" height="22" rx="4" fill="#c4501f"/><text x="13.5" y="41.6" font-size="16" fill="#fff">P</text>',
    {'ppt', 'pptx', 'pps', 'ppsx', 'odp'},
  ),
  photo(
    '@<rect x="11" y="19" width="26" height="26" rx="2" fill="#bcd9f2"/><circle cx="30.5" cy="25.5" r="3" fill="#fff3c4"/><path d="M11 40l8-9 6 7 4-4 8 9v0a2 2 0 0 1-2 2H13a2 2 0 0 1-2-2z" fill="#3f7f5f"/>',
    {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'svg', 'bmp'},
  ),
  video(
    '@<rect x="10" y="20" width="28" height="22" rx="3" fill="#6d3fa0"/><path d="M21 25.5v11l9-5.5z" fill="#fff"/>',
    {'mp4', 'mov', 'avi', 'mkv', 'webm'},
  ),
  audio(
    '@<path d="M20 41V23l13-3v18" fill="none" stroke="#b0336f" stroke-width="2.6"/><circle cx="17" cy="41" r="4" fill="#b0336f"/><circle cx="30" cy="38" r="4" fill="#b0336f"/>',
    {'mp3', 'm4a', 'ogg', 'wav'},
  ),
  zip(
    '<path d="M3 13a3 3 0 0 1 3-3h12l4 5h20a3 3 0 0 1 3 3v27a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z" fill="#f2c14b"/><path d="M3 20h42v25a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z" fill="#f8d57a"/><path d="M33 15v2.2M33 19.4v2.2M33 23.8v2.2M33 28.2v2.2" stroke="#6b7480" stroke-width="4"/><rect x="30" y="31" width="6" height="9" rx="1.5" fill="#6b7480"/>',
    {'zip', 'rar', '7z', 'gz', 'tar'},
  ),
  plain(
    '@<path d="M13 19H35" stroke="#8d98a5" stroke-width="2" stroke-linecap="round"/><path d="M13 25H35" stroke="#8d98a5" stroke-width="2" stroke-linecap="round"/><path d="M13 31H35" stroke="#8d98a5" stroke-width="2" stroke-linecap="round"/><path d="M13 37H35" stroke="#8d98a5" stroke-width="2" stroke-linecap="round"/><path d="M13 43H26" stroke="#8d98a5" stroke-width="2" stroke-linecap="round"/>',
    {'txt', 'md'},
  ),
  web(
    '@<circle cx="24" cy="32" r="11" fill="none" stroke="#1a7480" stroke-width="2"/><path d="M13 32h22M24 21c-7 6-7 16 0 22M24 21c7 6 7 16 0 22" fill="none" stroke="#1a7480" stroke-width="2"/>',
    {'html', 'htm'},
  ),
  mail(
    '@<rect x="11" y="22" width="26" height="19" rx="2" fill="#dbe8f7" stroke="#2b5eb0" stroke-width="1.8"/><path d="M11.5 23.5L24 33l12.5-9.5" fill="none" stroke="#2b5eb0" stroke-width="1.8"/>',
    {'eml', 'msg'},
  ),
  date(
    '@<rect x="12" y="21" width="24" height="23" rx="2.5" fill="#fff" stroke="#c8372d" stroke-width="1.8"/><path d="M12 23.5a2.5 2.5 0 0 1 2.5-2.5h19a2.5 2.5 0 0 1 2.5 2.5V28H12z" fill="#c8372d"/><path d="M18 18.5v4M30 18.5v4" stroke="#7d211a" stroke-width="2"/><text x="24" y="40.5" font-size="11" fill="#39424d">31</text>',
    {'ics'},
  ),
  contact(
    '@<circle cx="24" cy="27" r="5" fill="#1a7480"/><path d="M14 43c0-6 4.5-9 10-9s10 3 10 9z" fill="#1a7480"/>',
    {'vcf'},
  ),
  program(
    '@<rect x="10" y="19" width="28" height="21" rx="2" fill="#e8ecf1" stroke="#5c6673" stroke-width="1.6"/><path d="M10 24.5h28" stroke="#5c6673" stroke-width="1.6"/><path d="M33 32l10 17.5H23z" fill="#f0b429" stroke="#fff" stroke-width="1.5" stroke-linejoin="round"/><path d="M33 38.5v5" stroke="#3a2c05" stroke-width="2.2" stroke-linecap="round"/><circle cx="33" cy="46.7" r="1.2" fill="#3a2c05"/>',
    {'exe', 'msi', 'bat', 'cmd', 'apk', 'sh', 'js', 'vbs'},
  ),
  other('@', {});

  final String art;
  final Set<String> extensions;
  const FileKind(this.art, this.extensions);
  static FileKind of(String extension) => values.firstWhere(
    (k) => k.extensions.contains(extension),
    orElse: () => other,
  );
}

class FileIcon extends StatelessWidget {
  final FileKind kind;
  final double height;
  const FileIcon(this.kind, {this.height = 56, super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(height * 48 / 56, height),
    painter: Drawing(
      kind.art.replaceFirst('@', _sheet),
      box: const Size(48, 56),
    ),
  );
}
