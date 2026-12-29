# Comprobaciones manuales

Lo que las pruebas automáticas no pueden confirmar. Marca cada casilla al verificarla y anota la fecha y la plataforma.

## Con la demo

Compila con `./compilar.sh linux`, abre `build/linux/x64/release/bundle/buzon` y pulsa **Probar con datos ficticios**.

- [ ] **E1 y borradores.** Redactar, escribir algo y volver atrás: avisa de que está en Borradores. Al abrirlo desde ahí está todo. **Descartar** lo lleva a la papelera. Sin escribir nada, sale sin más.
- [ ] **E4.** El correo «Confirma tu contraseña» muestra `malo@example.net` y la etiqueta «Externo», no «Jefatura».
- [ ] **E5.** En «Nuevas lecturas para el trimestre» se avisa de que la respuesta irá a `prestamos@example.org`, y **Responder** rellena esa dirección.
- [ ] **E7.** Al abrir «Reunión de coordinación» desaparece su punto. «Marcar como no leído» cierra el mensaje y lo recupera.
- [ ] **Carpetas.** Se abren Archivo, Cursos y Papelera. En estrecho, con el botón de arriba a la izquierda.
- [ ] **Adjuntos.** En «Recogida de material», **Abrir** enseña `Material.txt` en el editor del sistema y **Guardar** lo deja donde elijas. Al guardarlo otra vez en el mismo sitio, pregunta antes de reemplazar.
- [ ] **Mover.** **Archivar** quita el mensaje de Entrada y **Deshacer** lo devuelve. Sin deshacer, a los seis segundos está en Archivo.
- [ ] **Diseño.** Se parece a las capturas de `docs/diseno/`, en claro y en oscuro (con la luna de abajo a la izquierda). **Ajustes**, el engranaje, abre **Autocompletado** y **Cerrar sesión**.
- [ ] **Varias cuentas.** En **Ajustes**, **Añadir otra cuenta** abre una segunda cuenta ficticia. **Todas**, en el lateral, las junta, cada mensaje dice de qué cuenta es y las carpetas de cada una se pliegan. **Responder** en «Portátiles del carro 2» pone `coordinacion@example.org` en **De**.
- [ ] Todo lo anterior con la ventana estrecha, como en un móvil.
- [ ] **Formato.** «Nuevas lecturas para el trimestre» sale con una imagen, colores y una tabla. **Mostrar imágenes** avisa de que la demo no descarga nada, y el enlace pregunta antes de abrir `example.org`.

## Interfaz nueva (0.1.3)

En el ordenador y en el móvil. Visto bueno del autor el 27-12-2026, en Linux y en su Android:

- [x] **Parecido.** Las pantallas son las del boceto que cerraste.
- [x] **Carpetas.** Se abren todas. **Sin leer** y **Marcados** reúnen los de todas tus carpetas, y el número coincide.
- [x] **Cuentas.** Con **Todas** se juntan y cada correo dice de cuál es; al elegir una se ve solo lo suyo.
- [x] **Bandera y respondido.** Marca un correo con bandera: en la web sale marcado. Responde a uno: le sale la flecha.
- [x] **Conversación.** Abre un correo con varias respuestas: las anteriores salen plegadas y se abren al pulsarlas.
- [x] **Adjuntos.** Las imágenes tienen miniatura, y **Guardar todo** los guarda juntos.
- [x] **Menú.** Botón derecho sobre un correo en el ordenador. En el móvil, mantén pulsado y usa los tres puntos; «Atrás» cierra solo el menú.
- [x] **Editar un programado.** Programa uno, cámbiale el asunto con **Editar** y mira en la web que sale el nuevo. Entra otra vez y sal sin guardar: sigue programado.
- [x] **Modo oscuro.** Con la luna, elige **Oscuro** y vuelve a abrir Buzón: sigue oscuro.
- [x] **Ajustes y Contactos.** Cambia el nombre de una cuenta y busca a alguien en Contactos.
- [x] **Junto al reloj.** El sobre no se mueve al aparecer el número.
- [x] **Espacio (0.1.4).** Encima de los tres iconos sale lo libre de cada cuenta, y coincide con lo que dice la web. Con **Todas** hay una línea por cuenta; con una elegida, la suya, igual (1.0.0).
- [x] **Animaciones (0.1.5).** Ni lentas ni bruscas. En el móvil, un correo entra desde la derecha y redactar sube desde abajo; en el ordenador aparecen en su columna.
- [x] **Firma (0.1.5).** En **Ajustes** sale la de tu correo. Cámbiala, redacta y mira que esté debajo del texto. Con dos cuentas, al cambiar **De** cambia la firma.
- [x] **Guardar (0.1.5).** En Linux se abre la ventana de archivos de tu escritorio. En el móvil, **Guardar todo** los deja en **Descargas** sin preguntar.
- [x] **Mover entre cuentas (0.1.5).** En **Todas**, arrastra un correo a una carpeta propia de la otra cuenta: no se mueve y dice por qué.

## Con una cuenta de pruebas autorizada

Hazlo tú: ninguna prueba automática se conecta a EducaMadrid. Usa mensajes sin datos del alumnado.

Primera prueba del autor con su cuenta: 25-12-2026, Linux.

Ese mismo día, con permiso expreso del autor y solo por esa vez, un programa manejó el motor y la interfaz con su cuenta, sin mostrar datos: carpetas, 52 mensajes ya leídos y un mensaje de prueba movido y marcado. Apareció un boletín con código HTML en la versión de texto, ya corregido. Lo marcado como «automático» se comprobó así, preguntando al servidor por otra conexión; nadie lo ha mirado en la pantalla.

- [x] Se puede entrar y se ven Entrada y Enviados.
- [x] **E2 y E3 (automático).** Mensajes con formato y boletines de la papelera salen con texto, sin restos de HTML.
- [x] **Formato (automático, 26-12-2026).** 44 mensajes ya leídos de la cuenta del autor se dibujan sin fallos a 1000 y 360 píxeles, en claro y oscuro. Solo se contaron, sin mirar el contenido.
- [x] **Formato.** Un boletín se parece al de la web y **Mostrar imágenes** las carga (autor, 26-12-2026).
- [ ] **Enlaces.** Al pulsar un enlace de un mensaje se abre el navegador.
- [x] **Formato, comparado (26-12-2026).** 35 mensajes con formato de la cuenta del autor, comparados a la vista con Chromium sin red, a 1000 píxeles, y revisados a 360. Tablas, columnas, imágenes incrustadas y firmas salen equivalentes.
- [ ] **E2 y E3.** Un boletín se lee con comodidad y un mensaje con un `.txt` adjunto muestra el cuerpo, no el adjunto.
- [x] **E4.** Los remitentes de fuera llevan «Externo».
- [x] **E6.** Enviarse un mensaje y responderlo: los dos salen en la misma conversación y la copia aparece una sola vez en Enviados.
- [x] **E6.** El `Message-ID` del mensaje recibido y el de la copia de Enviados coinciden (en Thunderbird, Ctrl+U en cada uno).
- [x] **E7.** Un mensaje abierto en Buzón aparece leído en la web, y «Marcar como no leído» también se refleja allí.
- [x] **E8.** Con la contraseña mal escrita, el aviso habla de la contraseña. Sin red, habla de la conexión.
- [x] **Carpetas (motor).** Entrada, Enviados, Borradores, Archivo, Correo no deseado y Papelera se reconocen y no hay rutas repetidas.
- [x] **Carpetas (automático).** Se abren todas, también en estrecho, y la abierta queda resaltada.
- [x] **Adjuntos (automático).** Un PDF se guarda completo y se prepara una copia de solo lectura para abrirlo, que se borra al cerrar.
- [ ] **Adjuntos.** Al pulsar **Abrir** en un PDF y en una foto, los enseña el programa del sistema.
- [x] **Actualización (automático).** Un cambio hecho por otra conexión aparece al volver a la ventana, sin pulsar Actualizar (si ha pasado medio minuto desde la última vez).
- [x] **Mover (motor).** Un mensaje de prueba pasa por Archivo y Papelera y vuelve a Entrada: siempre hay una sola copia y los demás mensajes siguen igual.
- [x] **Mover (automático).** Lo mismo desde los botones, y **Deshacer** a tiempo no cambia nada en el servidor.
- [x] **Cerrar (automático).** Si se cierra la ventana justo después de mover un mensaje, el cambio llega al servidor.
- [x] **Varias cuentas.** Con dos cuentas de EducaMadrid, las entradas se juntan y las carpetas de cada una son las suyas.
- [x] **Varias cuentas.** Responder a un mensaje de la segunda cuenta: sale desde ella y la copia queda en sus Enviados, no en los de la primera.
- [x] **Varias cuentas.** Archivar un mensaje de la segunda cuenta lo mueve en ella, y la primera no cambia.
- [ ] **Varias cuentas.** Al cerrar la sesión de una, la otra sigue funcionando.
- [x] **Recordar.** Con la casilla marcada, cerrar la ventana y volver a abrir Buzón entra sin pedir la contraseña, con las dos cuentas.
- [ ] **Recordar.** Tras **Cerrar sesión** en una cuenta, al volver a abrir Buzón esa cuenta ya no está. Si vuelves a entrar con ella, tampoco conserva el nombre corto.
- [ ] **Equipo compartido.** Entra sin marcar **Este equipo es mío**, cierra la ventana y vuelve a abrir Buzón: pide la contraseña.
- [ ] **Equipo compartido.** Igual, y déjalo 5 minutos sin tocar: avisa un minuto antes y se cierra la sesión.
- [x] **Fijado como compartido (Linux, entorno aislado sin red, 26-12-2026).** Con el archivo, al abrir se borran la contraseña y la copia de los correos que hubiera; sin él, no cambia nada.
- [ ] **Fijado como compartido.** Con `/etc/buzon/compartido` creado (ver README), al entrar no sale la casilla ni, en **Ajustes**, «Este equipo es mío». Al borrar el archivo vuelven.
- [x] **Equipo propio (pantalla virtual en X11 y Wayland, panel y servidor falsos, 26-12-2026).** Esconder la ventana, volver con el icono o abriendo Buzón otra vez, correo recibido mientras tanto, reinicio del panel y **Salir**. Falta verlo en el Plasma de verdad.
- [ ] **Al encender el equipo.** Con Buzón en el inicio automático, reinicia: queda el sobre junto al reloj, sin ventana, y los avisos llegan. Al abrirlo desde el menú de aplicaciones sale la ventana. En **Ajustes → Sesión**, **Abrir al encender el equipo** está activado; al apagarlo ya no se abre solo.
- [x] **Al encender el equipo (pantalla virtual, servidor falso, 29-12-2026).** Abierto como lo hace Plasma y con `--segundo-plano`: sin ventana, avisa del correo nuevo, y sale al pulsar el icono, al abrirlo a mano y al pulsar **Responder**. Sale sola si no hay cuentas, si se rechaza la contraseña o si no hay sitio para el icono. El interruptor pone y quita la entrada.
- [ ] **Equipo propio.** Cierra la ventana: queda un icono junto al reloj. Al pulsarlo vuelve la ventana, al momento y al día. En su menú, **Salir** lo cierra del todo.
- [ ] **Equipo propio.** En **Ajustes**, apaga **Este equipo es mío**: al cerrar y volver a abrir pide la contraseña. Vuelve a encenderlo.
- [x] **Borradores con la cuenta del autor, en la pantalla (26-12-2026).** Escrito en Linux, guardado solo y al cerrar la ventana; la web lo abre para seguirlo; terminado y enviado desde el emulador: llega una vez, queda en Enviados y desaparece de Borradores. Uno con formato: al cambiarlo, el original va a la papelera; **Descartar** lleva allí el nuevo.
- [x] **Borradores (Linux, 26-12-2026).** Con la cuenta del autor y sin pasar por la pantalla: guardar, sustituir, reabrir y quitar uno propio, sin tocar los que había. Con el servidor falso: se guarda al cerrar la ventana y, sin red, pregunta antes de cerrar.
- [ ] **Borradores.** Empieza un mensaje y espera a que ponga «Guardado a las…»: sale también en la web. Sigue escribiendo, vuelve atrás y ábrelo en **Borradores**: está todo y no se repite. Al enviarlo desaparece.
- [ ] **Borradores.** Empieza uno en el ordenador y termínalo en el móvil.
- [ ] **Borradores.** Escribe uno en la web, con formato, y ábrelo en Buzón: avisa de que sigue como texto sencillo.
- [ ] **Borradores.** Sin marcar **Este equipo es mío**, escribe algo y cierra la ventana: al volver a entrar está en **Borradores**.
- [ ] **Responder a todos.** En un mensaje con más destinatarios, la respuesta los incluye a todos y no a tu propia cuenta.
- [ ] **CC y CCO.** Enviar un mensaje a una cuenta propia y poner la otra en CCO: llega a las dos, en la recibida no se ve la copia oculta y en Enviados sí.
- [ ] **Adjuntar.** Enviarse un PDF y una foto: llegan completos, también vistos desde la web.
- [x] **Contactos.** **Sincronizar con la web** trae los mismos que hay en la web (26-12-2026, una cuenta, 88 fichas).
- [ ] **Contactos.** Al iniciar sesión salen solos, sin pulsar nada, en las dos cuentas.
- [ ] **Contactos.** Al día siguiente se actualizan solos: un contacto añadido en la web aparece en Buzón.
- [x] **Programados.** Un mensaje programado llega a su hora, con tildes y adjunto, y queda en Enviados (26-12-2026, sin pasar por la pantalla).
- [x] **Cancelar un programado.** Vuelve a Borradores con Para, CC, CCO, texto y adjunto, y deja de estar programado (27-12-2026, cuenta del autor, sin pasar por la pantalla).
- [ ] **Programados.** Programa uno desde la pantalla, míralo en **Programados** y en la web, y cancélalo: debe estar en **Borradores**, y poder terminarse y enviarse.
- [ ] **Grupos.** Sincroniza los contactos, escribe «ESO1B» en Para y elige el grupo: deben salir las mismas direcciones que en la web.

- [x] **Motor nuevo (26-12-2026, Linux, sin pasar por la pantalla).** Con la cuenta del autor: las ocho carpetas coinciden con lo que ve otro programa, leer, marcar, archivar y devolver llegan al servidor, y un mensaje enviado aparece solo a los 13 segundos. La misma sesión aguanta 14 minutos abierta sin un corte.
- [ ] **Copia local.** En un equipo propio, abre unos mensajes, sal de Buzón, quita la red y ábrelo: salen la lista y esos mensajes. Al volver la red se actualiza solo.
- [ ] **Correo nuevo.** Con Buzón abierto, escríbete desde otra cuenta: aparece en menos de medio minuto sin pulsar nada.
- [ ] **Avisos en Linux.** En un equipo propio, cierra la ventana y escríbete desde otra cuenta: sale el aviso y, al pulsarlo, vuelve la ventana, delante de las demás, con ese mensaje.
- [ ] **Botones del aviso, en el ordenador y en el móvil.** Escríbete desde otra cuenta. **Responder** abre Buzón con la respuesta empezada, y **Eliminar** lleva el mensaje a la papelera sin abrir la ventana. En el móvil, pruébalo también con Buzón cerrado.
- [ ] **Avisos en el móvil.** Acepta los avisos, cierra Buzón y escríbete: llega en 15 minutos o algo más. Comprueba al día siguiente que siguen llegando: algunos móviles frenan las aplicaciones en segundo plano.
- [ ] **Deslizar en el móvil.** Hacia la derecha archiva y hacia la izquierda manda a la papelera; **Deshacer** lo devuelve. Comprueba que no salta sin querer al subir y bajar por la lista.
- [ ] **Eliminar.** En la papelera, abre un mensaje que no quieras y pulsa **Eliminar**: pregunta antes y desaparece también de la web. **Vaciar** hace lo mismo con todos.
- [x] **Fase 4 (26-12-2026, Linux, cuenta del autor, sin pasar por la pantalla).** La lista entera de las ocho carpetas llega en 9 segundos; el contenido baja de fondo sin marcar nada como leído; buscar en las ocho tarda entre 7 y 10 segundos; un envío se deshace y otros dos salen, se encuentran, y van juntos a Archivo y a la papelera.
- [x] **Icono (26-12-2026, Linux, servidor falso).** El aviso de correo nuevo lleva el sobre azul.
- [ ] **Icono.** Con Buzón en el menú de aplicaciones, la barra de ventanas enseña el sobre azul. Al cerrar la ventana en un equipo tuyo, junto al reloj queda un sobre de línea fina.
- [ ] **Sin leer.** Marca un mensaje de Entrada como no leído y cierra la ventana: el sobre junto al reloj lleva el número de mensajes sin leer dentro de una circunferencia, y el icono de la barra de ventanas también. El sobre no se mueve al aparecer o quitarse el número. Al leerlo baja en los dos. Si cambias la barra a oscura, el sobre se aclara.
- [x] **Fase 4 (26-12-2026, pantalla virtual, servidor falso con 330 mensajes).** Iconos al pasar el ratón, Ctrl+clic, arrastrar, mensajes anteriores al bajar, búsqueda y ayuda de los atajos.
- [x] **Deshacer un envío.** Escríbete, pulsa **Enviar** y **Deshacer** antes de 10 segundos: vuelve lo escrito y no llega nada. Repítelo sin deshacer: llega una vez. *(El autor, en su escritorio, 26-12-2026.)*
- [x] **Sin red.** Quita la red, escríbete y espera: avisa y encima de la lista sale «Un mensaje sin enviar». Al volver la red sale solo en unos 5 o 10 segundos. *(El 26-12-2026 el autor vio que tardaba demasiado; corregido, falta repetirlo.)* *(Comprobado por el autor el 27-12-2026.)*
- [x] **Reenviar.** Reenvíate un mensaje con un PDF: llegan el texto y el PDF. *(El autor, en su escritorio, 26-12-2026.)*
- [x] **Varios.** Selecciona tres con Ctrl+clic, archívalos y pulsa **Deshacer**. Arrastra uno a una carpeta: en la web está en ella. *(El autor, en su escritorio, 26-12-2026.)*
- [x] **Buscar.** Busca una palabra que solo esté dentro de un mensaje antiguo y pulsa Intro: aparece, con el nombre de su carpeta. *(El autor, en su escritorio, 26-12-2026.)*
- [x] **Reenvío, grupos y sin asunto (26-12-2026, pantalla virtual, servidor falso y demo).** Al volver la red, el mensaje sale en unos 4 segundos; el grupo se despliega y el aviso dice «sin el asunto».
- [x] **Nombres.** Escríbete desde una cuenta a la otra: en la lista y al leer sale el nombre, no el usuario. Al redactar, escribe «Jesús» y elige tu ficha: queda el nombre y, al poner el ratón encima, la dirección. *(Comprobado por el autor el 27-12-2026.)*
- [x] **Un grupo, una ficha.** Pon un grupo en Para: sale una sola ficha con su número. Púlsala, quita a alguien y mira que el grupo siga; con el aspa del grupo se van todos. Sin enviar. *(Comprobado por el autor el 27-12-2026.)*
- [x] **Sin asunto o sin texto.** Escríbete uno sin asunto y otro sin texto: el aviso lo dice y llegan los dos. *(Comprobado por el autor el 27-12-2026.)*
- [ ] **Mensajes antiguos.** Baja hasta el final de Enviados: llega al primero que enviaste.
- [ ] **Atajos.** F1 los enseña; prueba las flechas, A, Supr y Ctrl+Intro.
- [ ] Deja Buzón abierto una mañana: no pide la contraseña ni dice «Demasiadas conexiones seguidas».
- [ ] **Almacén bloqueado (Linux).** Con KWallet cerrado, abre Buzón y cancela la ventana de su contraseña: Buzón debe seguir abierto y pedir la del correo, sin borrar tus cuentas.

## En Windows

Lo que Buzón le pide a Windows se prueba solo al compilar en GitHub, sin cuenta (`windows/instalador/probar-sistema.ps1`). Falta en un equipo de verdad:

- [ ] **Portable.** Copia el único archivo a un equipo del centro y ábrelo: tarda unos segundos la primera vez y después se abre enseguida. Si el equipo no lo deja, apunta qué dice.
- [ ] **Instalador.** Se instala sin pedir administrador, encima de la versión que hubiera y aunque Buzón esté abierto junto al reloj.
- [ ] **Con una cuenta.** Entra, lee, envíate un mensaje y guarda un adjunto.
- [ ] **Segundo plano.** Con **Este equipo es mío**, cierra la ventana: junto al reloj, quizá tras la flecha **^**, queda el sobre con el número de mensajes sin leer. Al pulsarlo vuelve la ventana.
- [x] **Windows sin cuenta (Windows Server 2022 en GitHub, 28-12-2026).** Instalar, abrir la portable dos veces, desinstalar, avisos con sus dos botones, icono junto al reloj, enlaces, adjuntos y cierre al apagar. No es Windows 10 ni 11, ni usa una cuenta de correo.
- [x] **Al encender el equipo (máquina de GitHub, sin cuenta, 29-12-2026).** Con `--segundo-plano` no enseña la ventana, abrirlo otra vez a mano la saca con el teclado puesto, y el interruptor se apunta y se quita en Windows.
- [ ] **Al encender el equipo.** En **Ajustes → Sesión**, activa **Abrir al encender el equipo** y reinicia: queda el sobre junto al reloj, sin ventana. Abierto desde el menú Inicio, sale la ventana.
- [ ] **Avisos.** Con la ventana cerrada, escríbete desde otra cuenta: sale el aviso y, al pulsarlo, se abre ese mensaje. Prueba también sus dos botones.
- [ ] **Enlaces y adjuntos.** Un enlace se abre en tu navegador, y un PDF y un Word, en su programa.
- [ ] **Al reiniciar el equipo**, no pide la contraseña si lo marcaste como tuyo.

## En el móvil Android

- [x] **Borradores (emulador, 26-12-2026).** En la demo: seguir uno, que se guarde solo, volver atrás y descartar. Con el servidor falso: se guarda al salir con el botón de inicio, al volver sigue escrito y no se repite.
- [x] **Avisos (emulador y pantalla virtual, servidor falso, 26-12-2026).** Android: pregunta la primera vez, avisa en segundo plano y cerrado, no repite, abre el mensaje, respeta el ajuste de la pantalla bloqueada y para si se rechaza la contraseña. Linux: no avisa con la ventana delante, avisa escondida y al pulsar abre el mensaje.
- [x] **Avisos (emulador, cuenta real, 26-12-2026).** Con Buzón cerrado llega el aviso de un mensaje a uno mismo y al pulsarlo se abre. La consulta se adelantó a mano, sin esperar los 15 minutos.
- [x] **Botones del aviso (emulador y pantalla virtual, servidor falso, 28-12-2026).** Linux: con la ventana escondida, Eliminar no la enseña y Responder sí. Android: Eliminar con Buzón cerrado y de fondo, dos seguidos sin red, que se eliminan al volver, y el aviso de que no se ha podido; Responder abre la respuesta.
- [x] **Versión 1.2.0 (emulador, demo, 29-12-2026).** Se instala encima de la 1.1.0, abre la demo y en Ajustes no sale nada de encender el equipo.
- [x] **Versión 1.1.0 (emulador, demo, 28-12-2026).** Un enlace se abre en el navegador tras preguntar y un adjunto ofrece con qué abrirlo.
- [x] **Deslizar (emulador, servidor falso y cuenta real, 26-12-2026).** Papelera, archivar y Deshacer; a medias no mueve nada.
- [x] **Motor nuevo (emulador, servidor falso, 26-12-2026).** Aparece el correo nuevo sin pedirlo, reabre sin red con lo último, relee un mensaje sin red, lo marcado sin red llega después al servidor, y al cerrar la sesión no queda ninguna copia.
- [x] **Motor nuevo (emulador, cuenta del autor, 26-12-2026).** Entra, lee, reabre en modo avión con lo último, se pone al día al volver la red y no deja copia al cerrar la sesión.
- [x] **Formato (emulador, demo, 26-12-2026; repetido con el arreglo de tablas).** El mensaje se ve igual que en Linux y su enlace, tras preguntar, se abre en el navegador.
- [x] Entra en EducaMadrid, enseña Entrada, sincroniza los contactos y pide los programados (26-12-2026, emulador, una cuenta).
- [x] **Demo (emulador, Android 16).** Dos cuentas, carpetas, modo oscuro, aviso al descartar con el botón Atrás, abrir y guardar un adjunto, responder a todos adjuntando dos archivos, importar contactos y recordar las cuentas.
- [x] **Equipo propio y compartido (emulador, servidor falso, 26-12-2026).** Sin marcar: al salir con Atrás se corta la conexión y al volver pide la contraseña; sin uso avisa y se cierra. Marcado: vuelve a entrar solo, y al pasarlo a compartido se borra la copia sin cerrar la sesión.
- [x] **Fase 4 (emulador, demo, 26-12-2026).** Mantener pulsado selecciona, seleccionar todos, elegir carpeta, Atrás quita la selección y reenviar.
- [x] **Icono (emulador, 26-12-2026).** Sale en el lanzador y en los ajustes, en un círculo porque así los recorta ese Android.
- [x] **Envíos (emulador, servidor falso, 26-12-2026).** Deshacer, enviar y quedarse sin red: el mensaje sale solo y una vez al volver, con Buzón abierto, en segundo plano y cerrado.
- [x] **Varios en el móvil.** Mantén pulsado un mensaje, toca otros dos y archívalos; **Deshacer** los devuelve. *(El autor, en su móvil, 26-12-2026.)*
- [x] **Deshacer un envío, enviar sin red y reenviar**, como en el ordenador. *(El autor, en su móvil, 26-12-2026.)*
- [x] **Un grupo, una ficha (emulador, demo, 26-12-2026).** Elegirlo, desplegarlo, quitar a alguien y ver la dirección al tocar un nombre.
- [x] **Nombres, grupos y sin asunto**, como en el ordenador. En el móvil la dirección sale al tocar la ficha. *(Comprobado por el autor el 27-12-2026.)*
- [ ] **Datos y batería.** Con datos móviles no debe bajar el contenido de fondo; con wifi, hasta 300 MB por cuenta. Míralo en los ajustes de Android, en el uso de datos de Buzón.
- [ ] En un móvil real: entrar con la cuenta, leer y recibir un mensaje.
- [ ] Mover un mensaje a Archivo y salir enseguida de Buzón: en la web aparece movido.
- [ ] Abrir un PDF y una foto adjuntos, y guardar uno.
- [ ] Con **Este equipo es mío**, cerrar Buzón del todo y volver a abrirlo: entra sin pedir la contraseña.
