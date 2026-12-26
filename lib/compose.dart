import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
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
  final List<String> to, cc;
  final String subject, thread;
  // Carpeta y número del mensaje al que se responde, en la primera cuenta.
  final (String, int)? reply;
  const Compose(
    this.accounts, {
    this.to = const [],
    this.cc = const [],
    this.subject = '',
    this.thread = '',
    this.reply,
    super.key,
  });
  @override
  State<Compose> createState() => _Compose();
}

class _Compose extends State<Compose> {
  late Account a = widget.accounts.first;
  late List<Person> recent = recentFor(a);
  late final to = Addresses(widget.to);
  late final cc = Addresses(widget.cc);
  final bcc = Addresses(const []);
  late final subject = TextEditingController(text: widget.subject);
  final body = TextEditingController();
  List<Attachment> files = const [];
  late bool copies = widget.cc.isNotEmpty;
  bool sending = false, picking = false;
  @override
  void dispose() {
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

  // Al responder, destinatarios y asunto ya vienen puestos: no cuentan como texto.
  bool get changed =>
      [to, cc, bcc].any((f) => f.text.text.trim().isNotEmpty) ||
      !listEquals(to.chosen, widget.to) ||
      !listEquals(cc.chosen, widget.cc) ||
      bcc.chosen.isNotEmpty ||
      subject.text != widget.subject ||
      body.text.trim().isNotEmpty ||
      files.isNotEmpty;

  Future<void> leave() async {
    if (sending) return;
    final discard =
        !changed ||
        await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('¿Descartar el mensaje?'),
                content: const Text('No se ha enviado y el texto se perderá.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Descartar'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Seguir escribiendo'),
                  ),
                ],
              ),
            ) ==
            true;
    if (discard && mounted) Navigator.pop(context);
  }

  Future<void> attach() async {
    if (picking || sending) return;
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
    final seen = <String>{};
    List<String> once(Addresses field) => [
      for (final e in field.chosen)
        if (seen.add(e.toLowerCase())) e,
    ];
    final draft = Draft(
      to: once(to),
      cc: once(cc),
      bcc: once(bcc),
      subject: subject.text.trim(),
      body: body.text,
      thread: widget.thread,
      attachments: files,
    );
    if (seen.isEmpty ||
        draft.subject.isEmpty ||
        (draft.body.trim().isEmpty && files.isEmpty)) {
      toast(context, 'Indica un destinatario válido, el asunto y el mensaje.');
      return null;
    }
    return draft;
  }

  // Con `later`, pregunta antes cuándo y lo deja programado en la web.
  Future<void> send({bool later = false}) async {
    if (sending || picking) return;
    late final Draft? draft;
    setState(() => draft = ready());
    if (draft == null) return;
    final d = draft!;
    final date = later ? await pickMoment(context) : null;
    if (!mounted || later && date == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          date != null
              ? '¿Programar este correo?'
              : a.demo
              ? '¿Simular el envío?'
              : '¿Enviar este correo?',
        ),
        content: Text(
          [
            if (date != null) 'Sale ${momentName(date)}\n',
            if (widget.accounts.length > 1) 'De ${a.email}',
            if (d.to.isNotEmpty) 'Para ${d.to.join(', ')}',
            if (d.cc.isNotEmpty) 'CC ${d.cc.join(', ')}',
            if (d.bcc.isNotEmpty) 'CCO ${d.bcc.join(', ')}',
            '\n${d.subject}',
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
            child: Text(
              date != null
                  ? 'Programar'
                  : a.demo
                  ? 'Simular'
                  : 'Enviar ahora',
            ),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => sending = true);
    try {
      if (date != null) {
        await a.schedule(
          d,
          date,
          reply: a == widget.accounts.first ? widget.reply : null,
        );
        if (!mounted) return;
        Navigator.pop(context, (
          a: a,
          status:
              '${a.demo ? 'Demo · ' : ''}Programado: sale ${momentName(date)}. Lo tienes en Programados.',
        ));
        return;
      }
      final saved = await a.send(d);
      if (!mounted) return;
      Navigator.pop(context, (
        a: a,
        status: a.demo
            ? 'Demo · No se ha enviado nada.'
            : saved
            ? 'Mensaje enviado.'
            : 'Enviado, pero falta la copia en Enviados. No repitas el envío.',
      ));
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        toast(context, failure(e));
      }
    }
  }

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
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (sending) const LinearProgressIndicator(),
                  if (widget.accounts.length == 1)
                    Text(
                      'De  ·  ${a.email}',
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
                                    x.email,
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
    );
  }
}
