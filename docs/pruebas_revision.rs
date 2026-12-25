// Pruebas de la revisión de Buzón 0.1.1. Las cinco fallan con el código original.
//
// Uso: copia cada función dentro del módulo `tests` de rust/src/mail.rs cuando
// vayas a corregir ese error. Necesitan acceso a las funciones privadas
// `plain` y `summary`. Si el arreglo cambia sus nombres, adapta la prueba.

fn cuerpo(raw: &[u8]) -> Option<String> {
    plain(&mailparse::parse_mail(raw).unwrap())
}

// E2
#[test]
fn txt_incrustado_no_es_el_cuerpo() {
    let raw = b"Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/html\r\n\r\n<p>El examen es el jueves</p>\r\n--x\r\nContent-Type: text/plain; name=notas.txt\r\nContent-Disposition: inline; filename=notas.txt\r\n\r\nLISTA\r\n--x--\r\n";
    assert!(!cuerpo(raw).unwrap_or_default().contains("LISTA"));
}

// E2
#[test]
fn alternativa_vacia_no_se_muestra_en_blanco() {
    let raw = b"Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\n \r\n--x\r\nContent-Type: text/html\r\n\r\n<p>Hola</p>\r\n--x--\r\n";
    assert!(cuerpo(raw).is_none_or(|t| !t.trim().is_empty()));
}

// E2
#[test]
fn se_leen_todas_las_partes_de_texto() {
    let raw = b"Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nPrimera\r\n--x\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename=a.pdf\r\n\r\nxx\r\n--x\r\nContent-Type: text/plain\r\n\r\nSegunda\r\n--x--\r\n";
    assert!(cuerpo(raw).unwrap().contains("Segunda"));
}

// E5
#[test]
fn reply_to_llega_a_la_interfaz() {
    let raw = b"From: A <a@example.org>\r\nReply-To: b@example.org\r\nSubject: x\r\n\r\n";
    assert!(summary(raw, 1, false, false)
        .unwrap()
        .to_string()
        .contains("b@example.org"));
}

// M1. Si se decide otra forma de indicar «sin fecha», cambia la condición.
#[test]
fn sin_fecha_no_es_1970() {
    let raw = b"From: A <a@example.org>\r\nSubject: x\r\n\r\n";
    assert_ne!(summary(raw, 1, false, false).unwrap()["time"], 0);
}
