import 'package:material_ui/material_ui.dart';

import 'attachments.dart';
import 'icons.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// Lo que se puede tener delante, además de la carpeta elegida.
enum Place { folder, unread, flagged, scheduled, outbox, contacts, settings }

// El orden de las carpetas lo eligió el autor. Las suyas van tras el Archivo.
const folderOrder = [
  FolderKind.sent,
  FolderKind.drafts,
  FolderKind.archive,
  FolderKind.other,
  FolderKind.junk,
  FolderKind.trash,
];

// El lateral: cuentas, bandeja, carpetas y, abajo, los ajustes, los contactos y el modo
// oscuro. En el móvil es el cajón, con todo más grande.
class Sidebar extends StatelessWidget {
  final List<Account> accounts;
  // La cuenta a la vista. Es nula si están todas juntas.
  final Account? shown;
  final Place place;
  final Folder current;
  final ThemeMode mode;
  // Es nulo si no se puede esconder.
  final VoidCallback? hide;
  final void Function(Account? a) onAccount;
  final void Function(Folder f) onFolder;
  final void Function(Place p) onPlace;
  final void Function(ThemeMode mode) onMode;
  // Mensajes arrastrados desde la lista. `accepts`: si alguno puede ir a esa carpeta.
  final bool Function(List<Mail> all, Folder f) accepts;
  final void Function(List<Mail> all, Folder f) onDrop;
  const Sidebar({
    required this.accounts,
    required this.shown,
    required this.place,
    required this.current,
    required this.mode,
    required this.hide,
    required this.onAccount,
    required this.onFolder,
    required this.onPlace,
    required this.onMode,
    required this.accepts,
    required this.onDrop,
    super.key,
  });

  // Las de la cuenta a la vista o, con todas juntas, las de todas sin repetir las comunes.
  List<Folder> get folders {
    final all = <(FolderKind, String), Folder>{};
    for (final a in shown == null ? accounts : [shown!]) {
      for (final f in a.folders) {
        final own = f.kind == FolderKind.other;
        all.putIfAbsent((f.kind, own ? f.path : ''), () => f);
      }
    }
    return [
      for (final kind in folderOrder)
        ...all.values.where((f) => f.kind == kind),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final seen = shown == null ? accounts : [shown!];
    int sum(int Function(Account a) count) =>
        seen.fold(0, (all, a) => all + count(a));
    // La misma carpeta en cada cuenta.
    int within(Folder f, int Function(Account a, Folder f) count) => sum(
      (a) => switch (sameFolder(a, f)) {
        final own? => count(a, own),
        null => 0,
      },
    );
    bool here(Folder f) =>
        place == Place.folder &&
        f.kind == current.kind &&
        (f.kind != FolderKind.other || f.path == current.path);
    final lead = big ? 20.0 : 17.0;
    Widget icon(Glyph g, [Color? color]) => Ico(g, size: lead, color: color);
    Widget folder(Folder f) => _Drop(
      accepts: (all) => accepts(all, f),
      onDrop: (all) => onDrop(all, f),
      builder: (over) => _Row(
        icon(folderIcons[f.kind]!),
        f.label,
        count: switch (f.kind) {
          FolderKind.drafts => within(f, (a, f) => a.messagesIn(f)),
          FolderKind.inbox ||
          FolderKind.other => within(f, (a, f) => a.unreadIn(f)),
          _ => 0,
        },
        on: here(f),
        over: over,
        onTap: () => onFolder(f),
      ),
    );
    final [sent, ...rest] = switch (folders) {
      [final first, ...final more] when first.kind == FolderKind.sent => [
        first,
        ...more,
      ],
      final all => [null, ...all],
    };
    return Material(
      color: t.side,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: t.sideLine)),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hide != null)
                Container(
                  height: 50,
                  padding: const EdgeInsets.only(left: 11),
                  alignment: Alignment.centerLeft,
                  child: RoundButton(
                    Glyph.panel,
                    'Ocultar las carpetas',
                    hide,
                    size: 36,
                    icon: 18,
                  ),
                )
              else
                const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    if (accounts.length > 1) ...[
                      const _Head('Cuentas'),
                      _Row(
                        icon(Glyph.all),
                        'Todas',
                        count: accounts.fold(0, (n, a) => n + a.unread),
                        bold: shown == null,
                        onTap: () => onAccount(null),
                      ),
                      for (final a in accounts)
                        _Row(
                          Avatar.account(a, size: lead + 5),
                          a.label,
                          count: a.unread,
                          bold: a == shown,
                          onTap: () => onAccount(a),
                        ),
                    ],
                    const _Head('Bandeja'),
                    folder(inboxFolder),
                    _Row(
                      Container(
                        width: 5,
                        height: lead + 2,
                        decoration: BoxDecoration(
                          color: t.blue,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      'Sin leer',
                      count: sum((a) => a.marks(flagged: false)),
                      on: place == Place.unread,
                      onTap: () => onPlace(Place.unread),
                    ),
                    _Row(
                      icon(Glyph.flag, t.red),
                      'Marcados',
                      count: sum((a) => a.marks(flagged: true)),
                      on: place == Place.flagged,
                      onTap: () => onPlace(Place.flagged),
                    ),
                    const _Head('Carpetas'),
                    if (sent != null) folder(sent),
                    _Row(
                      icon(Glyph.clock),
                      'Programados',
                      count: sum((a) => a.planned.length),
                      on: place == Place.scheduled,
                      onTap: () => onPlace(Place.scheduled),
                    ),
                    for (final f in rest) folder(f!),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.sideLine)),
                ),
                child: Column(
                  children: [
                    _Space(seen, all: shown == null && accounts.length > 1),
                    Row(
                      children: [
                        _Foot(
                          Glyph.gear,
                          'Ajustes',
                          on: place == Place.settings,
                          onTap: () => onPlace(Place.settings),
                        ),
                        _Foot(
                          Glyph.people,
                          'Contactos',
                          on: place == Place.contacts,
                          onTap: () => onPlace(Place.contacts),
                        ),
                        Expanded(
                          child: MenuButton(
                            right: true,
                            width: big ? 224 : 204,
                            blocks: () => [
                              [
                                for (final (glyph, name, value) in const [
                                  (Glyph.sun, 'Claro', ThemeMode.light),
                                  (Glyph.moon, 'Oscuro', ThemeMode.dark),
                                  (
                                    Glyph.auto,
                                    'Como el sistema',
                                    ThemeMode.system,
                                  ),
                                ])
                                  Act(
                                    glyph,
                                    name,
                                    () => onMode(value),
                                    color: t.ink,
                                    on: value == mode,
                                  ),
                              ],
                            ],
                            builder: (open, press) => Row(
                              children: [
                                _Foot(
                                  Glyph.moon,
                                  'Claro u oscuro',
                                  on: open,
                                  onTap: press,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// La carpeta que en esa cuenta hace de `f`. Las que ha creado cada uno solo son la misma si
// se llaman igual.
Folder? sameFolder(Account a, Folder f) => f.kind == FolderKind.other
    ? a.folders.where((x) => x.path == f.path).firstOrNull
    : f.kind == FolderKind.inbox
    ? a.inbox
    : a.folderFor(f.kind);

class _Head extends StatelessWidget {
  final String text;
  const _Head(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(10, roomy(context) ? 13 : 15, 10, 5),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          fontSize: roomy(context) ? 13 : 12,
          fontWeight: FontWeight.w500,
          color: Tones.of(context).soft,
        ),
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  final Widget first;
  final String label;
  final int count;
  // `on`: es lo que se ve. `bold`: es la cuenta a la vista. `over`: se arrastra algo encima.
  final bool on, bold, over;
  final VoidCallback onTap;
  const _Row(
    this.first,
    this.label, {
    required this.onTap,
    this.count = 0,
    this.on = false,
    this.bold = false,
    this.over = false,
  });
  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final strong = on || bold;
    final style = TextStyle(
      fontSize: big ? 16 : 14,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    );
    return Semantics(
      selected: strong,
      button: true,
      child: Material(
        color: on || over ? t.picked : Colors.transparent,
        shape: StadiumBorder(
          side: over ? BorderSide(color: t.blue, width: 1.5) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: big ? 44 : 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7.5),
              child: Row(
                children: [
                  // Un avatar es algo más ancho que un icono: los textos quedan alineados.
                  SizedBox(
                    width: big ? 25 : 22,
                    child: Center(child: first),
                  ),
                  SizedBox(width: big ? 11.5 : 8.5),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                  if (count > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, right: 2.5),
                      child: Text(
                        '$count',
                        style: style.copyWith(
                          fontSize: big ? 15 : 13,
                          color: strong ? t.ink : t.soft,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Cuánto ocupa el buzón en EducaMadrid y cuánto queda. Con todas las cuentas a la vista, el
// de la más llena: el sitio de una no le sirve a otra.
class _Space extends StatelessWidget {
  final List<Account> accounts;
  final bool all;
  const _Space(this.accounts, {required this.all});

  static double _part(Account a) => switch (a.quota) {
    final q? => (q.used / q.limit).clamp(0, 1).toDouble(),
    null => 0,
  };
  static String _said(Account a) =>
      '${roomSize(a.quota!.used)} de ${roomSize(a.quota!.limit)}';

  @override
  Widget build(BuildContext context) {
    final known = [
      for (final a in accounts)
        if (a.quota != null) a,
    ];
    // Mientras se pregunta, la barra vacía guarda el sitio: así no se mueve nada al llegar.
    if (known.isEmpty && accounts.every((a) => a.weighed)) {
      return const SizedBox.shrink();
    }
    final t = Tones.of(context);
    final big = roomy(context);
    final a = known.isEmpty
        ? null
        : known.reduce((a, b) => _part(b) > _part(a) ? b : a);
    final part = a == null ? 0.0 : _part(a);
    final full = part >= .9;
    final style = TextStyle(fontSize: big ? 13 : 12, color: t.soft);
    final bar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                a == null ? '' : _said(a),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (a != null)
              Text(
                part == 1
                    ? 'Lleno'
                    : '${roomSize(a.quota!.limit - a.quota!.used)} libres',
                style: full
                    ? style.copyWith(color: t.red, fontWeight: FontWeight.w600)
                    : style,
              ),
          ],
        ),
        SizedBox(height: big ? 7 : 6),
        // El texto de encima ya lo dice.
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: part,
            minHeight: big ? 6 : 5,
            borderRadius: BorderRadius.circular(3),
            color: full ? t.red : t.blue,
            backgroundColor: t.picked,
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        big ? 12 : 9,
        big ? 10 : 8,
        big ? 12 : 9,
        big ? 9 : 7,
      ),
      child: Tooltip(
        message: [
          for (final a in known)
            '${all ? '${a.label}: ' : 'Espacio en EducaMadrid: '}${_said(a)} (${(_part(a) * 100).round()} %)',
        ].join('\n'),
        child: all
            ? Row(
                children: [
                  if (a == null)
                    const SizedBox(width: 22)
                  else
                    Avatar.account(a, size: 22),
                  const SizedBox(width: 8),
                  Expanded(child: bar),
                ],
              )
            : bar,
      ),
    );
  }
}

// Uno de los tres botones de abajo.
class _Foot extends StatelessWidget {
  final Glyph glyph;
  final String tip;
  final bool on;
  final VoidCallback onTap;
  const _Foot(this.glyph, this.tip, {required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final big = roomy(context);
    return Expanded(
      child: Tooltip(
        message: tip,
        child: Material(
          color: on ? Tones.of(context).picked : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: big ? 50 : 40,
              child: Center(child: Ico(glyph, size: big ? 23 : 20)),
            ),
          ),
        ),
      ),
    );
  }
}

// Una carpeta donde se pueden soltar mensajes.
class _Drop extends StatelessWidget {
  final bool Function(List<Mail> all) accepts;
  final void Function(List<Mail> all) onDrop;
  final Widget Function(bool over) builder;
  const _Drop({
    required this.accepts,
    required this.onDrop,
    required this.builder,
  });
  @override
  // Se puede soltar en cualquiera, para poder decir por qué no se mueve. Solo se resaltan
  // las que valen.
  Widget build(BuildContext context) => DragTarget<List<Mail>>(
    onAcceptWithDetails: (d) => onDrop(d.data),
    builder: (_, over, _) => builder(over.any((all) => accepts(all!))),
  );
}
