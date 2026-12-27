import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// El cajón de las carpetas, para cuando no caben al lado. El de Flutter tarda siempre lo mismo
// en abrirse y no deja acelerarlo; este hace lo mismo en menos tiempo.
class SideDrawer extends StatefulWidget {
  // Es nulo si las carpetas ya están en su sitio.
  final Widget? drawer;
  final Widget child;
  const SideDrawer({required this.drawer, required this.child, super.key});
  @override
  State<SideDrawer> createState() => SideDrawerState();
}

class SideDrawerState extends State<SideDrawer>
    with SingleTickerProviderStateMixin {
  static const width = 304.0;
  // Desde el borde, lo que se puede tirar de él, y la rapidez que ya es un gesto.
  static const edge = 20.0, fast = 365.0;
  late final slide = AnimationController(vsync: this)
    ..addListener(() => setState(() {}));
  final focus = FocusScopeNode();
  // El mismo gesto sirve para abrirlo y, sin levantar el dedo, seguir moviéndolo.
  final grip = GlobalKey();
  // Con él, el botón Atrás del móvil cierra el cajón.
  LocalHistoryEntry? entry;

  bool get isOpen => entry != null;

  void open() {
    begin();
    slide.animateTo(1, duration: Pace.drawer, curve: Curves.easeOutCubic);
  }

  void close() {
    setState(end);
    slide.animateBack(0, duration: Pace.drawer, curve: Curves.easeOutCubic);
  }

  void begin() {
    if (entry != null) return;
    final own = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        if (entry == null) return;
        entry = null;
        if (mounted) close();
      },
    );
    ModalRoute.of(context)?.addLocalHistoryEntry(entry = own);
    // Quita el teclado si se estaba escribiendo.
    FocusScope.of(context).setFirstFocus(focus);
  }

  void end() {
    final own = entry;
    entry = null;
    own?.remove();
  }

  void drag(DragUpdateDetails d) {
    begin();
    slide.value += d.primaryDelta! / width;
  }

  void drop(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final opens = speed.abs() < fast ? slide.value > .5 : speed > 0;
    opens ? open() : close();
  }

  @override
  void didUpdateWidget(SideDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drawer != null || slide.isDismissed) return;
    // La ventana se ha ensanchado con el cajón abierto.
    end();
    slide.value = 0;
  }

  @override
  void dispose() {
    end();
    slide.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final touch = Theme.of(context).platform == TargetPlatform.android;
    final shut = slide.isDismissed && !isOpen;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (widget.drawer != null && touch && shut)
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              key: grip,
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onHorizontalDragUpdate: drag,
              onHorizontalDragEnd: drop,
              child: SizedBox(
                width: edge + MediaQuery.paddingOf(context).left,
                height: double.infinity,
              ),
            ),
          ),
        if (widget.drawer != null && !shut)
          GestureDetector(
            key: grip,
            excludeFromSemantics: true,
            onHorizontalDragUpdate: touch ? drag : null,
            onHorizontalDragEnd: touch ? drop : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Lo de debajo no se puede pulsar ni leer mientras tanto.
                BlockSemantics(
                  child: Semantics(
                    label: 'Cerrar las carpetas',
                    button: true,
                    onTap: close,
                    child: GestureDetector(
                      excludeFromSemantics: true,
                      behavior: HitTestBehavior.opaque,
                      onTap: close,
                      child: ColoredBox(
                        color: Tones.veil.withValues(
                          alpha: Tones.veil.a * slide.value,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: (slide.value - 1) * width,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: RepaintBoundary(
                    child: FocusScope(
                      node: focus,
                      child: Material(
                        elevation: 12,
                        color: Tones.of(context).side,
                        shadowColor: Tones.shadow,
                        child: widget.drawer,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
