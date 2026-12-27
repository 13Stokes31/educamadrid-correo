import 'package:buzon/mail_card.dart';
import 'package:buzon/settings.dart';
import 'package:buzon/sidebar.dart';
import 'package:buzon/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Lo que hace cualquiera con la pantalla delante, para no repetirlo en cada prueba.

// Una pantalla con el aspecto de la aplicación.
Widget app(Widget home) =>
    MaterialApp(theme: buzonTheme(Brightness.light), home: home);

void size(WidgetTester t, double width, [double height = 810]) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, height);
  addTearDown(t.view.reset);
}

// Un botón, por su descripción, o un texto. Con una pregunta abierta, solo lo que hay en ella.
Finder named(String name) {
  final over = find.byType(Dialog);
  if (over.evaluate().isNotEmpty) {
    return find.descendant(of: over.last, matching: find.text(name));
  }
  final tip = find.byTooltip(name);
  return tip.evaluate().isEmpty ? find.text(name) : tip;
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, String name) async {
  await t.ensureVisible(named(name).last);
  await t.pump();
  await tap(t, named(name).last);
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Finder _inside(String label) {
  Finder at(Finder f) => find.descendant(of: find.byType(Sidebar), matching: f);
  final tip = at(find.byTooltip(label));
  return tip.evaluate().isEmpty ? at(find.text(label)) : tip;
}

// Algo del lateral: una cuenta, una carpeta, los ajustes… Si está escondido, lo abre.
Finder aside(String label) => _inside(label).first;
Future<void> side(WidgetTester t, String label) async {
  if (find.byType(Sidebar).evaluate().isEmpty) {
    while (find.byTooltip('Carpetas').evaluate().isEmpty) {
      await press(t, 'Volver');
    }
    await press(t, 'Carpetas');
  }
  await t.ensureVisible(aside(label));
  await t.pump();
  await tap(t, aside(label));
}

// La ficha de una cuenta, en los ajustes.
Future<void> openAccount(WidgetTester t, String label) async {
  await side(t, 'Ajustes');
  await tap(
    t,
    find
        .descendant(of: find.byType(SettingsPage), matching: find.text(label))
        .first,
  );
}

Future<void> signOut(WidgetTester t, String label) async {
  await openAccount(t, label);
  await press(t, 'Cerrar sesión');
}

// Tira de la lista hacia abajo.
Future<void> pull(WidgetTester t) async {
  await t.fling(find.byType(MailCard).first, const Offset(0, 400), 1000);
  await t.pumpAndSettle();
}

// La ficha de la lista con ese asunto.
MailCard card(WidgetTester t, String title) => t
    .widgetList<MailCard>(find.byType(MailCard))
    .firstWhere((c) => c.title == title);

int unread(WidgetTester t) =>
    t.widgetList<MailCard>(find.byType(MailCard)).where((c) => c.fresh).length;

// Si un botón de los que siempre están a la vista se puede pulsar ahora.
bool works(WidgetTester t, String tip) =>
    t
        .widget<IconButton>(
          find.ancestor(
            of: find.byTooltip(tip),
            matching: find.byType(IconButton),
          ),
        )
        .onPressed !=
    null;
