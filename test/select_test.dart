import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/mail_card.dart';
import 'package:buzon/service.dart';
import 'package:buzon/widgets.dart' show Avatar;
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

const _archive = Folder(path: 'Ar', name: 'Ar', kind: FolderKind.archive);
const _course = Folder(path: '1B', name: 'Curso 1B', kind: FolderKind.other);
const _faults = Folder(path: 'Av', name: 'Averías', kind: FolderKind.other);
const _sent = Folder(path: 'En', name: 'En', kind: FolderKind.sent);
const _trash = Folder(path: 'Pa', name: 'Pa', kind: FolderKind.trash);

class _Fake extends FakeAccount {
  _Fake([super.user = 'ana']) {
    folders = const [inboxFolder, _sent, _archive, _course, _trash];
    copy['INBOX'] = [for (var i = 6; i > 0; i--) _note(i, inboxFolder)];
    copy['Pa'] = [for (var i = 3; i > 0; i--) _note(i, _trash)];
  }
  Note _note(int uid, Folder f) => Note(
    uid,
    1,
    f,
    uid.isEven,
    '${f.label} $uid de $user',
    DateTime.now().subtract(Duration(minutes: 90 - uid)),
    const [Person('Uno', 'uno@educa.madrid.org', 'Remitente')],
  );
  @override
  Future<void> sync(Folder f, {required bool asked}) async {}
  @override
  Future<Content> read(Note n) async {
    setSeen([n], true);
    return plainContent('Texto de ${n.uid}');
  }

  @override
  Future<void> moveOnServer(List<Note> all, Folder to) async {
    await super.moveOnServer(all, to);
    final gone = {for (final n in all) n.uid}, from = all.first.folder.path;
    copy[from] = [
      for (final n in copy[from]!)
        if (!gone.contains(n.uid)) n,
    ];
  }

  @override
  Future<void> eraseOnServer(List<Note> all) async =>
      done.add('eliminar ${all.map((n) => n.uid).join(',')}');
}

const _undo = Duration(seconds: 7);

Future<List<_Fake>> _open(
  WidgetTester t, {
  double width = 1250,
  List<String> users = const ['ana'],
}) async {
  size(t, width);
  final all = [for (final u in users) _Fake(u)];
  await t.pumpWidget(app(Home(all)));
  await t.pumpAndSettle();
  return all;
}

Future<void> _with(
  WidgetTester t,
  LogicalKeyboardKey key,
  Finder target,
) async {
  await t.sendKeyDownEvent(key);
  await tap(t, target);
  await t.sendKeyUpEvent(key);
}

// En el ordenador, con su plataforma puesta mientras dura la prueba.
void _desktop(String what, Future<void> Function(WidgetTester t) test) =>
    testWidgets(what, (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await test(t);
        await t.pump(_undo);
        await t.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

void main() {
  Finder row(int uid) => find.text('Entrada $uid de ana');
  final several = find.byTooltip('Quitar la selección');

  testWidgets('En el móvil se mantiene pulsado y luego basta con tocar', (
    t,
  ) async {
    final [a] = await _open(t, width: 390);
    final before = t.getRect(row(3));
    await t.longPress(row(5));
    await t.pumpAndSettle();
    await tap(t, row(3));
    expect(find.text('2 seleccionados'), findsOneWidget);
    // Nada cambia de sitio al seleccionar.
    expect(t.getRect(row(3)), before);
    // Y deslizar no mueve nada mientras tanto.
    await t.drag(row(4), const Offset(300, 0));
    await t.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
    await press(t, 'Archivar');
    expect(find.text('2 mensajes archivados.'), findsOneWidget);
    expect(row(5), findsNothing);
    await tap(t, find.text('Deshacer'));
    expect(row(5), findsOneWidget);
    expect(several, findsNothing);

    await t.longPress(row(5));
    await t.pumpAndSettle();
    await tap(t, row(3));
    await press(t, 'Mover a la papelera');
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done, ['mover 5,3 a Pa']);
  });
  testWidgets('«Atrás» quita la selección en vez de salir', (t) async {
    await _open(t, width: 390);
    await t.longPress(row(5));
    await t.pumpAndSettle();
    expect(several, findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(several, findsNothing);
    expect(row(5), findsOneWidget);
  });
  testWidgets('Se pueden marcar todos como leídos y como no leídos', (t) async {
    final [a] = await _open(t, width: 390);
    await t.longPress(row(5));
    await t.pumpAndSettle();
    Future<void> more(String label) async {
      await press(t, 'Más acciones');
      await press(t, label);
    }

    await more('Seleccionar todos');
    expect(find.text('6 seleccionados'), findsOneWidget);
    await more('Marcar como leídos');
    // Solo los que no lo estaban.
    expect(a.done, ['marcar 5,3,1 true']);
    expect(find.bySemanticsLabel('Sin leer'), findsNothing);
    expect(several, findsNothing);
    await t.longPress(row(2));
    await t.pumpAndSettle();
    await more('Marcar como no leído');
    expect(a.done.last, 'marcar 2 false');
  });
  testWidgets('Se mueven a cualquier carpeta', (t) async {
    final [a] = await _open(t, width: 390);
    await t.longPress(row(5));
    await t.pumpAndSettle();
    await tap(t, row(4));
    await press(t, 'Más acciones');
    await press(t, 'Mover a…');
    // Donde ya están no se ofrece.
    expect(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Entrada'),
      ),
      findsNothing,
    );
    await tap(t, find.text('Curso 1B'));
    expect(find.text('2 mensajes movidos a Curso 1B.'), findsOneWidget);
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done, ['mover 5,4 a 1B']);
  });
  testWidgets('A Enviados solo vuelve lo que escribió la cuenta', (t) async {
    final [a] = await _open(t, width: 390);
    Future<bool> offered(String text) async {
      await t.longPress(find.text(text));
      await t.pumpAndSettle();
      await press(t, 'Más acciones');
      await press(t, 'Mover a…');
      final there = find
          .descendant(
            of: find.byType(SimpleDialog),
            matching: find.text('Enviados'),
          )
          .evaluate()
          .isNotEmpty;
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      await tap(t, several);
      return there;
    }

    expect(await offered('Entrada 5 de ana'), isFalse);
    a.copy['Pa'] = [
      Note(9, 1, _trash, true, 'Mío', DateTime.now(), [
        Person('', a.email, ''),
      ]),
    ];
    await side(t, 'Papelera');
    expect(await offered('Mío'), isTrue);
  });
  testWidgets('Un mensaje abierto también, y cancelar lo deja abierto', (
    t,
  ) async {
    final [a] = await _open(t);
    await tap(t, row(5));
    await press(t, 'Mover a…');
    await t.tapAt(const Offset(1200, 790));
    await t.pumpAndSettle();
    expect(find.text('Texto de 5'), findsOneWidget);
    await press(t, 'Mover a…');
    await tap(t, find.widgetWithText(MenuItemButton, 'Curso 1B'));
    expect(find.text('Texto de 5'), findsNothing);
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done, ['mover 5 a 1B']);
  });
  testWidgets('En la papelera se eliminan varios, preguntando', (t) async {
    final [a] = await _open(t, width: 390);
    await side(t, 'Papelera');
    await t.longPress(find.text('Papelera 3 de ana'));
    await t.pumpAndSettle();
    await tap(t, find.text('Papelera 1 de ana'));
    await press(t, 'Eliminar del todo');
    expect(find.text('¿Eliminar 2 mensajes?'), findsOneWidget);
    await tap(t, find.text('Cancelar'));
    expect(a.done, isEmpty);
    await press(t, 'Eliminar del todo');
    await press(t, 'Eliminar');
    expect(a.done, ['eliminar 3,1']);
    expect(find.text('Papelera 2 de ana'), findsOneWidget);
    expect(find.text('Papelera 3 de ana'), findsNothing);
  });
  testWidgets('Con dos cuentas, cada mensaje va a la carpeta de la suya', (
    t,
  ) async {
    final [ana, tic] = await _open(t, width: 390, users: ['ana', 'tic']);
    await t.longPress(row(5));
    await t.pumpAndSettle();
    await tap(t, find.text('Entrada 6 de tic'));
    await press(t, 'Más acciones');
    expect(find.text('Marcar con bandera'), findsOneWidget);
    expect(find.text('Mover a…'), findsOneWidget);
    // «Atrás» cierra el menú, no la selección.
    await back(t);
    expect(find.text('Marcar con bandera'), findsNothing);
    expect(find.text('2 seleccionados'), findsOneWidget);
    await press(t, 'Archivar');
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(ana.done, ['mover 5 a Ar']);
    expect(tic.done, ['mover 6 a Ar']);
  });

  _desktop('En el ordenador, con Ctrl, con Mayús o en el sello', (t) async {
    final [a] = await _open(t);
    await tap(t, row(6));
    await _with(t, LogicalKeyboardKey.controlLeft, row(4));
    // El que estaba abierto cuenta.
    expect(find.text('2 seleccionados'), findsOneWidget);
    await _with(t, LogicalKeyboardKey.shiftLeft, row(2));
    expect(find.text('4 seleccionados'), findsOneWidget);
    await _with(t, LogicalKeyboardKey.controlLeft, row(3));
    expect(find.text('3 seleccionados'), findsOneWidget);
    // Pulsando en la cara también se marca.
    await tap(
      t,
      find
          .descendant(of: find.byType(MailCard), matching: find.byType(Avatar))
          .at(1),
    );
    expect(find.text('4 seleccionados'), findsOneWidget);
    // El de la lista. El de la lectura es para el abierto.
    await tap(t, find.byTooltip('Mover a la papelera').first);
    // El abierto se ha ido con los demás.
    expect(find.text('Selecciona un mensaje'), findsOneWidget);
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done.single, startsWith('mover 6,'));
    // Un clic normal quita la selección y abre.
    final left = a.notes(inboxFolder);
    expect(left.length, 2);
    await _with(t, LogicalKeyboardKey.controlLeft, row(left.first.uid));
    await tap(t, row(left.last.uid));
    expect(several, findsNothing);
    expect(find.text('Texto de ${left.last.uid}'), findsOneWidget);
  });
  _desktop('Se arrastran a una carpeta, uno o los seleccionados', (t) async {
    final [a] = await _open(t);
    Future<void> drag(Finder from, String folder) async {
      final mouse = await t.startGesture(
        t.getCenter(from),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(-40, 0));
      await t.pump();
      await mouse.moveTo(t.getCenter(aside(folder)));
      await t.pump();
      await mouse.up();
      await t.pumpAndSettle();
    }

    await drag(row(5), 'Curso 1B');
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done, ['mover 5 a 1B']);
    await _with(t, LogicalKeyboardKey.controlLeft, row(4));
    await _with(t, LogicalKeyboardKey.controlLeft, row(2));
    await drag(row(2), 'Archivo');
    expect(find.text('2 mensajes archivados.'), findsOneWidget);
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done.last, 'mover 4,2 a Ar');
    // Soltarlo donde ya está no hace nada.
    await drag(row(6), 'Entrada');
    await drag(row(6), 'Contactos');
    await t.pump(_undo);
    expect(a.done.length, 2);
  });
  testWidgets('Los de un mismo segundo salen siempre en el mismo orden', (
    t,
  ) async {
    final a = _Fake();
    final date = DateTime.now();
    a.copy['INBOX'] = [
      for (var i = 60; i > 0; i--)
        Note(i, 1, inboxFolder, true, 'Igual $i', date, const []),
    ];
    size(t, 390, 6000);
    await t.pumpWidget(app(Home([a])));
    await t.pumpAndSettle();
    final tops = [
      for (var i = 60; i > 0; i--) t.getTopLeft(find.text('Igual $i')).dy,
    ];
    expect(tops, [...tops]..sort());
  });
  _desktop('Al pasar el ratón salen los iconos sin mover nada', (t) async {
    final [a] = await _open(t);
    expect(find.byTooltip('Archivar'), findsNothing);
    final before = t.getRect(row(5));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(row(5)));
    await t.pumpAndSettle();
    expect(find.byTooltip('Archivar'), findsOneWidget);
    expect(t.getRect(row(5)), before);
    await press(t, 'Mover a la papelera');
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(a.done, ['mover 5 a Pa']);
    // Pulsar el icono no abre el mensaje.
    expect(find.text('Selecciona un mensaje'), findsOneWidget);
  });
  _desktop('Con dos cuentas se arrastra a la carpeta de la suya', (t) async {
    final [ana, tic] = await _open(t, users: ['ana', 'tic']);
    // Con todas juntas, cada carpeta es la de la cuenta del mensaje.
    expect(aside('Curso 1B'), findsOneWidget);
    final mouse = await t.startGesture(
      t.getCenter(find.text('Entrada 6 de tic')),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(-40, 0));
    await t.pump();
    await mouse.moveTo(t.getCenter(aside('Curso 1B')));
    await t.pump();
    await mouse.up();
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(ana.done, isEmpty);
    expect(tic.done, ['mover 6 a 1B']);
  });

  Future<void> drag(WidgetTester t, String title, String folder) async {
    final mouse = await t.startGesture(
      t.getCenter(find.text(title)),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(-40, 0));
    await t.pump();
    await mouse.moveTo(t.getCenter(aside(folder)));
    await t.pump();
    await mouse.up();
    await t.pumpAndSettle();
  }

  _desktop('A una carpeta de otra cuenta no se mueve, y dice por qué', (
    t,
  ) async {
    final [ana, tic] = await _open(t, users: ['ana', 'tic']);
    tic.folders = [...tic.folders, _faults];
    await side(t, 'Todas');
    await drag(t, 'Entrada 6 de ana', 'Averías');
    expect(
      find.text(
        'No se ha movido: «Averías» es de la cuenta tic, y este mensaje, de ana.',
      ),
      findsOneWidget,
    );
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(ana.done, isEmpty);
    expect(find.text('Entrada 6 de ana'), findsOneWidget);
    // Soltarlo en la carpeta donde ya está no es ningún error.
    await drag(t, 'Entrada 6 de ana', 'Entrada');
    expect(find.textContaining('No se ha movido'), findsNothing);
  });

  _desktop('Con mensajes de dos cuentas van los que pueden', (t) async {
    final [ana, tic] = await _open(t, users: ['ana', 'tic']);
    tic.folders = [...tic.folders, _faults];
    await side(t, 'Todas');
    for (final title in ['Entrada 6 de ana', 'Entrada 6 de tic']) {
      await _with(t, LogicalKeyboardKey.controlLeft, find.text(title));
    }
    // En el menú, solo las carpetas que tienen las dos.
    await press(t, 'Más acciones');
    await tap(t, find.text('Mover a').last);
    expect(find.text('Curso 1B'), findsNWidgets(2));
    expect(find.text('Averías'), findsOneWidget);
    // Con un menú abierto, Esc cierra el menú y deja la selección.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Mover a'), findsNothing);
    expect(find.text('2 seleccionados'), findsOneWidget);
    await t.tap(find.text('Entrada 6 de tic'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Mover a'), findsNothing);
    expect(find.text('2 seleccionados'), findsOneWidget);
    await drag(t, 'Entrada 6 de ana', 'Averías');
    expect(
      find.text(
        'Mensaje movido a Averías. El otro se queda: esa carpeta es de la cuenta tic.',
      ),
      findsOneWidget,
    );
    // El que se queda sigue seleccionado, para llevarlo a otro sitio.
    expect(card(t, 'Entrada 6 de ana').marked, isTrue);
    expect(find.text('Entrada 6 de tic'), findsNothing);
    await t.pump(_undo);
    await t.pumpAndSettle();
    expect(ana.done, isEmpty);
    expect(tic.done, ['mover 6 a Av']);
  });
}
