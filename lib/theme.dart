import 'package:material_ui/material_ui.dart';

// Los colores de Buzón, descritos en docs/DISENO.md. Salen todos de este archivo: las
// pantallas los piden por su uso.
// Claro, oscuro o como el sistema. Se guarda con esta clave.
const modeKey = 'buzon.mode.v1';
final themeMode = ValueNotifier(ThemeMode.system);

// Lo que duran las animaciones: acompañan, pero no hacen esperar.
abstract final class Pace {
  static const page = Duration(milliseconds: 280);
  static const drawer = Duration(milliseconds: 230);
  // Abrir y cerrar algo en el móvil, y en la tercera columna del ordenador.
  static const view = Duration(milliseconds: 260);
  static const column = Duration(milliseconds: 180);
  // Otra carpeta u otra cuenta.
  static const list = Duration(milliseconds: 160);
  // Preguntas, menús y avisos.
  static const box = AnimationStyle(duration: Duration(milliseconds: 125));
  static const pop = Duration(milliseconds: 85);
  static const notice = AnimationStyle(duration: Duration(milliseconds: 200));
  // Un interruptor, y pasar de claro a oscuro.
  static const flip = Duration(milliseconds: 105);
  static const mode = AnimationStyle(duration: Duration(milliseconds: 160));
  // Una tarjeta que se desliza, y las demás al ocupar su sitio.
  static const swipe = Duration(milliseconds: 165);
  static const shrink = Duration(milliseconds: 225);
}

// Cambiar de pantalla se ve como en cada sistema, solo que en menos tiempo.
class _Zoom extends ZoomPageTransitionsBuilder {
  const _Zoom();
  @override
  Duration get transitionDuration => Pace.page;
}

class _Back extends PredictiveBackPageTransitionsBuilder {
  const _Back();
  @override
  Duration get transitionDuration => Pace.page;
}

class Tones {
  // Texto, y texto secundario.
  final Color ink, soft;
  // Cabeceras y ventanas sueltas, fondo de la lista, y fondo de la lectura.
  final Color paper, list, read;
  // Fichas, y rayas que separan.
  final Color card, line, edge;
  // Lateral: fondo, lo elegido y su raya.
  final Color side, picked, sideLine;
  // Lo que se puede pulsar, y su texto. La ficha del mensaje abierto.
  final Color blue, onBlue, solid;
  // Archivar, y papelera o avisos.
  final Color green, red;
  // Fichas de personas y grupos, botones grises y lo que coincide al buscar.
  final Color chip, shade, hit;
  // Cuánto se tiñe la etiqueta de una cuenta.
  final int tint;
  const Tones({
    required this.ink,
    required this.soft,
    required this.paper,
    required this.list,
    required this.read,
    required this.card,
    required this.line,
    required this.edge,
    required this.side,
    required this.picked,
    required this.sideLine,
    required this.blue,
    required this.onBlue,
    required this.solid,
    required this.green,
    required this.red,
    required this.chip,
    required this.shade,
    required this.hit,
    required this.tint,
  });

  static const light = Tones(
    ink: Color(0xff16202c),
    soft: Color(0xff55606e),
    paper: Color(0xffffffff),
    list: Color(0xfff6f8fb),
    read: Color(0xffedf1f6),
    card: Color(0xffffffff),
    line: Color(0xffe3e8ee),
    edge: Color(0xffd5dce4),
    side: Color(0xffe3ecf5),
    picked: Color(0xffcddeee),
    sideLine: Color(0xffcfdbe7),
    blue: Color(0xff0b5cab),
    onBlue: Color(0xffffffff),
    solid: Color(0xff0b5cab),
    green: Color(0xff1f7a45),
    red: Color(0xffb3372b),
    chip: Color(0xffeaf2fb),
    shade: Color(0xffdfe5ec),
    hit: Color(0xffffe08a),
    tint: 0x1f,
  );
  // «Azul noche».
  static const dark = Tones(
    ink: Color(0xffe8edf4),
    soft: Color(0xff9fadbf),
    paper: Color(0xff172233),
    list: Color(0xff111a28),
    read: Color(0xff0d1521),
    card: Color(0xff1c293c),
    line: Color(0xff28374b),
    edge: Color(0xff384b63),
    side: Color(0xff14202f),
    picked: Color(0xff29405d),
    sideLine: Color(0xff26364a),
    blue: Color(0xff7db8f2),
    onBlue: Color(0xff0c1a29),
    solid: Color(0xff1b5796),
    green: Color(0xff7fd3a0),
    red: Color(0xffff9d92),
    chip: Color(0xff22344c),
    shade: Color(0xff2a3b51),
    hit: Color(0xff7a5a10),
    tint: 0x70,
  );
  static Tones on(Brightness b) => b == Brightness.light ? light : dark;
  static Tones of(BuildContext context) => on(Theme.of(context).brightness);

  // Sobre la ficha del mensaje abierto, en los dos modos.
  static const onSolid = Color(0xffffffff), softOnSolid = Color(0xffdbe8f6);
  static const tagOnSolid = Color(0x2effffff), ringOnSolid = Color(0xccffffff);
  // Avisos que salen encima de todo, también en los dos.
  static const notice = Color(0xff232b35), onNotice = Color(0xffffffff);
  static const softOnNotice = Color(0xffc3ccd6), noticeAct = Color(0xff9ccbf7);
  // Lo que oscurece el fondo cuando algo se abre encima, y las sombras.
  static const veil = Color(0x66000000), shadow = Color(0x33000000);
}

// Fondos de los avatares. Todos se leen bien con las iniciales en blanco.
const faces = [
  Color(0xff2a6fc9),
  Color(0xff1b7a5a),
  Color(0xff9a5b12),
  Color(0xff6a4bb0),
  Color(0xffb0413a),
  Color(0xff1a7480),
  Color(0xff5c6470),
  Color(0xff8a3f8f),
];
const onFace = Color(0xffffffff);

// El color de cada cuenta, y el texto de su etiqueta en claro y en oscuro.
const _accounts = [
  (Color(0xff0b5cab), Color(0xff0b4a8c), Color(0xffa3cff8)),
  (Color(0xffa3580c), Color(0xff854606), Color(0xfff5c08a)),
  (Color(0xff1b7a5a), Color(0xff15614a), Color(0xff96dcc0)),
  (Color(0xff6a4bb0), Color(0xff553a94), Color(0xffd3c4fb)),
  (Color(0xffb0413a), Color(0xff94332d), Color(0xffffb9b2)),
  (Color(0xff1a7480), Color(0xff145d67), Color(0xff9bdbe4)),
];
Color accountColor(int tint) => _accounts[tint % _accounts.length].$1;
Color accountInk(int tint, Brightness b) {
  final (_, light, dark) = _accounts[tint % _accounts.length];
  return b == Brightness.light ? light : dark;
}

// Lo que no es de Buzón, como los cuadros de diálogo, toma de aquí el mismo aspecto.
ThemeData buzonTheme(Brightness brightness) {
  final t = Tones.on(brightness);
  final light = brightness == Brightness.light;
  final box = light ? t.paper : t.card;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.blue,
    onPrimary: t.onBlue,
    secondary: t.blue,
    onSecondary: t.onBlue,
    secondaryContainer: t.picked,
    onSecondaryContainer: t.ink,
    tertiary: t.green,
    onTertiary: light ? t.paper : t.onBlue,
    error: t.red,
    onError: light ? t.paper : t.onBlue,
    surface: t.paper,
    onSurface: t.ink,
    onSurfaceVariant: t.soft,
    surfaceDim: t.read,
    surfaceContainerLowest: t.card,
    surfaceContainerLow: box,
    surfaceContainer: box,
    surfaceContainerHigh: box,
    surfaceContainerHighest: t.shade,
    outline: t.soft,
    outlineVariant: t.edge,
    inverseSurface: Tones.notice,
    onInverseSurface: Tones.onNotice,
    inversePrimary: Tones.noticeAct,
  );
  OutlineInputBorder field(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide(color: color, width: width),
  );
  const strong = TextStyle(
    fontFamily: 'Geist',
    fontSize: 14,
    height: 1.3,
    letterSpacing: 0,
    fontWeight: FontWeight.w600,
  );
  const pill = StadiumBorder();
  const tall = Size(44, 40);
  const pad = EdgeInsets.symmetric(horizontal: 18, vertical: 8);
  return ThemeData(
    // Material separa las letras pensando en Roboto; esta no lo necesita.
    typography: Typography.material2021(
      colorScheme: scheme,
      englishLike: Typography.englishLike2021.apply(letterSpacingFactor: 0),
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.3,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      headlineSmall: TextStyle(
        fontSize: 19,
        height: 1.3,
        fontWeight: FontWeight.w600,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _Back(),
        TargetPlatform.linux: _Zoom(),
        TargetPlatform.windows: _Zoom(),
      },
    ),
    // Las mismas medidas en ordenador y móvil.
    visualDensity: VisualDensity.standard,
    colorScheme: scheme,
    fontFamily: 'Geist',
    scaffoldBackgroundColor: t.paper,
    hoverColor: t.ink.withValues(alpha: light ? .05 : .07),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
    iconTheme: IconThemeData(color: t.ink),
    dialogTheme: DialogThemeData(
      backgroundColor: box,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      barrierColor: Tones.veil,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.card,
      enabledBorder: field(t.edge, 1),
      disabledBorder: field(t.edge, 1),
      focusedBorder: field(t.blue, 1.5),
      hintStyle: TextStyle(color: t.soft),
      labelStyle: TextStyle(color: t.soft),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: tall,
        padding: pad,
        shape: pill,
        textStyle: strong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: tall,
        padding: pad,
        shape: pill,
        textStyle: strong.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: tall,
        padding: pad,
        shape: pill,
        textStyle: strong,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.blue,
      foregroundColor: t.onBlue,
      shape: const CircleBorder(),
      elevation: 4,
      hoverElevation: 6,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.chip,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontFamily: 'Geist',
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w500,
        color: t.ink,
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(box),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        elevation: const WidgetStatePropertyAll(8),
        shadowColor: const WidgetStatePropertyAll(Tones.shadow),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: t.edge),
          ),
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: Tones.notice,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Geist',
        fontSize: 13,
        color: Tones.onNotice,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentTextStyle: const TextStyle(
        fontFamily: 'Geist',
        fontSize: 14,
        height: 1.3,
        color: Tones.onNotice,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.blue,
      linearTrackColor: t.shade,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.blue,
      selectionColor: t.blue.withValues(alpha: .28),
      selectionHandleColor: t.blue,
    ),
  );
}
