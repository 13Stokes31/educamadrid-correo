use lettre::{
    message::header::ContentType,
    transport::smtp::{
        authentication::{Credentials, DEFAULT_MECHANISMS},
        client::{SmtpConnection, TlsParameters},
        extension::ClientId,
    },
    Message,
};
use mailparse::{MailAddr, MailHeader, MailHeaderMap, ParsedMail};
use rustls::{ClientConfig, ClientConnection, RootCertStore, StreamOwned};
use serde_json::{json, Value};
use std::{
    collections::hash_map::RandomState,
    hash::{BuildHasher, Hasher},
    io::{Read, Write},
    net::{TcpStream, ToSocketAddrs},
    sync::Arc,
    time::Duration,
};

type Session = imap::Session<StreamOwned<ClientConnection, TcpStream>>;
const HOST: &str = "imap.educa.madrid.org";
const SMTP_HOST: &str = "smtp01.educa.madrid.org";
const NETWORK: &str = "No se pudo acceder al buzón. Comprueba la red y el acceso desde España.";
const DENIED: &str =
    "El servidor ha rechazado el usuario o la contraseña. Revísalos y comprueba que el acceso IMAP está activado.";
const SLOW: &str = "El servidor tarda demasiado en responder. Inténtalo de nuevo más tarde.";
const CUT: &str =
    "Se ha cortado la conexión con el servidor. Comprueba la red e inténtalo de nuevo.";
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
    login(StreamOwned::new(tls, socket), user, password)
}

// Causa del fallo al entrar. Solo un «NO» del servidor habla de la contraseña.
fn access_error(e: &imap::Error) -> &'static str {
    use std::io::ErrorKind::*;
    match e {
        // El servidor avisa así de que el fallo es suyo y pasajero (RFC 5530).
        imap::Error::No(text) if text.contains("[UNAVAILABLE]") => SLOW,
        imap::Error::No(_) => DENIED,
        imap::Error::ConnectionLost => CUT,
        imap::Error::Io(e) => match e.kind() {
            TimedOut | WouldBlock => SLOW,
            UnexpectedEof | ConnectionReset | ConnectionAborted | BrokenPipe => CUT,
            _ => NETWORK,
        },
        _ => NETWORK,
    }
}

// Separado de `connect` para poder probarlo con un servidor falso local.
fn login<T: Read + Write>(
    stream: T,
    user: &str,
    password: &str,
) -> Result<imap::Session<T>, String> {
    let mut client = imap::Client::new(stream);
    client.read_greeting().map_err(|e| access_error(&e))?;
    client
        .login(user, password)
        .map_err(|(e, _)| access_error(&e).into())
}

fn folder<T: Read + Write>(s: &mut imap::Session<T>, sent: bool) -> Result<String, String> {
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
    let text = read_in(&mut s, sent, uid, validity)?;
    let _ = s.logout();
    Ok(text)
}

// Abre la carpeta con permiso de escritura y comprueba que el mensaje sigue siendo el mismo.
fn open<T: Read + Write>(
    s: &mut imap::Session<T>,
    sent: bool,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    let path = folder(s, sent)?;
    if s.select(path).map_err(|_| NETWORK)?.uid_validity != Some(validity) || uid == 0 {
        return Err(CHANGED.into());
    }
    Ok(())
}

fn read_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    sent: bool,
    uid: u32,
    validity: u32,
) -> Result<String, String> {
    open(s, sent, uid, validity)?;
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
    // Solo cuando ya hay texto que enseñar. Si falla, el mensaje se puede leer igual.
    let _ = s.uid_store(uid.to_string(), "+FLAGS.SILENT (\\Seen)");
    Ok(text)
}

// Solo tiene sentido en la bandeja de entrada.
pub fn mark_unread(user: &str, password: &str, uid: u32, validity: u32) -> Result<(), String> {
    let mut s = connect(user, password)?;
    mark_unread_in(&mut s, uid, validity)?;
    let _ = s.logout();
    Ok(())
}

fn mark_unread_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    open(s, false, uid, validity)?;
    s.uid_store(uid.to_string(), "-FLAGS.SILENT (\\Seen)")
        .map_err(|_| "No se ha podido marcar como no leído. Inténtalo de nuevo.")?;
    Ok(())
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

// Fallo con la certeza de que el mensaje no ha salido: se puede repetir el envío.
fn not_sent(e: &lettre::transport::smtp::Error, rejected: &str) -> String {
    let cause = if e.is_permanent() {
        rejected
    } else if e.is_transient() {
        "el servidor no puede atenderlo ahora. Inténtalo más tarde."
    } else {
        "no se pudo conectar con el servidor. Comprueba la red e inténtalo de nuevo."
    };
    format!("No se ha enviado: {cause}")
}

// Entrega por SMTP. `tls` solo falta en las pruebas con el servidor falso local.
fn deliver(
    server: impl ToSocketAddrs,
    tls: Option<&TlsParameters>,
    user: &str,
    password: &str,
    message: &Message,
) -> Result<(), String> {
    let mut conn = SmtpConnection::connect(server, Some(WAIT), &ClientId::default(), tls, None)
        .map_err(|e| not_sent(&e, "el servidor ha rechazado la conexión."))?;
    conn.auth(
        DEFAULT_MECHANISMS,
        &Credentials::new(user.into(), password.into()),
    )
    .map_err(|e| not_sent(&e, "el servidor ha rechazado el usuario o la contraseña."))?;
    conn.send(message.envelope(), &message.formatted())
        .map_err(|e| {
            if e.is_permanent() || e.is_transient() || e.is_client() {
                not_sent(
                    &e,
                    "el servidor ha rechazado el mensaje. Revisa el destinatario.",
                )
            } else {
                // Sin respuesta no se sabe si el mensaje llegó a salir.
                "El servidor no ha confirmado el envío. Comprueba el buzón antes de repetirlo."
                    .into()
            }
        })?;
    conn.abort();
    Ok(())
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
    let tls = TlsParameters::new(SMTP_HOST.into()).map_err(|_| NETWORK)?;
    deliver((SMTP_HOST, 465), Some(&tls), user, password, &message)?;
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
    use std::{
        io::{BufRead, BufReader},
        net::{SocketAddr, TcpListener},
        thread::{self, JoinHandle},
    };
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
    // Servidor falso en este equipo. `reply` contesta a cada línea; con `None` corta.
    fn servidor(
        greeting: &'static str,
        mut reply: impl FnMut(&str) -> Option<String> + Send + 'static,
    ) -> (SocketAddr, JoinHandle<Vec<String>>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let task = thread::spawn(move || {
            let (mut out, _) = listener.accept().unwrap();
            let input = BufReader::new(out.try_clone().unwrap());
            let mut seen = vec![];
            out.write_all(greeting.as_bytes()).unwrap();
            for line in input.lines().map_while(Result::ok) {
                let answer = reply(&line);
                seen.push(line);
                let Some(answer) = answer else { break };
                if out.write_all(answer.as_bytes()).is_err() {
                    break;
                }
            }
            seen
        });
        (addr, task)
    }
    // Respuesta al inicio de sesión IMAP; con `None` se corta la conexión.
    fn entrar(answer: Option<&'static str>, delay: u64) -> String {
        let (addr, task) = servidor("* OK listo\r\n", move |line| {
            thread::sleep(Duration::from_millis(delay));
            let tag = line.split(' ').next()?;
            answer.map(|a| format!("{tag} {a}\r\n"))
        });
        let stream = TcpStream::connect(addr).unwrap();
        stream
            .set_read_timeout(Some(Duration::from_millis(300)))
            .unwrap();
        let error = login(stream, "ficticio", "ficticia")
            .err()
            .unwrap_or_default();
        task.join().unwrap();
        error
    }
    #[test]
    fn el_fallo_al_entrar_dice_su_causa() {
        assert_eq!(entrar(Some("OK dentro"), 0), "");
        assert!(entrar(Some("NO [AUTHENTICATIONFAILED] no"), 0).contains("contraseña"));
        for (error, expected) in [
            (entrar(None, 0), "cortado"),
            (entrar(None, 600), "tarda"),
            (entrar(Some("NO [UNAVAILABLE] luego"), 0), "tarda"),
        ] {
            assert!(error.contains(expected), "{expected}: {error}");
            assert!(!error.contains("contraseña") && !error.contains("credenciales"));
        }
    }
    // Buzón falso con un único mensaje, UID 5, en una carpeta con UIDVALIDITY 7.
    // Devuelve el resultado y las órdenes que ha recibido el servidor.
    fn buzon<R>(
        mail: &'static str,
        work: impl FnOnce(&mut imap::Session<TcpStream>) -> R,
    ) -> (R, Vec<String>) {
        let (addr, task) = servidor("* OK listo\r\n", move |line| {
            let (tag, order) = line.split_once(' ')?;
            let data = if order.starts_with("SELECT") || order.starts_with("EXAMINE") {
                "* 1 EXISTS\r\n* OK [UIDVALIDITY 7] bien\r\n".into()
            } else if order.contains("RFC822.SIZE") {
                format!("* 1 FETCH (UID 5 RFC822.SIZE {})\r\n", mail.len())
            } else if order.contains("BODY.PEEK[]") {
                format!("* 1 FETCH (UID 5 BODY[] {{{}}}\r\n{mail})\r\n", mail.len())
            } else {
                String::new()
            };
            Some(format!("{data}{tag} OK bien\r\n"))
        });
        let mut s = login(TcpStream::connect(addr).unwrap(), "ficticio", "ficticia").unwrap();
        let result = work(&mut s);
        s.logout().unwrap();
        drop(s);
        let orders = task.join().unwrap();
        (result, orders)
    }
    const TEXTO: &str = "Subject: x\r\n\r\nHola\r\n";
    #[test]
    fn abrir_un_mensaje_lo_marca_como_leido() {
        let (text, orders) = buzon(TEXTO, |s| read_in(s, false, 5, 7));
        assert_eq!(text.unwrap().trim(), "Hola");
        assert!(orders.iter().any(|o| o.contains("SELECT")), "{orders:?}");
        assert!(
            orders
                .iter()
                .any(|o| o.ends_with("UID STORE 5 +FLAGS.SILENT (\\Seen)")),
            "{orders:?}"
        );
    }
    #[test]
    fn se_puede_volver_a_marcar_como_no_leido() {
        let (result, orders) = buzon(TEXTO, |s| mark_unread_in(s, 5, 7));
        assert_eq!(result, Ok(()));
        assert!(
            orders
                .iter()
                .any(|o| o.ends_with("UID STORE 5 -FLAGS.SILENT (\\Seen)")),
            "{orders:?}"
        );
        let (result, orders) = buzon(TEXTO, |s| mark_unread_in(s, 5, 8));
        assert_eq!(result, Err(CHANGED.into()));
        assert!(!orders.iter().any(|o| o.contains("STORE")), "{orders:?}");
    }
    #[test]
    fn lo_que_no_se_ha_podido_leer_sigue_sin_leer() {
        let image = "Content-Type: text/html\r\n\r\n<img src='x'>\r\n";
        for (mail, validity) in [(image, 7), (TEXTO, 8)] {
            let (text, orders) = buzon(mail, |s| read_in(s, false, 5, validity));
            assert!(text.is_err());
            assert!(!orders.iter().any(|o| o.contains("STORE")), "{orders:?}");
        }
    }
    // Entrega un mensaje a un servidor SMTP falso que falla en `step`.
    fn entregar(step: &'static str, answer: Option<&'static str>) -> String {
        let mut data = false;
        let (addr, task) = servidor("220 falso\r\n", move |line| {
            let now = match line {
                "." if data => "FIN",
                _ if data => return Some(String::new()),
                _ => line.split([' ', ':']).next()?,
            };
            data = now == "DATA";
            if now == step {
                return answer.map(|a| format!("{a}\r\n"));
            }
            Some(
                match now {
                    "EHLO" => "250-falso\r\n250 AUTH PLAIN\r\n",
                    "AUTH" => "235 dentro\r\n",
                    "DATA" => "354 sigue\r\n",
                    _ => "250 bien\r\n",
                }
                .into(),
            )
        });
        let message = build("ficticio", "b@example.org", "x", "hola".into(), "").unwrap();
        let error = deliver(addr, None, "ficticio", "ficticia", &message)
            .err()
            .unwrap_or_default();
        task.join().unwrap();
        error
    }
    #[test]
    fn solo_se_puede_repetir_un_envio_que_no_ha_salido() {
        assert_eq!(entregar("nunca", None), "");
        for (error, expected) in [
            (entregar("EHLO", None), "conectar"),
            (entregar("AUTH", None), "conectar"),
            (entregar("AUTH", Some("535 no")), "contraseña"),
            (entregar("AUTH", Some("454 luego")), "más tarde"),
            (entregar("RCPT", Some("550 no existe")), "destinatario"),
            (entregar("FIN", Some("451 luego")), "más tarde"),
        ] {
            assert!(error.starts_with("No se ha enviado"), "{expected}: {error}");
            assert!(error.contains(expected), "{expected}: {error}");
        }
        // El mensaje ya había salido: puede que haya llegado.
        assert!(entregar("FIN", None).contains("antes de repetirlo"));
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
