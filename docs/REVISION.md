# Revisión de Buzón 0.1.1

Fecha: 25 de diciembre de 2026.

## Alcance

- Leído: todo el código propio de Dart y Rust, la compilación y las dependencias.
- Ejecutado: las 3 pruebas de Rust originales, que pasan, y las 5 nuevas de `docs/pruebas_revision.rs`, que fallan.
- Sin ejecutar: Flutter, Android, Windows y cualquier conexión con EducaMadrid.

Cada hallazgo indica su base:

- **Reproducido**: comprobado ejecutando código.
- **Leído**: se deduce del código. Hay que confirmarlo con una prueba antes de corregirlo.

## Errores que hay que corregir primero

### E1. Se pierde el borrador al volver atrás

- **Estado:** corregido. Prueba: `test/compose_test.dart`.
- **Dónde:** `lib/main.dart:893`, `canPop: !sending`.
- **Base:** leído.
- **Qué pasa:** al redactar, Atrás cierra la pantalla y descarta el texto sin preguntar.
- **Prueba:** de interfaz. Abrir la demo, pulsar Redactar, escribir en el cuerpo y volver atrás. Debe aparecer un aviso y conservarse el texto si se cancela.
- **Arreglo mínimo:** impedir la salida si hay texto y ofrecer «Seguir escribiendo» o «Descartar». Los borradores guardados llegan en la fase 4.

### E2. Muestra un texto que no es el mensaje

- **Estado:** corregido. Pruebas en `rust/src/mail.rs`.
- **Dónde:** `rust/src/mail.rs:149`, función `plain`.
- **Base:** reproducido. Pruebas `txt_incrustado_no_es_el_cuerpo`, `alternativa_vacia_no_se_muestra_en_blanco` y `se_leen_todas_las_partes_de_texto`.
- **Qué pasa:** se queda con la primera parte `text/plain` que encuentra. Tiene tres consecuencias:
  - Un `.txt` incrustado sustituye al cuerpo HTML.
  - Una versión de texto vacía se enseña en blanco.
  - Si hay varias partes de texto, solo se ve la primera.
- **Arreglo:** interpretar `multipart/alternative`, `mixed` y `related` según su significado. Una parte con nombre de archivo es un adjunto, aunque esté marcada como `inline`.

### E3. No abre mensajes que solo tienen HTML

- **Estado:** corregido. Se muestra con formato y, si no se puede, como texto con `html2text`. Pruebas en `rust/src/mail.rs` y `test/message_test.dart`.
- **Dónde:** `rust/src/mail.rs:149` y el error que devuelve `read`.
- **Base:** reproducido. La prueba original `no_html` fija este comportamiento.
- **Qué pasa:** pide abrir el mensaje en la web.
- **Arreglo por pasos:** primero, convertir el HTML a texto legible en Rust. Después, mostrarlo con formato (PLAN, fase 1).
- **Condición:** nunca ejecutar scripts ni cargar imágenes remotas sin permiso.

### E4. Facilita la suplantación de remitentes

- **Estado:** corregido. Prueba: `test/sender_test.dart`. «Externo» compara con el dominio de la propia cuenta, así que `madrid.org` también es externo.

- **Dónde:** `lib/service.dart:28`, `sender`, que usa solo el nombre.
- **Base:** reproducido en Rust: la dirección falsa llega intacta dentro del nombre. La lista se ha comprobado leyendo.
- **Ejemplo:** `"Jefatura <jefatura@educa.madrid.org>" <malo@example.net>` aparece en la lista como si fuera Jefatura.
- **Arreglo:** si el nombre contiene una dirección distinta de la real, mostrar la real. Añadir la etiqueta «Externo» cuando el dominio no sea `educa.madrid.org`.
- **Límite:** la etiqueta ayuda, pero no demuestra que un remitente interno sea auténtico.

### E5. «Responder» puede dirigirse a otra persona

- **Estado:** corregido. Pruebas: `test/reply_test.dart` y `rust/src/mail.rs`. Si `Reply-To` trae varias direcciones se usa la primera, porque la aplicación solo admite un destinatario.

- **Dónde:** `lib/main.dart:595`. Las cabeceras pedidas están en `rust/src/mail.rs:126`.
- **Base:** reproducido en Rust con la prueba `reply_to_llega_a_la_interfaz`. El botón se ha comprobado leyendo.
- **Arreglo:** pedir `REPLY-TO` y usarlo al responder. Si difiere del remitente, avisarlo en pantalla.

### E6. Envía sin `Message-ID` ni cabeceras de hilo

- **Estado:** corregido. Pruebas: `rust/src/mail.rs` y `test/reply_test.dart`. Falta comprobar con el servicio real que EducaMadrid respeta el identificador.

- **Dónde:** `rust/src/mail.rs:215`.
- **Base:** reproducido con el mismo código de construcción. El mensaje generado lleva `Date`, pero no `Message-ID`.
- **Qué pasa:** complica los hilos y puede perjudicar la entrega. Si el servidor añade el identificador, la copia de Enviados no coincidirá con el mensaje enviado.
- **Arreglo:** separar la construcción del mensaje en una función que se pueda probar. Añadir `Message-ID` con dominio `educa.madrid.org` y, al responder, `In-Reply-To` y `References`.

### E7. Nada pasa a leído

- **Estado:** corregido. Pruebas: `test/read_state_test.dart` y, con un servidor falso local, `rust/src/mail.rs`. Un mensaje que no se ha podido mostrar sigue sin leer.

- **Dónde:** `rust/src/mail.rs:117`, `168` y `183`. Se abre la carpeta con `EXAMINE` y se lee con `BODY.PEEK`.
- **Base:** leído. El README lo describe como algo intencionado.
- **Qué pasa:** los puntos de no leído no desaparecen nunca.
- **Arreglo:** marcar como leído al abrir y ofrecer «Marcar como no leído».

### E8. Un corte de red parece una contraseña incorrecta

- **Estado:** corregido. Pruebas con un servidor falso local en `rust/src/mail.rs`. Si la red falla mientras se entrega el mensaje, se sigue avisando de que puede haber llegado.

- **Dónde:** `rust/src/mail.rs:57`.
- **Base:** leído. Cualquier error durante `login` devuelve el mismo texto.
- **Arreglo:** distinguir rechazo del servidor, tiempo agotado y conexión cortada. Hacer lo mismo en el envío (`mail.rs:228`): un fallo anterior a la entrega del mensaje sí permite reintentar.

## Fallos menores

| Id | Dónde | Problema | Base |
|---|---|---|---|
| M1 | `mail.rs:107` | Un correo sin fecha válida aparece como de 1970 | Reproducido |
| M2 | `service.dart:29` | La fecha corta no muestra el año | Leído |
| M3 | `main.dart:29` | Falta la localización: los textos propios de Flutter saldrán en inglés. Corregido el 27-12-2026 con las traducciones que ya trae `material_ui`, sin añadir dependencias | Leído |
| M4 | `main.dart:524` | La hora tiene un contraste de 4,37 sobre blanco y 3,95 en la fila seleccionada. El mínimo recomendado es 4,5 | Calculado |
| M5 | `main.dart:187` | El rojo de error tiene un contraste de 3,68 | Calculado |
| M6 | `main.dart` | Solo hay tema claro y los colores están escritos en cada pantalla | Leído |
| M7 | `contacts.dart` | Un VCF que no sea UTF-8 muestra un error técnico en inglés | Leído |
| M8 | `contacts.dart:14` | La búsqueda encuentra trozos en mitad de palabra y no ordena por parecido | Leído |
| M9 | `contacts.dart` | Corregido el 26-12-2026: se leen los grupos de la agenda | Leído |
| M10 | `mail.rs`, `html_text` | Un HTML malicioso con decenas de miles de etiquetas anidadas tarda mucho en convertirse (20 000, unos 4 s; 50 000, unos 23 s). La interfaz sigue respondiendo, pero ese mensaje no se abre. Corregido el 26-12-2026 con un límite de anidamiento | Reproducido |
| M11 | `message.dart` | No se aplican los estilos de `<style>`. Los usan 11 de los 62 mensajes con formato medidos en la cuenta del autor, y 10 llevan marcas de Outlook | Medido |
| M12 | `mail_layout.dart` | En pantallas estrechas, una tabla con ancho en tanto por ciento no crece aunque no quepa: hay que desplazarla con el dedo | Visto en un mensaje de 35 |
| M13 | `compose.dart` | Al cerrar la ventana en un equipo compartido, al elegir «Salir» en el icono o al acabarse el tiempo sin uso se perdía el mensaje a medias, sin preguntar. Corregido el 26-12-2026: se guarda en Borradores (`test/drafts_test.dart`) | Leído |
| M14 | `compose.dart` | Una respuesta que se guarda como borrador, se vuelve a abrir y se **programa** no queda en su conversación: la web necesita el número del mensaje original, que el borrador no guarda. Al enviarla sin programar, sí queda | Leído |
| M15 | `home.dart` | Un borrador descartado se puede leer en la papelera, pero no seguir escribiéndolo desde ahí. Solo en la web | Leído |
| M16 | `mail.rs`, `reach_smtp` | Si el primer dato tardaba más de unas décimas de segundo, el servidor de EducaMadrid saludaba sin cifrar y el envío fallaba con «no se pudo conectar». Pasaba siempre en el emulador y puede pasar en un móvil con mala cobertura. Corregido el 26-12-2026: entonces se cifra con STARTTLS (`se_envia_aunque_el_servidor_salude_sin_cifrar`) | Reproducido |
| M17 | `attachments.dart`, `maxAttachments` | El servidor anuncia un máximo de 15 MB por mensaje ya codificado, unos 11 MB de adjuntos, pero Buzón deja elegir hasta 25 MB. El envío se rechaza con un aviso, sin perder el mensaje. Corregido el 26-12-2026: el tope es de 10 MB | Leído |
| M18 | `AndroidManifest.xml:17` | Si Android cambia sus recursos con Buzón abierto (se vio en el emulador al cambiar la barra de navegación), recrea la pantalla: se vuelve a empezar, y sin sesión mantenida hay que entrar otra vez. De un mensaje a medias se puede perder lo escrito desde el último guardado | Reproducido |
| M19 | `linux/runner/CMakeLists.txt` | En Linux, Buzón se cerraba solo si el almacén de contraseñas daba un error: sin KWallet ni GNOME Keyring no llegaba a abrirse. La biblioteca de Flutter 3.50.3 deja a la vista parte de su manejo de excepciones de C++ y estropeaba el de los complementos. Corregido el 27-12-2026: la del sistema se enlaza antes. Lo comprueba `linux/paquete/probar.sh`, que abre la demo sin almacén | Reproducido |
| M20 | `message.dart`, `launchLink` | En Windows no se abre ningún enlace: se llama a `xdg-open`, que allí no existe, y sale «No se ha podido abrir el enlace». Se puede copiar la dirección desde la pregunta. Corregido el 28-12-2026: lo abre Windows, y solo si es una dirección web. Comprobado en la máquina de GitHub con `windows/instalador/probar-sistema.ps1` | Leído |
| M21 | `compilar.sh`, `build.gradle.kts` | El APK solo lleva Buzón para móviles ARM de 64 bits, pero incluye una biblioteca de un complemento (`libdartjni.so`) para otros procesadores. Por eso Android lo deja instalar en ellos y se cierra al abrirlo. Visto en el emulador x86-64 el 28-12-2026; en móviles ARM de 32 bits debería pasar lo mismo. Corregido el 29-12-2026: el APK solo lleva `arm64-v8a`, y Android avisa de que no es compatible. |

## Arquitectura

### A1. El motor no guarda estado

- **Estado:** corregido. Una sola sesión por cuenta, que también pregunta por el correo nuevo (`rust/src/engine.rs`).

`list`, `read` y `send` abren cada uno su conexión (`mail.rs:35`). Al entrar se hacen dos sesiones completas, una para Entrada y otra para Enviados. Abrir un mensaje exige otra, y reabrirlo la repite.

### A2. Se descarga el mensaje completo

- **Estado:** pendiente. Desde la fase 3 se descarga una sola vez y se guarda en la copia local.

`mail.rs:183` pide todo el mensaje, hasta 8 MiB, aunque solo se muestre el texto. Hay que pedir antes la estructura (`BODYSTRUCTURE`) y bajar solo la parte necesaria.

### A3. No hay copia local

- **Estado:** corregido (`rust/src/store.rs`). Guarda los 200 mensajes más recientes de cada carpeta que se abre, y el contenido de los que se leen, hasta 200 MiB por cuenta. Para buscar en todo el correo (fase 4) habrá que preguntar al servidor o ampliar ese límite.

Sin ella no son posibles la lectura sin conexión, la búsqueda completa, las notificaciones fiables ni una bandeja de salida.

### A4. JSON entre Rust y Dart

- **Estado:** corregido.

`service.dart:61` interpreta texto sin tipos. El puente permite devolver estructuras propias, que evitan errores de nombre o de tipo.

### A5. No se puede probar la red

- **Estado:** corregido (`rust/src/server.rs` y el servidor falso, `rust/src/fake.rs`).

El servidor está fijo en `mail.rs:15` y `mail.rs:222`. Hay que recibir servidor, puertos y certificados como configuración para probar contra un servidor falso.

### A6. Casi toda la interfaz en un archivo

- **Estado:** corregido.

`lib/main.dart` tiene 987 líneas y mezcla pantallas, estado y almacenamiento.

### A7. Dependencias

- `imap` 2.4.1 usa `imap-proto` 0.10.2, que futuras versiones de Rust rechazarán.
- Por esa vía llega `lexical-core` 0.7.6, con el aviso RUSTSEC-2023-0086, corregido en la 1.0.0.
- No encontré otras versiones instaladas afectadas por avisos con corrección publicada. `cargo audit` (25-12-2026) lo confirma: solo avisa de `lexical-core` y de que `chrono` ya no tiene mantenimiento.
- Alternativa que hay que evaluar: `async-imap`. En la fase 3 se conservó `imap`: hace todo lo que necesita el motor, y cambiarla no arreglaba ningún fallo visible.

## Seguridad en el centro

- **Equipos compartidos.** En ordenadores con sesión congelada, los datos locales desaparecen al reiniciar. Y mientras tanto no deben quedar al alcance de otra persona. Corregido el 26-12-2026: si el equipo no se marca como propio no se guarda nada, y la sesión se cierra con la ventana o tras 5 minutos sin uso. En Linux, el administrador puede impedir que se marque como propio.
- **Equipo privado.** La copia local va cifrada, con la clave en el almacén del sistema (hecho en la fase 3).
- **Doble factor.** La ayuda oficial de clientes de correo no lo menciona. Está sin comprobar.
- **Normas.** La misma ayuda indica que el acceso con clientes está cortado desde fuera de España y que no se permiten clientes de terceros con transferencias internacionales de datos. Conviene pedir confirmación antes de repartir la aplicación.

Fuente: <https://ayuda.educa.madrid.org/books/correo/page/clientes-de-correo>

## Lo que está bien y hay que conservar

- TLS con verificación de certificados.
- Errores sin credenciales.
- Validación del usuario y rechazo de saltos de línea en asunto y contraseña.
- Comprobación de `UIDVALIDITY`.
- Distinción entre «enviado» y «copia guardada», para no repetir envíos.
- `allowBackup="false"` en Android.
- Demo sin red.
