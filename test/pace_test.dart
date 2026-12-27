import 'package:buzon/compose.dart';
import 'package:buzon/home.dart';
import 'package:buzon/mail_card.dart';
import 'package:buzon/service.dart';
import 'package:buzon/side_drawer.dart';
import 'package:buzon/sidebar.dart';
import 'package:buzon/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

// Lo que tardan las animaciones, y el cajón de las carpetas.
void main() {
  testWidgets('El cajón se abre rápido, se tira de él y se cierra', (t) async {
    size(t, 400);
    await t.pumpWidget(app(Home([FakeAccount('docente')])));
    await t.pumpAndSettle();
    final box = find.byType(Sidebar);
    await t.tap(find.byTooltip('Carpetas'));
    await t.pump();
    await t.pump(Pace.drawer);
    expect(t.getTopLeft(box).dx, 0);
    // El botón Atrás del móvil.
    await back(t);
    expect(box, findsNothing);
    // Tirando desde el borde, sin levantar el dedo.
    final finger = await t.startGesture(const Offset(4, 400));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(20, 0));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(t.getTopLeft(box).dx, inExclusiveRange(-160, -80));
    await finger.up();
    await t.pumpAndSettle();
    expect(t.getTopLeft(box).dx, 0);
    // Lo de debajo no se puede pulsar: solo cierra.
    await t.tapAt(const Offset(380, 400));
    await t.pumpAndSettle();
    expect(box, findsNothing);
    expect(find.byType(SideDrawer), findsOneWidget);
  });

  testWidgets('En el móvil, redactar sube desde abajo y se va por donde vino', (
    t,
  ) async {
    size(t, 400);
    await t.pumpWidget(app(Home([Account.sample()..fill()])));
    await t.pumpAndSettle();
    final sheet = find.byType(Compose), list = find.byType(MailCard);
    await t.tap(find.byTooltip('Redactar'));
    // Las cuentas ya están leídas: tarda un instante en crearse.
    await t.pump();
    await t.pump();
    await t.pump(Pace.view ~/ 4);
    expect(t.getTopLeft(sheet).dy, inExclusiveRange(20, 700));
    // Mientras sube se sigue viendo la lista.
    expect(list, findsWidgets);
    await t.pump(Pace.view);
    await t.pump();
    expect(t.getTopLeft(sheet).dy, 0);
    expect(list, findsNothing);
    await t.tap(find.byTooltip('Cerrar y guardar en Borradores'));
    await t.pump();
    await t.pump();
    await t.pump(Pace.view ~/ 2);
    expect(t.getTopLeft(sheet).dy, inExclusiveRange(20, 700));
    // El que se va ya no se puede pulsar.
    await t.tapAt(const Offset(200, 780));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(list, findsWidgets);
  });

  testWidgets('Sin animaciones en el sistema, todo cambia de golpe', (t) async {
    size(t, 400);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpWidget(app(Home([Account.sample()..fill()])));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Redactar'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 1));
    }
    expect(t.getTopLeft(find.byType(Compose)).dy, 0);
  });

  testWidgets('Si la ventana se ensancha, el cajón abierto se quita', (
    t,
  ) async {
    size(t, 800);
    await t.pumpWidget(app(Home([FakeAccount('docente')])));
    await t.pumpAndSettle();
    await press(t, 'Carpetas');
    size(t, 1280);
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsOneWidget);
    size(t, 800);
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
  });

  for (final system in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('Cambiar de pantalla no hace esperar (${system.name})', (
      t,
    ) async {
      debugDefaultTargetPlatformOverride = system;
      late BuildContext at;
      await t.pumpWidget(
        app(
          Builder(
            builder: (context) {
              at = context;
              return const SizedBox();
            },
          ),
        ),
      );
      final page = MaterialPageRoute<void>(builder: (_) => const Text('Otra'));
      Navigator.push(at, page).ignore();
      await t.pumpAndSettle();
      expect(page.transitionDuration, Pace.page);
      expect(page.reverseTransitionDuration, Pace.page);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
