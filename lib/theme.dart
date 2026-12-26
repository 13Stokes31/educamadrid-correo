import 'package:material_ui/material_ui.dart';

// «Correo aéreo 2», descrito en docs/DISENO.md. Todos los colores salen de este
// archivo: las pantallas los piden al tema por su uso.
//
//   surfaceDim               fondo de la ventana
//   surface                  panel
//   surfaceContainerLowest   ficha
//   secondaryContainer       selección
//   error                    aviso y papelera
//   tertiary                 archivar
const _light = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xff2149c1),
  onPrimary: Color(0xffffffff),
  secondary: Color(0xff2149c1),
  onSecondary: Color(0xffffffff),
  secondaryContainer: Color(0xffd3e0ff),
  onSecondaryContainer: Color(0xff12286e),
  tertiary: Color(0xff1f7a45),
  onTertiary: Color(0xffffffff),
  tertiaryContainer: Color(0xffd3e0ff),
  onTertiaryContainer: Color(0xff12286e),
  error: Color(0xffb02c25),
  onError: Color(0xffffffff),
  surface: Color(0xfff4f7fc),
  onSurface: Color(0xff14203a),
  onSurfaceVariant: Color(0xff4a5874),
  surfaceDim: Color(0xffe3ebf6),
  surfaceContainerLowest: Color(0xffffffff),
  surfaceContainerLow: Color(0xfff4f7fc),
  surfaceContainer: Color(0xfff4f7fc),
  surfaceContainerHigh: Color(0xffffffff),
  surfaceContainerHighest: Color(0xffe3ebf6),
  outline: Color(0xff4a5874),
  outlineVariant: Color(0xffcfdae9),
  inverseSurface: Color(0xff14203a),
  onInverseSurface: Color(0xfff4f7fc),
  inversePrimary: Color(0xffafc5ff),
);
const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xffafc5ff),
  onPrimary: Color(0xff0b2164),
  secondary: Color(0xffafc5ff),
  onSecondary: Color(0xff0b2164),
  secondaryContainer: Color(0xff2c4180),
  onSecondaryContainer: Color(0xffdce6ff),
  tertiary: Color(0xff86d6a4),
  onTertiary: Color(0xff0c1322),
  tertiaryContainer: Color(0xff2c4180),
  onTertiaryContainer: Color(0xffdce6ff),
  error: Color(0xffff9a90),
  onError: Color(0xff0c1322),
  surface: Color(0xff141d30),
  onSurface: Color(0xffe7edf9),
  onSurfaceVariant: Color(0xffa8b5ce),
  surfaceDim: Color(0xff0c1322),
  surfaceContainerLowest: Color(0xff1d2842),
  surfaceContainerLow: Color(0xff141d30),
  surfaceContainer: Color(0xff141d30),
  surfaceContainerHigh: Color(0xff1d2842),
  surfaceContainerHighest: Color(0xff0c1322),
  outline: Color(0xffa8b5ce),
  outlineVariant: Color(0xff303e5c),
  inverseSurface: Color(0xffe7edf9),
  onInverseSurface: Color(0xff14203a),
  inversePrimary: Color(0xff2149c1),
);

ThemeData airmail(Brightness brightness) {
  final c = brightness == Brightness.light ? _light : _dark;
  OutlineInputBorder field(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );
  const strong = TextStyle(
    fontFamily: 'Schibsted Grotesk',
    fontSize: 15,
    letterSpacing: 0,
    fontWeight: FontWeight.w700,
  );
  final button = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  // Altura mínima cómoda para el dedo.
  const tall = Size(44, 44);
  return ThemeData(
    // Material separa las letras pensando en Roboto; esta no lo necesita.
    typography: Typography.material2021(
      colorScheme: c,
      englishLike: Typography.englishLike2021.apply(letterSpacingFactor: 0),
    ),
    // Las mismas medidas en ordenador y móvil.
    visualDensity: VisualDensity.standard,
    colorScheme: c,
    fontFamily: 'Schibsted Grotesk',
    scaffoldBackgroundColor: c.surfaceDim,
    dividerTheme: DividerThemeData(color: c.outlineVariant),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainerLowest,
      enabledBorder: field(c.outlineVariant, 1),
      disabledBorder: field(c.outlineVariant, 1),
      focusedBorder: field(c.primary, 2),
      hintStyle: TextStyle(color: c.onSurfaceVariant),
      labelStyle: TextStyle(color: c.onSurfaceVariant),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.surfaceDim,
      foregroundColor: c.onSurface,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: tall,
        shape: button,
        textStyle: strong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: tall,
        shape: button,
        textStyle: strong.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: tall,
        shape: button,
        textStyle: strong.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.secondaryContainer,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    listTileTheme: ListTileThemeData(selectedColor: c.onSecondaryContainer),
  );
}

// Rojo, blanco y azul de la franja.
List<Color> stripeColors(Brightness b) => b == Brightness.light
    ? const [Color(0xffc2362e), Color(0xffffffff), Color(0xff2149c1)]
    : const [Color(0xffe0564c), Color(0xffe8eef8), Color(0xff5f86f5)];

// Tintas de los sellos. Todas se leen bien con las iniciales en blanco.
List<Color> stampColors(Brightness b) => [
  b == Brightness.light ? const Color(0xff2149c1) : const Color(0xff2a56d8),
  const Color(0xff1f6b70),
  const Color(0xff8a5200),
  const Color(0xffa52a24),
  b == Brightness.light ? const Color(0xff14203a) : const Color(0xff4a5c8a),
  b == Brightness.light ? const Color(0xff4f5f7b) : const Color(0xff566a90),
];
const stampInk = Color(0xffffffff);
