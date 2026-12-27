import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// Por dónde llega lo que se abre: desde el lado, desde abajo o, en la columna del ordenador,
// apareciendo en su sitio.
enum Way { side, up, fade }

// Lo que se abre encima de otra cosa y, al cerrarlo, se va por donde ha venido.
class Layers extends StatefulWidget {
  final Widget under;
  // Es nulo si no hay nada abierto. Con otra clave, es otra cosa.
  final Widget? top;
  final Way way;
  const Layers({
    required this.under,
    required this.top,
    required this.way,
    super.key,
  });
  @override
  State<Layers> createState() => _LayersState();
}

class _LayersState extends State<Layers> with SingleTickerProviderStateMixin {
  late final move = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status.isCompleted && mounted) setState(() => old = null);
    });
  // Lo que había antes, mientras lo nuevo lo tapa o hasta que se ha ido.
  Widget? old;
  late Way way = widget.way;

  @override
  void didUpdateWidget(Layers before) {
    super.didUpdateWidget(before);
    if (before.top?.key == widget.top?.key) return;
    old = before.top;
    way = widget.top == null ? before.way : widget.way;
    move.duration = switch ((MediaQuery.disableAnimationsOf(context), way)) {
      (true, _) => Duration.zero,
      (_, Way.fade) => Pace.column,
      _ => Pace.view,
    };
    move.forward(from: 0);
  }

  @override
  void dispose() {
    move.dispose();
    super.dispose();
  }

  // `shown`: cuánto se ve, de 0 a 1.
  Widget layer(Widget w, Animation<double> shown, {required bool alive}) =>
      KeyedSubtree(
        key: ValueKey(w.key),
        // Lo que se va ya no se puede usar.
        child: ExcludeFocus(
          excluding: !alive,
          child: ExcludeSemantics(
            excluding: !alive,
            child: IgnorePointer(
              ignoring: !alive,
              child: FadeTransition(
                opacity: way == Way.fade ? shown : kAlwaysCompleteAnimation,
                child: SlideTransition(
                  position: shown.drive(
                    Tween(
                      begin: switch (way) {
                        Way.side => const Offset(1, 0),
                        Way.up => const Offset(0, 1),
                        Way.fade => const Offset(0, .02),
                      },
                      end: Offset.zero,
                    ),
                  ),
                  child: RepaintBoundary(child: w),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final top = widget.top, last = old;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Sigue ahí debajo, para volver al mismo sitio.
          Offstage(
            offstage: top != null && move.isCompleted,
            child: widget.under,
          ),
          if (last != null)
            layer(
              last,
              top != null
                  ? kAlwaysCompleteAnimation
                  : ReverseAnimation(move)
                        .drive(CurveTween(curve: Curves.easeInCubic)),
              alive: false,
            ),
          if (top != null)
            layer(
              top,
              move.drive(CurveTween(curve: Curves.easeOutCubic)),
              alive: true,
            ),
        ],
      ),
    );
  }
}

// Aparece poco a poco. Con otra clave, vuelve a hacerlo.
class Arrive extends StatelessWidget {
  final Widget child;
  const Arrive({required this.child, super.key});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Pace.list,
    builder: (_, shown, child) => Opacity(opacity: shown, child: child),
    child: child,
  );
}
