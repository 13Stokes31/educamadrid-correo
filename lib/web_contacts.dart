import 'dart:convert';

import 'contacts.dart';
import 'webmail.dart';

// La libreta de la web. EducaMadrid no ofrece otra forma de leerla: se pide la misma
// exportación que da «Contactos → Exportar». No se cambia nada en la web.
Future<List<Person>> downloadBook(String user, String password, {Uri? web}) =>
    WebSession.run(user, password, web: web, (session) async {
      await session.page('contactos', {'_task': 'addressbook'});
      final book = await session.ask('descarga', {
        '_task': 'addressbook',
        '_action': 'export',
        '_source': '0',
        '_token': session.key,
      });
      final text = book.text.trimLeft();
      if (book.code != 200 ||
          !(text.isEmpty || text.startsWith('BEGIN:VCARD'))) {
        throw const FormatException();
      }
      // Una libreta vacía, o sin ningún correo, también es una respuesta buena.
      return text.contains('EMAIL') ? parseBook(utf8.encode(text)) : const [];
    });
