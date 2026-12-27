import 'package:material_ui/material_ui.dart';

import 'drawing.dart';

// Los iconos de Buzón, en una caja de 24 por 24. Son trazos: el color y el grosor los pone
// quien los usa.
enum Glyph {
  panel('<path d="M3.5 5h17v14h-17z"/><path d="M9.5 5v14"/>'),
  all(
    '<path d="M3 15.2l2.6-5.7h12.8l2.6 5.7v5H3z"/><path d="M3 15.2h5l1.4 2.3h5.2l1.4-2.3h5"/><path d="M6.3 6.2h11.4M8.3 3h7.4"/>',
  ),
  inbox('<path d="M3 13l3-8h12l3 8v6H3z"/><path d="M3 13h5l1.5 3h5L16 13h5"/>'),
  flag('<path d="M6 21V4"/><path d="M6 4.5h12l-2.8 4 2.8 4H6"/>'),
  send('<path d="M21 3L10 14"/><path d="M21 3l-7 18-4-7-7-4z"/>'),
  clock('<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>'),
  drafts(
    '<path d="M18.5 9.5V7.2L14.3 3H5v18h5.5"/><path d="M14 3.2v4.3h4.3"/><path d="M13.3 20.8l.6-3 5-5 2.4 2.4-5 5z"/>',
  ),
  archive(
    '<path d="M4.5 8.5v11h15v-11"/><path d="M3 4.5h18v4H3z"/><path d="M10 12.5h4"/>',
  ),
  folder('<path d="M3 6h6l2 2h10v11H3z"/>'),
  junk(
    '<path d="M8.2 3.5h7.6l4.7 4.7v7.6l-4.7 4.7H8.2l-4.7-4.7V8.2z"/><path d="M12 8v4.6M12 16h.01"/>',
  ),
  trash(
    '<path d="M4 7h16"/><path d="M9 7V4h6v3"/><path d="M6 7l1 13h10l1-13"/>',
  ),
  gear(
    '<path d="M10.24 5.64L10.44 2.93L13.56 2.93L13.76 5.64L15.25 6.26L17.31 4.49L19.51 6.69L17.74 8.75L18.36 10.24L21.07 10.44L21.07 13.56L18.36 13.76L17.74 15.25L19.51 17.31L17.31 19.51L15.25 17.74L13.76 18.36L13.56 21.07L10.44 21.07L10.24 18.36L8.75 17.74L6.69 19.51L4.49 17.31L6.26 15.25L5.64 13.76L2.93 13.56L2.93 10.44L5.64 10.24L6.26 8.75L4.49 6.69L6.69 4.49L8.75 6.26z"/><circle cx="12" cy="12" r="2.9"/>',
  ),
  people(
    '<circle cx="9" cy="8" r="3.2"/><path d="M3 19c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5"/><path d="M15.5 5.2a3.2 3.2 0 0 1 0 5.6"/><path d="M17.5 14c2.1.7 3.5 2.6 3.5 5"/>',
  ),
  moon('<path d="M20 14.3A8.4 8.4 0 1 1 9.7 4a6.8 6.8 0 0 0 10.3 10.3z"/>'),
  sun(
    '<circle cx="12" cy="12" r="4"/><path d="M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7M16.8 16.8l1.7 1.7M18.5 5.5l-1.7 1.7M7.2 16.8l-1.7 1.7"/>',
  ),
  auto(
    '<circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 1 0 17z" fill="currentColor"/>',
  ),
  search('<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>'),
  pencil('<path d="M4 20l1-4L16 5l3 3L8 19z"/>'),
  back('<path d="M11 5l-7 7 7 7"/><path d="M4 12h16"/>'),
  close('<path d="M6 6l12 12M18 6L6 18"/>'),
  down('<path d="M6 9l6 6 6-6"/>'),
  right('<path d="M9 6l6 6-6 6"/>'),
  more('<path d="M5.5 12h.01M12 12h.01M18.5 12h.01" stroke-width="3"/>'),
  plus('<path d="M12 5v14M5 12h14"/>'),
  refresh('<path d="M20 12a8 8 0 1 1-2.5-5.8"/><path d="M20 4v4h-4"/>'),
  check('<path d="M5 12.5l4.5 4.5L19 7.5"/>'),
  clip(
    '<path d="M20 11l-8.5 8.5a5 5 0 0 1-7-7L13 4a3.3 3.3 0 0 1 4.7 4.7l-8.4 8.4a1.7 1.7 0 0 1-2.4-2.4L14.5 7"/>',
  ),
  reply('<path d="M9 7l-5 5 5 5"/><path d="M4 12h10c3.5 0 6 2 6 6"/>'),
  replyAll(
    '<path d="M8 7l-5 5 5 5"/><path d="M13 7l-5 5 5 5"/><path d="M8 12h7c3 0 5.5 2 5.5 6"/>',
  ),
  forward('<path d="M15 7l5 5-5 5"/><path d="M20 12H10c-3.5 0-6 2-6 6"/>'),
  move(
    '<path d="M3 5.5h6l2 2.3h10V19.5H3z"/><path d="M8.2 13.7h7.4"/><path d="M13 11l2.7 2.7-2.7 2.7"/>',
  ),
  unread(
    '<path d="M13.5 6H3v13h18v-7.5"/><path d="M3.2 7l8.8 7 4-3.2"/><circle cx="18.8" cy="6" r="3" fill="currentColor" stroke="none"/>',
  ),
  read(
    '<path d="M3.5 10.5L12 4.5l8.5 6v9h-17z"/><path d="M3.5 11l8.5 5.5 8.5-5.5"/>',
  ),
  unflag(
    '<path d="M6 21V4.5"/><path d="M6 5h11.5l-2.8 4.2 2.8 4.3H6"/><path d="M3.5 3.5l17 17"/>',
  ),
  erase(
    '<path d="M4 7h16"/><path d="M9 7V4h6v3"/><path d="M6 7l1 13h10l1-13"/><path d="M10 11l4 5M14 11l-4 5"/>',
  ),
  cancel('<circle cx="12" cy="12" r="8.5"/><path d="M9 9l6 6M15 9l-6 6"/>'),
  offline(
    '<path d="M4 4l16 16"/><path d="M8.7 15.3a4.7 4.7 0 0 1 6.6 0"/><path d="M5.4 12a9.3 9.3 0 0 1 4.6-2.5"/><path d="M14.2 9.6a9.3 9.3 0 0 1 4.4 2.4"/><path d="M2.3 8.7a13.8 13.8 0 0 1 4-2.6"/><path d="M10.4 4.9A13.8 13.8 0 0 1 21.7 8.7"/><path d="M12 19h.01"/>',
  ),
  download('<path d="M12 4v11"/><path d="M7 11l5 5 5-5"/><path d="M5 20h14"/>'),
  calendar(
    '<path d="M6 5.5h12a2 2 0 0 1 2 2v10.5a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7.5a2 2 0 0 1 2-2z"/><path d="M4 10h16M8.5 3.5v4M15.5 3.5v4"/>',
  );

  final String svg;
  const Glyph(this.svg);
}

class Ico extends StatelessWidget {
  final Glyph glyph;
  final double size;
  // Sin color, el del botón o el texto donde está.
  final Color? color;
  final double weight;
  final String? label;
  const Ico(
    this.glyph, {
    this.size = 18,
    this.color,
    this.weight = 1.7,
    this.label,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    image: label != null,
    child: CustomPaint(
      size: Size.square(size),
      painter: Drawing(
        glyph.svg,
        box: const Size.square(24),
        ink: color ?? IconTheme.of(context).color!,
        weight: weight,
      ),
    ),
  );
}
