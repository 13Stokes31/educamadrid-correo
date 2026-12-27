import 'package:material_ui/material_ui.dart';

// Pinta un dibujo escrito como en un archivo SVG. Solo entiende lo que usan los de Buzón:
// `path`, `circle`, `rect` y `text`. Con `ink` es un icono: todo son trazos de ese color.
class Drawing extends CustomPainter {
  final String svg;
  final Size box;
  final Color? ink;
  final double weight;
  const Drawing(this.svg, {required this.box, this.ink, this.weight = 1.7});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / box.width, size.height / box.height);
    for (final p in _known[svg] ??= _parse(svg)) {
      p.paint(canvas, ink, weight);
    }
  }

  @override
  bool shouldRepaint(Drawing old) =>
      old.svg != svg || old.ink != ink || old.weight != weight;

  // Cada dibujo se interpreta una sola vez.
  static final _known = <String, List<_Piece>>{};
  static List<_Piece> _parse(String svg) => [
    for (final m in RegExp(r'<(\w+)([^>]*?)/?>([^<]*)').allMatches(svg))
      _Piece(m[1]!, {
        for (final a in RegExp(r'([\w-]+)="([^"]*)"').allMatches(m[2]!))
          a[1]!: a[2]!,
      }, m[3]!),
  ];
}

class _Piece {
  final Map<String, String> has;
  final String text;
  final Path? path;
  _Piece(String tag, this.has, this.text)
    : path = switch (tag) {
        'path' => _path(has['d']!),
        'circle' =>
          Path()..addOval(
            Rect.fromCircle(
              center: Offset(_n(has['cx']), _n(has['cy'])),
              radius: _n(has['r']),
            ),
          ),
        'rect' =>
          Path()..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                _n(has['x']),
                _n(has['y']),
                _n(has['width']),
                _n(has['height']),
              ),
              Radius.circular(_n(has['rx'])),
            ),
          ),
        _ => null,
      };

  static double _n(String? text) => double.parse(text ?? '0');
  static Color? _color(String? text, Color? ink) => switch (text) {
    null || 'none' => null,
    'currentColor' => ink,
    '#fff' => const Color(0xffffffff),
    _ => Color(0xff000000 | int.parse(text.substring(1), radix: 16)),
  };

  void paint(Canvas canvas, Color? ink, double weight) {
    final path = this.path;
    if (path == null) return write(canvas);
    final fill = _color(has['fill'] ?? (ink == null ? '#000000' : null), ink);
    if (fill != null) canvas.drawPath(path, Paint()..color = fill);
    final stroke = _color(
      has['stroke'] ?? (ink == null ? null : 'currentColor'),
      ink,
    );
    if (stroke == null) return;
    final round = ink != null || has['stroke-linecap'] == 'round';
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = stroke
        ..strokeWidth = double.parse(has['stroke-width'] ?? '$weight')
        ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
        ..strokeJoin = ink != null || has['stroke-linejoin'] == 'round'
            ? StrokeJoin.round
            : StrokeJoin.miter,
    );
  }

  // Centrado en su sitio, sobre la línea.
  void write(Canvas canvas) {
    final letters = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Geist',
          fontWeight: FontWeight.w700,
          fontSize: _n(has['font-size']),
          color: _color(has['fill'], null),
        ),
      ),
    )..layout();
    letters.paint(
      canvas,
      Offset(
        _n(has['x']) - letters.width / 2,
        _n(has['y']) -
            letters.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    letters.dispose();
  }

  static Path _path(String d) {
    final words = RegExp(r'[A-Za-z]|-?\d*\.?\d+')
        .allMatches(d)
        .map((m) => m[0]!)
        .toList();
    final path = Path();
    // `at`: dónde está la pluma. `bend`: el último tirador, que la orden «s» refleja.
    var i = 0, at = Offset.zero, start = Offset.zero, bend = Offset.zero;
    var order = '';
    double next() => double.parse(words[i++]);
    while (i < words.length) {
      if (RegExp('[A-Za-z]').hasMatch(words[i])) order = words[i++];
      final base = order == order.toLowerCase() ? at : Offset.zero;
      Offset point() => base + Offset(next(), next());
      var handle = false;
      switch (order.toUpperCase()) {
        case 'M':
          at = start = point();
          path.moveTo(at.dx, at.dy);
          // Los puntos que siguen sin orden son líneas.
          order = order == 'm' ? 'l' : 'L';
        case 'L':
          at = point();
          path.lineTo(at.dx, at.dy);
        case 'H':
          at = Offset(base.dx + next(), at.dy);
          path.lineTo(at.dx, at.dy);
        case 'V':
          at = Offset(at.dx, base.dy + next());
          path.lineTo(at.dx, at.dy);
        case 'C' || 'S':
          final a = order.toUpperCase() == 'C' ? point() : at * 2 - bend;
          final b = point();
          at = point();
          path.cubicTo(a.dx, a.dy, b.dx, b.dy, at.dx, at.dy);
          bend = b;
          handle = true;
        case 'A':
          final radius = Radius.elliptical(next(), next());
          final turn = next(), large = next() == 1, clockwise = next() == 1;
          at = point();
          path.arcToPoint(
            at,
            radius: radius,
            rotation: turn,
            largeArc: large,
            clockwise: clockwise,
          );
        case 'Z':
          path.close();
          at = start;
      }
      if (!handle) bend = at;
    }
    return path;
  }
}
