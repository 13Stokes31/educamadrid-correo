import 'package:material_ui/material_ui.dart';

import 'service.dart';
import 'widgets.dart';

// Los mensajes que no han podido salir, y qué hacer con ellos.
class OutboxPage extends StatefulWidget {
  final List<Account> accounts;
  // Lo intenta otra vez. Cuenta en un aviso cómo ha ido.
  final Future<void> Function(Account a, String id) send;
  // Vuelve a abrirlo en el redactor.
  final void Function(Account a, String id) edit;
  const OutboxPage(
    this.accounts, {
    super.key,
    required this.send,
    required this.edit,
  });
  @override
  State<OutboxPage> createState() => _OutboxPage();
}

class _OutboxPage extends State<OutboxPage> {
  bool busy = false;

  Future<void> send(Account a, Outgoing m) async {
    // Si puede que ya saliera, repetirlo es decisión de quien lo escribió.
    if (m.state == SendState.unsure &&
        !await sure(
          '¿Enviarlo otra vez?',
          'Mira antes si está en Enviados: puede que ya haya llegado y lo reciban dos veces.',
          'Enviar otra vez',
        )) {
      return;
    }
    await act(() => widget.send(a, m.id));
  }

  Future<void> discard(Account a, Outgoing m) async {
    if (!await sure(
      '¿Descartar este mensaje?',
      '«${titled(m.subject)}» no se enviará. Irá a la papelera.',
      'Descartar',
    )) {
      return;
    }
    await act(() async {
      final open = await a.unpost(m.id);
      try {
        // En la papelera se puede recuperar. Si no se puede, vuelve a la salida.
        await a.saveDraft(open.draft, m.id, asked: true);
        await a.dropDraft(m.id, trash: true);
      } catch (_) {
        await a.post(open.draft, m.id);
        rethrow;
      }
    });
  }

  Future<void> act(Future<void> Function() work) async {
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
    for (final a in widget.accounts) {
      await a.readOutbox();
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (widget.accounts.every((a) => a.waiting.isEmpty)) Navigator.pop(context);
  }

  Future<bool> sure(String title, String text, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final grey = TextStyle(color: c.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Sin enviar')),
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
                const SizedBox(height: 12),
                for (final a in widget.accounts)
                  for (final m in a.waiting)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    titled(m.subject),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (widget.accounts.length > 1) AccountTag(a),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Para ${a.people(m.people, '').map((p) => p.brief).join(', ')}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: grey,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              m.state == SendState.waiting
                                  ? '${m.note} Saldrá solo en cuanto se pueda.'
                                        .trim()
                                  : m.note,
                              style: m.state == SendState.waiting
                                  ? grey
                                  : TextStyle(color: c.error),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: busy ? null : () => discard(a, m),
                                  child: const Text('Descartar'),
                                ),
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () {
                                          Navigator.pop(context);
                                          widget.edit(a, m.id);
                                        },
                                  child: const Text('Editar'),
                                ),
                                FilledButton(
                                  onPressed: busy ? null : () => send(a, m),
                                  child: Text(
                                    m.state == SendState.unsure
                                        ? 'Enviar otra vez'
                                        : 'Enviar ahora',
                                  ),
                                ),
                              ],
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
