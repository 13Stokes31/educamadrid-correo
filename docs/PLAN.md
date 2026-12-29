# Plan de trabajo

Propuesta de la revisión. El autor puede cambiar el orden. No se empieza una fase sin su visto bueno.

Orden acordado el 26-12-2026: fase 1, fase 3, lo que falta de la fase 4, interfaz con lo que falta de la fase 5 y, por último, fase 6. Se para al terminar cada una para que el autor la pruebe.

**Versión 1.0.0** (decidido por el autor el 27-12-2026): cuando esté todo, con la interfaz nueva aplicada y probada por él en el ordenador y en el móvil. Hasta entonces, 0.1.x; cada APK que se le entregue sube el número de versión.

## Fase 0. Preparar el terreno

- [x] Repositorio Git con la versión 0.1.1 sin cambios como primer commit.
- [x] Compilación de Linux y pruebas reproducidas en el equipo del autor.
- [ ] El autor comprueba a mano, con Thunderbird y una cuenta autorizada de pruebas, si IMAP y SMTP funcionan con el doble factor activado. Al autor, Thunderbird no se lo ha pedido (25-12-2026). Quedan sin comprobar las cuentas que lo tengan activado.

**Terminada cuando** la compilación funciona y se conoce el resultado del doble factor. Si IMAP no funciona con 2FA, se para y se replantea el proyecto.

## Fase 1. Resolver la duda del HTML

Prueba desechable, en una rama aparte.

- [x] Sin scripts, formularios ni recursos remotos. No hizo falta limpiar el HTML con `ammonia`: el visor no ejecuta nada y todas sus imágenes pasan por una función que decide Buzón (`_Factory`, en `lib/message.dart`). Rust descarta lo que atascaría la pantalla.
- [x] Mostrarlo con componentes de Flutter: `flutter_widget_from_html_core`, aceptado por el autor el 26-12-2026 frente a meter un navegador.
- [x] Probar con mensajes ficticios: texto con formato, tabla, boletín, imagen incrustada y HTML mal formado.
- [x] Llevarlo a la aplicación, con enlaces que se puedan pulsar.

**Terminada cuando** hay capturas de los cinco casos y una recomendación. Si el resultado no es aceptable, se comparan otras opciones antes de seguir, incluida Tauri.

## Fase 2. Corregir los ocho errores

- [x] De E1 a E8, según `docs/REVISION.md`. Faltan las comprobaciones manuales de `TESTING.md`.
- [x] Prueba que falla, arreglo y commit, de uno en uno.

**Terminada cuando** pasan las pruebas nuevas y las antiguas. La prueba `no_html` cambia con E3, porque hoy fija el comportamiento que se corrige.

## Fase 3. Motor con copia local

- [x] Servidor, puertos y certificados como configuración.
- [x] Servidor IMAP y SMTP falso para las pruebas.
- [x] Tipos propios en el puente, en lugar de JSON.
- [x] Sesión persistente con reconexión, una por cuenta y con límite de inicios de sesión.
- [x] SQLite cifrado (SQLCipher) para cabeceras, textos y estados. Una base por cuenta: al quitar la cuenta se borra entera.
- [x] Sincronización por UID: altas, bajas y cambios de estado. Primero los 200 mensajes más recientes de cada carpeta y, desde la fase 4, todos los demás.
- [x] Rust avisa a Flutter de los cambios. La interfaz lee solo de la copia local.
- [x] Modo de equipo compartido: no se escribe nada en disco y la sesión se cierra con la ventana o tras 5 minutos sin uso.
- [x] Equipo propio (pedido por el autor el 26-12-2026): se marca en cada aparato y, en Linux, Buzón sigue en segundo plano con un icono junto al reloj.
- [x] Equipo fijado como compartido con `/etc/buzon/compartido`, para la sala de profesores (acordado el 26-12-2026). Falta que Ansible cree el archivo.
- [x] `lib/main.dart` dividido por pantallas y tema en un archivo propio.

**Terminada cuando** la aplicación abre sin red mostrando lo último descargado, un mensaje ya leído se reabre sin conexión y las pruebas cubren un corte en mitad de la descarga.

## Fase 4. Uso diario

- [x] Varios destinatarios, CC y CCO.
- [x] Adjuntos: ver, guardar y enviar.
- [x] Borradores, en la carpeta del servidor. Se guardan solos.
- [x] Bandeja de salida, con 10 segundos para deshacer el envío. Sustituye a la pregunta de antes de enviar. Sin red, el mensaje espera y sale solo al volver.
- [x] Responder a todos.
- [x] Reenviar, con sus adjuntos. El texto va sin formato.
- [x] Correos programados (pedido por el autor el 25-12-2026), con el envío programado de la web de EducaMadrid (Roundcube 1.7.3 con el complemento `xemail_schedule`). Se programan, se ven y se cancelan; al cancelar uno vuelve a Borradores, para cambiarlo (27-12-2026).
- [x] Archivar y mover a la papelera, con deshacer. Sin borrado definitivo.
- [x] Android: deslizar un mensaje hacia la izquierda lo manda a la papelera y hacia la derecha lo archiva, con deshacer (pedido por el autor el 26-12-2026).
- [x] Eliminar del todo un mensaje desde la papelera, y vaciarla, siempre con confirmación (decidido por el autor el 26-12-2026).
- [x] Bajar el tope de adjuntos a lo que admite el servidor: 10 MB (M17 de `REVISION.md`).
- [x] Seleccionar varios mensajes para archivarlos, moverlos, mandarlos a la papelera o marcarlos (idea del autor, 26-12-2026). En Android, manteniendo pulsado; en el ordenador, con Ctrl y Mayús.
- [x] Mover un mensaje a cualquier carpeta, no solo a Archivo, Entrada y Papelera. En el ordenador, también arrastrándolo a la carpeta (idea del autor, 26-12-2026).
- [x] En el ordenador, archivar y papelera en la ficha al pasar el ratón: hace lo que deslizar en el móvil.
- [x] Descargar todos los mensajes, poco a poco y empezando por los más recientes (decidido por el autor, 26-12-2026). La lista, entera en todos los equipos. El contenido con sus adjuntos, solo en un equipo propio: hasta 2 GB por cuenta en el ordenador y hasta 300 MB en el móvil, y ahí solo con wifi. En uno compartido se baja al abrir cada mensaje.
- [x] Buscar en todo el correo, también en el texto de los mensajes.
- [x] Notificaciones en Linux: al momento, mientras Buzón esté abierto o en segundo plano. Solo en un equipo propio, para no enseñar remitentes en uno compartido. Al terminarlas, enseñar al autor cómo quedan y el icono de la bandeja (pedido el 26-12-2026).
- [x] Mensajes sin leer en el icono (pedido por el autor el 26-12-2026): en Linux, junto al reloj y en la barra de ventanas. En Android el número lo pone cada móvil según los avisos que haya, y Buzón le dice de cuántos correos habla cada uno. En Windows, el mismo sobre con número cuando exista esa versión: allí hay que elegir el dibujo claro u oscuro según la barra.
- [x] Atajos de teclado en el ordenador. **F1** los enseña.

**Terminada cuando** el autor puede usarla una semana con su cuenta de pruebas sin abrir la web.

Pedido por el autor tras la primera prueba con su cuenta (25-12-2026), sin orden decidido:

- [x] Ver todas las carpetas, incluidas Archivo y Papelera.
- [x] Adjuntos recibidos: ver, abrir y guardar.
- [x] Que la lista se actualice sola. Que los cambios lleguen al momento exige la sesión persistente de la fase 3.
- [x] Varias cuentas de EducaMadrid a la vez, con todas las entradas juntas.
- [x] Recordar las cuentas y sus contraseñas en el almacén seguro del sistema, solo si se marca al entrar.
- [x] Ver los contactos sin tener que exportar el VCF a mano.
- [x] Con varias cuentas, traer los contactos una sola vez (idea del autor, 26-12-2026). Las libretas de casi todas sus cuentas son iguales, porque Ágora las repone cada día y las sincroniza si hay cambios. Basta con que se traigan bien desde una cuenta y sirvan para todas; si falla, se prueba con la siguiente. Una libreta vacía no se copia a las demás. No hace falta unir libretas: Ágora borra y repone la libreta entera en cada cambio, así que ninguna cuenta tiene contactos propios.

## Fase 5. Diseño definitivo

- [x] Aplicar `docs/DISENO.md` en claro y oscuro.
- [x] Número de mensajes sin leer en cada carpeta. La lista ya se descarga entera, así que la cuenta puede ser exacta.
- [x] Aplicar el diseño que dictó el autor, cerrado el 27-12-2026: tres columnas, correos en tarjetas agrupadas por fecha, lectura y redacción en la tercera columna, Ajustes y Contactos nuevos, y lo mismo en el móvil. Sustituye a «Por responder», «Para leer» y «Avisos».
- [x] Modo claro, oscuro (azul noche) o como el sistema, desde la luna.
- [x] Marcas de respondido y bandera; carpetas «Sin leer» y «Marcados».
- [x] Conversación plegada en la lectura, solo por las cabeceras del mensaje, nunca por el asunto.
- [x] Adjuntos con icono por tipo, miniatura de las imágenes y «Guardar todo».
- [x] Menú con el botón derecho; en el móvil, al seleccionar.
- [x] Editar un envío programado sin cancelarlo antes: cuándo sale, de, para, asunto, texto y adjuntos (pedido por el autor el 27-12-2026).
- [x] Vista por fecha.
- [x] Firma de cada cuenta: se trae de la web la primera vez y se cambia en Ajustes (pedida por el autor el 27-12-2026).
- [x] Al mover, explicar por qué un mensaje no puede ir a la carpeta de otra cuenta. Si se eligen de varias, van los que pueden y los demás siguen seleccionados (27-12-2026).
- [x] Visto bueno del autor en el ordenador y en el móvil (27-12-2026). Con él, versión 1.0.0.

## Versión 1.1.0 (publicada el 28-12-2026)

Pedida por el autor el 27-12-2026, mientras usa unos días la 1.0.2. Sobre todo, que Windows haga lo mismo que Linux.

- [x] Windows: abrir los enlaces de los mensajes en el navegador predeterminado (M20).
- [x] Windows: abrir los adjuntos con el programa del sistema, solo los tipos que ya se abren en Linux.
- [x] Windows: avisos de correo nuevo, al momento y con el mismo ajuste de cuánto enseñan.
- [x] Windows: icono junto al reloj, con el número de mensajes sin leer, para seguir en segundo plano al cerrar la ventana.
- [x] Windows: la versión portable, en un solo archivo (pedido por el autor el 27-12-2026).
- [ ] Windows: probarlo con una cuenta real, el instalador y la portable, también en un equipo que no deje instalar programas. Lo tiene que hacer el autor.
- [x] En todas: botones **Responder** y **Eliminar** en el aviso de correo nuevo (pedido por el autor el 28-12-2026). Responder abre Buzón con la respuesta empezada; Eliminar lo manda a la papelera sin abrir la ventana.
- [x] Linux: añadir `xdg-utils` a lo que necesita el paquete de AUR. Sin él no se abren enlaces ni adjuntos.
- [ ] Corregir lo que el autor encuentre estos días con la 1.0.2.

Terminada cuando la demo de Windows abra enlaces y adjuntos, avise y siga en segundo plano, y el autor la dé por buena.

## Versión 1.2.0 (publicada el 29-12-2026)

Pedida por el autor el 29-12-2026.

- [x] Linux y Windows: al iniciar sesión en el equipo, Buzón se queda junto al reloj, sin ventana. Abierto desde el menú, sale con ella. En Plasma lo distingue solo, aunque la entrada se haya puesto a mano; en lo demás, por la orden `--segundo-plano`.
- [x] Linux y Windows: interruptor en Ajustes para ponerlo y quitarlo, solo en un equipo propio.
- [x] Android: el APK solo se deja instalar en móviles ARM de 64 bits (M21).
- [ ] Confirmar lo primero reiniciando un equipo de verdad. Lo tiene que hacer el autor.

## Fase 6. Lo que la diferencia

- [ ] Modo proyector: una tecla oculta remitentes y textos.
- [ ] Aviso para usar CCO con muchos destinatarios externos.
- [ ] Aplazar según el horario del docente.
- [ ] Idea del autor (27-12-2026), sin decidir: preparar borradores de respuesta con un asistente de IA. Quien lo haga no recibiría la dirección de quien escribe; el resto del mensaje no sería anónimo. Apagado de serie, con el texto a la vista antes de que salga y sin poder enviar nada. Los mensajes del alumnado y las familias llevan datos personales: antes, consultarlo con protección de datos.
- [x] Android: compilación y mismas funciones que en Linux, comprobadas en el emulador.
- [x] Android: sincronización periódica y notificaciones, también con Buzón cerrado (lo espera el autor, 26-12-2026). Sin servidor propio no hay aviso inmediato: decidido mirar cada cierto tiempo, no quedarse siempre activo. Cada 15 minutos, el mínimo de Android, que puede retrasarlo con el móvil en reposo; solo con red y sin batería baja. Con un interruptor para apagarlo (aceptado por el autor).
- [x] Windows, en dos versiones (pedido por el autor el 26-12-2026): instalable y portable, una carpeta que se abre sin instalar nada. La portable le interesa para ordenadores donde no se pueden instalar programas. Las dos se compilan en GitHub desde la 1.0.1, con las bibliotecas de Visual C++ y un instalador que no pide administrador, y una prueba comprueba que se abren (27-12-2026). Lo que le falta para igualar a Linux está en «Siguiente versión».

## Preguntas abiertas para el autor

1. ¿Se añaden a las sugerencias las personas que te han escrito?

Resueltas el 27-12-2026: es para cualquier docente, con el repositorio público y licencia GPL-3.0.
