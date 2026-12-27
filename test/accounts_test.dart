import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/login.dart';
import 'package:buzon/main.dart';
import 'package:buzon/widgets.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';
import 'pantalla.dart';

const _sent = Folder(path: 'Sent', name: 'Sent', kind: FolderKind.sent);
const _trash = Folder(path: 'Trash', name: 'Trash', kind: FolderKind.trash);

// Cuenta real sin red. Todas numeran igual sus mensajes, como puede pasar en el servidor.
class _Fake extends FakeAccount {
  final int minutes;
  _Fake(String user, this.minutes) : super(user, '');
  final log = <String>[];
  bool rejects = false;
  int logins = 0;
  void _login() {
    logins++;
    if (rejects) throw 'El servidor $deniedText.';
  }

  @override
  Future<void> loadFolders({bool asked = false}) async {
    _login();
    folders = const [inboxFolder, _sent, _trash];
  }

  @override
  Future<List<Note>> fetch(Folder f) async {
    _login();
    return [
      Note(
        1,
        1,
        f,
        false,
        '${f.label} de $user',
        DateTime.now().subtract(Duration(minutes: minutes)),
        [Person('Alguien', 'para-$user@educa.madrid.org', 'Remitente')],
      ),
    ];
  }

  @override
  Future<Content> read(Note n) async {
    log.add('leer');
    setSeen([n], true);
    return plainContent('Hola');
  }

  @override
  Future<void> moveOnServer(List<Note> all, Folder to) async =>
      log.add(to.path);
  @override
  void sent(Draft d) => log.add('enviar a ${emails(d.to).join(', ')}');
}

Future<(_Fake, _Fake)> _open(WidgetTester t, {double width = 1250}) async {
  size(t, width);
  final one = _Fake('ana', 30), two = _Fake('tic', 5);
  await one.refresh(inboxFolder);
  await two.refresh(inboxFolder);
  await t.pumpWidget(app(Home([one, two])));
  await t.pumpAndSettle();
  return (one, two);
}

Finder _tag(String label) => find.widgetWithText(AccountTag, label);
double _top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('Todas las entradas van juntas, por fecha y con su cuenta', (
    t,
  ) async {
    await _open(t);
    expect(find.text('todas las cuentas'), findsOneWidget);
    expect(_top(t, 'Entrada de tic'), lessThan(_top(t, 'Entrada de ana')));
    expect(_tag('ana'), findsOneWidget);
    expect(_tag('tic'), findsOneWidget);
  });
  testWidgets('Dos mensajes con el mismo número no se confunden', (t) async {
    final (one, two) = await _open(t);
    await t.tap(find.text('Entrada de tic'));
    await t.pumpAndSettle();
    expect(card(t, 'Entrada de tic').open, isTrue);
    expect(card(t, 'Entrada de ana').open, isFalse);
    expect(two.notes(inboxFolder).single.seen, isTrue);
    expect(one.notes(inboxFolder).single.seen, isFalse);
    await press(t, 'Mover a la papelera');
    expect(find.text('Entrada de tic'), findsNothing);
    expect(find.text('Entrada de ana'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(two.log, ['leer', 'Trash']);
    expect(one.log, isEmpty);
  });
  testWidgets('Se responde desde la cuenta que recibió el mensaje', (t) async {
    final (one, two) = await _open(t);
    await t.tap(find.text('Entrada de tic'));
    await t.pumpAndSettle();
    await press(t, 'Responder');
    expect(find.text('tic@educa.madrid.org'), findsOneWidget);
    await t.enterText(find.byType(EditableText).last, 'Vale');
    await press(t, 'Enviar');
    // Hasta que pasa el tiempo de deshacer no sale. Dice desde qué cuenta y a quién.
    expect(find.textContaining('tic · Enviando a'), findsOneWidget);
    expect(two.log.where((l) => l != 'leer'), isEmpty);
    await t.pump(Account.hold);
    await t.pumpAndSettle();
    expect(two.log.last, 'enviar a para-tic@educa.madrid.org');
    expect(one.log, isEmpty);
  });
  testWidgets('Al cambiar «De» cambian el envío y las sugerencias', (t) async {
    final (one, two) = await _open(t);
    await press(t, 'Redactar');
    await t.enterText(find.byType(EditableText).first, 'para');
    await t.pumpAndSettle();
    expect(find.text('para-ana@educa.madrid.org'), findsOneWidget);
    expect(find.text('para-tic@educa.madrid.org'), findsNothing);
    await press(t, 'Cambiar de cuenta');
    await tap(t, find.widgetWithText(MenuItemButton, 'tic'));
    // Al volver al campo, las sugerencias son ya de la otra cuenta.
    await t.tap(find.text('para'));
    await t.pumpAndSettle();
    expect(find.text('para-ana@educa.madrid.org'), findsNothing);
    await t.tap(find.text('para-tic@educa.madrid.org'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).at(1), 'Asunto');
    await t.enterText(find.byType(EditableText).last, 'Texto');
    await press(t, 'Enviar');
    await t.pump(Account.hold);
    await t.pumpAndSettle();
    expect(two.log, ['enviar a para-tic@educa.madrid.org']);
    expect(one.log, isEmpty);
  });
  testWidgets('Si una cuenta falla, la otra sigue y se dice cuál es', (
    t,
  ) async {
    final (one, two) = await _open(t);
    one.rejects = true;
    one.logins = two.logins = 0;
    await pull(t);
    expect(find.textContaining('ana · Sin actualizar'), findsOneWidget);
    expect(find.text('Entrada de tic'), findsOneWidget);
    // Un solo intento con la contraseña rechazada, también al actualizar solo.
    expect(one.logins, 1);
    final before = two.logins;
    await t.pump(const Duration(minutes: 3));
    await t.pumpAndSettle();
    expect(one.logins, 1);
    expect(two.logins, greaterThan(before));
  });
  testWidgets('Las carpetas son las de la cuenta elegida, o las de todas', (
    t,
  ) async {
    await _open(t);
    // Aunque la tengan las dos, sale una vez.
    await side(t, 'Papelera');
    expect(find.text('Papelera de tic'), findsOneWidget);
    expect(find.text('Papelera de ana'), findsOneWidget);
    // Al elegir una se sigue en la misma carpeta.
    await side(t, 'tic');
    expect(find.text('Papelera de tic'), findsOneWidget);
    expect(find.text('Papelera de ana'), findsNothing);
    await side(t, 'Entrada');
    expect(find.text('Entrada de tic'), findsOneWidget);
    expect(find.text('Entrada de ana'), findsNothing);
    await side(t, 'Todas');
    expect(find.text('Entrada de ana'), findsOneWidget);
  });
  testWidgets('Cerrar una sesión deja la otra como si fuera la única', (
    t,
  ) async {
    await _open(t);
    await signOut(t, 'tic');
    await side(t, 'Entrada');
    expect(find.text('Entrada de tic'), findsNothing);
    expect(find.text('Entrada de ana'), findsOneWidget);
    expect(find.text('todas las cuentas'), findsNothing);
    expect(find.text('Todas'), findsNothing);
    expect(find.byType(AccountTag), findsNothing);
  });
  testWidgets('El nombre corto se puede cambiar', (t) async {
    await _open(t);
    await openAccount(t, 'tic');
    await t.enterText(find.byType(TextField), ' Aula TIC ');
    await press(t, 'Guardar');
    await side(t, 'Entrada');
    expect(_tag('Aula TIC'), findsOneWidget);
    expect(aside('Aula TIC'), findsOneWidget);
  });
  testWidgets('Cada cuenta enseña su propia agenda', (t) async {
    final (one, two) = await _open(t);
    one.book = const [Person('Eva', 'eva@example.org', 'Libreta')];
    two.book = const [Person('Luis', 'luis@example.org', 'Libreta')];
    await side(t, 'ana');
    await side(t, 'Contactos');
    expect(find.text('Eva'), findsOneWidget);
    expect(find.text('Luis'), findsNothing);
    await side(t, 'tic');
    await side(t, 'Contactos');
    expect(find.text('Eva'), findsNothing);
    await press(t, 'Luis');
    await press(t, 'Escribir');
    expect(find.text('tic@educa.madrid.org'), findsOneWidget);
  });
  testWidgets('No se añade dos veces la misma cuenta', (t) async {
    size(t, 1250);
    await t.pumpWidget(app(Login(open: [_Fake('ana', 1)])));
    await t.enterText(find.byType(TextField).first, 'Ana@educa.madrid.org');
    await t.enterText(find.byType(TextField).last, 'ficticia');
    await t.tap(find.text('Añadir cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Esa cuenta ya está abierta.'), findsOneWidget);
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('La demo añade una segunda cuenta a $width px', (t) async {
      size(t, width);
      await t.pumpWidget(const Buzon());
      await t.pump();
      await t.tap(find.text('Probar con datos ficticios'));
      await t.pumpAndSettle();
      expect(find.byType(AccountTag), findsNothing);
      await side(t, 'Ajustes');
      await press(t, 'Añadir otra cuenta');
      expect(find.text('Reunión de coordinación'), findsOneWidget);
      expect(find.text('Portátiles del carro 2'), findsOneWidget);
      await t.tap(find.text('Portátiles del carro 2'));
      await t.pumpAndSettle();
      expect(_tag('Coordinación'), findsWidgets);
      if (width > 760) return;
      await back(t);
      // Las demás carpetas también las juntan, hasta que se elige una.
      await side(t, 'Enviados');
      expect(find.text('Horario del jueves'), findsOneWidget);
      expect(find.text('Revisión de los portátiles'), findsOneWidget);
      await side(t, 'Papelera');
      expect(find.text('Novedades de enero'), findsOneWidget);
      expect(_tag('Docente'), findsOneWidget);
      await press(t, 'Cambiar de cuenta');
      await tap(t, find.widgetWithText(MenuItemButton, 'Coordinación'));
      expect(find.text('Novedades de enero'), findsNothing);
    });
  }
}
