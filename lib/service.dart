import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'src/rust/api.dart' as rust;
import 'src/rust/frb_generated.dart';
import 'contacts.dart';

class Note {
  final int uid, validity;
  final bool sent;
  bool seen;
  final String subject;
  final DateTime date;
  final List<Person> people, replyTo;
  // Identificadores de la conversación, para que la respuesta no quede suelta.
  final String thread;
  final String? demoBody;
  Note(
    this.uid,
    this.validity,
    this.sent,
    this.seen,
    this.subject,
    this.date,
    this.people, {
    this.replyTo = const [],
    this.thread = '',
    this.demoBody,
  });
  // Quien escribe puede pedir que se le conteste en otra dirección (Reply-To).
  Person? get replyTarget => replyTo.firstOrNull ?? people.firstOrNull;
  bool get repliesElsewhere =>
      replyTo.isNotEmpty &&
      !people.any(
        (p) => p.email.toLowerCase() == replyTo.first.email.toLowerCase(),
      );
  String get title => subject.isEmpty ? '(Sin asunto)' : subject;
  String get sender => people.isEmpty ? 'Sin dirección' : people.first.label;
  String get shortDate {
    final today = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    if (today.year == date.year &&
        today.month == date.month &&
        today.day == date.day) {
      return '${pad(date.hour)}:${pad(date.minute)}';
    }
    return '${pad(date.day)}/${pad(date.month)}';
  }
}

class Account {
  final String user;
  final String _password;
  final bool demo;
  Account(this.user, this._password) : demo = false;
  Account.sample() : user = 'demo', _password = '', demo = true;
  String get email => demo ? 'docente@example.org' : '$user@educa.madrid.org';
  // Orienta, pero no demuestra que un remitente interno sea auténtico.
  bool isExternal(Person p) => p.domain != email.split('@').last;
  static Future<void>? _ready;
  static Future<void> start() => _ready ??= RustLib.init(
    externalLibrary: ExternalLibrary.open(
      Platform.isAndroid
          ? 'libcorreo_core.so'
          : Platform.isWindows
          ? '${File(Platform.resolvedExecutable).parent.path}\\correo_core.dll'
          : '${File(Platform.resolvedExecutable).parent.path}/lib/libcorreo_core.so',
    ),
  );
  Future<List<Note>> list(bool sent) async {
    if (demo) return sent ? outbox : inbox;
    await start();
    final data = jsonDecode(
      await rust.mailbox(user: user, password: _password, sent: sent),
    );
    return [
      for (final m in data['items'])
        Note(
          m['uid'],
          data['validity'],
          sent,
          m['seen'],
          m['subject'],
          DateTime.fromMillisecondsSinceEpoch(m['time'] * 1000),
          [
            for (final a in m['people'])
              Person.from(a, sent ? 'Enviados' : 'Remitente'),
          ],
          replyTo: [for (final a in m['reply_to']) Person.from(a, 'Remitente')],
          thread: m['thread'],
        ),
    ];
  }

  // Leer un mensaje también lo marca como leído en el servidor.
  Future<String> read(Note n) async {
    final text = demo
        ? n.demoBody!
        : await rust.readMessage(
            user: user,
            password: _password,
            sent: n.sent,
            uid: n.uid,
            validity: n.validity,
          );
    _setSeen(n, true);
    return text;
  }

  Future<void> markUnread(Note n) async {
    _setSeen(n, false);
    if (demo) return;
    try {
      await rust.markUnread(
        user: user,
        password: _password,
        uid: n.uid,
        validity: n.validity,
      );
    } catch (_) {
      _setSeen(n, true);
      rethrow;
    }
  }

  // Al actualizar llegan objetos nuevos: se cambian también los de la lista.
  void _setSeen(Note n, bool seen) {
    for (final m in [n, ...inbox, ...outbox]) {
      if (m.sent == n.sent && m.uid == n.uid && m.validity == n.validity) {
        m.seen = seen;
      }
    }
  }

  Future<bool> send(
    String to,
    String subject,
    String body, {
    String thread = '',
  }) async {
    if (!demo) {
      return await rust.sendMessage(
        user: user,
        password: _password,
        to: to,
        subject: subject,
        body: body,
        thread: thread,
      );
    }
    outbox.insert(
      0,
      Note(outbox.length + 1, 1, true, true, subject, DateTime.now(), [
        Person('', to, 'Enviados'),
      ], demoBody: body),
    );
    return true;
  }

  List<Note> outbox = [];
  List<Note> inbox = [];
  void fill() {
    if (!demo) return;
    void example(
      int i,
      String name,
      String alias,
      String subject,
      String body,
      int minutes, {
      bool sent = false,
      String domain = 'example.org',
      String? replyTo,
    }) {
      (sent ? outbox : inbox).add(
        Note(
          i,
          1,
          sent,
          sent || i > 2,
          subject,
          DateTime.now().subtract(Duration(minutes: minutes)),
          [Person(name, '$alias@$domain', sent ? 'Enviados' : 'Remitente')],
          replyTo: [if (replyTo != null) Person('', replyTo, 'Remitente')],
          demoBody: body,
        ),
      );
    }

    example(
      1,
      'Jefatura de estudios',
      'jefatura',
      'Reunión de coordinación',
      'Buenos días,\n\nNos vemos el jueves a las 11:15 en la biblioteca para cerrar el calendario de evaluaciones.\n\nGracias por traer vuestras propuestas.\n\nUn saludo,\nJefatura de estudios',
      12,
    );
    example(
      2,
      'Clara Ríos',
      'clara',
      'Actividades de Matemáticas · 4.º ESO',
      'Hola,\n\n¿Revisamos juntos las actividades de polinomios del próximo viernes?\n\nGracias,\nClara',
      52,
    );
    example(
      3,
      'Biblioteca',
      'biblioteca',
      'Nuevas lecturas para el trimestre',
      'Ya podéis reservar los nuevos ejemplares en el recreo.',
      185,
      replyTo: 'prestamos@example.org',
    );
    example(
      4,
      'Coordinación TIC',
      'tic',
      'Aula de informática disponible',
      'La segunda aula vuelve a estar disponible a partir del lunes.',
      1480,
    );
    example(
      6,
      'Jefatura <jefatura@example.org>',
      'malo',
      'Confirma tu contraseña',
      'Ejemplo de suplantación: el nombre dice ser Jefatura, pero la dirección real es otra.',
      1600,
      domain: 'example.net',
    );
    example(
      5,
      'Secretaría',
      'secretaria',
      'Recogida de material',
      'Tenéis el material preparado en conserjería.',
      2900,
    );
    example(
      3,
      'Marcos Ruiz',
      'marcos',
      'Horario del jueves',
      'Confirmado, gracias.',
      26,
      sent: true,
    );
    example(
      1,
      'Clara Ríos',
      'clara',
      'Propuesta de ejercicios',
      'Te envío la propuesta mañana.',
      65,
      sent: true,
    );
    example(
      2,
      'Jefatura de estudios',
      'jefatura',
      'Calendario de evaluaciones',
      'El jueves me viene bien.',
      150,
      sent: true,
    );
  }
}
