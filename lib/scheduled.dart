import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'service.dart' show clock, dayDate;
import 'theme.dart';
import 'web_schedule.dart' show two;
import 'widgets.dart';

const _days = [
  ...['lunes', 'martes', 'miércoles', 'jueves'],
  ...['viernes', 'sábado', 'domingo'],
];

int _until(DateTime d, DateTime now) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

String dayName(DateTime d, DateTime now) => switch (_until(d, now)) {
  0 => 'hoy',
  1 => 'mañana',
  > 1 && < 7 => 'el ${_days[d.weekday - 1]}',
  _ => 'el ${dayDate(d)}',
};
String momentName(DateTime d, [DateTime? now]) =>
    '${dayName(d, now ?? DateTime.now())} a las ${clock(d)}';

// «mañana a las 8:00» al empezar una frase.
String capital(String text) => text[0].toUpperCase() + text.substring(1);

// En qué grupo de la lista va un envío programado.
String dueGroup(DateTime d, DateTime now) => switch (_until(d, now)) {
  <= 0 => 'Hoy',
  1 => 'Mañana',
  final n when n < 8 - now.weekday => 'Esta semana',
  final n when n < 15 - now.weekday => 'La semana que viene',
  _ => 'Más adelante',
};

// Pregunta cuándo enviar, en una ventana pegada al botón. Con `form` se va directamente a
// elegir día y hora, empezando por los de `at`.
Future<DateTime?> pickMoment(
  BuildContext anchor, {
  DateTime? now,
  DateTime? at,
}) => showPop<DateTime>(
  anchor,
  right: true,
  width: roomy(anchor) ? 330 : 312,
  padding: EdgeInsets.zero,
  builder: (_) => _Moment(now ?? DateTime.now(), at),
);

class _Moment extends StatefulWidget {
  final DateTime now;
  final DateTime? at;
  const _Moment(this.now, this.at);
  @override
  State<_Moment> createState() => _MomentState();
}

class _MomentState extends State<_Moment> {
  late final now = widget.now;
  late bool form = widget.at != null;
  late int day = widget.at == null ? 1 : _until(widget.at!, now).clamp(0, 89);
  late int hour = widget.at?.hour ?? 8;
  late int minute = widget.at?.minute ?? 0;
  // Sumar días al número, y no horas a la fecha: así no afecta el cambio de hora.
  DateTime at(int days, int hour, [int minute = 0]) =>
      DateTime(now.year, now.month, now.day + days, hour, minute);
  DateTime get chosen => at(day, hour, minute);
  bool get past => !chosen.isAfter(now);

  Widget pick(
    String label,
    int value,
    Map<int, String> all,
    void Function(int) set,
  ) {
    final t = Tones.of(context);
    final big = roomy(context);
    final edge = OutlineInputBorder(
      borderRadius: BorderRadius.circular(23),
      borderSide: BorderSide(color: t.edge),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: t.soft)),
        Semantics(
          label: label,
          child: DropdownButtonFormField<int>(
            initialValue: value,
            isExpanded: true,
            icon: Ico(Glyph.down, size: 14, color: t.soft, weight: 1.9),
            menuMaxHeight: 320,
            borderRadius: BorderRadius.circular(14),
            style: TextStyle(
              fontFamily: 'Geist',
              fontSize: big ? 16 : 14,
              height: 1.3,
              color: t.ink,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: big ? 12 : 8,
              ),
              enabledBorder: edge,
            ),
            items: [
              for (final e in all.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => set(v!)),
          ),
        ),
      ],
    );
  }

  Widget row(Glyph glyph, String label, String detail, VoidCallback act) {
    final t = Tones.of(context);
    final big = roomy(context);
    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: act,
      child: SizedBox(
        height: big ? 52 : 42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Ico(glyph, size: 18, color: t.soft),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: big ? 16 : 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                detail,
                style: TextStyle(fontSize: big ? 15 : 13, color: t.soft),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final monday = 8 - now.weekday;
    final soon = now.add(const Duration(hours: 1));
    if (!form) {
      return Padding(
        padding: EdgeInsets.all(roomy(context) ? 8 : 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, date, detail) in [
              ('Dentro de una hora', soon, clock(soon)),
              ('Mañana a las 8:00', at(1, 8), dayDate(at(1, 8))),
              if (monday > 1)
                ('El lunes a las 8:00', at(monday, 8), dayDate(at(monday, 8))),
            ])
              row(
                Glyph.clock,
                label,
                detail,
                () => Navigator.pop(context, date),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Divider(color: t.line),
            ),
            row(
              Glyph.calendar,
              'Elegir día y hora',
              '',
              () => setState(() => form = true),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          pick('Día', day, {
            for (var i = 0; i < 90; i++) i: longDay(at(i, 12), now),
          }, (v) => day = v),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: pick('Hora', hour, {
                  for (var i = 0; i < 24; i++) i: '$i',
                }, (v) => hour = v),
              ),
              Expanded(
                child: pick('Minutos', minute, {
                  for (var i = 0; i < 60; i += 5) i: two(i),
                  if (minute % 5 != 0) minute: two(minute),
                }, (v) => minute = v),
              ),
            ],
          ),
          Row(
            children: [
              Pill(
                'Volver',
                look: Look.plain,
                () => widget.at == null
                    ? setState(() => form = false)
                    : Navigator.pop(context),
              ),
              // Siempre ocupa lo mismo, para que la ventana no cambie de alto.
              Expanded(
                child: Text(
                  past ? 'Ya ha pasado' : '',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: t.red),
                ),
              ),
              Pill(
                widget.at == null ? 'Programar' : 'Elegir',
                past ? null : () => Navigator.pop(context, chosen),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const _long = [
  ...['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes'],
  ...['Sábado', 'Domingo'],
];
// «Hoy», «Mañana» o «Martes, 13/10/2026».
String longDay(DateTime d, DateTime now) => switch (_until(d, now)) {
  0 => 'Hoy, ${dayDate(d)}',
  1 => 'Mañana, ${dayDate(d)}',
  _ => '${_long[d.weekday - 1]}, ${dayDate(d)}',
};
// Con el día de la semana, aunque sea hoy o mañana.
String weekDay(DateTime d) => '${_long[d.weekday - 1]}, ${dayDate(d)}';
