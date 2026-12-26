import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// Cuenta el tiempo que Buzón lleva sin usarse. Vale cualquier movimiento, toque o tecla.
class Idle {
  static const limit = Duration(minutes: 15), notice = Duration(minutes: 1);
  // La hora del reloj, porque sigue corriendo con el equipo suspendido.
  final DateTime Function() now;
  // Falta un minuto; se ha vuelto a usar después del aviso; se ha acabado el tiempo.
  final VoidCallback soon, again, over;
  DateTime _used;
  bool _warned = false;
  String? _text;
  late final Timer _tick;

  Idle({
    required this.now,
    required this.soon,
    required this.again,
    required this.over,
  }) : _used = now() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    _tick = Timer.periodic(const Duration(seconds: 10), (_) => check());
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    _tick.cancel();
  }

  void _pointer(PointerEvent _) => _touch();
  bool _key(KeyEvent _) {
    _touch();
    return false;
  }

  void _touch() {
    // Al volver después de suspender el equipo, el primer toque llega tarde.
    if (_expired) return;
    _used = now();
    if (_warned) again();
    _warned = false;
  }

  bool get _expired {
    if (now().difference(_used) < limit) return false;
    _used = now();
    _warned = false;
    over();
    return true;
  }

  void check() {
    if (_expired) return;
    // El teclado del móvil no manda teclas: se nota en que cambia el texto.
    final text = primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.textEditingValue
        .text;
    if (text != _text) {
      _text = text;
      _touch();
    } else if (!_warned && now().difference(_used) >= limit - notice) {
      _warned = true;
      soon();
    }
  }
}
