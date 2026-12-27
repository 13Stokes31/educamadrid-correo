import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'idle.dart';
import 'service.dart';
import 'drawing.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

class Login extends StatefulWidget {
  // Cuentas ya abiertas, si se entra para añadir otra.
  final List<Account> open;
  final String notice;
  // Se cambia en las pruebas, donde no hay servidor.
  final Account Function(String user, String password) create;
  const Login({
    this.open = const [],
    this.notice = '',
    this.create = Account.new,
    super.key,
  });
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final user = TextEditingController(), pass = TextEditingController();
  bool busy = false, show = false;
  // Si aquí ya se mantiene otra cuenta, el equipo es suyo.
  late bool remember = widget.open.any((a) => a.remembered);
  // Aquí no se puede mantener la sesión: lo ha decidido el administrador.
  final locked = alwaysShared;
  bool get adding => widget.open.isNotEmpty;
  late String error = widget.notice;
  @override
  void dispose() {
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> enter(bool demo) async {
    if (busy) return;
    final id = user.text.trim().toLowerCase().replaceFirst(
      RegExp(r'@educa\.madrid\.org$'),
      '',
    );
    if (!demo && (id.isEmpty || pass.text.isEmpty || id.contains('@'))) {
      setState(
        () => error = 'Introduce tu usuario de EducaMadrid y la contraseña.',
      );
      return;
    }
    if (widget.open.any((a) => a.user == id)) {
      setState(() => error = 'Esa cuenta ya está abierta.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final a = demo ? Account.sample() : widget.create(id, pass.text);
    try {
      if (demo) {
        a.fill();
      } else {
        await a.refresh(inboxFolder);
      }
      // El servidor ya la ha aceptado: una contraseña mal escrita no se guarda.
      if (remember && !demo && mounted) {
        try {
          await a.save();
        } catch (_) {
          if (mounted) {
            toast(
              context,
              'No se pudo guardar la contraseña. Tendrás que escribirla la próxima vez.',
            );
          }
        }
      }
      if (!mounted) return;
      pass.clear();
      final nav = Navigator.of(context);
      if (adding) {
        nav.pop(a);
      } else {
        nav.pushReplacement(MaterialPageRoute(builder: (_) => Home([a])));
      }
    } catch (e) {
      a.close().ignore();
      if (mounted) {
        setState(() {
          error = failure(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tones.of(context);
    final big = roomy(context);
    final soft = TextStyle(fontSize: 13, height: 1.45, color: t.soft);
    return Scaffold(
      backgroundColor: t.read,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(12, adding ? 62 : 16, 12, 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Panel(
                    padding: EdgeInsets.all(big ? 22 : 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          spacing: 14,
                          children: [
                            const Brand(size: 48),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 1,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      adding ? 'Otra cuenta' : 'Buzón',
                                      style: const TextStyle(
                                        fontSize: 22,
                                        height: 1.3,
                                        letterSpacing: -.33,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    'Correo para EducaMadrid, independiente',
                                    style: soft,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        TextField(
                          controller: user,
                          enabled: !busy,
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Usuario o correo',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: pass,
                          enabled: !busy,
                          obscureText: !show,
                          autocorrect: false,
                          enableSuggestions: false,
                          onSubmitted: (_) => enter(false),
                          decoration: InputDecoration(
                            labelText: 'Contraseña',
                            suffixIcon: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: TextButton(
                                onPressed: () => setState(() => show = !show),
                                child: Text(show ? 'Ocultar' : 'Ver'),
                              ),
                            ),
                          ),
                        ),
                        if (!locked)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: CheckboxListTile(
                              value: remember,
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => remember = v!),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              controlAffinity: ListTileControlAffinity.leading,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              title: Text(
                                'Este ${touch ? 'móvil' : 'equipo'} es mío: mantener la sesión',
                              ),
                            ),
                          ),
                        if (error.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(error, style: TextStyle(color: t.red)),
                          ),
                        const SizedBox(height: 18),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: Size(44, big ? 50 : 44),
                          ),
                          onPressed: busy ? null : () => enter(false),
                          child: Text(
                            busy
                                ? 'Conectando…'
                                : adding
                                ? 'Añadir cuenta'
                                : 'Iniciar sesión',
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (!adding)
                          TextButton(
                            onPressed: busy ? null : () => enter(true),
                            child: const Text('Probar con datos ficticios'),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          // Siempre el mismo texto: si cambiara de largo, la ficha se movería.
                          locked
                              ? 'Este equipo es compartido: la sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo, y no queda nada guardado.'
                              : 'Si lo marcas, la contraseña se guarda en el almacén seguro del sistema, y tus correos, cifrados en este equipo, hasta que uses «Cerrar sesión». Si no, la sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo, y no queda nada. No lo marques en un equipo compartido.',
                          style: soft,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Para volver sin añadir nada.
            if (adding)
              Positioned(
                left: 6,
                top: 6,
                child: RoundButton(
                  Glyph.back,
                  'Volver',
                  busy ? null : () => Navigator.pop(context),
                  size: 46,
                  icon: 22,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// El icono de la aplicación: el mismo dibujo que tool/icono/buzon.svg.
class Brand extends StatelessWidget {
  final double size;
  const Brand({required this.size, super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Tones.onSolid,
      borderRadius: BorderRadius.circular(size * .22),
      border: Border.all(color: Tones.of(context).line),
    ),
    child: CustomPaint(
      size: Size.square(size * .68),
      painter: const Drawing(_envelope, box: Size.square(24)),
    ),
  );

  static const _envelope =
      '<path fill="#084981" d="M4,5h16a2,2 0 0 1 2,2v0.6l-10,5.9l-10,-5.9v-0.6a2,2 0 0 1 2,-2z M2,9.9l9.5,5.6a1,1 0 0 0 1,0l9.5,-5.6v7.1a2,2 0 0 1 -2,2h-16a2,2 0 0 1 -2,-2z"/>';
}
