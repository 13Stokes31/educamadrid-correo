import 'package:material_ui/material_ui.dart';

import 'contacts.dart' show Person;
import 'icons.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// Un mensaje que aún no ha salido: programado para más tarde o esperando en la bandeja de
// salida. Dice qué le pasa y qué se puede hacer con él.
class Ticket extends StatelessWidget {
  final String title, headline, detail, subject, note;
  final Glyph glyph;
  final Account account;
  final List<Person> to;
  // Lo que pasa es un problema.
  final bool wrong, busy;
  final List<Widget> actions;
  // En el móvil ocupa toda la pantalla y hay que poder volver.
  final VoidCallback? back;
  const Ticket({
    required this.title,
    required this.glyph,
    required this.headline,
    required this.detail,
    required this.account,
    required this.to,
    required this.subject,
    required this.note,
    required this.actions,
    this.wrong = false,
    this.busy = false,
    this.back,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final size = big ? 16.0 : 15.0;
    Widget line(String name, Widget child) => Container(
      constraints: BoxConstraints(minHeight: big ? 50 : 44),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(name, style: TextStyle(color: t.soft)),
          ),
          Expanded(child: child),
        ],
      ),
    );
    Widget person(Widget face, String name, [String email = '']) => Tooltip(
      message: email,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          face,
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: size),
            ),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: t.read,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Header(
            title,
            size: big ? 17 : 15,
            first: back == null
                ? null
                : RoundButton(Glyph.back, 'Volver', back, size: 46, icon: 22),
          ),
          Expanded(
            child: Busy(
              on: busy,
              child: ListView(
                padding: EdgeInsets.all(big ? 10 : 12),
                children: [
                  Panel(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
                          child: Row(
                            children: [
                              Ico(
                                glyph,
                                size: 26,
                                color: wrong ? t.red : t.blue,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      headline,
                                      style: TextStyle(
                                        fontSize: big ? 19 : 20,
                                        height: 1.3,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (detail.isNotEmpty)
                                      Text(
                                        detail,
                                        style: TextStyle(color: t.soft),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        line(
                          'De',
                          person(
                            Avatar.account(account, size: 22),
                            account.label,
                            account.email,
                          ),
                        ),
                        line(
                          'Para',
                          Wrap(
                            spacing: 14,
                            runSpacing: 6,
                            children: [
                              for (final p in to.take(8))
                                person(
                                  Avatar(p.label, size: 22),
                                  p.brief,
                                  p.email,
                                ),
                              if (to.length > 8)
                                Text(
                                  'y ${to.length - 8} más',
                                  style: TextStyle(
                                    fontSize: size,
                                    color: t.soft,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        line(
                          'Asunto',
                          Text(
                            titled(subject),
                            style: TextStyle(
                              fontSize: size,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Text(
                            note,
                            style: TextStyle(height: 1.45, color: t.soft),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: actions,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
