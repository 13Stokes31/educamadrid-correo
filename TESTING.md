# Comprobaciones manuales

Lo que las pruebas automáticas no pueden confirmar. Marca cada casilla al verificarla y anota la fecha y la plataforma.

## Con la demo

Compila con `./compilar.sh linux`, abre `build/linux/x64/release/bundle/buzon` y pulsa **Probar con datos ficticios**.

- [ ] **E1.** Redactar, escribir algo y volver atrás: pregunta si se descarta. «Seguir escribiendo» conserva el texto. Sin escribir nada, sale sin preguntar.
- [ ] **E4.** El correo «Confirma tu contraseña» muestra `malo@example.net` y la etiqueta «Externo», no «Jefatura».
- [ ] **E5.** En «Nuevas lecturas para el trimestre» se avisa de que la respuesta irá a `prestamos@example.org`, y **Responder** rellena esa dirección.
- [ ] **E7.** Al abrir «Reunión de coordinación» desaparece su punto. «Marcar como no leído» cierra el mensaje y lo recupera.
- [ ] Todo lo anterior con la ventana estrecha, como en un móvil.

## Con una cuenta de pruebas autorizada

Hazlo tú: ninguna prueba automática se conecta a EducaMadrid. Usa mensajes sin datos del alumnado.

- [ ] Se puede entrar y se ven Entrada y Enviados.
- [ ] **E2 y E3.** Un mensaje con formato, un boletín y uno con un `.txt` adjunto muestran el texto correcto.
- [ ] **E6.** Responder a un mensaje propio: en la web y en Thunderbird aparece en la misma conversación. El `Message-ID` recibido y el de la copia de Enviados coinciden, y no hay copias duplicadas.
- [ ] **E7.** Un mensaje abierto en Buzón aparece leído en la web, y «Marcar como no leído» también se refleja allí.
- [ ] **E8.** Con la contraseña mal escrita, el aviso habla de la contraseña. Sin red, habla de la conexión.
