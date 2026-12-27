import 'package:buzon/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Los textos que pone Flutter por su cuenta: el menú de copiar y pegar, sobre todo.
void main() {
  testWidgets(
    'El menú de cortar, copiar y pegar está en español',
    (t) async {
      await t.pumpWidget(const Buzon());
      await t.pumpAndSettle();
      final user = find.byType(TextField).first;
      await t.enterText(user, 'docente');
      if (defaultTargetPlatform == TargetPlatform.android) {
        await t.longPress(user);
      } else {
        await t.tapAt(t.getCenter(user), buttons: kSecondaryButton);
      }
      await t.pumpAndSettle();
      expect(find.text('Seleccionar todo'), findsOneWidget);
      expect(find.text('Select all'), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
}
