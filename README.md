# Buzón · 1.2.0

Cliente de correo libre para EducaMadrid, en Linux, Android y Windows. Junta varias cuentas, trae los contactos y los grupos de la web, programa envíos, avisa del correo nuevo y busca al instante, porque guarda una copia cifrada en el equipo.

**No es una aplicación oficial de EducaMadrid ni de la Comunidad de Madrid.** Se conecta directamente al servicio de correo: no hay ningún servidor intermedio, y ni la contraseña ni los mensajes pasan por nadie más. Antes de usarlo con el correo del centro, comprueba que sus normas lo permiten.

| Claro | Oscuro |
|---|---|
| ![Lista y lectura en modo claro](docs/diseno/ordenador-claro.png) | ![Lista y lectura en modo oscuro](docs/diseno/ordenador-oscuro.png) |

## Instalar

| Sistema | Versión 1.2.0 |
|---|---|
| Windows, instalable | [buzon-1.2.0-windows-instalador.exe](https://github.com/13Stokes31/educamadrid-correo/releases/download/v1.2.0/buzon-1.2.0-windows-instalador.exe) |
| Windows, portable | [buzon-1.2.0-windows-portable.exe](https://github.com/13Stokes31/educamadrid-correo/releases/download/v1.2.0/buzon-1.2.0-windows-portable.exe) |
| Android | [buzon-1.2.0.apk](https://github.com/13Stokes31/educamadrid-correo/releases/download/v1.2.0/buzon-1.2.0.apk) |
| Arch Linux y derivados, desde AUR | [educamadrid-correo-bin](https://aur.archlinux.org/packages/educamadrid-correo-bin) |
| Otro Linux, a mano | [buzon-1.2.0-linux-x86_64.tar.gz](https://github.com/13Stokes31/educamadrid-correo/releases/download/v1.2.0/buzon-1.2.0-linux-x86_64.tar.gz) |

Todas las versiones y sus cambios están en [la página de descargas](https://github.com/13Stokes31/educamadrid-correo/releases).

### Windows 10 y 11, de 64 bits

- **Instalable:** abre el archivo y sigue los pasos. Se instala solo para tu usuario, no pide administrador y queda en el menú Inicio. Para quitarlo, usa **Aplicaciones instaladas** en la configuración de Windows.
- **Portable:** no se instala. Es un único archivo que se abre desde donde esté, también desde un USB. La primera vez deja lo que necesita en `%LOCALAPPDATA%\Buzon portable`; para quitarla, borra esa carpeta y el archivo.

Windows puede avisar de que no conoce la aplicación, porque no está firmada: pulsa **Más información** y **Ejecutar de todas formas**. Si el equipo tiene bloqueados los programas, puede que no deje abrir ninguna de las dos. Buzón no se actualiza solo en Windows: descarga la versión nueva y ábrela. Aún no se ha probado con una cuenta real.

### Android 7 o posterior, ARM de 64 bits

Sirve en casi todos los móviles actuales. Abre el `.apk` en el móvil; si Android lo pide, permite instalar aplicaciones desde el navegador o el gestor de archivos. Para actualizar, instala el nuevo encima, sin desinstalar: así no se pierden las cuentas.

### Arch Linux y derivados, desde AUR

```sh
paru -S educamadrid-correo-bin
```

Vale cualquier otro ayudante de AUR, como `yay`. Queda en el menú de aplicaciones y como `buzon` en el terminal, y se actualiza con el resto del sistema.

### Otro Linux x86-64, a mano

```sh
tar -xzf buzon-1.2.0-linux-x86_64.tar.gz
cd buzon-1.2.0-linux-x86_64
./buzon
```

No separes `lib` y `data` del programa. Hacen falta GTK 3, libsecret, `xdg-utils` (para abrir enlaces y adjuntos) y glibc 2.34 o posterior, como en Ubuntu 22.04 o Debian 12. Para actualizar, descarga la versión nueva; las cuentas se conservan.

## Primer recorrido

1. Pulsa **Probar con datos ficticios**. Este modo funciona sin red y nunca envía mensajes.
   En la lista hay un ejemplo de suplantación: se muestra la dirección real y la etiqueta «Externo», que aparece cuando el remitente no es del dominio de tu cuenta. La etiqueta orienta, pero no garantiza que un remitente interno sea auténtico.
2. En **Contactos**, busca «Mar». María García figura en la agenda. Marcos Ruiz solo está en el historial y no aparece aquí.
3. Pulsa **Redactar** y escribe «Mar» en **Para**. Verás primero a María en **Contactos** y después a Marcos en **Enviados recientes**. Selecciona a Marcos, completa el asunto y el texto y pulsa **Simular el envío**, el botón redondo. Después, vuelve a Contactos para comprobar que la libreta sigue igual.
4. En **Ajustes**, el engranaje de abajo del lateral, busca el autocompletado, elige **Solo contactos** y vuelve a redactar. Al teclear «Mar» solo aparecerá María. Se puede escribir cualquier dirección válida a mano, aunque no esté en la agenda.

## La pantalla

En el ordenador hay tres columnas: las carpetas, los correos de la elegida y el que se lee o se escribe. En el móvil es lo mismo, una detrás de otra, y las carpetas salen con el botón de arriba a la izquierda. En el ordenador ese botón las oculta.

- **Lateral:** las cuentas, si hay más de una; **Entrada**, **Sin leer** y **Marcados**; las demás carpetas; y abajo el espacio ocupado y libre del buzón, **Ajustes**, **Contactos** y la luna, que elige entre claro, oscuro o como el sistema. **Sin leer** y **Marcados** reúnen los de todas las carpetas, salvo correo no deseado y papelera.
- **Lista:** una tarjeta por correo, agrupadas por día. La barra azul de la izquierda es que está sin leer; a la derecha salen el clip, la flecha de respondido y la bandera. La lupa abre el buscador.
- **Lectura:** los mensajes anteriores de la conversación van plegados encima. Buzón los reúne por los identificadores del correo, no por el asunto. Los adjuntos quedan abajo, siempre a la vista, y **Guardar todo** los guarda juntos; en el móvil, en Descargas.
- **Botón derecho** sobre un correo: todo lo que se puede hacer con él, sin abrirlo. En el móvil, mantén pulsado y usa los tres puntos.
- Con el modo oscuro, un correo que trae sus propios colores se deja sobre papel blanco, para que se lea bien.

## Contactos de solo lectura

Los contactos se traen solos al iniciar sesión. Buzón entra en [Correo web](https://correoweb.educa.madrid.org/) con tu usuario y contraseña, descarga la misma libreta que da **Contactos → Exportar** y cierra la sesión. Con varias cuentas los trae de una sola y sirven para todas, porque en el centro la libreta es la misma; si esa falla, prueba con la siguiente.

- **Solo va de la web a Buzón.** No se crean, editan ni borran fichas: para cambiarlas, usa la web. Lo que borres allí desaparece aquí en la siguiente sincronización.
- **Se repite sola una vez al día** desde la última vez. En un equipo compartido no se guarda, así que se trae en cada inicio de sesión. Si falla, conserva la libreta anterior y lo intenta al cabo de una hora. Si la web rechaza la contraseña, avisa y no insiste.
- Para no esperar, pulsa **Sincronizar con la web** en **Contactos**.
- **La copia se guarda en el almacén seguro solo si la cuenta está recordada** en el equipo, y se borra al cerrar la sesión.
- EducaMadrid no ofrece una forma oficial de leer la libreta desde otro programa. Si cambia la web, puede dejar de funcionar. Para ese caso sigue estando **Abrir un VCF**, con el archivo exportado a mano. La app no puede verificar el origen de ese archivo.

Se leen nombres y direcciones de vCard de texto UTF-8 de hasta 5 MiB, varias direcciones por ficha y líneas plegadas. No se importan fotos ni campos codificados en base64 o quoted-printable.

**Nombres.** Si alguien está en la libreta y su mensaje no trae nombre, se ve el de la libreta, en la lista, al leer y en los avisos. Al redactar, de tus contactos se ve el nombre, con la dirección al poner el ratón encima o tocar la ficha; de los demás se ven las dos cosas. Lo que envías lleva también tu nombre, si tu dirección está en la libreta.

**Grupos.** Se traen con los contactos. Al escribir «ESO1B» en Para, CC o CCO sale el grupo con su número de direcciones y, al pulsarlo, se pone como una sola ficha: «ESO1B · 19». Púlsala para ver quién hay dentro y quitar a quien no quieras: el grupo sigue con los demás y dice «18 de 19». Su aspa los quita a todos. Quien esté en dos grupos recibe un solo mensaje, y al quitarlo de uno se quita de los dos. El mensaje solo lleva las direcciones: al deshacer un envío el grupo sigue siéndolo, pero un borrador abierto otro día, en la web o en otro aparato las enseña sueltas. Da igual escribirlo con espacios, puntos o minúsculas. En **Contactos** también se busca por grupo.

## Varias cuentas

En **Ajustes**, pulsa **Añadir otra cuenta**. Todas tienen que ser de EducaMadrid. En la demo se añade una segunda cuenta ficticia.

- Con **Todas** elegida, en el lateral, cada carpeta junta los mensajes de todas las cuentas, y cada uno lleva el nombre de la suya. Al elegir una cuenta se ve solo lo suyo. En el móvil se cambia también con el botón de arriba a la derecha.
- Se responde desde la cuenta que recibió el mensaje. Al redactar, la cuenta se elige en **De**, y las sugerencias son solo de esa cuenta.
- La agenda de **Contactos** se trae de una cuenta y sirve para todas. Las sugerencias de Enviados recientes son de cada una.
- En **Ajustes**, al pulsar una cuenta se abre su ficha: el nombre que quieras darle y **Cerrar sesión**.
- Si una cuenta falla, las demás siguen y el aviso dice cuál es.
- No se pueden mover mensajes de una cuenta a otra.

## Equipo propio o compartido

En cada ordenador o móvil se dice si es tuyo, con la casilla **Este equipo es mío: mantener la sesión** al entrar, o después en **Ajustes**, con **Este equipo es mío** (**Este móvil es mío** en Android). La marca es de ese aparato y no viaja a los demás.

| | Es mío | Es compartido (lo normal si no se marca) |
|---|---|---|
| Al cerrar la ventana | En Linux y Windows sigue en segundo plano, con un icono junto al reloj | Se cierra la sesión |
| Tras 5 minutos sin usarlo | Sigue abierta | Se cierra la sesión, con un aviso un minuto antes |
| Contraseña, correos, contactos y ajustes | Guardados en el equipo | Solo en la memoria |

- **Segundo plano (Linux y Windows):** el icono enseña cuántos mensajes hay sin leer en Entrada, sumando todas las cuentas. Al pulsarlo abre la ventana, y su menú tiene **Abrir Buzón** y **Salir**. Abrir Buzón otra vez enseña la ventana que ya había. Si el escritorio no tiene bandeja del sistema, cerrar la ventana cierra Buzón. Windows suele guardar los iconos nuevos tras la flecha **^**: arrástralo a la barra para tenerlo siempre a la vista.
- **Al encender el equipo (Linux y Windows):** en **Ajustes → Sesión**, **Abrir al encender el equipo** pone Buzón en marcha al iniciar sesión, directo junto al reloj y sin enseñar la ventana. La ventana solo sale si no hay cuentas guardadas, si hace falta la contraseña o si en medio minuto el escritorio no tiene sitio para el icono. Abierto desde el menú, sale siempre. Si lo añades desde los ajustes de Plasma hace lo mismo; en otro escritorio que no lo ponga en marcha con systemd, usa la orden `buzon --segundo-plano`.
- **En Android** no hay icono: el sistema para las aplicaciones que no se ven. En un móvil propio Buzón vuelve a abrirse sin pedir la contraseña.
- **Al cerrarse la sesión, lo que se estuviera escribiendo queda en Borradores** (ver **Borradores**).
- Al pasar de propio a compartido se borra lo guardado en ese equipo, sin cerrar la sesión. Con varias cuentas, el cambio vale para todas.

**Para el administrador (Linux).** En los ordenadores que usa más de una persona se puede impedir que alguien los marque como suyos: basta con que exista el archivo `/etc/buzon/compartido`, aunque esté vacío.

```sh
sudo install -D -m 644 /dev/null /etc/buzon/compartido
```

Con él desaparecen la casilla y ese ajuste, y al abrir Buzón se borra lo que esa persona tuviera guardado de antes. Al quitar el archivo todo vuelve a ser como siempre. No protege de quien tenga permisos de administrador.

En un equipo propio:

- La contraseña se guarda en el almacén seguro del sistema (KWallet en KDE, el almacén de claves en Android), solo cuando el servidor la ha aceptado. La próxima vez Buzón se abre directamente con las cuentas guardadas.
- Se guarda también una copia de los correos, para verlos al momento y sin conexión (ver **Copia local**).
- **Cerrar sesión** borra de este equipo todo lo de esa cuenta: la contraseña, la copia de los correos, los contactos y los ajustes. No borra los adjuntos que hayas guardado tú. Cerrar la ventana no.
- Si cambias la contraseña en EducaMadrid, Buzón avisará de que el servidor la rechaza: cierra la sesión y vuelve a entrar con la nueva.
- Quien use tu sesión del ordenador con el almacén abierto puede leer tu correo.

## Avisos

En un equipo propio, Buzón avisa del correo nuevo con las notificaciones del sistema: quién escribe, el asunto y, con varias cuentas, a cuál llega. Al pulsar el aviso se abre el mensaje. Lleva dos botones: **Responder** abre Buzón con la respuesta empezada y **Eliminar** manda el mensaje a la papelera sin abrir la ventana. Si no se puede eliminar, lo dice otro aviso. Cuando llegan más de tres mensajes a la vez sale un solo aviso, sin botones. Si Buzón está delante no avisa, porque el mensaje ya aparece en la lista, y al volver a la aplicación se retiran los que hubiera. En un equipo compartido no hay avisos: enseñarían a otros quién te escribe.

- **Linux y Windows:** en cuanto llega, con un margen de unos 20 segundos, mientras Buzón esté abierto o en segundo plano.
- **Android:** también con Buzón cerrado. Mira el correo cada 15 minutos, solo con red y sin batería baja, y Android puede retrasarlo con el móvil en reposo. La primera vez pregunta si se quieren avisos. **Eliminar** espera a que haya red y, con el móvil bloqueado, pide desbloquearlo antes. Con la pantalla bloqueada, que se vea quién escribe o solo «Correo nuevo» lo decide el ajuste del móvil sobre contenido privado.

En **Ajustes** se apagan y se elige qué enseñan: nombre y asunto, solo el nombre o solo «Correo nuevo». Si EducaMadrid rechaza la contraseña guardada, Android deja de mirar y lo dice, para no bloquear la cuenta, hasta que se abra Buzón.

## Borradores

Lo que escribes se guarda solo en la carpeta Borradores de tu cuenta, en el servidor. Por eso puedes seguirlo en otro ordenador, en el móvil o en la web, y en un equipo compartido no queda nada.

- **Cuándo se guarda:** cada 15 segundos si hay cambios (hasta minuto y medio con adjuntos pesados, porque se sube entero), al volver atrás, al cerrar la ventana, al acabarse el tiempo sin uso y, en Android, al salir de la aplicación. Junto al título se ve la hora de la última vez.
- **Para seguirlo:** ábrelo en **Borradores**. Al enviarlo o programarlo desaparece de ahí.
- **Descartar** lo lleva a la papelera.
- **Sin red** no se puede guardar. Al volver atrás o cerrar la ventana, Buzón avisa y deja elegir. Si la sesión se cierra por inactividad sin red, se pierde lo escrito desde la última vez que se guardó.
- **Los escritos en la web con formato** se siguen como texto sencillo. Si los cambias, el original va a la papelera.
- Si sigues un borrador en dos sitios a la vez, vale lo último que se guarde.

## Copia local

La lista y los mensajes se leen siempre de una copia en el equipo, y el motor la pone al día por detrás. Por eso Buzón abre al momento, aunque no haya red, y un mensaje ya leído se reabre sin conexión.

- **Qué guarda:** la lista de todos los mensajes (remitente, asunto y fecha). Primero trae los 200 más recientes de cada carpeta y el resto llega solo, poco a poco. En un equipo tuyo baja también el contenido con sus adjuntos, empezando por Entrada y por lo más nuevo: hasta 2 GB por cuenta en el ordenador y hasta 300 MB en el móvil, y ahí solo con wifi. Lo de la papelera y el correo no deseado se baja al abrirlo. En un equipo compartido, el contenido solo se baja al abrir cada mensaje.
- **Dónde:** solo en disco si el equipo es tuyo. El archivo va cifrado entero, con una clave al azar que está en el almacén seguro. En Linux, en `~/.local/share/org.proyectocorreo.buzon/`; en Windows, en `%LOCALAPPDATA%\Buzon`; en Android, en una carpeta privada que no entra en las copias de seguridad.
- **Correo nuevo:** el motor pregunta cada 20 segundos si hay algo en Entrada. EducaMadrid no avisa antes, aunque se le pida, y corta las conexiones que pasan 30 segundos calladas. En Android solo mientras Buzón está a la vista.
- **Sin red** se puede leer y marcar como leído; se comunica al servidor al volver la conexión. Mover necesita red. Un mensaje enviado sin red espera y sale solo al volver.
- **Entradas al servidor:** Buzón mantiene la sesión abierta y limita cuántas veces entra, para que EducaMadrid no lo tome por un ataque. Una contraseña rechazada no se vuelve a probar sola.

## Enviar, deshacer y mensajes sin enviar

Al pulsar **Enviar** no se pregunta nada: hay 10 segundos para **Deshacer**, y hasta entonces el mensaje no sale. Deshacer lo abre otra vez para seguir escribiendo.

- **Sin asunto o sin texto** se puede enviar, y el aviso de deshacer lo dice. Vacío del todo, no.
- **Sin red** queda en espera, con una tira al final de la lista que lo dice, y sale solo unos segundos después de volver. En Android, también con Buzón cerrado, al mirar el correo.
- **Si el servidor lo rechaza**, por ejemplo por una dirección mal escrita, no se repite solo: una tira al final de la lista lo dice y lleva a la **Bandeja de salida**, donde se corrige, se descarta o se envía otra vez.
- **Si la conexión se corta justo al entregarlo**, puede que haya salido. Buzón lo dice y no lo repite sin preguntarte.
- **En un equipo compartido**, lo que no haya podido salir se pierde al cerrar la sesión. Al cerrarla tú o cerrar la ventana, avisa antes; si se cierra por inactividad estando sin red, no.

**Reenviar** abre un mensaje nuevo con el texto original y sus adjuntos. Va sin formato, y las imágenes que iban dentro del texto se añaden como adjuntos.

## Varios mensajes a la vez

- **En el móvil:** mantén pulsado un mensaje y toca los demás. Deslizar uno a la derecha lo archiva y a la izquierda lo manda a la papelera.
- **En el ordenador:** Ctrl+clic para añadir de uno en uno y Mayús+clic hasta donde pulses, o pulsa en el círculo de quien escribe. También se pueden arrastrar a una carpeta del lateral. Al pasar el ratón por un mensaje salen los iconos de archivar y papelera.
- Los seleccionados se archivan, se mueven a cualquier carpeta de su cuenta, van a la papelera, se marcan como leídos o no leídos o se les pone la bandera. No se pueden pasar de una cuenta a otra.

## Buscar

La lupa de encima de la lista abre el buscador. Lo que escribes filtra por remitente y asunto la carpeta abierta. **Buscar en todo el correo**, al final de la lista, o Intro, busca también en el texto de los mensajes de todas las carpetas. Lo hace el servidor, así que necesita red y puede tardar unos segundos. De cada carpeta salen como mucho los 100 más nuevos.

Las tildes dan igual en el remitente y el asunto. Dentro del texto el servidor sí las distingue: busca «reunión», no «reunion».

## Atajos de teclado

En el ordenador, **F1** los enseña todos. Los más útiles: Ctrl+N redacta, R responde, F reenvía, A archiva, Supr manda a la papelera, U marca como leído o no leído, las flechas pasan de un mensaje a otro y Ctrl+Intro envía.

## Firma

La primera vez, Buzón trae la firma que tengas en la web del correo. En **Ajustes → Firma** se cambia, se apaga o se vuelve a traer, una por cuenta. Va como texto, sin negritas, enlaces ni imágenes, y la de la web no se cambia. En un equipo compartido no se guarda.

## Envíos programados

Al redactar, el reloj que hay junto a **Enviar** deja el mensaje programado: dentro de una hora, mañana, el lunes o el día y la hora que elijas. **Programados**, en el lateral, enseña los pendientes y permite cambiarlos o cancelarlos.

- Usa el envío programado de la web de EducaMadrid: **el mensaje sale de su servidor aunque Buzón esté cerrado**, y la copia queda en Enviados. También se ve en la web, en **Más → Envíos programados**.
- **Editar** cambia cuándo sale, la cuenta, los destinatarios, el asunto, el texto o los adjuntos. La web lo saca de la cola al abrirlo, así que mientras lo cambias no está programado. Si sales sin guardar, Buzón lo programa otra vez como estaba; si algo falla a medias, queda en Borradores.
- **Cancelar el envío** lo devuelve entero a Borradores, con sus adjuntos.
- Límites de la web: 10 MB por adjunto, 2048 caracteres en cada campo de destinatarios y algunos días bloqueados por mantenimiento.
- Buzón comprueba que la web siga ofreciendo la opción antes de mandarle nada. Si cambia, avisa y no envía.

## Autocompletado

- La libreta se consulta primero. Las sugerencias de Enviados usan los campos Para y CC de hasta 100 mensajes recientes. Se excluyen CCO, la propia cuenta del historial y las direcciones repetidas, sin distinguir mayúsculas. Se muestran hasta cinco coincidencias de la libreta y cuatro del historial.
- Al iniciar sesión, actualizar el correo o enviar, la app intenta leer la carpeta Enviados. Las sugerencias adicionales se calculan en memoria al abrir el redactor. No se añaden a la agenda. Si se elimina un contacto en la web, su dirección podría seguir en el historial de correo y aparecer como reciente.
- La opción **Solo contactos** desactiva estas sugerencias. El ajuste se guarda por cuenta si el sistema de secretos está disponible. En la demo solo se mantiene durante la sesión.

## Conexión real y límites

El autor lo ha probado con sus cuentas, en Linux y en Android, pero es un programa joven: si algo importante no cuadra, mira en la web. EducaMadrid solo deja entrar con programas de correo desde España. Si informas de un fallo, no adjuntes contraseñas, contactos ni mensajes reales.

Usa el usuario o correo y la contraseña en la aplicación. La contraseña se mantiene en memoria durante la sesión, salvo en un equipo marcado como propio. Se ven todas las carpetas del servidor, incluidas Archivo y Papelera. Cada carpeta se actualiza al abrirla, y la que está a la vista, además, cada tres minutos y al volver a la ventana. Si el servidor rechaza la contraseña, deja de intentarlo para no bloquear la cuenta. Se comprueba UIDVALIDITY. Al abrir un mensaje se marca como leído, también en el servidor, y «Marcar como no leído» lo deshace. Se muestran mensajes que pesen como máximo 40 MiB en total, con sus adjuntos.

**Formato.** Los mensajes se ven con sus colores, tablas e imágenes. Las imágenes que viajan dentro del mensaje, como el logo de una firma, salen siempre. Las de internet no se piden hasta pulsar **Mostrar imágenes**, porque avisan al remitente de que lo has abierto; hay que pulsarlo en cada mensaje. No se ejecuta nada ni se muestran formularios. No se aplican los estilos definidos aparte, en `<style>`: algunos mensajes se verán más sencillos que en la web. Si un mensaje es demasiado enrevesado para dibujarlo sin atascar la aplicación, sale solo el texto.

**Enlaces.** Los de `madrid.org` y `comunidad.madrid` se abren en el navegador. Con los demás, Buzón enseña antes la dirección real. Los de correo abren el redactor.

Un mensaje se puede archivar, mover a la papelera o a cualquier otra carpeta. Durante seis segundos se puede deshacer, y hasta entonces no se cambia nada en el servidor. Al cerrar la sesión o la ventana se completa el movimiento pendiente. Eliminar del todo solo se puede en la **Papelera**: un mensaje, al abrirlo, o todos con **Vaciar**. Pregunta siempre antes, porque desaparecen también de la web y no se puede deshacer. Al vaciarla se quedan los que hayan llegado después de verla. Si el servidor no permite mover un mensaje sin riesgo para los demás, lo avisa y no hace nada.

Los adjuntos se pueden guardar y abrir con el programa del sistema. Solo se abren documentos, imágenes, audio y vídeo de tipos conocidos; los programas y las páginas web solo se guardan. La copia que se abre es de solo lectura y se borra al cerrar la sesión o la aplicación: para modificar un documento, guárdalo antes. Si la aplicación se interrumpe de golpe, la copia queda en la carpeta temporal del sistema, donde solo puede leerla tu usuario. En Windows, Word y Excel los abren en su vista protegida, porque vienen de internet, y si otro programa tiene abierta la copia al salir de Buzón, se borra la próxima vez que lo abras.

El envío va en texto plano. Admite varios destinatarios, CC y CCO: la copia oculta no aparece en el mensaje que reciben los demás, solo en tu copia de Enviados. Si el servidor rechaza una dirección, no se envía a nadie. Se pueden adjuntar archivos, hasta 10 MB en total: EducaMadrid admite 15 MB por mensaje, y al enviarlos los adjuntos ocupan un tercio más. «Responder» prepara un mensaje con asunto Re: dentro de la misma conversación, y «Responder a todos» añade a los demás de Para y CC, sin tu propia dirección. No cita el texto original. Si el remitente pide respuesta en otra dirección (Reply-To), se usa esa y se avisa antes de responder. Verifica siempre la dirección antes de enviar. Si el envío falla, el aviso empieza por «No se ha enviado» cuando se puede repetir sin riesgo. Tras la aceptación SMTP se intenta guardar una copia IMAP en Enviados. Si la copia falla, no repitas el envío.

Sigue sin comprobar el acceso con doble factor. No se editan contactos de la web.

[Clientes de correo](https://ayuda.educa.madrid.org/books/correo/page/clientes-de-correo) · [Exportación de contactos](https://ayuda.educa.madrid.org/books/correo/page/grupos-de-contactos)

## Android

Buzón tiene que comportarse igual en Linux y en Android. El 25-12-2026 se recorrió la demo en un emulador con Android 16: dos cuentas, adjuntos, contactos, recordar la contraseña, modo oscuro y botón Atrás. El 26-12-2026 se comprobó en el emulador, con la cuenta del autor, la conexión con EducaMadrid: Entrada, contactos y lista de programados. El 27-12-2026 se recorrió la demo con la interfaz nueva: lista, carpetas, lectura, redactar, selección y su menú, deslizar, guardar todos los adjuntos, Ajustes, Contactos, modo oscuro y botón Atrás. En un móvil real, el autor dio el visto bueno a la 0.1.5.

Dos cosas las decide el sistema y no son idénticas: al guardar un adjunto suelto se usa la pantalla de archivos de Android, y al salir de Buzón se confirma el movimiento que se pudiera deshacer, porque Android puede cerrar la aplicación sin avisar.

## Compilar

Se ha usado Flutter 3.50.3, Dart 3.14.3 y Rust estable con Cargo. El código generado del puente se incluye. Comprueba los requisitos locales con `flutter doctor -v`.

- Linux x86-64. Instala el entorno Flutter para Linux, Clang, CMake, Ninja, pkg-config y las cabeceras GTK 3 y libsecret. Ejecuta `./compilar.sh linux`. El programa queda en `build/linux/x64/release/bundle/`. El que se reparte se compila en GitHub, con `.github/workflows/linux.yml`, para que se abra también en distribuciones y procesadores antiguos.
- Android ARM64. Requiere el SDK de Android, NDK, JDK y Flutter configurados. Define ANDROID_NDK_HOME con la ruta del NDK instalado. Instala cargo-ndk mediante `cargo install cargo-ndk --locked` y ejecuta `./compilar.sh android`. Si existe `android/key.properties`, firma con la clave que indica; si no, con la de pruebas de tu equipo, que no sirve para repartirla. Un APK con otra firma no se puede instalar encima.
- Windows x64. Usa el entorno de Visual Studio con desarrollo de escritorio de C++, Rust MSVC y Flutter para Windows. Desde PowerShell ejecuta `.\compilar.ps1`. Conserva el directorio Release completo. También se compila en GitHub, con `.github/workflows/windows.yml`, que prepara el instalador y la versión portable y comprueba que se abren.

El motor incluye SQLCipher y OpenSSL, que se compilan desde su código: la primera compilación tarda unos minutos más y necesita Perl y un compilador de C.

Para verificar el proyecto, ejecuta desde la raíz después de compilar el núcleo de escritorio. `cargo test` compila también el servidor falso que usa `bridge_test.dart`.

```sh
cargo test --manifest-path rust/Cargo.toml --release --locked
dart tool/bridge_test.dart
flutter analyze
flutter test
```

Para cambiar la API de Rust, regenera los enlaces desde la raíz con `flutter_rust_bridge_codegen generate` usando la versión 2.12.0. El registro de compilación de Rust advierte de una obsolescencia del proveedor ring y de incompatibilidad futura de imap-proto 0.10.2. Revisar dependencias y validar el servicio real antes de cualquier despliegue en el centro.

## Licencia

Buzón es software libre: puedes usarlo, estudiarlo, cambiarlo y repartirlo según la [GPL-3.0](LICENSE) (`GPL-3.0-only`). Si repartes una versión modificada, tienes que ofrecer también su código con la misma licencia. Se entrega sin ninguna garantía.

La letra Geist y la Schibsted Grotesk del icono tienen licencia SIL OFL 1.1, incluida junto a cada una.
