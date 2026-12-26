import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'idle.dart';
import 'service.dart';
import 'stamp.dart';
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
  Widget build(BuildContext context) => Scaffold(
    // Con la flecha para volver sin añadir nada.
    appBar: adding ? AppBar() : null,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Container(
            width: 430,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Stripe(),
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Brand(size: 28),
                      const SizedBox(height: 8),
                      Text(
                        'Cliente independiente para EducaMadrid',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 30),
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
                          suffixIcon: IconButton(
                            tooltip: 'Mostrar u ocultar',
                            icon: Icon(
                              show ? Icons.visibility_off : Icons.visibility,
                            ),
                            onPressed: () => setState(() => show = !show),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (!locked)
                        // Sin recuadro gris al pasar el ratón: la casilla ya reacciona.
                        Theme(
                          data: Theme.of(context)
                              .copyWith(hoverColor: Colors.transparent),
                          child: Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              value: remember,
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => remember = v!),
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              title: const Text(
                                'Este equipo es mío: mantener la sesión',
                              ),
                            ),
                          ),
                        ),
                      if (error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: busy ? null : () => enter(false),
                        child: Text(
                          busy
                              ? 'Conectando…'
                              : adding
                              ? 'Añadir cuenta'
                              : 'Iniciar sesión',
                        ),
                      ),
                      if (adding)
                        const SizedBox(height: 12)
                      else
                        TextButton(
                          onPressed: busy ? null : () => enter(true),
                          child: const Text('Probar con datos ficticios'),
                        ),
                      Text(
                        // Siempre el mismo texto: si cambiara de largo, la ficha se movería.
                        locked
                            ? 'Este equipo es compartido: la sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo, y no queda nada guardado.'
                            : 'Si lo marcas, la contraseña se guarda en el almacén seguro del sistema, y tus correos, cifrados en este equipo, hasta que uses «Cerrar sesión». Si no, la sesión se cierra al cerrar Buzón o tras ${Idle.limit.inMinutes} minutos sin usarlo, y no queda nada. No lo marques en un equipo compartido.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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
