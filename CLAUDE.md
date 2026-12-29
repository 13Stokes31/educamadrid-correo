# Buzón · Guía para Claude Code

Cliente de correo independiente para EducaMadrid. Interfaz en Flutter y motor en Rust, unidos con flutter_rust_bridge 2.12.0. Interfaz y comentarios en español. Código libre con licencia GPL-3.0 y repositorio público: nada personal ni del centro en el código, los documentos ni los commits.

Plataformas, por orden: Linux (Arch con KDE Plasma), Android y Windows. Buzón debe funcionar de forma idéntica en Linux y Android: cada cambio de interfaz o de archivos se comprueba también en el emulador.

Responde siempre en español, de forma concisa y directa. Explica en una o dos frases el porqué de cada cambio, sin dar nada por sabido.

## Documentos

- `docs/REVISION.md`: errores encontrados en la versión 0.1.1, con archivo, línea y forma de reproducirlos.
- `docs/PLAN.md`: fases y condiciones para dar cada una por terminada.
- `docs/DISENO.md`: estilo visual elegido, colores, medidas y comportamiento.
- `README.md`: compilación, recorrido de la demo y límites.

## Decisiones del autor. No cambiarlas sin preguntar

- Flutter para la interfaz y Rust para IMAP, SMTP y el tratamiento de mensajes. Conexión directa del dispositivo al servicio de correo, sin servidor propio.
- La agenda de la web de EducaMadrid es la fuente de los contactos, y solo va de la web a la aplicación. Buzón no crea, edita ni borra fichas. Se descarga la exportación completa de la web, o se abre un VCF, en modo de solo lectura.
- Las sugerencias al redactar mantienen separados «Contactos», «Grupos» y «Enviados recientes», en ese orden. Los grupos son los de la web: se ponen como una sola ficha, con toda su gente dentro. El historial usa Para y CC de hasta 100 mensajes enviados, sin duplicados, sin CCO y sin la propia cuenta. No se guarda como contactos. Se respeta «Solo contactos».
- Eliminar del todo solo se puede en la papelera, y siempre con confirmación. El motor lo rechaza en cualquier otra carpeta.
- El diseño lo dictó el autor y está cerrado (27-12-2026). Está descrito en `docs/DISENO.md`.

## Reglas de trabajo

1. Trabaja en una rama por tarea, nunca directamente en `main`.
2. Para corregir un error, escribe primero una prueba que falle. Después, el arreglo. Un commit por error.
3. Haz solo la tarea pedida. Si ves otro problema, apúntalo en `docs/REVISION.md` y sigue.
4. Antes de añadir una dependencia, di cuál, para qué y qué alternativa hay. Espera respuesta.
5. No edites a mano los archivos generados: `lib/src/rust/` y `rust/src/frb_generated.rs`. Si cambias `rust/src/api.rs`, regenera con `flutter_rust_bridge_codegen generate`.
6. Conserva `pubspec.lock` y `rust/Cargo.lock` en el repositorio.
7. No digas que algo funciona en Android o Windows si solo se ha probado en Linux.

## Seguridad

- No pidas ni uses contraseñas reales, tampoco en variables de entorno o archivos de prueba.
- Las pruebas de red van contra un servidor falso local, nunca contra EducaMadrid.
- No envíes correos reales.
- No escribas en registros ni en errores contraseñas, direcciones ni contenido de mensajes.
- No metas en el repositorio archivos VCF reales ni correos reales. Los datos de ejemplo usan `example.org`.

## Comprobaciones antes de cada commit

```sh
./compilar.sh linux
cargo test --manifest-path rust/Cargo.toml --release --locked
dart tool/bridge_test.dart
flutter analyze
flutter test
```

## Pruebas de la interfaz

`test/pantalla.dart` tiene los pasos comunes (abrir una carpeta, pulsar un botón por su nombre, buscar una tarjeta) y `test/fake_account.dart`, una cuenta sin red. `test/flutter_test_config.dart` carga la letra de verdad y un almacén de contraseñas vacío.

## Mapa del código

- `lib/main.dart`: arranque. Las pantallas: `lib/login.dart` (entrar), `lib/home.dart` (principal: qué se ve y qué hace cada acción), `lib/sidebar.dart` (lateral; en estrecho va en el cajón de `lib/side_drawer.dart`), `lib/mail_card.dart` (tarjetas de la lista y deslizar), `lib/reader.dart` (lectura y conversación), `lib/compose.dart` (redactar), `lib/settings.dart` (ajustes) y `lib/contacts_page.dart` (contactos). `lib/widgets.dart`: botones, menús, avisos y etiquetas que comparten.
- `lib/layers.dart`: cómo entra y sale lo que se abre. Los tiempos están en `Pace`, en `lib/theme.dart`.
- `lib/idle.dart`: tiempo sin usar la aplicación, para cerrar la sesión en equipos compartidos. `lib/tray.dart`: seguir en segundo plano al cerrar la ventana y abrirse sin ella al encender el equipo; en Linux lo hacen `linux/runner/my_application.cc` y `linux/runner/tray.cc`; en Windows, `windows/runner/flutter_window.cpp`, `windows/runner/tray.cpp` y `windows/runner/login.cpp`.
- `lib/notices.dart`: avisos de correo nuevo. En Linux los enseña `my_application.cc`; en Windows, `windows/runner/notices.cpp`; en Android, `Notices.kt`, y `MailJob.kt` mira el correo con Buzón cerrado llamando a `checkMail`, y elimina desde el aviso llamando a `trashMail`.
- `lib/theme.dart`: colores (`Tones`, en claro y en oscuro), letra y formas del diseño. Es el único sitio donde se escriben colores, salvo los de los dibujos de `lib/file_icons.dart`.
- `lib/icons.dart` y `lib/file_icons.dart`: iconos propios, escritos como SVG; los pinta `lib/drawing.dart`.
- `windows/instalador/`: instalador, versión portable y sus pruebas; lo compila GitHub con `.github/workflows/windows.yml`. `windows/portable/`: el programa que lleva dentro la portable. `tool/windows_prueba.dart`: lo que Buzón le pide a Windows, para probarlo allí sin cuenta. `linux/paquete/`: el archivo de Linux que se reparte, que compila GitHub con `.github/workflows/linux.yml`, y la receta de AUR.
- `tool/icono/`: originales del icono y `generar.sh`, que crea los de cada sistema; `bandeja.py` dibuja los de junto al reloj, que están en `linux/bandeja/` y `windows/bandeja/`. No edites los PNG, esos SVG ni el `.ico` a mano. `linux/share/`: icono y acceso del menú, que van dentro de la aplicación.
- `lib/message.dart`: texto de un mensaje, con su formato, enlaces e imágenes. Ninguna imagen de internet se pide sin permiso. `lib/mail_layout.dart`: columnas, medidas y letra como en un navegador.
- `lib/compose.dart` guarda los borradores en el servidor; los borra del todo solo al enviarlos o al sustituirlos por otra versión.
- `lib/outbox.dart`: mensajes sin enviar. Al pulsar **Enviar**, el mensaje queda en la bandeja de salida de la copia local; `lib/home.dart` lo entrega pasados los segundos de deshacer.
- `lib/address_field.dart`: campo de destinatarios y a quién iba un mensaje.
- `lib/attachments.dart`: elegir, enseñar, abrir y guardar adjuntos. En Android lo hace `MainActivity.kt`.
- `lib/service.dart`: cuenta, demo y llamadas al motor.
- `lib/webmail.dart`: sesión en la web del correo, para lo que no dan IMAP ni SMTP.
- `lib/web_contacts.dart`: descarga de la libreta desde la web. `lib/web_signature.dart`: lectura de la firma.
- `lib/web_schedule.dart`: programar envíos en la web, verlos, cambiarlos y cancelarlos. `lib/scheduled.dart`: elegir la hora y cómo se dice.
- `lib/contacts.dart`: lectura del VCF, búsqueda y sugerencias.
- `rust/src/api.rs`: funciones expuestas a Dart.
- `rust/src/engine.rs`: motor de una cuenta: sesión abierta, sincronización, descarga de fondo de lo más antiguo, bandeja de salida, preguntar por el correo nuevo y límite de entradas al servidor. La interfaz lee siempre de la copia local, nunca de la red.
- `rust/src/store.rs`: copia local cifrada. Si cambian las tablas, sube `VERSION`: la copia se vuelve a descargar.
- `rust/src/server.rs`: conexión cifrada con el servidor. `rust/src/mail.rs`: lectura e interpretación de mensajes y envío.
- `rust/src/fake.rs`: servidor falso para las pruebas, con el certificado de `rust/pruebas/`. `rust/examples/servidor_falso.rs`: el mismo, para usarlo desde Dart o el emulador.
