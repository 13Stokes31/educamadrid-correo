import 'package:material_ui/material_ui.dart';

import 'service.dart';
import 'widgets.dart';
import 'web_schedule.dart';

const _days = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  ...['ene', 'feb', 'mar', 'abr', 'may', 'jun'],
  ...['jul', 'ago', 'sep', 'oct', 'nov', 'dic'],
];

String dayName(DateTime d, DateTime now) => switch (DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays) {
  0 => 'hoy',
  1 => 'mañana',
  _ => '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}',
};
String momentName(DateTime d, [DateTime? now]) =>
    '${dayName(d, now ?? DateTime.now())} a las ${d.hour}:${two(d.minute)}';

// Pregunta cuándo enviar. El calendario de Flutter saldría en inglés.
Future<DateTime?> pickMoment(BuildContext context, [DateTime? now]) =>
    showDialog<DateTime>(
      context: context,
      builder: (_) => _Moment(now ?? DateTime.now()),
    );

class _Moment extends StatefulWidget {
  final DateTime now;
  const _Moment(this.now);
  @override
  State<_Moment> createState() => _MomentState();
}

class _MomentState extends State<_Moment> {
  late final now = widget.now;
  int day = 1, hour = 8, minute = 0;
  // Sumar días al número, y no horas a la fecha: así no afecta el cambio de hora.
  DateTime at(int days, int hour, [int minute = 0]) =>
      DateTime(now.year, now.month, now.day + days, hour, minute);
  DateTime get chosen => at(day, hour, minute);
  bool get late_ => !chosen.isAfter(now);

  Widget pick(
    String label,
    int value,
    Map<int, String> all,
    void Function(int) set,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in all.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (v) => setState(() => set(v!)),
  );

  @override
  Widget build(BuildContext context) {
    final monday = 8 - now.weekday;
    final soon = now.add(const Duration(hours: 1));
    return AlertDialog(
      scrollable: true,
      title: const Text('Programar envío'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (label, date) in [
            ('Dentro de una hora', soon),
            ('Mañana a las 8:00', at(1, 8)),
            if (monday > 1) ('El lunes a las 8:00', at(monday, 8)),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(label),
              onTap: () => Navigator.pop(context, date),
            ),
          const Divider(),
          const SizedBox(height: 10),
          pick('Día', day, {
            for (var i = 0; i < 90; i++) i: dayName(at(i, 12), now),
          }, (v) => day = v),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: pick('Hora', hour, {
                  for (var i = 0; i < 24; i++) i: two(i),
                }, (v) => hour = v),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: pick('Minutos', minute, {
                  for (var i = 0; i < 60; i += 5) i: two(i),
                }, (v) => minute = v),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Siempre ocupa lo mismo, para que el cuadro no cambie de alto.
          Text(
            late_
                ? 'Esa hora ya ha pasado.'
                : 'Lo envía EducaMadrid, aunque Buzón esté cerrado.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: late_ ? null : () => Navigator.pop(context, chosen),
          child: const Text('Elegir'),
        ),
      ],
    );
  }
}

// Los envíos pendientes de cada cuenta. Se piden a la web cada vez que se abre.
class ScheduledPage extends StatefulWidget {
  final List<Account> accounts;
  const ScheduledPage(this.accounts, {super.key});
  @override
  State<ScheduledPage> createState() => _ScheduledPage();
}

class _ScheduledPage extends State<ScheduledPage> {
  late Account a = widget.accounts.first;
  List<Scheduled>? rows;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => _do(() async {});

  // Hace algo en la web y vuelve a pedir la lista.
  Future<void> _do(Future<void> Function() act) async {
    final a = this.a;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await act();
      final all = await a.scheduled();
      if (mounted && a == this.a) setState(() => rows = all);
    } catch (e) {
      if (mounted && a == this.a) setState(() => error = failure(e));
    } finally {
      if (mounted && a == this.a) setState(() => busy = false);
    }
  }

  Future<void> cancel(Scheduled m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cancelar este envío?'),
        content: Text(
          '«${titled(m.subject)}» no se enviará. Volverá a Borradores.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mantener'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancelar envío'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _do(() => a.cancelScheduled(m.id));
    if (mounted && error == null) {
      toast(context, 'Envío cancelado. Lo tienes en Borradores.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final grey = TextStyle(color: c.onSurfaceVariant);
    final rows = this.rows ?? const <Scheduled>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Programados'),
        actions: [
          IconButton(
            onPressed: busy ? null : load,
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                SizedBox(
                  height: 4,
                  child: busy ? const LinearProgressIndicator() : null,
                ),
                if (widget.accounts.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final x in widget.accounts)
                          ChoiceChip(
                            label: Text(x.label),
                            selected: x == a,
                            onSelected: (_) {
                              setState(() {
                                a = x;
                                this.rows = null;
                              });
                              load();
                            },
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    a.demo ? 'Demo · No se enviará nada.' : 'Los envía EducaMadrid a su hora, aunque Buzón esté cerrado. Para cambiar uno, cancélalo: vuelve a Borradores.',
                    style: grey,
                  ),
                ),
                if (error != null)
                  Text(error!, style: TextStyle(color: c.error))
                else if (this.rows != null && rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No hay envíos programados.'),
                  ),
                for (final m in rows)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  titled(m.subject),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text('Sale el ${m.time}'),
                                Text(
                                  'Para ${m.to}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: grey,
                                ),
                                if (m.problem.isNotEmpty)
                                  Text(
                                    'La web avisa: ${m.problem}',
                                    style: TextStyle(color: c.error),
                                  ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: busy ? null : () => cancel(m),
                            child: const Text('Cancelar'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
