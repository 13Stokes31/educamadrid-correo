import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'login.dart';
import 'service.dart';
import 'theme.dart';
import 'tray.dart';

void main() => runApp(const Buzon());

class Buzon extends StatelessWidget {
  const Buzon({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (_, mode, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Buzón',
      // Los textos que pone Flutter, como el menú de copiar y pegar, siempre en español.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('es')],
      theme: buzonTheme(Brightness.light),
      darkTheme: buzonTheme(Brightness.dark),
      themeMode: mode,
      themeAnimationStyle: Pace.mode,
      home: const Start(),
    ),
  );
}

// Con cuentas guardadas se entra directamente; si no, se pide una.
class Start extends StatefulWidget {
  const Start({super.key});
  @override
  State<Start> createState() => _Start();
}

class _Start extends State<Start> {
  late final saved = start();

  @override
  void initState() {
    super.initState();
    saved
        .then(
          (accounts) => stayHidden(ready: accounts.isNotEmpty),
          onError: (_) => stayHidden(ready: false),
        )
        .ignore();
  }

  Future<List<Account>> start() async {
    // Lo claro u oscuro se lee antes de pintar nada, para que no cambie nada más entrar.
    try {
      final name = await const FlutterSecureStorage().read(key: modeKey);
      themeMode.value = ThemeMode.values.asNameMap()[name] ?? themeMode.value;
    } catch (_) {
      // Sin el almacén seguro, como el sistema.
    }
    return Account.saved();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: saved,
    builder: (_, snap) => switch (snap) {
      AsyncSnapshot(hasError: true) => const Login(
        notice: 'No se pudo consultar el almacén seguro del sistema. Escribe tu contraseña.',
      ),
      AsyncSnapshot(data: []) => const Login(),
      AsyncSnapshot(data: final accounts?) => Home(accounts),
      _ => const Scaffold(),
    },
  );
}
