import 'package:material_ui/material_ui.dart';

import 'attachments.dart' show fileSize;
import 'icons.dart';
import 'idle.dart';
import 'notices.dart';
import 'service.dart';
import 'theme.dart';
import 'tray.dart';
import 'widgets.dart';

// La misma que en pubspec.yaml: una prueba lo comprueba.
const version = '1.2.0';

class SettingsPage extends StatefulWidget {
  final List<Account> accounts;
  final void Function(Account a) onAccount;
  final void Function(Account a) onSign;
  final VoidCallback? onAdd;
  // Si este equipo es de quien lo usa. Es nulo si aquí no se elige.
  final bool? mine;
  final Future<void> Function(bool mine) onMine;
  // Si se avisa del correo nuevo, y qué se enseña. Es nulo si aquí no hay avisos.
  final bool? notices;
  final NoticeDetail detail;
  final void Function(bool on) onNotices;
  final void Function(NoticeDetail detail) onDetail;
  final bool recent;
  final void Function(bool recent) onRecent;
  final VoidCallback onShortcuts;
  // Para volver al correo, en el móvil.
  final VoidCallback? back;
  final Widget? first;
  const SettingsPage({
    required this.accounts,
    required this.onAccount,
    required this.onSign,
    required this.onAdd,
    required this.mine,
    required this.onMine,
    required this.notices,
    required this.detail,
    required this.onNotices,
    required this.onDetail,
    required this.recent,
    required this.onRecent,
    required this.onShortcuts,
    this.back,
    this.first,
    super.key,
  });
  @override
  State<SettingsPage> createState() => _SettingsPage();
}

class _SettingsPage extends State<SettingsPage> {
  int? used;
  bool changing = false;
  // Si Buzón se abre con el equipo. Es nulo si aquí no se elige.
  bool? atLogin;

  @override
  void initState() {
    super.initState();
    measure();
    opensAtLogin().then((on) {
      if (mounted) setState(() => atLogin = on);
    }).ignore();
  }

  Future<void> setAtLogin(bool on) async {
    final now = await openAtLogin(on);
    if (!mounted) return;
    setState(() => atLogin = now);
    if (now != on) toast(context, 'El sistema no ha dejado cambiarlo.');
  }

  Future<void> measure() async {
    try {
      final all = await Future.wait([
        for (final a in widget.accounts)
          if (a.remembered) a.used(),
      ]);
      if (mounted) setState(() => used = all.fold<int>(0, (x, y) => x + y));
    } catch (_) {
      // Solo es un dato: sin él, la línea no sale.
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final w = widget;
    final what = touch ? 'móvil' : 'equipo';
    final cards = [
      _Card('Cuentas', [
        for (final a in w.accounts)
          _Line(
            face: Avatar.account(a, size: 34),
            a.label,
            sub: a.email,
            end: Ico(Glyph.right, size: 16, color: t.soft, weight: 1.9),
            onTap: () => w.onAccount(a),
          ),
        if (w.onAdd != null) ...[
          Divider(color: t.line, height: 11),
          _Line(
            face: SizedBox(
              width: 36,
              child: Center(child: Ico(Glyph.plus, size: 18, color: t.blue)),
            ),
            'Añadir otra cuenta',
            color: t.blue,
            onTap: w.onAdd,
          ),
        ],
      ]),
      if (w.mine case final mine?)
        _Card('Sesión', [
          _Line(
            'Este $what es mío',
            sub: 'Mantiene la sesión abierta y guarda tus correos, cifrados.',
            end: _Switch(mine, 'Este $what es mío', changing ? null : flip),
            onTap: changing ? null : () => flip(!mine),
          ),
          if (atLogin case final on? when mine)
            _Line(
              'Abrir al encender el equipo',
              sub: 'Se queda junto al reloj, sin enseñar la ventana.',
              end: _Switch(on, 'Abrir al encender el equipo', setAtLogin),
              onTap: () => setAtLogin(!on),
            ),
          if (mine && used != null)
            _Line(
              'Correos guardados',
              end: Text(fileSize(used!), style: TextStyle(color: t.soft)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              mine
                  ? 'Apágalo si lo usa más gente: borra lo guardado y cierra la sesión tras ${Idle.limit.inMinutes} minutos sin usarlo.'
                  : 'Mientras esté apagado, la sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo, y no queda nada guardado.',
              style: TextStyle(fontSize: 13, height: 1.45, color: t.soft),
            ),
          ),
        ]),
      if (w.notices case final on?)
        _Card('Avisos', [
          _Line(
            'Avisar del correo nuevo',
            sub: touch
                ? 'Mira el correo cada 15 minutos, también con Buzón cerrado.'
                : 'También con la ventana cerrada.',
            end: _Switch(on, 'Avisar del correo nuevo', w.onNotices),
            onTap: () => w.onNotices(!on),
          ),
          if (on) ...[
            Divider(color: t.line, height: 9),
            const _Small('Qué enseñan'),
            for (final d in NoticeDetail.values)
              _Option(d.label, d == w.detail, () => w.onDetail(d)),
          ],
        ]),
      _Card('Al redactar', [
        const _Small('Sugerir direcciones de'),
        for (final recent in [true, false])
          _Option(
            recent ? 'Contactos y enviados recientes' : 'Solo contactos',
            recent == w.recent,
            () => w.onRecent(recent),
          ),
      ]),
      _Card('Firma', [
        for (final a in w.accounts)
          _Line(
            face: Avatar.account(a, size: 34),
            a.label,
            sub: (a.sign ?? '').isEmpty
                ? 'Sin firma'
                : a.signs
                ? a.sign!.split('\n').first
                : 'No se pone',
            end: Ico(Glyph.right, size: 16, color: t.soft, weight: 1.9),
            onTap: () => w.onSign(a),
          ),
      ]),
      _Card('Ayuda', [
        if (!touch)
          _Line(
            'Atajos de teclado',
            end: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Text('F1', style: TextStyle(fontSize: 13, color: t.soft)),
                Ico(Glyph.right, size: 16, color: t.soft, weight: 1.9),
              ],
            ),
            onTap: w.onShortcuts,
          ),
        const _Line(
          'Buzón $version',
          sub: 'Aplicación independiente. No es oficial de EducaMadrid.',
        ),
      ]),
    ];
    // En dos columnas, a la izquierda lo del equipo y a la derecha lo que se elige.
    bool right(_Card c) =>
        const {'Avisos', 'Al redactar', 'Firma'}.contains(c.title);
    Widget column(Iterable<_Card> some) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: big ? 9 : 12,
      children: [...some],
    );
    return ColoredBox(
      color: t.read,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Header(
            'Ajustes',
            first: w.back == null
                ? w.first
                : RoundButton(
                    Glyph.back,
                    'Volver',
                    w.back,
                    size: big ? 46 : 36,
                    icon: big ? 22 : 19,
                  ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: big ? 10 : 16,
                  vertical: big ? 10 : 14,
                ),
                child: box.maxWidth < 720
                    ? column(cards)
                    : Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 960),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 12,
                            children: [
                              Expanded(
                                child: column(cards.where((c) => !right(c))),
                              ),
                              Expanded(child: column(cards.where(right))),
                            ],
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

  Future<void> flip(bool mine) async {
    setState(() => changing = true);
    await widget.onMine(mine);
    if (!mounted) return;
    setState(() => changing = false);
    await measure();
  }
}

class _Card extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  const _Card(this.title, this.rows);
  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    rim: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                fontSize: roomy(context) ? 14 : 13,
                fontWeight: FontWeight.w600,
                color: Tones.of(context).soft,
              ),
            ),
          ),
        ),
        ...rows,
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  final Widget? face, end;
  final String title, sub;
  final Color? color;
  final VoidCallback? onTap;
  const _Line(
    this.title, {
    this.face,
    this.sub = '',
    this.end,
    this.color,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final big = roomy(context);
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: big ? 58 : 46),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            if (face != null) ...[face!, const SizedBox(width: 13)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: big ? 16 : 14,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: Tones.of(context).soft,
                      ),
                    ),
                ],
              ),
            ),
            if (end != null) ...[const SizedBox(width: 12), end!],
          ],
        ),
      ),
    );
    return onTap == null
        ? body
        : InkWell(
            borderRadius: BorderRadius.circular(10),
            // El texto llega hasta el borde: un fondo al pasar el ratón quedaría pegado a él.
            hoverColor: Colors.transparent,
            onTap: onTap,
            child: body,
          );
  }
}

class _Small extends StatelessWidget {
  final String text;
  const _Small(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: Tones.of(context).soft),
    ),
  );
}

class _Option extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Option(this.label, this.on, this.onTap);
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(23),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: big ? 46 : 36),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on ? t.blue : t.soft,
                    width: on ? 2 : 1.5,
                  ),
                ),
                child: on
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: t.blue,
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: big ? 16 : 14,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  final bool on;
  final String label;
  final void Function(bool on)? onChanged;
  const _Switch(this.on, this.label, this.onChanged);
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    return Semantics(
      label: label,
      toggled: on,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!on),
        child: AnimatedContainer(
          duration: Pace.flip,
          width: 40,
          height: 24,
          padding: const EdgeInsets.all(3),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: on ? t.blue : t.soft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: on ? t.onBlue : t.card,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

// Un ajuste con su propia ficha: en el ordenador es una ventana y en el móvil, una pantalla.
Future<T?> _ask<T>(
  BuildContext context,
  String title,
  Widget card, {
  double width = 420,
}) => roomy(context)
    ? Navigator.push<T>(
        context,
        MaterialPageRoute(
          builder: (ctx) => Scaffold(
            backgroundColor: Tones.of(ctx).read,
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Header(
                    title,
                    first: RoundButton(
                      Glyph.back,
                      'Volver',
                      () => Navigator.pop(ctx),
                      size: 46,
                      icon: 22,
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(10),
                      child: Panel(
                        padding: const EdgeInsets.all(18),
                        child: card,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      )
    : showDialog<T>(
        context: context,
        animationStyle: Pace.box,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
              child: card,
            ),
          ),
        ),
      );

// La ficha de una cuenta: cómo se llama aquí y cerrar su sesión. Devuelve lo elegido.
typedef AccountChoice = ({String? name, bool leave});

Future<AccountChoice?> showAccount(BuildContext context, Account a) =>
    _ask(context, 'Cuenta', _AccountCard(a));

// La firma de una cuenta. Devuelve la nueva, si se guarda.
typedef SignChoice = ({String text, bool on});

Future<SignChoice?> showSignature(BuildContext context, Account a) =>
    _ask(context, 'Firma', _SignCard(a), width: 520);

class _SignCard extends StatefulWidget {
  final Account a;
  const _SignCard(this.a);
  @override
  State<_SignCard> createState() => _SignCardState();
}

class _SignCardState extends State<_SignCard> {
  late final text = TextEditingController(text: widget.a.sign);
  late bool on = widget.a.signs;
  bool asking = false;
  String? wrong;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> bring() async {
    setState(() {
      asking = true;
      wrong = null;
    });
    String? sign, error;
    try {
      sign = await widget.a.webSignature();
      if (sign.isEmpty) error = 'En la web no tienes ninguna firma.';
    } catch (e) {
      error = failure(e);
    }
    if (!mounted) return;
    setState(() {
      asking = false;
      wrong = error;
      if (error == null) text.text = sign!;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final a = widget.a;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Avatar.account(a, size: 34),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                big ? a.label : 'Firma de ${a.label}',
                style: TextStyle(
                  fontSize: big ? 19 : 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          label: 'Texto de la firma',
          child: TextField(
            controller: text,
            minLines: 5,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Tu nombre, tu cargo, tu centro…',
              contentPadding: const EdgeInsets.all(14),
              border: _edge(t.line),
              enabledBorder: _edge(t.line),
              focusedBorder: _edge(t.blue),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          wrong ?? 'Va sin negritas, enlaces ni imágenes. La de la web no se cambia.',
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: wrong == null ? t.soft : t.red,
          ),
        ),
        const SizedBox(height: 8),
        _Line(
          'Ponerla en lo que escriba',
          end: _Switch(
            on,
            'Ponerla en lo que escriba',
            (x) => setState(() => on = x),
          ),
          onTap: () => setState(() => on = !on),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Pill(
              asking ? 'Mirando…' : 'Traer la de la web',
              asking ? null : bring,
              look: Look.soft,
            ),
            Pill('Guardar', () {
              Navigator.pop<SignChoice>(context, (text: text.text, on: on));
            }),
          ],
        ),
      ],
    );
  }

  static OutlineInputBorder _edge(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c),
  );
}

class _AccountCard extends StatefulWidget {
  final Account a;
  const _AccountCard(this.a);
  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  late final name = TextEditingController(text: widget.a.label);
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void end({String? name, bool leave = false}) =>
      Navigator.pop(context, (name: name, leave: leave));

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final a = widget.a;
    final soft = TextStyle(fontSize: 13, height: 1.45, color: t.soft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Avatar.account(a, size: big ? 56 : 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    a.label,
                    style: TextStyle(
                      fontSize: big ? 19 : 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SelectableText(a.email, style: TextStyle(color: t.soft)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Nombre en Buzón', style: TextStyle(fontSize: 14, color: t.soft)),
        const SizedBox(height: 7),
        Semantics(
          label: 'Nombre en Buzón',
          child: TextField(
            controller: name,
            maxLength: 20,
            onSubmitted: (_) => end(name: name.text),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 17,
                vertical: big ? 14 : 10,
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text('Solo lo ves tú, en las carpetas y en la lista.', style: soft),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Pill('Cerrar sesión', look: Look.danger, () => end(leave: true)),
            Pill('Guardar', () => end(name: name.text)),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Cerrar sesión quita la cuenta de este ${touch ? 'móvil' : 'equipo'}. En EducaMadrid no se borra nada.',
          style: soft,
        ),
      ],
    );
  }
}
