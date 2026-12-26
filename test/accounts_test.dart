import 'package:flutter_test/flutter_test.dart';
import 'package:buzon/contacts.dart';
import 'package:buzon/home.dart';
import 'package:buzon/login.dart';
import 'package:buzon/main.dart';
import 'package:buzon/widgets.dart';
import 'package:buzon/service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_account.dart';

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
  void sent(Draft d) => log.add('enviar a ${d.to.join(', ')}');
}

void _size(WidgetTester t, double width) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 810);
  addTearDown(t.view.reset);
}

Future<(_Fake, _Fake)> _open(WidgetTester t, {double width = 1250}) async {
  _size(t, width);
  final one = _Fake('ana', 30), two = _Fake('tic', 5);
  await one.refresh(inboxFolder);
  await two.refresh(inboxFolder);
  await t.pumpWidget(MaterialApp(home: Home([one, two])));
  await t.pumpAndSettle();
  return (one, two);
}

Finder _tile(String label) => find.widgetWithText(ListTile, label);
Finder _tag(String label) => find.widgetWithText(AccountTag, label);
double _top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('Todas las entradas van juntas, por fecha y con su cuenta', (
    t,
  ) async {
    await _open(t);
    expect(find.text('Todas las entradas'), findsNWidgets(2));
    expect(_top(t, 'Entrada de tic'), lessThan(_top(t, 'Entrada de ana')));
    expect(_tag('ana'), findsOneWidget);
    expect(_tag('tic'), findsOneWidget);
  });
  testWidgets('Dos mensajes con el mismo número no se confunden', (t) async {
    final (one, two) = await _open(t);
    await t.tap(find.text('Entrada de tic'));
    await t.pumpAndSettle();
    bool picked(String subject) =>
        t.widget<ListTile>(_tile(subject).first).selected;
    expect(picked('Entrada de tic'), isTrue);
    expect(picked('Entrada de ana'), isFalse);
    expect(two.notes(inboxFolder).single.seen, isTrue);
    expect(one.notes(inboxFolder).single.seen, isFalse);
    await t.tap(find.text('Mover a la papelera'));
    await t.pumpAndSettle();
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
    await t.tap(find.text('Responder'));
    await t.pumpAndSettle();
    expect(find.text('tic@educa.madrid.org'), findsOneWidget);
    await t.enterText(find.byType(EditableText).last, 'Vale');
    await t.tap(find.text('Enviar'));
    await t.pumpAndSettle();
    // Hasta que pasa el tiempo de deshacer no sale. Dice desde qué cuenta y a quién.
    expect(
      find.text('tic · Enviando a para-tic@educa.madrid.org…'),
      findsOneWidget,
    );
    expect(two.log, ['leer']);
    await t.pump(Account.hold);
    await t.pumpAndSettle();
    expect(two.log, ['leer', 'enviar a para-tic@educa.madrid.org']);
    expect(one.log, isEmpty);
  });
  testWidgets('Al cambiar «De» cambian el envío y las sugerencias', (t) async {
    final (one, two) = await _open(t);
    await t.tap(find.text('Redactar'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).first, 'para');
    await t.pumpAndSettle();
    expect(find.text('para-ana@educa.madrid.org'), findsOneWidget);
    expect(find.text('para-tic@educa.madrid.org'), findsNothing);
    await t.tap(find.text('ana@educa.madrid.org'));
    await t.pumpAndSettle();
    await t.tap(find.text('tic@educa.madrid.org').last);
    await t.pumpAndSettle();
    // Al volver al campo, las sugerencias son ya de la otra cuenta.
    await t.tap(find.text('para'));
    await t.pumpAndSettle();
    expect(find.text('para-ana@educa.madrid.org'), findsNothing);
    await t.tap(find.text('para-tic@educa.madrid.org'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).at(1), 'Asunto');
    await t.enterText(find.byType(EditableText).last, 'Texto');
    await t.tap(find.text('Enviar'));
    await t.pumpAndSettle();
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
    await t.tap(find.byTooltip('Actualizar'));
    await t.pumpAndSettle();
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
  testWidgets('El lateral pliega cada cuenta y abre sus carpetas', (t) async {
    await _open(t);
    // La primera se ve desplegada; la segunda, no.
    expect(_tile('Papelera'), findsOneWidget);
    await t.tap(_tile('ana').first);
    await t.pumpAndSettle();
    expect(_tile('Papelera'), findsNothing);
    await t.tap(_tile('tic').first);
    await t.pumpAndSettle();
    await t.tap(_tile('Papelera'));
    await t.pumpAndSettle();
    expect(find.text('Papelera de tic'), findsOneWidget);
    expect(find.text('Papelera de ana'), findsNothing);
  });
  testWidgets('Cerrar una sesión deja la otra como si fuera la única', (
    t,
  ) async {
    await _open(t);
    await t.tap(find.byTooltip('Cuentas'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('tic@educa.madrid.org'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cerrar sesión'));
    await t.pumpAndSettle();
    expect(find.text('Entrada de tic'), findsNothing);
    expect(find.text('Entrada de ana'), findsOneWidget);
    expect(find.text('Todas las entradas'), findsNothing);
    expect(find.byType(AccountTag), findsNothing);
    expect(find.byTooltip('Cuenta'), findsOneWidget);
  });
  testWidgets('El nombre corto se puede cambiar', (t) async {
    await _open(t);
    await t.tap(find.byTooltip('Cuentas'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('tic@educa.madrid.org'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), ' Aula TIC ');
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(_tag('Aula TIC'), findsOneWidget);
    expect(_tile('Aula TIC'), findsWidgets);
  });
  testWidgets('Cada cuenta enseña su propia agenda', (t) async {
    final (one, two) = await _open(t);
    one.book = const [Person('Eva', 'eva@example.org', 'Libreta')];
    two.book = const [Person('Luis', 'luis@example.org', 'Libreta')];
    await t.tap(_tile('Contactos'));
    await t.pumpAndSettle();
    expect(find.text('Eva'), findsOneWidget);
    expect(find.text('Luis'), findsNothing);
    await t.tap(find.widgetWithText(ChoiceChip, 'tic'));
    await t.pumpAndSettle();
    expect(find.text('Eva'), findsNothing);
    await t.tap(find.text('Luis'));
    await t.pumpAndSettle();
    expect(find.text('tic@educa.madrid.org'), findsOneWidget);
  });
  testWidgets('No se añade dos veces la misma cuenta', (t) async {
    _size(t, 1250);
    await t.pumpWidget(MaterialApp(home: Login(open: [_Fake('ana', 1)])));
    await t.enterText(find.byType(TextField).first, 'Ana@educa.madrid.org');
    await t.enterText(find.byType(TextField).last, 'ficticia');
    await t.tap(find.text('Añadir cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Esa cuenta ya está abierta.'), findsOneWidget);
  });
  for (final width in [390.0, 1250.0]) {
    testWidgets('La demo añade una segunda cuenta a $width px', (t) async {
      _size(t, width);
      await t.pumpWidget(const Buzon());
      await t.pump();
      await t.tap(find.text('Probar con datos ficticios'));
      await t.pumpAndSettle();
      expect(find.byType(AccountTag), findsNothing);
      await t.tap(find.byTooltip('Cuenta'));
      await t.pumpAndSettle();
      await t.tap(find.text('Añadir cuenta'));
      await t.pumpAndSettle();
      expect(find.text('Reunión de coordinación'), findsOneWidget);
      expect(find.text('Portátiles del carro 2'), findsOneWidget);
      await t.tap(find.text('Portátiles del carro 2'));
      await t.pumpAndSettle();
      expect(_tag('Coordinación'), findsWidgets);
      if (width > 760) return;
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      // En el móvil, Enviados también las junta y Carpetas las separa.
      await t.tap(find.text('Enviados'));
      await t.pumpAndSettle();
      expect(find.text('Horario del jueves'), findsOneWidget);
      expect(find.text('Revisión de los portátiles'), findsOneWidget);
      await t.tap(find.text('Carpetas'));
      await t.pumpAndSettle();
      await t.tap(find.text('Papelera').first);
      await t.pumpAndSettle();
      expect(find.text('Novedades de enero'), findsOneWidget);
      expect(_tag('Docente'), findsOneWidget);
    });
  }
}
