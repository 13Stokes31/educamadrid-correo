import 'package:buzon/home.dart';
import 'package:buzon/sidebar.dart';
import 'package:buzon/src/rust/api.dart' show Quota;
import 'package:buzon/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

// El espacio del buzón, en el lateral.
Quota taken(int mebibytes) => Quota(used: mebibytes << 20, limit: 5 << 30);

class _Slow extends FakeAccount {
  _Slow(super.user);
  @override
  Future<Quota?> quotaOnServer() =>
      Future.delayed(const Duration(seconds: 2), () => room);
}

LinearProgressIndicator bar(WidgetTester t) => t.widget(
  find.descendant(
    of: find.byType(Sidebar),
    matching: find.byType(LinearProgressIndicator),
  ),
);

void main() {
  testWidgets('El lateral dice cuánto ocupa el buzón y cuánto queda', (
    t,
  ) async {
    size(t, 1280);
    final a = _Slow('docente')..room = taken(548);
    await t.pumpWidget(app(Home([a])));
    await t.pump(const Duration(seconds: 1));
    // Mientras se pregunta, la barra vacía ya está en su sitio.
    expect(bar(t).value, 0);
    final before = t.getRect(find.byTooltip('Ajustes'));
    final height = t.getSize(find.byType(LinearProgressIndicator).first);
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byTooltip('${a.label}: 548 MB de 5 GB (11 %)'), findsOneWidget);
    expect(find.text('4,5 GB libres'), findsOneWidget);
    expect(bar(t).value, closeTo(.107, .001));
    expect(bar(t).color, Tones.light.blue);
    expect(t.getRect(find.byTooltip('Ajustes')), before);
    expect(t.getSize(find.byType(LinearProgressIndicator).first), height);
    expect(
      t.getBottomLeft(find.text('4,5 GB libres')).dy,
      lessThan(before.top),
    );
  });

  testWidgets('Con todas las cuentas se ve el sitio de cada una', (t) async {
    size(t, 1280);
    final a = _Slow('docente')..room = taken(548);
    final b = _Slow('tic')..room = taken(4800);
    await t.pumpWidget(app(Home([a, b])));
    await t.pump(const Duration(seconds: 1));
    final before = t.getRect(find.byType(LinearProgressIndicator).last);
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('4,5 GB libres'), findsOneWidget);
    expect(find.text('320 MB libres'), findsOneWidget);
    final [one, other] = [
      ...t.widgetList<LinearProgressIndicator>(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(LinearProgressIndicator),
        ),
      ),
    ];
    expect([one.color, other.color], [Tones.light.blue, Tones.light.red]);
    // Al llegar los datos no se mueve nada.
    expect(t.getRect(find.byType(LinearProgressIndicator).last), before);
    expect(find.byTooltip('${b.label}: 4,7 GB de 5 GB (94 %)'), findsOneWidget);
    // Con una sola a la vista, la suya, y con el mismo aspecto.
    final shape = t.getSize(find.byType(LinearProgressIndicator).first);
    await side(t, a.label);
    expect(find.text('4,5 GB libres'), findsOneWidget);
    expect(find.text('320 MB libres'), findsNothing);
    expect(bar(t).color, Tones.light.blue);
    expect(t.getSize(find.byType(LinearProgressIndicator).first), shape);
  });

  testWidgets('Sin límite no hay barra', (t) async {
    size(t, 1280);
    await t.pumpWidget(app(Home([FakeAccount('docente')])));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.byType(LinearProgressIndicator),
      ),
      findsNothing,
    );
  });
}
