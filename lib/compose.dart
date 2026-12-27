import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import 'address_field.dart';
import 'attachments.dart';
import 'contacts.dart';
import 'icons.dart';
import 'message.dart';
import 'scheduled.dart';
import 'service.dart';
import 'theme.dart';
import 'widgets.dart';

// Cómo ha acabado: lo que hay que contar y, si se ha enviado, el mensaje que se ha dejado
// en la bandeja de salida. `planned`: ha quedado programado.
typedef Ending = ({Account a, String status, String? sent, bool planned});

// El mensaje al que se responde o que se reenvía. `quote`: lo que se añade al final del
// texto al enviarlo.
typedef Original = ({Account a, Note n, String quote});

class Compose extends StatefulWidget {
  // Cuentas desde las que se puede enviar. Se empieza con la primera.
  final List<Account> accounts;
  // Con `group`, `to` es toda la gente de ese grupo.
  final List<Person> to, cc;
  final String group;
  final String subject, thread, body;
  final List<Attachment> files;
  // Carpeta y número del mensaje al que se responde, en la primera cuenta.
  final (String, int)? reply;
  // Borrador que se sigue escribiendo, y el mensaje que lo guarda en la primera cuenta. Si
  // se acaba de deshacer su envío, todavía no hay ninguno.
  final (OpenDraft, Note?)? draft;
  final String title;
  final Original? original;
  // Se está cambiando un envío programado para entonces.
  final DateTime? at;
  final void Function(Ending end) done;
  const Compose(
    this.accounts, {
    required this.done,
    this.title = 'Mensaje nuevo',
    this.original,
    this.at,
    this.to = const [],
    this.group = '',
    this.cc = const [],
    this.subject = '',
    this.thread = '',
    this.body = '',
    this.files = const [],
    this.reply,
    this.draft,
    super.key,
  });
  @override
  State<Compose> createState() => ComposeState();
}

class ComposeState extends State<Compose> {
  late Account a = widget.accounts.first;
  late List<Person> recent = recentFor(a);
  late final Draft? opened = widget.draft?.$1.draft;
  late final to = widget.group.isEmpty
      ? field(opened?.to, widget.to)
      : (field(null, const [])..addGroup(widget.group, widget.to));
  late final cc = field(opened?.cc, widget.cc);
  late final bcc = field(opened?.bcc, const []);
  Addresses field(List<Address>? kept, List<Person> asked) =>
      Addresses(kept == null ? asked : a.people(kept, ''), a.names);
  late final subject = TextEditingController(
    text: opened?.subject ?? widget.subject,
  );
  // Se empieza a escribir por delante de lo que ya haya.
  late final body = TextEditingController.fromValue(
    TextEditingValue(
      text: opened?.body ?? '${widget.body}$sign',
      selection: const TextSelection.collapsed(offset: 0),
    ),
  );
  // La firma tal como se ha puesto. Un borrador ya trae la suya.
  late String sign = widget.draft == null ? a.signature : '';
  // Lo escrito, sin contar la firma.
  String get said => body.text.replaceFirst(sign, '').trim();
  late List<Attachment> files = opened?.attachments ?? widget.files;
  late bool copies = cc.chosen.isNotEmpty || bcc.chosen.isNotEmpty;
  // Lo que se añade al reenviar, mientras no se pase al texto para cambiarlo.
  late String quote = widget.original?.quote ?? '';
  // Se ve el mensaje original entero.
  bool unfolded = false;
  // Cuándo saldrá el envío programado que se está cambiando.
  late DateTime? at = widget.at;
  bool get editing => widget.at != null;
  final writing = FocusNode();
  // `leaving`: se está guardando o descartando para salir.
  bool sending = false, picking = false, leaving = false;

  // Todas las versiones del borrador llevan el mismo identificador.
  late final String id;
  // Cuentas donde hay una versión. Es una, salvo mientras se cambia de cuenta.
  final kept = <Account>{};
  // Borrador que no se puede sustituir por uno de texto sencillo: al guardar el nuevo, va a
  // la papelera.
  Note? replaced;
  // Lo escrito cuando se guardó por última vez o, si no se ha guardado, al empezar.
  late String saved;
  // Lo que había al empezar.
  late final String start;
  DateTime? savedAt;
  String? problem;
  bool saving = false;
  Future<String?> queue = Future.value();
  late final Timer every;
  int turns = 0;

  @override
  void initState() {
    super.initState();
    saved = start = written;
    if (widget.draft case (final open, final note)) {
      if (a.grouped[open.id] case final all?) {
        for (final (i, groups) in all.indexed) {
          [to, cc, bcc][i].regroup(groups);
        }
      }
      final same = open.id.isNotEmpty && !open.formatted;
      id = same ? open.id : newDraftId();
      same ? kept.add(a) : replaced = note;
      if (note == null) {
        // Ya no está en la salida: hay que guardarlo cuanto antes.
        saved = '';
        save(asked: false);
      }
    } else {
      id = newDraftId();
    }
    every = Timer.periodic(const Duration(seconds: 15), (_) {
      // Cada vez se sube entero: cuanto más pesan los adjuntos, menos a menudo.
      final weight = files.fold(0, (sum, f) => sum + f.data.length);
      if (sending || leaving || turns++ < weight ~/ (4 * 1024 * 1024)) return;
      turns = 0;
      save(asked: false);
    });
  }

  @override
  void dispose() {
    every.cancel();
    for (final field in [to, cc, bcc]) {
      field.dispose();
    }
    subject.dispose();
    body.dispose();
    writing.dispose();
    super.dispose();
  }

  // Las sugerencias son de la cuenta que envía, sin mezclar las de otras.
  List<Person> recentFor(Account a) => a.suggestRecent
      ? recentOnly(a.book, a.outbox.take(100).expand((m) => m.people), a.email)
      : const [];

  // El mensaje tal como está, sin repetir a nadie.
  Draft get content {
    final seen = <String>{};
    List<Address> once(Addresses field) => [
      for (final p in field.all)
        if (seen.add(p.email.toLowerCase())) addressOf(p),
    ];
    return Draft(
      name: a.name,
      to: once(to),
      cc: once(cc),
      bcc: once(bcc),
      subject: subject.text.trim(),
      body: quote.isEmpty ? body.text : '${body.text}\n\n$quote',
      thread: opened?.thread ?? widget.thread,
      attachments: files,
    );
  }

  // Para saber si ha cambiado algo. Los adjuntos no cambian por dentro.
  String get written {
    final d = content;
    return jsonEncode([
      for (final all in [d.to, d.cc, d.bcc]) [for (final x in all) x.email],
      d.subject,
      d.body,
      '${at ?? ''}',
      for (final f in files) identityHashCode(f),
    ]);
  }

  // Guarda lo escrito en Borradores, si hay algo nuevo. Devuelve por qué no ha podido. Lo
  // que se guarda es lo que hay al llamarla, aunque después se cierre la pantalla.
  Future<String?> save({bool asked = true}) {
    if (sending) return Future.value();
    remember();
    final from = a, text = written, d = content;
    return queue = queue.then((_) => keep(from, text, d, asked));
  }

  // El mensaje no dice qué grupos se eligieron. Hace falta al deshacer el envío.
  void remember() => a.grouped[id] = [
    for (final f in [to, cc, bcc]) f.groups,
  ];

  Future<String?> keep(Account from, String text, Draft d, bool asked) async {
    final fresh = text == saved && (kept.isEmpty || kept.contains(from));
    if (fresh && kept.length < 2) return problem = null;
    show(() => saving = true);
    String? error;
    try {
      if (!fresh) {
        await from.saveDraft(d, id, asked: asked);
        kept.add(from);
        saved = text;
        savedAt = DateTime.now();
      }
      // Al cambiar de cuenta, el borrador se va con ella.
      for (final x in [...kept.where((x) => x != from)]) {
        await x.dropDraft(id, trash: false);
        kept.remove(x);
      }
      await retire();
    } catch (e) {
      error = failure(e);
    }
    show(() {
      saving = false;
      problem = error;
    });
    return error;
  }

  // La pantalla se puede haber cerrado mientras se guardaba.
  void show(VoidCallback change) => mounted ? setState(change) : change();

  Future<void> retire() async {
    final first = widget.accounts.first;
    final trash = first.folderFor(FolderKind.trash);
    if (replaced case final n? when trash != null) await first.move([n], trash);
    replaced = null;
  }

  // Lo enviado ya no es un borrador. Dice si se ha podido quitar.
  Future<bool> clear() async {
    await queue;
    try {
      for (final x in [...kept]) {
        await x.dropDraft(id, trash: false);
        kept.remove(x);
      }
      await retire();
      return true;
    } catch (_) {
      return false;
    }
  }

  // Al salir se guarda solo: no hay que decidir nada para no perder el texto.
  Future<void> leave() async {
    if (sending || leaving) return;
    if (editing) return restore();
    FocusScope.of(context).unfocus();
    setState(() => leaving = true);
    final error = await save();
    if (!mounted) return;
    setState(() => leaving = false);
    if (error == null) {
      // Si no se ha tocado nada, tampoco hay nada que contar.
      close(savedAt == null ? '' : 'Guardado en Borradores.');
      return;
    }
    if (await stop(
      'No se ha podido guardar el borrador',
      '$error\n\nSi sales, se perderá lo que no se haya guardado.',
      'Salir sin guardar',
    )) {
      close('');
    }
  }

  // Salir sin cambiar un envío programado: al abrirlo dejó de estarlo, así que se vuelve a
  // programar como estaba.
  Future<void> restore() async {
    final open = widget.draft!.$1;
    if (written != start &&
        !await stop(
          '¿Salir sin guardar los cambios?',
          'El mensaje saldrá como estaba, ${momentName(widget.at!)}.',
          'Salir sin guardar',
        )) {
      return;
    }
    // Con formato, programarlo otra vez desde aquí se lo quitaría.
    if (open.formatted) {
      if (await stop(
        'Este mensaje tiene formato',
        'Buzón no puede volver a programarlo como estaba. Si sales, se queda en Borradores y no se enviará.',
        'Dejarlo en Borradores',
      )) {
        close('Ya no está programado. Lo tienes en Borradores.');
      }
      return;
    }
    setState(() => leaving = true);
    try {
      await queue;
      await widget.accounts.first.schedule(open.draft, widget.at!);
      final gone = await clear();
      if (mounted) close(gone ? '' : _left, planned: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => leaving = false);
      if (await stop(
        'No se ha podido volver a programar',
        '${failure(e)}\n\nSi sales, se queda en Borradores y no se enviará.',
        'Dejarlo en Borradores',
      )) {
        close('Ya no está programado. Lo tienes en Borradores.');
      }
    }
  }

  Future<void> discard() async {
    if (sending || leaving) return;
    final stored = kept.isNotEmpty || replaced != null;
    if (!stored && written == saved) return close('');
    if (!await stop(
      '¿Descartar el borrador?',
      stored ? 'Irá a la papelera.' : 'El texto se perderá.',
      'Descartar',
    )) {
      return;
    }
    setState(() => leaving = true);
    await queue;
    try {
      for (final x in [...kept]) {
        await x.dropDraft(id, trash: true);
        kept.remove(x);
      }
      await retire();
      if (mounted) close(stored ? 'Borrador en la papelera.' : '');
    } catch (e) {
      if (!mounted) return;
      setState(() => leaving = false);
      toast(context, failure(e));
    }
  }

  // Dice si se ha elegido `yes`. Lo contrario siempre es seguir escribiendo.
  Future<bool> stop(String title, String text, String yes) =>
      confirm(context, title, text, yes, no: 'Seguir escribiendo');

  void close(String status, {String? sent, bool planned = false}) =>
      widget.done((a: a, status: status, sent: sent, planned: planned));

  Future<void> attach() async {
    if (picking || sending || leaving) return;
    setState(() => picking = true);
    try {
      final more = await attachmentFiles.pick(
        files.fold(0, (sum, f) => sum + f.data.length),
      );
      if (mounted) setState(() => files = [...files, ...more]);
    } on String catch (message) {
      if (mounted) toast(context, message);
    } catch (_) {
      if (mounted) toast(context, 'No se ha podido leer el archivo.');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  // El mensaje listo para enviar, sin repetir a nadie. Si falta algo, avisa.
  Draft? ready() {
    for (final field in [to, cc, bcc]) {
      field.commit();
      final wrong = field.text.text;
      if (wrong.isNotEmpty) {
        toast(context, '«$wrong» no es una dirección de correo válida.');
        return null;
      }
    }
    final draft = content;
    if ([...draft.to, ...draft.cc, ...draft.bcc].isEmpty) {
      toast(context, 'Indica un destinatario.');
      return null;
    }
    // Puede faltar el asunto o el texto, pero algo tiene que decir.
    if (draft.subject.isEmpty &&
        said.isEmpty &&
        quote.isEmpty &&
        files.isEmpty) {
      toast(
        context,
        'El mensaje está vacío: falta el asunto, el texto o algún archivo.',
      );
      return null;
    }
    // Los de un mensaje reenviado no se han elegido aquí.
    if (files.fold(0, (sum, f) => sum + f.data.length) > maxAttachments) {
      toast(
        context,
        'Los adjuntos pasan de ${fileSize(maxAttachments)} en total. Quita alguno.',
      );
      return null;
    }
    return draft;
  }

  // Lo deja en la bandeja de salida, y la pantalla principal lo entrega pasado el tiempo de
  // deshacer: por eso no se pregunta antes.
  Future<void> send() async {
    if (sending || picking || leaving) return;
    if (editing) return plan(at!);
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    final d = draft!;
    setState(() => sending = true);
    try {
      remember();
      await queue;
      await a.post(d, id);
      // Su borrador se quita al entregarlo. Las demás versiones ya sobran.
      kept.remove(a);
      final gone = await clear();
      final status =
          '${a.demo ? 'Demo · Simulando el envío' : 'Enviando'}${missing(d)} a ${whom(d)}…';
      if (mounted) close(gone ? status : '$status $_left', sent: id);
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        toast(context, failure(e));
      }
    }
  }

  // Pregunta cuándo y lo deja programado en la web. `button`: donde sale la pregunta.
  Future<void> later(BuildContext button) async {
    if (sending || picking || leaving) return;
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    final date = await pickMoment(button);
    if (date != null && mounted) await plan(date);
  }

  Future<void> plan(DateTime date) async {
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    setState(() => sending = true);
    try {
      await queue;
      await a.schedule(
        draft!,
        date,
        reply: a == widget.accounts.first ? widget.reply : null,
      );
      final status =
          '${a.demo ? 'Demo · ' : ''}Programado${missing(draft!)}: sale ${momentName(date)}.';
      final gone = await clear();
      if (mounted) close(gone ? status : '$status $_left', planned: true);
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        toast(context, failure(e));
      }
    }
  }

  // A quién va, en pocas palabras.
  String whom(Draft d) => switch ([...to.chosen, ...cc.chosen, ...bcc.chosen]) {
    [final e] => e.label,
    _ => directions(d.to.length + d.cc.length + d.bcc.length),
  };

  // Se dice al enviar, por si es un descuido: aún se puede deshacer.
  String missing(Draft d) => d.subject.isEmpty
      ? ' sin el asunto'
      : said.isEmpty && quote.isEmpty && files.isEmpty
      ? ' sin el texto'
      : '';

  static const _left =
      'Su borrador sigue en Borradores: no lo envíes otra vez.';

  Widget addressField(
    String label,
    Addresses field, {
    Widget? action,
    String hint = '',
  }) => AddressField(
    label,
    field,
    key: ValueKey(label),
    contacts: a.book,
    recent: recent,
    enabled: !sending,
    action: action,
    hint: hint,
  );

  void change(Account x) => setState(() {
    final clean = written == saved && kept.isEmpty;
    a = x;
    resign();
    // Cambiar solo la firma no es haber escrito nada.
    if (clean) saved = written;
    recent = recentFor(a);
    for (final f in [to, cc, bcc]) {
      f.names = a.names;
    }
  });

  // Pone la firma de la cuenta que envía, salvo que la otra se haya tocado o borrado.
  void resign() {
    if (widget.draft != null) return;
    final next = a.signature, at = body.text.indexOf(sign);
    if (next == sign || at < 0) return;
    // Sin ninguna, va al final de lo escrito.
    final from = sign.isEmpty ? body.text.length : at;
    final cursor = body.selection;
    body.value = TextEditingValue(
      text: body.text.replaceRange(from, from + sign.length, next),
      selection: cursor.isValid && cursor.end <= from
          ? cursor
          : TextSelection.collapsed(offset: from),
    );
    sign = next;
  }

  // Quién envía. Con varias cuentas, se elige.
  Widget sender() {
    final t = Tones.of(context);
    final big = roomy(context);
    Widget who(bool more) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Avatar.account(a, size: big ? 24 : 22),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            a.name.isEmpty ? a.email : a.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: big ? 15 : 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (more) ...[
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(
              a.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: big ? 15 : 14, color: t.soft),
            ),
          ),
          const SizedBox(width: 8),
          const Ico(Glyph.down, size: 14, weight: 1.9),
        ],
      ],
    );
    if (widget.accounts.length == 1) {
      return Tooltip(message: a.email, child: who(false));
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: MenuButton(
        blocks: () => [
          [
            for (final x in widget.accounts)
              Act(
                Glyph.people,
                x.label,
                () => change(x),
                hint: big ? '' : x.email,
                on: x == a ? true : null,
                face: Avatar.account(x, size: big ? 26 : 22),
              ),
          ],
        ],
        width: 330,
        builder: (_, press) => Tooltip(
          message: 'Cambiar de cuenta',
          child: InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: sending ? null : press,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: who(true),
            ),
          ),
        ),
      ),
    );
  }

  Widget header() {
    final t = Tones.of(context);
    final big = roomy(context);
    final still = sending || picking || leaving;
    final wrong = !saving && problem != null;
    final state = saving
        ? 'Guardando…'
        : wrong
        ? 'Sin guardar · $problem'
        : savedAt != null
        ? 'Guardado a las ${clock(savedAt!)}'
        : 'Sin guardar todavía';
    return Container(
      constraints: BoxConstraints(minHeight: big ? 60 : 50),
      padding: EdgeInsets.fromLTRB(big ? 6 : 12, 2, big ? 8 : 14, 2),
      decoration: BoxDecoration(
        color: t.paper,
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        spacing: big ? 0 : 3,
        children: [
          RoundButton.of(
            context,
            Glyph.close,
            editing
                ? 'Salir sin cambiar nada'
                : 'Cerrar y guardar en Borradores',
            leaving || sending ? null : leave,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: big ? 17 : 15,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // Siempre ocupa lo mismo: al guardarse solo no se mueve nada.
                  if (!editing)
                    Tooltip(
                      message: state,
                      triggerMode: TooltipTriggerMode.tap,
                      showDuration: const Duration(seconds: 6),
                      child: Text(
                        state,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: wrong ? t.red : t.soft,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          RoundButton.of(
            context,
            Glyph.clip,
            'Adjuntar archivos',
            still ? null : attach,
          ),
          if (editing) ...[
            const SizedBox(width: 8),
            Pill('Guardar', still ? null : send),
          ] else ...[
            Builder(
              builder: (button) => RoundButton.of(
                context,
                Glyph.clock,
                'Programar el envío',
                still ? null : () => later(button),
              ),
            ),
            RoundButton.of(
              context,
              Glyph.trash,
              'Descartar',
              still ? null : discard,
              color: t.red,
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              tooltip: a.demo ? 'Simular el envío' : 'Enviar',
              onPressed: still ? null : send,
              style: IconButton.styleFrom(
                foregroundColor: t.onBlue,
                fixedSize: Size.square(big ? 44 : 38),
                minimumSize: Size.square(big ? 44 : 38),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Ico(Glyph.send, size: big ? 20 : 18),
            ),
          ],
        ],
      ),
    );
  }

  Widget fields() {
    final t = Tones.of(context);
    final big = roomy(context);
    final line = TextStyle(
      fontSize: big ? 16 : 15,
      height: 1.3,
      fontWeight: FontWeight.w600,
    );
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          if (at case final date?)
            Builder(
              builder: (row) => FieldRow(
                'Sale',
                Row(
                  children: [
                    Ico(Glyph.clock, size: 18, color: t.blue),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(capital(momentName(date)), style: line),
                    ),
                  ],
                ),
                end: SmallLink(
                  'Cambiar',
                  sending
                      ? null
                      : () async {
                          final next = await pickMoment(row, at: date);
                          if (next != null && mounted) {
                            setState(() => at = next);
                          }
                        },
                ),
              ),
            ),
          FieldRow('De', sender()),
          addressField(
            'Para',
            to,
            action: copies
                ? null
                : SmallLink(
                    'CC y CCO',
                    sending ? null : () => setState(() => copies = true),
                  ),
          ),
          if (copies) ...[
            addressField('CC', cc),
            addressField('CCO', bcc, hint: 'Los demás no los ven'),
          ],
          FieldRow(
            'Asunto',
            Semantics(
              label: 'Asunto',
              child: TextField(
                enabled: !sending,
                controller: subject,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => writing.requestFocus(),
                style: line,
                decoration: bare(''),
              ),
            ),
            last: true,
          ),
        ],
      ),
    );
  }

  Widget text() => Panel(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: sending ? null : writing.requestFocus,
      child: Container(
        alignment: Alignment.topLeft,
        constraints: const BoxConstraints(minHeight: 150),
        padding: const EdgeInsets.all(16),
        child: TextField(
          controller: body,
          focusNode: writing,
          enabled: !sending,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: roomy(context) ? 16 : 15, height: 1.55),
          decoration: bare('Escribe tu mensaje…'),
        ),
      ),
    ),
  );

  late final Future<Content> before = widget.original!.a.read(
    widget.original!.n,
  );

  // El mensaje al que se responde o que se reenvía, plegado debajo de lo que se escribe.
  Widget original(Original o) {
    final t = Tones.of(context);
    final n = o.n;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            child: InkWell(
              onTap: () => setState(() => unfolded = !unfolded),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    spacing: 10,
                    children: [
                      n.outgoing
                          ? Avatar.account(o.a, size: 26)
                          : Avatar(n.sender, size: 26),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          n.outgoing ? 'Tú' : n.sender,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          unfolded ? '' : n.glimpse,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: t.soft),
                        ),
                      ),
                      Text(
                        n.longDate,
                        style: TextStyle(fontSize: 13, color: t.soft),
                      ),
                      RotatedBox(
                        quarterTurns: unfolded ? 2 : 0,
                        child: Ico(
                          Glyph.down,
                          size: 15,
                          color: t.soft,
                          label: unfolded ? 'Plegar' : 'Ver el mensaje',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (unfolded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: quote.isEmpty
                  ? FutureBuilder<Content>(
                      future: before,
                      builder: (_, snap) => snap.hasError
                          ? Text(failure(snap.error!))
                          : !snap.hasData
                          ? const LinearProgressIndicator()
                          : MessageBody(
                              snap.data!,
                              offline: o.a.demo,
                              write: (email) =>
                                  setState(() => to.add(a.person(email))),
                              notify: (m) => toast(context, m),
                            ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        SelectableText(
                          quote,
                          style: const TextStyle(fontSize: 15, height: 1.55),
                        ),
                        Pill(
                          'Cambiar este texto',
                          look: Look.soft,
                          sending
                              ? null
                              : () => setState(() {
                                  body.text = '${body.text}\n\n$quote';
                                  quote = '';
                                }),
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final gap = roomy(context) ? 10.0 : 12.0;
    // Pasado al texto para cambiarlo, ya no hay nada que enseñar aparte.
    final o = switch (widget.original) {
      final o? when o.quote.isEmpty || quote.isNotEmpty => o,
      _ => null,
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): send,
      },
      child: Material(
        color: t.read,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header(),
            Expanded(
              child: AbsorbPointer(
                absorbing: leaving,
                child: Busy(
                  on: sending || leaving,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(gap, gap, gap, 8),
                              sliver: SliverList.list(
                                children: [
                                  if (widget.draft?.$1.formatted ?? false)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        4,
                                        0,
                                        4,
                                        gapUnder,
                                      ),
                                      child: Text(
                                        'Este borrador tenía formato y aquí sigue como texto sencillo. Si lo cambias, el original irá a la papelera.',
                                        style: TextStyle(color: t.soft),
                                      ),
                                    ),
                                  fields(),
                                ],
                              ),
                            ),
                            if (o != null && unfolded) ...[
                              SliverPadding(
                                padding: EdgeInsets.symmetric(horizontal: gap),
                                sliver: SliverToBoxAdapter(child: text()),
                              ),
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(gap, 8, gap, gap),
                                sliver: SliverToBoxAdapter(child: original(o)),
                              ),
                            ] else
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    gap,
                                    0,
                                    gap,
                                    o == null ? gap : 8,
                                  ),
                                  child: text(),
                                ),
                              ),
                          ],
                        ),
                      ),
                      // Plegado, siempre a la vista debajo del texto.
                      if (o != null && !unfolded)
                        Padding(
                          padding: EdgeInsets.fromLTRB(gap, 0, gap, gap),
                          child: original(o),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (files.isNotEmpty)
              AttachmentStrip(
                files,
                editing: true,
                notify: (m) => toast(context, m),
                onAdd: sending || picking ? null : attach,
                onRemove: sending
                    ? null
                    : (f) => setState(
                        () => files = [
                          for (final x in files)
                            if (!identical(x, f)) x,
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }

  static const gapUnder = 12.0;
}
