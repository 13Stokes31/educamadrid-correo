import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/home.dart';
import 'package:buzon/service.dart';

import 'pantalla.dart';

void main() {
  for (final width in [390, 1250]) {
    testWidgets('Abrir marca como leído y se deshace a $width px', (t) async {
      size(t, width.toDouble());
      await t.pumpWidget(app(Home([Account.sample()..fill()])));
      expect(unread(t), 2);
      await t.tap(find.text('Reunión de coordinación'));
      await t.pumpAndSettle();
      if (width < 760) await back(t);
      expect(unread(t), 1);
      await t.tap(find.text('Reunión de coordinación').first);
      await t.pumpAndSettle();
      if (width < 760) await press(t, 'Más acciones');
      await press(t, 'Marcar como no leído');
      // Vuelve a la lista: si siguiera abierto, parecería leído.
      expect(find.text('Reunión de coordinación'), findsOneWidget);
      expect(unread(t), 2);
    });
  }
}
