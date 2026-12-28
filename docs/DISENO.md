# Diseño

Lo dictó el autor pieza a pieza el 26-12-2026, sobre ideas de Hylki y Nimbra, y quedó cerrado el 27-12-2026. Sustituye a «Correo aéreo 2». De esos programas se toman ideas, no código ni dibujos. Las capturas de `docs/diseno/` son de la aplicación, con datos ficticios.

| Captura | Contenido |
|---|---|
| `ordenador-claro.png`, `ordenador-oscuro.png` | Las tres columnas |
| `movil-claro.png`, `movil-oscuro.png` | La lista en el móvil |
| `movil-mensaje.png` | Lectura en el móvil |
| `movil-carpetas.png` | Carpetas en el móvil |

## Idea

Lo mismo en el ordenador y en el móvil, con los mismos iconos. Lo que se pulsa es redondo; lo que contiene algo es una tarjeta con esquinas de 12 px. Nada se mueve de sitio al cambiar de estado: lo que aparece va por encima.

## Pantallas

**Lateral** (232 px; en el móvil, un cajón de 304). De arriba abajo:

1. **Cuentas**, si hay más de una: «Todas» y cada una con su color.
2. **Bandeja:** Entrada, Sin leer y Marcados. La marca de Sin leer es la misma barra que llevan los correos, y la de Marcados, la misma bandera.
3. **Carpetas:** Enviados, Programados, Borradores, Archivo, las del usuario, Correo no deseado y Papelera.
4. **Espacio** (pedido por el autor el 27-12-2026): justo encima de los tres iconos, una línea por cuenta con su avatar, una barra con lo ocupado y lo que queda libre. Con «Todas» salen todas; al elegir una, la suya, con el mismo aspecto. Desde el 90 % se pone roja. Las cifras de lo ocupado salen al pasar el ratón. Mientras se pregunta, la barra vacía guarda el sitio.
5. Al pie, sin nombre pero con descripción: Ajustes, Contactos y la luna (claro, oscuro o como el sistema).

**Lista** (366 px). Cabecera con el nombre de la carpeta y, debajo, de qué cuenta es; una lupa que se convierte en buscador. Los correos van agrupados en Hoy, Ayer, Esta semana, Este mes y, después, por meses. Cada tarjeta ocupa siempre lo mismo:

- Tres líneas: quién, asunto y principio del texto, con puntos suspensivos si no caben.
- Barra azul en todo el lado izquierdo si está sin leer.
- A la derecha, la hora, «Ayer» o la fecha como 30/12/2026; debajo, el clip; y al final, la flecha de respondido y la bandera.
- Con todas las cuentas juntas, un aro y una etiqueta con el color y el nombre de la suya.

El lápiz de redactar va abajo a la derecha. La tira de los mensajes sin enviar sale al pie de la lista, por encima, solo si los hay.

**Lectura.** Barra con responder, responder a todos, reenviar, archivar, papelera y tres puntos. El mensaje va en una ficha con la cabecera azul. Los anteriores de la conversación, plegados encima en una línea cada uno, y si son muchos, en «N mensajes anteriores». Los adjuntos, en una franja al pie, con el icono de su tipo o la miniatura de la imagen y «Guardar todo».

**Redactar, responder y reenviar.** La misma pantalla, en la tercera columna. Enviar es un botón redondo. Cada persona es una ficha; un grupo, una sola con su número, que al pulsarla enseña quién hay dentro. El mensaje al que se responde va plegado debajo.

**Firma** (pedida por el autor el 27-12-2026). En Ajustes, una tarjeta con una línea por cuenta que abre su ficha: el texto, si se pone y **Traer la de la web**. Al redactar va debajo del cursor, separada por una raya, y cambia con la cuenta que envía si no se ha tocado.

**Botón derecho.** Tres bloques: responder y reenviar; leído y bandera; mover, archivar y papelera, con su tecla a la derecha. No abre el correo. En el móvil, mantener pulsado selecciona, y los tres puntos abren el mismo menú.

**Deslizar (Android).** A la derecha archiva, en verde; a la izquierda, a la papelera, en rojo.

## Colores

| Uso | Claro | Oscuro («Azul noche») |
|---|---|---|
| Texto | `#16202C` | `#E8EDF4` |
| Texto secundario | `#55606E` | `#9FADBF` |
| Cabeceras y ventanas | `#FFFFFF` | `#172233` |
| Fondo de la lista | `#F6F8FB` | `#111A28` |
| Fondo de la lectura | `#EDF1F6` | `#0D1521` |
| Tarjeta | `#FFFFFF` | `#1C293C` |
| Lateral | `#E3ECF5` | `#14202F` |
| Elegido en el lateral y en la lista | `#CDDEEE` | `#29405D` |
| Lo que se pulsa, y la barra de sin leer | `#0B5CAB` | `#7DB8F2` |
| Texto sobre lo anterior | `#FFFFFF` | `#0C1A29` |
| Ficha del mensaje abierto | `#0B5CAB` | `#1B5796` |
| Archivar | `#1F7A45` | `#7FD3A0` |
| Papelera y avisos | `#B3372B` | `#FF9D92` |
| Persona o grupo | `#EAF2FB` | `#22344C` |
| Coincidencia al buscar | `#FFE08A` | `#7A5A10` |

Todos van en `lib/theme.dart`. Ninguna pantalla escribe un color a mano. Los correos que traen sus propios colores se enseñan sobre papel blanco también en oscuro.

## Letra

Geist, incluida en la aplicación para que no se descargue de internet. Licencia SIL Open Font.

| Uso | Tamaño |
|---|---|
| Asunto abierto | 22 en ordenador, 23 en móvil |
| Cuerpo del mensaje | 15 en ordenador, 16 en móvil, interlineado 1,55 |
| Lateral | 14 en ordenador, 16 en móvil |
| Datos secundarios | 12-13 |

## Animaciones

El autor las pidió más rápidas que las de Flutter y después, un término medio (27-12-2026). Están todas en `Pace`, en `lib/theme.dart`.

| | De Flutter | Buzón |
|---|---|---|
| Cambiar de pantalla | 450 ms en Android, 300 en Linux | 280 ms |
| Cajón de las carpetas | unos 300 ms | 230 ms |
| Abrir y cerrar un correo o redactar | ninguna | 260 ms en el móvil, 180 en el ordenador |
| Cambiar de carpeta o de cuenta | ninguna | 160 ms |
| Avisos al pie | 250 ms | 200 ms |
| Preguntas y menús | 150 y 100 ms | 125 y 85 ms |
| Deslizar un correo | 200 ms, y 300 en cerrar el hueco | 165 y 225 ms |
| Claro y oscuro | 200 ms | 160 ms |

En el móvil, un correo entra desde la derecha y redactar sube desde abajo; al cerrarlos se van por donde vinieron. En el ordenador aparecen en su columna. Si el sistema tiene las animaciones quitadas, estas dos y el cambio de carpeta son de golpe.

El cajón es propio (`lib/side_drawer.dart`) porque el de Flutter no deja cambiar su velocidad.

## Icono

Un sobre azul oscuro sobre un cuadrado blanco de esquinas redondeadas, el mismo en Android, Linux y Windows (pedido por el autor el 26-12-2026).

- **Azul `#084981`:** el tono del logotipo de EducaMadrid (`#0D77D1`), más oscuro. El dibujo es propio: Buzón es independiente y no usa su logotipo.
- **Originales:** `tool/icono/buzon.svg` y `buzon-pequeno.svg`, con menos margen para tamaños de menos de 40 píxeles. `tool/icono/generar.sh` crea los demás archivos.
- **Android:** la forma del fondo la pone cada móvil. En la barra de estado, el sobre va de un solo color, como pide el sistema.
- **Linux:** el azul sale en la barra de ventanas, el menú y los avisos. El de la barra de ventanas lleva encima los mensajes sin leer.
- **Junto al reloj (pedido por el autor):** un sobre de línea fina, sin fondo y solo con la raya del cierre, como los demás iconos del panel. Arriba a la derecha, una circunferencia, sin rellenar, con los mensajes sin leer de Entrada, sumando todas las cuentas: el número exacto hasta 99 y después «99+». El sobre no cambia de sitio ni de tamaño: el número solo se le pone encima. Dentro se ve el color de la barra, y el escritorio pinta las líneas y el número claros u oscuros. Los dibuja `tool/icono/bandeja.py`. En Windows irá el mismo. En Windows es el mismo dibujo, con el círculo y el número algo mayores, porque allí mide 16 píxeles.

## Accesibilidad

- Contraste mínimo de 4,5 en texto normal.
- Todo se puede usar con teclado y el foco se ve.
- Los iconos sin texto llevan descripción.
- La interfaz aguanta el tamaño de letra del sistema al 200 %.
- El color nunca es la única señal: lo pendiente también se distingue por grosor o texto.
