# Cómo empezar con Claude Code

## 1. Qué hay en esta carpeta

- El código de Buzón 0.1.1, sin cambios.
- `docs/`: la revisión, el plan, el diseño y las pruebas.
- `CLAUDE.md`: sustituye al original, que sigue en tu ZIP de la 0.1.1.

## 2. Guárdala en Git

Descomprime el ZIP y ejecuta dentro de la carpeta `Buzon`:

```sh
git init -b main
git add .
git commit -m "Buzón 0.1.1 con revisión, plan y diseño"
```

## 3. Comprueba el doble factor

Hazlo tú, sin Claude Code. Configura en Thunderbird una cuenta autorizada de pruebas que tenga el doble factor activado:

- IMAP: `imap.educa.madrid.org`, puerto 993, SSL/TLS.
- SMTP: `smtp01.educa.madrid.org`, puerto 465, SSL/TLS.
- Usuario sin `@educa.madrid.org`.

Prueba a leer y a enviarte un mensaje. Anota si funciona. Si no funciona, no sigas con el desarrollo hasta decidir qué hacer.

## 4. Abre Claude Code

En la carpeta del proyecto ejecuta `claude` y pega los mensajes de uno en uno. No pases al siguiente hasta estar conforme.

### Mensaje 1. Comprobar

```text
Lee CLAUDE.md, README.md y los documentos de docs/. No cambies nada todavía.
Compila en Linux, pasa todas las comprobaciones y dime qué funciona y qué falla.
Si falta alguna herramienta, dime qué instalar en Arch y espera.
```

### Mensaje 2. HTML en Linux

```text
Haz la fase 1 de docs/PLAN.md en una rama llamada prueba-html.
Es una prueba desechable: no la mezcles con main.
Propón primero las dependencias y espera mi visto bueno.
Al terminar, enséñame las capturas y dime si recomiendas seguir con Flutter.
```

### Mensaje 3. Errores

```text
Empieza la fase 2 de docs/PLAN.md. Corrige solo E1.
Escribe primero una prueba que falle, enséñamela, haz el arreglo y pasa
todas las comprobaciones. Explícame el cambio en pocas líneas y espera.
```

Repite el mensaje con E2, E3 y así hasta E8. Para E2, E5 y M1 ya hay pruebas escritas en `docs/pruebas_revision.rs`.

### Mensaje 4. Motor nuevo

```text
Prepara la fase 3 de docs/PLAN.md, pero no escribas código.
Quiero un documento docs/MOTOR.md con las tablas, los tipos que viajan entre
Rust y Dart, qué ocurre si se corta la red y cómo se prueba.
Compara async-imap con otras opciones y di cuál elegirías y por qué.
```

## 5. ChatGPT o Codex como revisor

Cuando una rama esté lista, pásale solo los cambios:

```sh
git diff main...HEAD > cambios.diff
```

```text
Revisa estos cambios de forma crítica. No reescribas el código.
Señala errores, riesgos de seguridad y pruebas que falten, con archivo y línea.
Di también si algún cambio se sale de la tarea.
```

## Tres precauciones

- No escribas tu contraseña de EducaMadrid en Claude Code ni en ningún archivo.
- No metas en el proyecto correos ni contactos reales.
- Lee lo que te pida autorizar antes de aceptar.
