import 'package:material_ui/material_ui.dart';

import 'theme.dart';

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

// El remitente como un sello de borde dentado. Cada nombre tiene siempre el mismo color,
// salvo las cuentas propias, que llevan el suyo en `tint`.
class Stamp extends StatelessWidget {
  final String name;
  final double size;
  final int? tint;
  const Stamp(this.name, {this.size = 40, this.tint, super.key});
  @override
  Widget build(BuildContext context) {
    final inks = stampColors(Theme.of(context).brightness);
    final sum = name.toLowerCase().codeUnits.fold(0, (a, b) => a + b);
    // El nombre completo está siempre al lado: leer también las iniciales estorba.
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _StampPainter(inks[(tint ?? sum) % inks.length]),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: Text(
              initials(name),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: stampInk,
                fontSize: size * .36,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StampPainter extends CustomPainter {
  final Color color;
  const _StampPainter(this.color);
  // Dientes y huecos alternos; al ser impares, las esquinas quedan enteras.
  static const parts = 13;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final step = size.width / parts;
    canvas.drawRect((Offset.zero & size).deflate(step), paint);
    for (var i = 0; i < parts; i += 2) {
      final at = i * step;
      for (final corner in [
        Offset(at, 0),
        Offset(at, size.height - step),
        Offset(0, at),
        Offset(size.width - step, at),
      ]) {
        // Un poco más grande, para que no asome una línea entre las piezas.
        canvas.drawRect(corner & Size.square(step + .3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_StampPainter old) => old.color != color;
}

// Rayas de sobre de correo aéreo.
class Stripe extends StatelessWidget {
  final double height;
  // Ancho de cada raya.
  final double band;
  const Stripe({this.height = 8, this.band = 13, super.key});
  @override
  Widget build(BuildContext context) => ClipRect(
    child: CustomPaint(
      size: Size(double.infinity, height),
      painter: _StripePainter(stripeColors(Theme.of(context).brightness), band),
    ),
  );
}

class _StripePainter extends CustomPainter {
  final List<Color> colors;
  final double band;
  const _StripePainter(this.colors, this.band);
  @override
  void paint(Canvas canvas, Size size) {
    final [red, white, blue] = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = white);
    final slant = size.height;
    var i = 0;
    for (var x = -slant; x < size.width; x += band * 2, i++) {
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + slant, 0)
          ..lineTo(x + slant + band, 0)
          ..lineTo(x + band, size.height)
          ..close(),
        Paint()..color = i.isEven ? red : blue,
      );
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) =>
      old.colors != colors || old.band != band;
}

// Nombre de la aplicación con su sobre.
class Brand extends StatelessWidget {
  final double size;
  const Brand({this.size = 20, super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          width: size * 1.4,
          child: Stripe(height: size, band: size * .22),
        ),
      ),
      SizedBox(width: size * .5),
      Text(
        'Buzón',
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w800),
      ),
    ],
  );
}
