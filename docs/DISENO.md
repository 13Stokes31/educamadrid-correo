# Diseño: Correo aéreo 2

Estilo elegido por el autor entre las propuestas. Las capturas de `docs/diseno/` son la referencia visual, no una lista de funciones ya hechas. El nombre «Valija», las personas y los correos que aparecen son de ejemplo: la aplicación se llama Buzón.

| Captura | Contenido |
|---|---|
| `ordenador-claro.png`, `ordenador-oscuro.png` | Bandeja en tres columnas |
| `movil-claro.png`, `movil-oscuro.png` | Bandeja en el móvil |
| `movil-mensaje.png` | Lectura en el móvil |
| `movil-por-fecha.png` | Vista cronológica en oscuro |

## Idea

Papel de correo aéreo: fondos fríos, tinta azul marino, azul y rojo como acentos. Dos señas de identidad:

- **Sello:** el remitente aparece como un sello cuadrado con el borde dentado y sus iniciales.
- **Franja:** rayas diagonales rojas, blancas y azules, solo en el borde superior.

## Colores

| Uso | Claro | Oscuro |
|---|---|---|
| Fondo | `#E3EBF6` | `#0C1322` |
| Panel | `#F4F7FC` | `#141D30` |
| Ficha | `#FFFFFF` | `#1D2842` |
| Texto | `#14203A` | `#E7EDF9` |
| Texto secundario | `#4A5874` | `#A8B5CE` |
| Línea | `#CFDAE9` | `#303E5C` |
| Acción principal | `#2149C1` | `#AFC5FF` |
| Texto sobre la acción | `#FFFFFF` | `#0B2164` |
| Selección | `#D3E0FF` | `#2C4180` |
| Texto sobre la selección | `#12286E` | `#DCE6FF` |
| Aviso y papelera | `#B02C25` | `#FF9A90` |
| Archivar, al deslizar | `#1F7A45` | `#86D6A4` |
| Franja, rojo | `#C2362E` | `#E0564C` |
| Franja, azul | `#2149C1` | `#5F86F5` |
| Franja, blanco | `#FFFFFF` | `#E8EEF8` |

Todos van en un único archivo de tema. Ninguna pantalla escribe un color a mano.

## Letra

Schibsted Grotesk, incluida en la aplicación para que no se descargue de internet.

| Uso | Tamaño y grosor |
|---|---|
| Asunto abierto | 36 en ordenador, 28 en móvil, 800 |
| Título de pantalla | 26 en ordenador, 30 en móvil, 800 |
| Título de grupo | 16-17, 700 |
| Remitente | 16, 700 si espera respuesta, 600 si no |
| Cuerpo del mensaje | 17, 400, interlineado 1,55 |
| Asunto en la lista | 14, 400 |
| Hora | 13, 400 |

## Formas

- Lista en fichas agrupadas, con 3 px de separación. Las esquinas exteriores del grupo miden 16 y las interiores 5.
- Zonas táctiles de 44 px como mínimo.
- Sin sombras, salvo el botón flotante del móvil.

## Icono

Un sobre azul oscuro sobre un cuadrado blanco de esquinas redondeadas, el mismo en Android, Linux y Windows (pedido por el autor el 26-12-2026).

- **Azul `#084981`:** el tono del logotipo de EducaMadrid (`#0D77D1`), más oscuro. El dibujo es propio: Buzón es independiente y no usa su logotipo.
- **Originales:** `tool/icono/buzon.svg` y `buzon-pequeno.svg`, con menos margen para tamaños de menos de 40 píxeles. `tool/icono/generar.sh` crea los demás archivos.
- **Android:** la forma del fondo la pone cada móvil. En la barra de estado, el sobre va de un solo color, como pide el sistema.
- **Linux:** el azul sale en la barra de ventanas, el menú y los avisos. El de la barra de ventanas lleva encima los mensajes sin leer.
- **Junto al reloj (pedido por el autor):** un sobre de línea fina, sin fondo y solo con la raya del cierre, como los demás iconos del panel. Arriba a la derecha, una circunferencia, sin rellenar, con los mensajes sin leer de Entrada, sumando todas las cuentas: el número exacto hasta 99 y después «99+». El sobre no cambia de sitio ni de tamaño: el número solo se le pone encima. Dentro se ve el color de la barra, y el escritorio pinta las líneas y el número claros u oscuros. Los dibuja `tool/icono/bandeja.py`. En Windows irá el mismo.

## Pantallas

**Ordenador.** Buscador arriba, carpetas a la izquierda, lista en el centro y lectura a la derecha. Respuesta rápida bajo el mensaje.

**Móvil.** Buscador en forma de píldora, lista, botón flotante para redactar y barra inferior. Al tocar un correo se abre a pantalla completa.

## Comportamiento

- **Grupos o Fecha:** un botón cambia la ordenación de la lista.
- **Mover a:** cambia el correo de grupo con un toque.
- **Deshacer:** disponible tras archivar, eliminar o responder.
- **Avisos** aparece plegado en el móvil.

### Reglas de los grupos

Propuesta sin inteligencia artificial. El usuario debe poder ver por qué un correo está en un grupo.

1. **Lo que decida el usuario** con «Mover a» manda sobre las demás reglas.
2. **Avisos:** el mensaje lleva cabeceras de envío automático o de lista, como `List-Id`, `List-Unsubscribe` o `Auto-Submitted`.
3. **Por responder:** va dirigido al usuario en Para, no es automático y no está contestado.
4. **Para leer:** todo lo demás.

Al responder, el correo sale de «Por responder».

La decisión del usuario se guardaría en el servidor con palabras clave de IMAP, si la carpeta las admite. Hay que comprobarlo en EducaMadrid. Si no las admite, se guarda en local y se avisa de que no se comparte entre dispositivos.

## Cambios sobre las capturas

Aplicados el 25-12-2026, con el visto bueno del autor:

- La franja está solo en el mensaje abierto y en la entrada, no en la lista.
- En Linux, se respeta el modo claro u oscuro del sistema. La versión de ordenador se dibujó con ideas de Windows, y Linux es la prioridad.
- La lista va por fecha hasta que las reglas de los grupos sean fiables.
- Se muestran la dirección real y la etiqueta «Externo», que no aparecen en las capturas.
- El lateral es más estrecho que en las capturas (188 px), por petición del autor.
- Con varias cuentas, cada una tiene un nombre corto sobre el color de una tinta de los sellos. Se ve en la lista conjunta, en el lateral y encima del asunto. El nombre va siempre escrito.
- Bajo el mensaje solo hay botones, «Responder» y «Responder a todos», sin barra para escribir, por petición del autor.
- Al redactar, cada destinatario es una ficha con su nombre, o nombre y dirección si no es un contacto. Un grupo es una sola ficha con su número de personas; al pulsarla se despliega debajo, con una línea a la izquierda, y se ve quién hay.
- Los adjuntos son fichas con un dibujo de color según el tipo, el nombre y el tamaño. Al pulsarlas se abren; la flecha los guarda.

## Accesibilidad

- Contraste mínimo de 4,5 en texto normal.
- Todo se puede usar con teclado y el foco se ve.
- Los iconos sin texto llevan descripción.
- La interfaz aguanta el tamaño de letra del sistema al 200 %.
- El color nunca es la única señal: lo pendiente también se distingue por grosor o texto.
