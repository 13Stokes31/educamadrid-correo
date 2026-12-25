use lettre::{
    message::header::ContentType, transport::smtp::authentication::Credentials, Message,
    SmtpTransport, Transport,
};
use mailparse::{MailAddr, MailHeader, MailHeaderMap, ParsedMail};
use rustls::{ClientConfig, ClientConnection, RootCertStore, StreamOwned};
use serde_json::{json, Value};
use std::{
    collections::hash_map::RandomState,
    hash::{BuildHasher, Hasher},
    net::{TcpStream, ToSocketAddrs},
    sync::Arc,
    time::Duration,
};

type Session = imap::Session<StreamOwned<ClientConnection, TcpStream>>;
const HOST: &str = "imap.educa.madrid.org";
const NETWORK: &str = "No se pudo acceder al buzón. Comprueba la red y el acceso desde España.";
const CHANGED: &str = "Ha cambiado la carpeta. Actualiza la lista.";
const HEADERS: &str = "(UID FLAGS BODY.PEEK[HEADER.FIELDS (DATE FROM SUBJECT TO CC REPLY-TO MESSAGE-ID REFERENCES IN-REPLY-TO)])";
// Mensajes anteriores que se citan como mucho al responder.
const THREAD: usize = 20;
const LIMIT: u32 = 8 * 1024 * 1024;
// Anchura sin límite práctico: las líneas las parte la pantalla, no el motor.
const LINE: usize = 100_000;
const WAIT: Duration = Duration::from_secs(20);

fn validate(user: &str, password: &str) -> Result<(), String> {
    if user.is_empty()
        || user.len() > 128
        || !user
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
        || password.is_empty()
        || password.contains(['\n', '\r', '\0'])
    {
        return Err("Comprueba el usuario y la contraseña.".into());
    }
    Ok(())
}

fn connect(user: &str, password: &str) -> Result<Session, String> {
    validate(user, password)?;
    let socket = (HOST, 993)
        .to_socket_addrs()
        .map_err(|_| NETWORK)?
        .find_map(|addr| TcpStream::connect_timeout(&addr, WAIT).ok())
        .ok_or(NETWORK)?;
    socket.set_read_timeout(Some(WAIT)).map_err(|_| NETWORK)?;
    socket.set_write_timeout(Some(WAIT)).map_err(|_| NETWORK)?;
    let roots = RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let config =
        ClientConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
            .with_safe_default_protocol_versions()
            .map_err(|_| NETWORK)?
            .with_root_certificates(roots)
            .with_no_client_auth();
    let tls = ClientConnection::new(Arc::new(config), HOST.try_into().map_err(|_| NETWORK)?)
        .map_err(|_| NETWORK)?;
    let mut client = imap::Client::new(StreamOwned::new(tls, socket));
    client.read_greeting().map_err(|_| NETWORK)?;
    client
        .login(user, password)
        .map_err(|_| "No se pudo iniciar sesión. Revisa las credenciales y el acceso IMAP.".into())
}

fn folder(s: &mut Session, sent: bool) -> Result<String, String> {
    if !sent {
        return Ok("INBOX".into());
    }
    let names = s.list(Some(""), Some("*")).map_err(|_| NETWORK)?;
    let mut fallback = None;
    for name in names.iter() {
        let path = name.name();
        if path.contains(['\r', '\n', '\0']) {
            continue;
        }
        if name.attributes().iter().any(|a|matches!(a,imap::types::NameAttribute::Custom(c) if c.trim_start_matches('\\').eq_ignore_ascii_case("sent"))){
            return Ok(path.into());
        }
        match path.to_ascii_lowercase().as_str() {
            "sent" | "inbox.sent" | "inbox/sent" | "enviados" | "sent items" | "sent messages" => {
                fallback = Some(path.to_owned())
            }
            _ => (),
        }
    }
    fallback.ok_or("No se ha identificado la carpeta de enviados.".into())
}

// Personas de esas cabeceras, sin las direcciones mal escritas.
fn people(headers: &[MailHeader<'_>], keys: &[&str]) -> Vec<Value> {
    let mut people = vec![];
    for key in keys {
        for h in headers.get_all_headers(key) {
            if let Ok(addrs) = mailparse::addrparse_header(h) {
                for addr in addrs.iter() {
                    let members = match addr {
                        MailAddr::Single(a) => std::slice::from_ref(a),
                        MailAddr::Group(g) => g.addrs.as_slice(),
                    };
                    for a in members {
                        if a.addr.parse::<lettre::Address>().is_ok() {
                            people.push(json!({"name":a.display_name.as_deref().unwrap_or(""),"email":a.addr}));
                        }
                    }
                }
            }
        }
    }
    people
}

// Identificadores `<...>` de una cabecera. Vienen de un correo ajeno: se descarta todo
// lo demás para que no puedan colar otras cabeceras en el mensaje que se envía.
fn message_ids(text: &str) -> Vec<String> {
    text.split('<')
        .filter_map(|t| t.split_once('>'))
        .filter(|(id, _)| id.contains('@') && id.bytes().all(|b| b.is_ascii_graphic()))
        .map(|(id, _)| format!("<{id}>"))
        .collect()
}

// Conversación a la que se une una respuesta: los mensajes anteriores y, al final, este.
fn thread(headers: &[MailHeader<'_>]) -> String {
    let ids = |key| message_ids(&headers.get_first_value(key).unwrap_or_default());
    let Some(own) = ids("Message-ID").pop() else {
        return String::new();
    };
    let mut all = ids("References");
    if all.is_empty() {
        all = ids("In-Reply-To");
    }
    all.push(own);
    all[all.len().saturating_sub(THREAD)..].join(" ")
}

fn new_message_id() -> String {
    // Cada `RandomState` trae claves aleatorias: basta para que no se repita.
    let random = || RandomState::new().build_hasher().finish();
    format!("<{:016x}{:016x}@educa.madrid.org>", random(), random())
}

fn summary(raw: &[u8], uid: u32, seen: bool, sent: bool) -> Option<Value> {
    let (headers, _) = mailparse::parse_headers(raw).ok()?;
    let shown: &[&str] = if sent { &["To", "Cc"] } else { &["From"] };
    let timestamp = headers
        .get_first_value("Date")
        .and_then(|d| mailparse::dateparse(&d).ok())
        .unwrap_or_default();
    Some(
        json!({"uid":uid,"seen":seen,"people":people(&headers, shown),
        "reply_to":people(&headers, &["Reply-To"]),"thread":thread(&headers),"time":timestamp,
        "subject":headers.get_first_value("Subject").unwrap_or_default()}),
    )
}

pub fn list(user: &str, password: &str, sent: bool) -> Result<String, String> {
    let mut s = connect(user, password)?;
    let path = folder(&mut s, sent)?;
    let info = s.examine(path).map_err(|_| NETWORK)?;
    let validity = info.uid_validity.ok_or(CHANGED)?;
    let n = info.exists;
    let mut items = vec![];
    if n > 0 {
        let first = n.saturating_sub(if sent { 99 } else { 49 }).max(1);
        let rows = s
            .fetch(format!("{first}:{n}"), HEADERS)
            .map_err(|_| NETWORK)?;
        for row in rows.iter().rev() {
            if let (Some(data), Some(uid)) = (row.header(), row.uid) {
                if let Some(item) = summary(
                    data,
                    uid,
                    row.flags().contains(&imap::types::Flag::Seen),
                    sent,
                ) {
                    items.push(item)
                }
            }
        }
        if items.is_empty() {
            return Err("No se pudieron leer las cabeceras.".into());
        }
    }
    let _ = s.logout();
    Ok(json!({"validity":validity,"items":items}).to_string())
}

// Una parte con nombre de archivo es un adjunto, aunque venga marcada como `inline`.
fn is_attachment(m: &ParsedMail<'_>) -> bool {
    let d = m.get_content_disposition();
    d.disposition == mailparse::DispositionType::Attachment
        || d.params.contains_key("filename")
        || m.ctype.params.contains_key("name")
}

// Solo extrae el texto: no ejecuta scripts ni pide imágenes. Los enlaces quedan
// numerados al final, para que se vea a dónde llevan de verdad.
fn html_text(html: &str) -> Option<String> {
    html2text::config::plain_no_decorate()
        .raw_mode(true)
        .link_footnotes(true)
        .empty_img_mode(html2text::config::ImageRenderMode::IgnoreEmpty)
        .string_from_read(html.as_bytes(), LINE)
        .ok()
}

// Texto que hay que mostrar, o `None` si la parte no aporta ninguno.
fn plain(m: &ParsedMail<'_>) -> Option<String> {
    if is_attachment(m) {
        return None;
    }
    match m.ctype.mimetype.as_str() {
        "text/plain" => m.get_body().ok().filter(|t| !t.trim().is_empty()),
        "text/html" => html_text(&m.get_body().ok()?).filter(|t| !t.trim().is_empty()),
        // Versiones del mismo contenido: basta la primera que tenga texto.
        "multipart/alternative" => m.subparts.iter().find_map(plain),
        // La primera parte es el cuerpo; las demás son recursos suyos, como imágenes.
        "multipart/related" => m.subparts.first().and_then(plain),
        t if t.starts_with("multipart/") => {
            let parts: Vec<_> = m.subparts.iter().filter_map(plain).collect();
            (!parts.is_empty()).then(|| {
                let parts: Vec<_> = parts.iter().map(|t| t.trim_end()).collect();
                parts.join("\n\n")
            })
        }
        _ => None,
    }
}

pub fn read(
    user: &str,
    password: &str,
    sent: bool,
    uid: u32,
    validity: u32,
) -> Result<String, String> {
    let mut s = connect(user, password)?;
    let path = folder(&mut s, sent)?;
    if s.examine(path).map_err(|_| NETWORK)?.uid_validity != Some(validity) || uid == 0 {
        return Err(CHANGED.into());
    }
    let rows = s
        .uid_fetch(uid.to_string(), "(UID RFC822.SIZE)")
        .map_err(|_| NETWORK)?;
    let size = rows
        .iter()
        .find(|r| r.uid == Some(uid))
        .and_then(|r| r.size)
        .ok_or(CHANGED)?;
    if size > LIMIT {
        return Err("El mensaje supera los 8 MiB. Ábrelo en el correo web.".into());
    }
    let body = s
        .uid_fetch(uid.to_string(), "(UID BODY.PEEK[])")
        .map_err(|_| NETWORK)?;
    let bytes = body
        .iter()
        .find(|r| r.uid == Some(uid))
        .and_then(|r| r.body())
        .ok_or(CHANGED)?;
    let parsed = mailparse::parse_mail(bytes).map_err(|_| "Formato de mensaje desconocido.")?;
    let text = plain(&parsed)
        .ok_or("Este mensaje no tiene texto que mostrar. Puede contener solo imágenes o adjuntos. Ábrelo en el correo web.")?;
    let _ = s.logout();
    Ok(text)
}

// Mensaje completo, listo para enviar y para guardar en Enviados.
fn build(
    user: &str,
    to: &str,
    subject: &str,
    body: String,
    thread: &str,
) -> Result<Message, String> {
    if subject.contains(['\r', '\n', '\0']) || subject.trim().is_empty() || body.trim().is_empty() {
        return Err("Revisa el asunto y el texto.".into());
    }
    let from = format!("{user}@educa.madrid.org")
        .parse()
        .map_err(|_| "Usuario no válido.")?;
    let dest = to
        .trim()
        .parse::<lettre::Address>()
        .map_err(|_| "Usa una sola dirección de correo válida.")?;
    let ids = message_ids(thread);
    let mut message = Message::builder().message_id(Some(new_message_id()));
    if let Some(parent) = ids.last() {
        message = message
            .in_reply_to(parent.clone())
            .references(ids.join(" "));
    }
    message
        .from(from)
        .to(dest.into())
        .subject(subject)
        .header(ContentType::TEXT_PLAIN)
        .body(body)
        .map_err(|_| "Revisa el mensaje.".into())
}

// `thread` son los identificadores de la conversación a la que se responde.
pub fn send(
    user: &str,
    password: &str,
    to: &str,
    subject: &str,
    body: String,
    thread: &str,
) -> Result<bool, String> {
    validate(user, password)?;
    let message = build(user, to, subject, body, thread)?;
    let transport = SmtpTransport::relay("smtp01.educa.madrid.org")
        .map_err(|_| NETWORK)?
        .port(465)
        .timeout(Some(WAIT))
        .credentials(Credentials::new(user.into(), password.into()))
        .build();
    transport.send(&message).map_err(|_| {
        "El servidor no ha confirmado el envío. Comprueba el buzón antes de repetirlo."
    })?;
    // The SMTP transaction has succeeded. Never signal that it should be retried if APPEND fails.
    let Ok(mut s) = connect(user, password) else {
        return Ok(false);
    };
    let saved = folder(&mut s, true).is_ok_and(|name| {
        s.append_with_flags(name, message.formatted(), &[imap::types::Flag::Seen])
            .is_ok()
    });
    let _ = s.logout();
    Ok(saved)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn headers() {
        let raw=b"From: Uno <uno@example.org>\r\nTo: =?UTF-8?Q?Jos=C3=A9?= <dos@example.org>\r\nCc: a@example.org\r\nBcc: oculto@example.org\r\nSubject: Prueba\r\n\r\n";
        let a = summary(raw, 91, true, true).unwrap();
        assert_eq!(a["people"][0]["name"], "José");
        assert_eq!(a["people"].as_array().unwrap().len(), 2);
        assert_eq!(
            summary(raw, 91, false, false).unwrap()["people"][0]["email"],
            "uno@example.org"
        );
    }
    #[test]
    fn html_se_convierte_en_texto_legible() {
        let raw = b"Content-Type: text/html; charset=iso-8859-1\r\n\r\n<style>p{color:red}</style><script>alert(1)</script><p>La reuni\xf3n es el <b>jueves</b></p><img src='https://example.org/espia.png'><table><tr><td>Aula<td>Hora</table><a href='https://example.org/acta'>Acta</a>";
        let text = cuerpo(raw).unwrap();
        for expected in [
            "La reunión es el jueves",
            "Aula",
            "Hora",
            "Acta",
            "https://example.org/acta",
        ] {
            assert!(text.contains(expected), "falta {expected}: {text}");
        }
        for hidden in ["alert", "color", "espia", "<", "─"] {
            assert!(!text.contains(hidden), "sobra {hidden}: {text}");
        }
    }
    #[test]
    fn html_no_parte_los_parrafos() {
        let long = "palabra ".repeat(300);
        let raw = format!("Content-Type: text/html\r\n\r\n<p>{long}</p>");
        assert_eq!(cuerpo(raw.as_bytes()).unwrap().trim(), long.trim());
    }
    #[test]
    fn html_solo_con_imagenes_no_tiene_texto() {
        assert!(cuerpo(b"Content-Type: text/html\r\n\r\n<img src='x'>").is_none());
    }
    #[test]
    fn bad_input() {
        assert!(validate("a@b", "123").is_err());
        assert!(validate("maria", "x\r\n").is_err());
    }

    #[test]
    fn reply_to_llega_a_la_interfaz() {
        let raw = b"From: A <a@example.org>\r\nReply-To: B <b@example.org>\r\nSubject: x\r\n\r\n";
        let a = summary(raw, 1, false, false).unwrap();
        assert_eq!(a["reply_to"][0]["email"], "b@example.org");
        assert_eq!(a["people"][0]["email"], "a@example.org");
        assert!(HEADERS.contains("REPLY-TO"));
    }
    fn enviado(thread: &str) -> String {
        let m = build("ficticio", "b@example.org", "x", "hola".into(), thread).unwrap();
        String::from_utf8(m.formatted()).unwrap()
    }
    fn cabecera(message: &str, name: &str) -> Option<String> {
        let (headers, _) = mailparse::parse_headers(message.as_bytes()).unwrap();
        headers.get_first_value(name)
    }
    #[test]
    fn cada_mensaje_lleva_su_identificador() {
        let id = |m: &str| cabecera(m, "Message-ID").expect("falta Message-ID");
        let (a, b) = (enviado(""), enviado(""));
        assert!(id(&a).starts_with('<') && id(&a).ends_with("@educa.madrid.org>"));
        assert_ne!(id(&a), id(&b));
        assert_eq!(cabecera(&a, "In-Reply-To"), None);
        assert_eq!(cabecera(&a, "References"), None);
    }
    #[test]
    fn responder_conserva_el_hilo() {
        let raw = b"From: A <a@example.org>\r\nMessage-ID: <dos@example.org>\r\nReferences: <cero@example.org>\r\n <uno@example.org>\r\nSubject: x\r\n\r\n";
        let a = summary(raw, 1, false, false).unwrap();
        let thread = a["thread"].as_str().unwrap();
        assert_eq!(
            thread,
            "<cero@example.org> <uno@example.org> <dos@example.org>"
        );
        let m = enviado(thread);
        assert_eq!(cabecera(&m, "In-Reply-To").unwrap(), "<dos@example.org>");
        assert_eq!(cabecera(&m, "References").unwrap(), thread);
        assert!(HEADERS.contains("MESSAGE-ID") && HEADERS.contains("REFERENCES"));
    }
    #[test]
    fn un_hilo_largo_se_recorta_y_cabe_en_las_lineas() {
        let refs: Vec<_> = (0..200).map(|i| format!("<{i:060}@example.org>")).collect();
        let raw = format!(
            "Message-ID: <fin@example.org>\r\nReferences: {}\r\n\r\n",
            refs.join("\r\n ")
        );
        let a = summary(raw.as_bytes(), 1, false, false).unwrap();
        let m = enviado(a["thread"].as_str().unwrap());
        assert_eq!(
            message_ids(&cabecera(&m, "References").unwrap()).len(),
            THREAD
        );
        assert!(m.lines().all(|l| l.len() < 998));
    }
    #[test]
    fn sin_identificador_no_se_inventa_un_hilo() {
        let raw = b"References: <uno@example.org>\r\nSubject: x\r\n\r\n";
        assert_eq!(summary(raw, 1, false, false).unwrap()["thread"], "");
    }
    #[test]
    fn un_hilo_malicioso_no_anade_cabeceras() {
        let m = enviado("<a@example.org>\r\nBcc: malo@example.net\r\n\r\ntexto <b@example.org>");
        assert_eq!(cabecera(&m, "Bcc"), None);
        assert_eq!(
            cabecera(&m, "References").unwrap(),
            "<a@example.org> <b@example.org>"
        );
    }
    fn cuerpo(raw: &[u8]) -> Option<String> {
        plain(&mailparse::parse_mail(raw).unwrap())
    }
    #[test]
    fn txt_incrustado_no_es_el_cuerpo() {
        let raw = b"Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/html\r\n\r\n<p>El examen es el jueves</p>\r\n--x\r\nContent-Type: text/plain; name=notas.txt\r\nContent-Disposition: inline; filename=notas.txt\r\n\r\nLISTA\r\n--x--\r\n";
        assert!(!cuerpo(raw).unwrap_or_default().contains("LISTA"));
    }
    #[test]
    fn alternativa_vacia_no_se_muestra_en_blanco() {
        let raw = b"Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\n \r\n--x\r\nContent-Type: text/html\r\n\r\n<p>Hola</p>\r\n--x--\r\n";
        assert!(cuerpo(raw).is_none_or(|t| !t.trim().is_empty()));
    }
    #[test]
    fn se_leen_todas_las_partes_de_texto() {
        let raw = b"Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nPrimera\r\n--x\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename=a.pdf\r\n\r\nxx\r\n--x\r\nContent-Type: text/plain\r\n\r\nSegunda\r\n--x--\r\n";
        assert_eq!(cuerpo(raw).unwrap(), "Primera\n\nSegunda");
    }
    #[test]
    fn alternativa_y_related_muestran_una_sola_version() {
        let raw = b"Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nHola\r\n--x\r\nContent-Type: text/plain\r\n\r\nHola otra vez\r\n--x--\r\n";
        assert_eq!(cuerpo(raw).unwrap(), "Hola");
        let raw = b"Content-Type: multipart/related; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nCuerpo\r\n--x\r\nContent-Type: text/plain\r\nContent-ID: <estilo>\r\n\r\nRecurso\r\n--x--\r\n";
        assert_eq!(cuerpo(raw).unwrap(), "Cuerpo");
    }
}
