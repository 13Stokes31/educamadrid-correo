# Plan de trabajo

Propuesta de la revisión. El autor puede cambiar el orden. No se empieza una fase sin su visto bueno.

## Fase 0. Preparar el terreno

- [x] Repositorio Git con la versión 0.1.1 sin cambios como primer commit.
- [x] Compilación de Linux y pruebas reproducidas en el equipo del autor.
- [ ] El autor comprueba a mano, con Thunderbird y una cuenta autorizada de pruebas, si IMAP y SMTP funcionan con el doble factor activado. Al autor, Thunderbird no se lo ha pedido (25-12-2026). Quedan sin comprobar las cuentas que lo tengan activado.

**Terminada cuando** la compilación funciona y se conoce el resultado del doble factor. Si IMAP no funciona con 2FA, se para y se replantea el proyecto.

## Fase 1. Resolver la duda del HTML

Prueba desechable, en una rama aparte.

- [ ] Limpiar el HTML en Rust, por ejemplo con `ammonia`: sin scripts, formularios ni recursos remotos.
- [ ] Mostrarlo en Linux con componentes de Flutter.
- [ ] Probar con mensajes ficticios: texto con formato, tabla, boletín, imagen incrustada y HTML mal formado.

**Terminada cuando** hay capturas de los cinco casos y una recomendación. Si el resultado no es aceptable, se comparan otras opciones antes de seguir, incluida Tauri.

## Fase 2. Corregir los ocho errores

- [x] De E1 a E8, según `docs/REVISION.md`. Faltan las comprobaciones manuales de `TESTING.md`.
- [x] Prueba que falla, arreglo y commit, de uno en uno.

**Terminada cuando** pasan las pruebas nuevas y las antiguas. La prueba `no_html` cambia con E3, porque hoy fija el comportamiento que se corrige.

## Fase 3. Motor con copia local

- [ ] Servidor, puertos y certificados como configuración.
- [ ] Servidor IMAP y SMTP falso para las pruebas.
- [ ] Tipos propios en el puente, en lugar de JSON.
- [ ] Sesión persistente con reconexión, una por cuenta y con límite de inicios de sesión.
- [ ] SQLite cifrado para cabeceras, textos y estados. Una base por cuenta: al quitar la cuenta se borra entera.
- [ ] Sincronización por UID: altas, bajas y cambios de estado.
- [ ] Rust avisa a Flutter de los cambios. La interfaz lee solo de la copia local.
- [ ] Modo de equipo compartido, sin nada en disco.
- [ ] `lib/main.dart` dividido por pantallas y tema en un archivo propio.

**Terminada cuando** la aplicación abre sin red mostrando lo último descargado, un mensaje ya leído se reabre sin conexión y las pruebas cubren un corte en mitad de la descarga.

## Fase 4. Uso diario

- [x] Varios destinatarios, CC y CCO.
- [x] Adjuntos: ver, guardar y enviar.
- [ ] Borradores.
- [ ] Bandeja de salida, con unos segundos para deshacer el envío.
- [x] Responder a todos.
- [ ] Reenviar.
- [ ] Correos programados (pedido por el autor el 25-12-2026), con el envío programado de la web de EducaMadrid. Lo que se sabe:
  - La web es Roundcube 1.7.3 y usa el complemento `xemail_schedule`. Envía el servidor, así que Buzón puede estar cerrado.
  - Los programados no se ven por IMAP. Para verlos: `xemail_schedule_get_scheduled_message_list`. Para borrarlos: `xemail_schedule_delete_scheduled_message`, con `message_id`.
  - Se programan al enviar desde la web, con estos campos en el formulario: `_xschedule-select` (minutos: `0` ahora, `5`, `10`, `15`, `30`, `60`, `120`, `360`; `X` a una hora concreta), `_xschedule-time` (con `X`, la fecha en UTC como la da `toUTCString()` de JavaScript), `_xschedule-timezone` (`auto`) y `_xschedule-input` (la fecha que se ve, `25-12-2026 23:40`).
  - Límites: 2048 caracteres entre Para, CC y CCO, días bloqueados que publica la propia web (`xemail_schedule_blocked_dates`) y posibles fallos con adjuntos muy grandes.
  - Usa la misma entrada que los contactos: primero hay que comprobar esa con una cuenta real.
- [x] Archivar y mover a la papelera, con deshacer. Sin borrado definitivo.
- [ ] Buscar en todo el correo.
- [ ] Notificaciones en Linux.
- [ ] Atajos de teclado.

**Terminada cuando** el autor puede usarla una semana con su cuenta de pruebas sin abrir la web.

Pedido por el autor tras la primera prueba con su cuenta (25-12-2026), sin orden decidido:

- [x] Ver todas las carpetas, incluidas Archivo y Papelera.
- [x] Adjuntos recibidos: ver, abrir y guardar.
- [x] Que la lista se actualice sola. Que los cambios lleguen al momento exige la sesión persistente de la fase 3.
- [x] Varias cuentas de EducaMadrid a la vez, con todas las entradas juntas.
- [x] Recordar las cuentas y sus contraseñas en el almacén seguro del sistema, solo si se marca al entrar.
- [x] Ver los contactos sin tener que exportar el VCF a mano. Falta probarlo con una cuenta real.

## Fase 5. Diseño definitivo

- [x] Aplicar `docs/DISENO.md` en claro y oscuro.
- [ ] Número de mensajes sin leer en cada carpeta. Hoy solo se descargan los últimos 50 y la cuenta podría ser falsa.
- [ ] «Por responder», «Para leer» y «Avisos» con reglas visibles.
- [x] Vista por fecha. El botón «Grupos o Fecha» llegará con los grupos.

## Fase 6. Lo que la diferencia

- [ ] Modo proyector: una tecla oculta remitentes y textos.
- [ ] Aviso para usar CCO con muchos destinatarios externos.
- [ ] Aplazar según el horario del docente.
- [x] Android: compilación y mismas funciones que en Linux, comprobadas en el emulador.
- [ ] Android: sincronización periódica y notificaciones.
- [ ] Windows.

## Preguntas abiertas para el autor

1. ¿Es para uso propio, para el centro o para cualquier docente?
2. ¿La vista inicial será por grupos o por fecha?
3. ¿Se añaden a las sugerencias las personas que te han escrito?
4. ¿Qué licencia tendrá el proyecto?
