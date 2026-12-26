import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'login.dart';
import 'service.dart';
import 'theme.dart';

void main() => runApp(const Buzon());

class Buzon extends StatelessWidget {
  const Buzon({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Buzón',
    theme: airmail(Brightness.light),
    darkTheme: airmail(Brightness.dark),
    home: const Start(),
  );
}

// Con cuentas guardadas se entra directamente; si no, se pide una.
class Start extends StatefulWidget {
  const Start({super.key});
  @override
  State<Start> createState() => _Start();
}

class _Start extends State<Start> {
  final saved = Account.saved();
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
