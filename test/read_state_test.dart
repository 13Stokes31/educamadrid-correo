import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  int unread() => find.byIcon(Icons.circle).evaluate().length;

  for (final width in [390, 1250]) {
    testWidgets('Abrir marca como leído y se deshace a $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), 810);
      addTearDown(t.view.reset);
      Future<void> back() async {
        if (width < 970) await t.pageBack();
        await t.pumpAndSettle();
      }

      await t.pumpWidget(MaterialApp(home: Home([Account.sample()..fill()])));
      expect(unread(), 2);
      await t.tap(find.text('Reunión de coordinación'));
      await t.pumpAndSettle();
      await back();
      expect(unread(), 1);
      await t.tap(find.text('Reunión de coordinación').first);
      await t.pumpAndSettle();
      final undo = width < 760
          ? find.byTooltip('Marcar como no leído')
          : find.text('Marcar como no leído');
      await t.tap(undo);
      await t.pumpAndSettle();
      // Vuelve a la lista: si siguiera abierto, parecería leído.
      expect(undo, findsNothing);
      expect(unread(), 2);
    });
  }
}
