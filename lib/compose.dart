import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import 'address_field.dart';
import 'attachments.dart';
import 'contacts.dart';
import 'scheduled.dart';
import 'service.dart';
import 'widgets.dart';

class Compose extends StatefulWidget {
  // Cuentas desde las que se puede enviar. Se empieza con la primera.
  final List<Account> accounts;
  final List<Person> to, cc;
  final String subject, thread, body;
  final List<Attachment> files;
  // Carpeta y número del mensaje al que se responde, en la primera cuenta.
  final (String, int)? reply;
  // Borrador que se sigue escribiendo, y el mensaje que lo guarda en la primera cuenta. Si
  // se acaba de deshacer su envío, todavía no hay ninguno.
  final (OpenDraft, Note?)? draft;
  const Compose(
    this.accounts, {
    this.to = const [],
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
  late final to = field(opened?.to, widget.to);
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
      text: opened?.body ?? widget.body,
      selection: const TextSelection.collapsed(offset: 0),
    ),
  );
  late List<Attachment> files = opened?.attachments ?? widget.files;
  late bool copies = cc.chosen.isNotEmpty || bcc.chosen.isNotEmpty;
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
  DateTime? savedAt;
  String? problem;
  bool saving = false;
  Future<String?> queue = Future.value();
  late final Timer every;
  int turns = 0;

  @override
  void initState() {
    super.initState();
    saved = written;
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
      body: body.text,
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
    if (await confirm(
      'No se ha podido guardar el borrador',
      '$error\n\nSi sales, se perderá lo que no se haya guardado.',
      'Salir sin guardar',
    )) {
      close('');
    }
  }

  Future<void> discard() async {
    if (sending || leaving) return;
    final stored = kept.isNotEmpty || replaced != null;
    if (!stored && written == saved) return close('');
    if (!await confirm(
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
  Future<bool> confirm(String title, String text, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Seguir escribiendo'),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  // `sent`: el mensaje que se ha dejado en la bandeja de salida.
  void close(String status, {String? sent}) =>
      Navigator.pop(context, (a: a, status: status, sent: sent));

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
    if (draft.subject.isEmpty && draft.body.trim().isEmpty && files.isEmpty) {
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
  // deshacer: por eso no se pregunta antes. Con `later`, pregunta cuándo y lo deja
  // programado en la web.
  Future<void> send({bool later = false}) async {
    if (sending || picking || leaving) return;
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    final d = draft!;
    final date = later ? await pickMoment(context) : null;
    if (!mounted || later && date == null) return;
    if (date != null && !await agreed(d, date) || !mounted) return;
    setState(() => sending = true);
    try {
      if (date == null) {
        remember();
        await queue;
        await a.post(d, id);
        // Su borrador se quita al entregarlo. Las demás versiones ya sobran.
        kept.remove(a);
        final gone = await clear();
        final status =
            '${a.demo ? 'Demo · Simulando el envío' : 'Enviando'}${missing(d)} a ${whom(d)}…';
        if (mounted) close(gone ? status : '$status $_left', sent: id);
        return;
      }
      await a.schedule(
        d,
        date,
        reply: a == widget.accounts.first ? widget.reply : null,
      );
      final status =
          '${a.demo ? 'Demo · ' : ''}Programado: sale ${momentName(date)}. Lo tienes en Programados.';
      final gone = await clear();
      if (mounted) close(gone ? status : '$status $_left');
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
      : d.body.trim().isEmpty && files.isEmpty
      ? ' sin el texto'
      : '';

  Future<bool> agreed(Draft d, DateTime date) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('¿Programar este correo?'),
        content: Text(
          [
            'Sale ${momentName(date)}\n',
            if (widget.accounts.length > 1) 'De ${a.email}',
            for (final (label, field) in [
              ('Para', to),
              ('CC', cc),
              ('CCO', bcc),
            ])
              if (field.chosen.isNotEmpty)
                '$label ${field.chosen.map((e) => e.label).join(', ')}',
            '\n${titled(d.subject)}',
            if (files.isNotEmpty)
              files.length == 1 ? '1 adjunto' : '${files.length} adjuntos',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Programar'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  static const _left =
      'Su borrador sigue en Borradores: no lo envíes otra vez.';

  Widget addressField(String label, Addresses field, {Widget? action}) =>
      AddressField(
        label,
        field,
        key: ValueKey(label),
        contacts: a.book,
        recent: recent,
        enabled: !sending,
        action: action,
      );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): send,
        },
        child: Scaffold(
          appBar: AppBar(
            // En estrecho no cabe entero junto a los botones.
            title: MediaQuery.sizeOf(context).width < 600
                ? null
                : const Text('Redactar'),
            actions: [
              if (MediaQuery.sizeOf(context).width < 600)
                IconButton(
                  onPressed: sending || picking ? null : attach,
                  tooltip: 'Adjuntar archivos',
                  icon: const Icon(Icons.attach_file),
                )
              else
                TextButton.icon(
                  onPressed: sending || picking ? null : attach,
                  icon: const Icon(Icons.attach_file, size: 20),
                  label: const Text('Adjuntar'),
                ),
              IconButton(
                onPressed: sending || picking ? null : () => send(later: true),
                tooltip: 'Programar envío',
                icon: const Icon(Icons.schedule_send_outlined),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: sending ? null : send,
                icon: const Icon(Icons.send_outlined, size: 18),
                label: Text(a.demo ? 'Simular' : 'Enviar'),
              ),
              const SizedBox(width: 12),
            ],
          ),
          // Siempre ocupa lo mismo: al guardarse solo no se mueve nada.
          bottomNavigationBar: SafeArea(
            child: SizedBox(
              height: 48,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            saving
                                ? 'Guardando…'
                                : problem != null
                                ? 'Sin guardar · $problem'
                                : savedAt != null
                                ? 'Guardado en Borradores a las ${clock(savedAt!)}'
                                : '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: !saving && problem != null
                                  ? c.error
                                  : c.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: sending ? null : discard,
                          icon: const Icon(Icons.delete_outline, size: 20),
                          label: const Text('Descartar'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: leaving,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      SizedBox(
                        height: 4,
                        child: sending || leaving
                            ? const LinearProgressIndicator()
                            : null,
                      ),
                      if (widget.draft?.$1.formatted ?? false)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Text(
                            'Este borrador tenía formato y aquí sigue como texto sencillo. Si lo cambias, el original irá a la papelera.',
                            style: TextStyle(color: c.onSurfaceVariant),
                          ),
                        ),
                      if (widget.accounts.length == 1)
                        Text(
                          'De  ·  ${a.person(a.email).full}',
                          style: TextStyle(color: c.onSurfaceVariant),
                        )
                      else
                        DropdownButtonFormField<Account>(
                          initialValue: a,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'De'),
                          items: [
                            for (final x in widget.accounts)
                              DropdownMenuItem(
                                value: x,
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        x.person(x.email).full,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    AccountTag(x),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: sending
                              ? null
                              : (x) => setState(() {
                                  a = x!;
                                  recent = recentFor(a);
                                  for (final f in [to, cc, bcc]) {
                                    f.names = a.names;
                                  }
                                }),
                        ),
                      const SizedBox(height: 16),
                      addressField(
                        'Para',
                        to,
                        action: copies
                            ? null
                            : TextButton(
                                onPressed: sending
                                    ? null
                                    : () => setState(() => copies = true),
                                child: const Text('CC y CCO'),
                              ),
                      ),
                      if (copies) ...[
                        const SizedBox(height: 12),
                        addressField('CC', cc),
                        const SizedBox(height: 12),
                        addressField('CCO (los demás no la ven)', bcc),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        enabled: !sending,
                        controller: subject,
                        decoration: const InputDecoration(labelText: 'Asunto'),
                      ),
                      const SizedBox(height: 12),
                      if (files.isNotEmpty) ...[
                        AttachmentCards(
                          files,
                          action: (f) => IconButton(
                            onPressed: sending
                                ? null
                                : () => setState(
                                    () => files = [
                                      for (final x in files)
                                        if (!identical(x, f)) x,
                                    ],
                                  ),
                            tooltip: 'Quitar',
                            icon: const Icon(Icons.close),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextField(
                        controller: body,
                        enabled: !sending,
                        minLines: 9,
                        maxLines: null,
                        decoration: const InputDecoration(
                          hintText: 'Escribe tu mensaje…',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
