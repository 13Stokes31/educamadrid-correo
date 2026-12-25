# Comprobaciones manuales

Lo que las pruebas automáticas no pueden confirmar. Marca cada casilla al verificarla y anota la fecha y la plataforma.

## Con la demo

Compila con `./compilar.sh linux`, abre `build/linux/x64/release/bundle/buzon` y pulsa **Probar con datos ficticios**.

- [ ] **E1.** Redactar, escribir algo y volver atrás: pregunta si se descarta. «Seguir escribiendo» conserva el texto. Sin escribir nada, sale sin preguntar.
- [ ] **E4.** El correo «Confirma tu contraseña» muestra `malo@example.net` y la etiqueta «Externo», no «Jefatura».
- [ ] **E5.** En «Nuevas lecturas para el trimestre» se avisa de que la respuesta irá a `prestamos@example.org`, y **Responder** rellena esa dirección.
- [ ] **E7.** Al abrir «Reunión de coordinación» desaparece su punto. «Marcar como no leído» cierra el mensaje y lo recupera.
- [ ] **Carpetas.** Se abren Archivo, Cursos y Papelera. En estrecho, desde **Carpetas**.
- [ ] **Adjuntos.** En «Recogida de material», **Abrir** enseña `Material.txt` en el editor del sistema y **Guardar** lo deja donde elijas. Al guardarlo otra vez en el mismo sitio, pregunta antes de reemplazar.
- [ ] **Mover.** **Archivar** quita el mensaje de Entrada y **Deshacer** lo devuelve. Sin deshacer, a los seis segundos está en Archivo.
- [ ] Todo lo anterior con la ventana estrecha, como en un móvil.

## Con una cuenta de pruebas autorizada

Hazlo tú: ninguna prueba automática se conecta a EducaMadrid. Usa mensajes sin datos del alumnado.

Primera prueba del autor con su cuenta: 25-12-2026, Linux.

- [x] Se puede entrar y se ven Entrada y Enviados.
- [ ] **E2 y E3.** Un mensaje con formato, un boletín y uno con un `.txt` adjunto muestran el texto correcto. Los boletines que el autor tiene en la papelera ya se pueden abrir.
- [x] **E4.** Los remitentes de fuera llevan «Externo».
- [x] **E6.** Enviarse un mensaje y responderlo: los dos salen en la misma conversación y la copia aparece una sola vez en Enviados.
- [ ] **E6.** El `Message-ID` del mensaje recibido y el de la copia de Enviados coinciden (en Thunderbird, Ctrl+U en cada uno).
- [x] **E7.** Un mensaje abierto en Buzón aparece leído en la web, y «Marcar como no leído» también se refleja allí.
- [x] **E8.** Con la contraseña mal escrita, el aviso habla de la contraseña. Sin red, habla de la conexión.
- [ ] **Carpetas.** Salen las mismas que en la web, con sus tildes. Entrada, Enviados, Archivo y Papelera se reconocen y no aparecen repetidas.
- [ ] **Adjuntos.** Un PDF y una foto recibidos se abren y se guardan bien.
- [ ] **Actualización.** Un mensaje marcado como leído en la web cambia en Buzón al volver a la ventana, sin pulsar Actualizar (si ha pasado medio minuto desde la última vez).
- [ ] **Mover.** Con un mensaje de prueba: archivarlo, llevarlo a la papelera y devolverlo a Entrada. La web refleja cada paso y no queda ninguna copia.
- [ ] **Cerrar.** Mover un mensaje de prueba y cerrar la ventana enseguida: la web refleja el cambio.
