use lettre::{
    message::{header::ContentType, Attachment as FilePart, Mailbox, MultiPart, SinglePart},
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
    collections::{hash_map::RandomState, HashMap},
    hash::{BuildHasher, Hasher},
    io::{Read, Write},
    net::{TcpStream, ToSocketAddrs},
    sync::Arc,
    time::Duration,
};

use crate::api::{Attachment, Content, Draft, Folder, FolderKind, Picture};
use imap::types::NameAttribute;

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
const HEADERS: &str = "(UID FLAGS BODY.PEEK[HEADER.FIELDS (DATE FROM SUBJECT TO CC BCC REPLY-TO MESSAGE-ID REFERENCES IN-REPLY-TO)])";
// Mensajes anteriores que se citan como mucho al responder.
const THREAD: usize = 20;
// Mensaje completo, con los adjuntos codificados.
const LIMIT: u32 = 40 * 1024 * 1024;
// Un HTML mayor no es un correo normal y tardaría demasiado en convertirse.
const HTML: usize = 8 * 1024 * 1024;
// Etiquetas una dentro de otra. Un correo normal no pasa de unas decenas; con miles, la
// aplicación se quedaría atascada.
const DEPTH: usize = 300;
// Etiquetas en total que se dibujan. Con más, se enseña solo el texto.
const TAGS: usize = 6_000;
// Tablas una dentro de otra. Cada nivel casi duplica lo que tarda en dibujarse. Los
// boletines con los que se probó llegan a cuatro.
const TABLES: usize = 8;
// Anchura sin límite práctico: las líneas las parte la pantalla, no el motor.
const LINE: usize = 100_000;
const WAIT: Duration = Duration::from_secs(20);
// Con adjuntos, el servidor puede tardar en revisarlos antes de confirmar el envío.
const DELIVERY: Duration = Duration::from_secs(120);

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

// Nombres habituales, para los servidores que no dicen para qué sirve cada carpeta.
const USUAL: [(FolderKind, &str, &[&str]); 5] = [
    (
        FolderKind::Sent,
        "\\Sent",
        &[
            "sent",
            "enviados",
            "sent items",
            "sent messages",
            "elementos enviados",
        ],
    ),
    (FolderKind::Drafts, "\\Drafts", &["drafts", "borradores"]),
    (
        FolderKind::Archive,
        "\\Archive",
        &["archive", "archives", "archivo", "archivos"],
    ),
    (
        FolderKind::Junk,
        "\\Junk",
        &["junk", "spam", "correo no deseado"],
    ),
    (
        FolderKind::Trash,
        "\\Trash",
        &[
            "trash",
            "papelera",
            "deleted items",
            "deleted messages",
            "elementos eliminados",
        ],
    ),
];

// Carpetas que guardan mensajes, en el orden en que se enseñan.
fn folders_in<T: Read + Write>(s: &mut imap::Session<T>) -> Result<Vec<Folder>, String> {
    let names = s.list(Some(""), Some("*")).map_err(|_| NETWORK)?;
    let mut all = vec![];
    for item in names.iter() {
        let path = item.name();
        let has = |wanted: &str| {
            item.attributes().iter().any(|a| match a {
                NameAttribute::NoSelect => wanted == "\\Noselect",
                NameAttribute::Custom(c) => c.eq_ignore_ascii_case(wanted),
                _ => false,
            })
        };
        if path.contains(['\r', '\n', '\0']) || has("\\Noselect") || has("\\NonExistent") {
            continue;
        }
        let kind = if path.eq_ignore_ascii_case("INBOX") {
            FolderKind::Inbox
        } else {
            let known = USUAL.iter().find(|(_, attribute, _)| has(attribute));
            known.map_or(FolderKind::Other, |(kind, ..)| *kind)
        };
        // Algunos servidores cuelgan todas las carpetas de INBOX: ese prefijo sobra.
        let mut name = decode_name(path);
        if let Some(d) = item.delimiter().filter(|d| !d.is_empty()) {
            if name
                .get(..5)
                .is_some_and(|p| p.eq_ignore_ascii_case("INBOX"))
                && name[5..].starts_with(d)
            {
                name.drain(..5 + d.len());
            }
            name = name.replace(d, " / ");
        }
        // INBOX vale escrito de cualquier forma; así la interfaz siempre la reconoce.
        let path = if kind == FolderKind::Inbox {
            "INBOX"
        } else {
            path
        };
        all.push(Folder {
            path: path.into(),
            name,
            kind,
        });
    }
    for (kind, _, usual) in USUAL {
        if all.iter().any(|f| f.kind == kind) {
            continue;
        }
        let same = |f: &&mut Folder| {
            f.kind == FolderKind::Other && usual.contains(&f.name.to_lowercase().as_str())
        };
        if let Some(f) = all.iter_mut().find(same) {
            f.kind = kind;
        }
    }
    all.sort_by_cached_key(|f| (f.kind, f.name.to_lowercase()));
    Ok(all)
}

pub fn folders(user: &str, password: &str) -> Result<Vec<Folder>, String> {
    let mut s = connect(user, password)?;
    let all = folders_in(&mut s)?;
    let _ = s.logout();
    Ok(all)
}

// IMAP escribe las tildes de las carpetas en UTF-7 modificado (RFC 3501, 5.1.3).
// Si el nombre está mal codificado se enseña tal cual.
fn decode_name(path: &str) -> String {
    let mut out = String::new();
    let mut rest = path;
    while let Some((before, after)) = rest.split_once('&') {
        out.push_str(before);
        let Some((code, tail)) = after.split_once('-') else {
            return path.into();
        };
        if code.is_empty() {
            out.push('&');
        } else if let Some(text) = decode_utf16(code) {
            out.push_str(&text);
        } else {
            return path.into();
        }
        rest = tail;
    }
    out + rest
}

// Base64 con `,` en lugar de `/` y sin relleno, que contiene UTF-16.
fn decode_utf16(code: &str) -> Option<String> {
    let (mut bits, mut len, mut units) = (0u32, 0, vec![]);
    for b in code.bytes() {
        let value = match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'+' => 62,
            b',' => 63,
            _ => return None,
        };
        bits = (bits << 6) | u32::from(value);
        len += 6;
        if len >= 16 {
            len -= 16;
            units.push((bits >> len) as u16);
            bits &= (1 << len) - 1;
        }
    }
    String::from_utf16(&units).ok()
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

fn summary(raw: &[u8], uid: u32, seen: bool, outgoing: bool) -> Option<Value> {
    let (headers, _) = mailparse::parse_headers(raw).ok()?;
    let shown: &[&str] = if outgoing { &["To", "Cc"] } else { &["From"] };
    let timestamp = headers
        .get_first_value("Date")
        .and_then(|d| mailparse::dateparse(&d).ok())
        .unwrap_or_default();
    Some(
        json!({"uid":uid,"seen":seen,"people":people(&headers, shown),
        "reply_to":people(&headers, &["Reply-To"]),"to":people(&headers, &["To"]),
        "cc":people(&headers, &["Cc"]),"bcc":people(&headers, &["Bcc"]),"thread":thread(&headers),"time":timestamp,
        "subject":headers.get_first_value("Subject").unwrap_or_default()}),
    )
}

// `outgoing`: carpeta con mensajes propios, donde interesa a quién van y no de quién son.
pub fn list(user: &str, password: &str, folder: &str, outgoing: bool) -> Result<String, String> {
    let mut s = connect(user, password)?;
    let items = list_in(&mut s, folder, outgoing)?;
    let _ = s.logout();
    Ok(items)
}

fn list_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    folder: &str,
    outgoing: bool,
) -> Result<String, String> {
    let info = s.examine(folder).map_err(|_| NETWORK)?;
    let validity = info.uid_validity.ok_or(CHANGED)?;
    let n = info.exists;
    let mut items = vec![];
    if n > 0 {
        let first = n.saturating_sub(if outgoing { 99 } else { 49 }).max(1);
        let rows = s
            .fetch(format!("{first}:{n}"), HEADERS)
            .map_err(|_| NETWORK)?;
        for row in rows.iter().rev() {
            if let (Some(data), Some(uid)) = (row.header(), row.uid) {
                if let Some(item) = summary(
                    data,
                    uid,
                    row.flags().contains(&imap::types::Flag::Seen),
                    outgoing,
                ) {
                    items.push(item)
                }
            }
        }
        if items.is_empty() {
            return Err("No se pudieron leer las cabeceras.".into());
        }
    }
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
    if html.len() > HTML || Shape::of(html).depth > DEPTH {
        return None;
    }
    html2text::config::plain_no_decorate()
        .raw_mode(true)
        .link_footnotes(true)
        .empty_img_mode(html2text::config::ImageRenderMode::IgnoreEmpty)
        .string_from_read(html.as_bytes(), LINE)
        .ok()
}

// Lo justo para saber si un HTML se puede dibujar, sin interpretarlo.
#[derive(Default)]
struct Shape {
    depth: usize,
    tables: usize,
    tags: usize,
    visible: bool,
}
impl Shape {
    fn of(html: &str) -> Shape {
        let html = html.to_ascii_lowercase();
        let mut shape = Shape::default();
        let mut open: HashMap<&str, usize> = HashMap::new();
        let mut now = 0;
        let mut rest = html.as_str();
        loop {
            let (text, tag) = rest.split_once('<').unwrap_or((rest, ""));
            shape.visible |= !text.replace("&nbsp;", "").trim().is_empty();
            // Los comentarios de Outlook llevan tablas a medio cerrar que no cuentan.
            if let Some(comment) = tag.strip_prefix("!--") {
                rest = comment.split_once("-->").map_or("", |c| c.1);
                continue;
            }
            let Some((tag, after)) = tag.split_once('>') else {
                return shape;
            };
            rest = after;
            let closing = tag.starts_with('/');
            let name = tag
                .trim_start_matches('/')
                .split(|c: char| !c.is_ascii_alphanumeric())
                .next()
                .unwrap_or_default();
            match name {
                "style" | "script" | "title" if !closing => {
                    let end = rest.find(&format!("</{name}")).unwrap_or(rest.len());
                    rest = &rest[end..];
                }
                "img" => shape.visible = true,
                // Se cierran solas, o no tienen nada dentro.
                "" | "br" | "hr" | "meta" | "link" | "input" | "col" | "base" | "area" | "wbr"
                | "p" | "li" | "td" | "th" | "tr" | "tbody" | "thead" | "tfoot" | "dt" | "dd"
                | "option" => {}
                _ if closing => {
                    // Solo cierra algo si estaba abierto: `<b></i>` sigue anidando.
                    if let Some(n) = open.get_mut(name).filter(|n| **n > 0) {
                        *n -= 1;
                        now -= 1;
                    }
                }
                _ => {
                    *open.entry(name).or_default() += 1;
                    now += 1;
                    shape.depth = shape.depth.max(now);
                    if name == "table" {
                        shape.tables = shape.tables.max(open[name]);
                    }
                }
            }
            shape.tags += 1;
        }
    }
}

// El mensaje con su formato, o `None` si no lo trae o es mejor enseñar solo el texto.
// No se limpia aquí: quien lo dibuja no ejecuta nada ni pide imágenes sin permiso.
fn rich(m: &ParsedMail<'_>) -> Option<String> {
    if is_attachment(m) {
        return None;
    }
    match m.ctype.mimetype.as_str() {
        "text/html" => m.get_body().ok().filter(|h| {
            let shape = Shape::of(h);
            let light = shape.depth <= DEPTH && shape.tables <= TABLES && shape.tags <= TAGS;
            h.len() <= HTML && shape.visible && light
        }),
        // De peor a mejor: la última es la más completa.
        "multipart/alternative" => m.subparts.iter().rev().find_map(rich),
        "multipart/related" => m.subparts.first().and_then(rich),
        // Las listas de correo añaden un pie de texto aparte: van una detrás de otra.
        t if t.starts_with("multipart/") => {
            let mut found = false;
            let parts: Vec<_> = m
                .subparts
                .iter()
                .filter_map(|part| {
                    let html = rich(part);
                    found |= html.is_some();
                    html.or_else(|| plain(part).map(|t| escape(t.trim_end())))
                })
                .collect();
            found.then(|| parts.join("\n"))
        }
        _ => None,
    }
}
fn escape(text: &str) -> String {
    let safe = text
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;");
    format!("<div><br>{}</div>", safe.replace('\n', "<br>"))
}

// Imágenes que el HTML enseña dentro del texto, como el logo de una firma. Las demás
// siguen siendo adjuntos.
fn picture(m: &ParsedMail<'_>, html: &str) -> Option<Picture> {
    let id = m.headers.get_first_value("Content-ID")?;
    let id = id.trim().trim_matches(['<', '>']);
    let used = html.match_indices("cid:").any(|(i, _)| {
        let end = html[i + 4..].split(['"', '\'', ' ', '>', ')']).next();
        end.is_some_and(|e| e == id || e.replace("%40", "@") == id)
    });
    (used && !id.is_empty()).then(|| Picture {
        id: id.into(),
        data: m.get_body_raw().unwrap_or_default(),
    })
}

// Texto que hay que mostrar, o `None` si la parte no aporta ninguno.
// Algunos boletines meten código HTML en la versión de texto.
fn has_markup(text: &str) -> bool {
    text.matches("</").count() >= 3
}
fn plain(m: &ParsedMail<'_>) -> Option<String> {
    if is_attachment(m) {
        return None;
    }
    match m.ctype.mimetype.as_str() {
        "text/plain" => m.get_body().ok().filter(|t| !t.trim().is_empty()),
        "text/html" => html_text(&m.get_body().ok()?).filter(|t| !t.trim().is_empty()),
        // Versiones del mismo contenido: basta la primera que tenga texto legible.
        "multipart/alternative" => {
            let mut versions = m.subparts.iter().filter_map(plain);
            let first = versions.next()?;
            let better = has_markup(&first)
                .then(|| versions.find(|t| !has_markup(t)))
                .flatten();
            Some(better.unwrap_or(first))
        }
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

// Todo lo que no es el texto del mensaje.
fn collect_attachments(
    m: &ParsedMail<'_>,
    html: &str,
    pictures: &mut Vec<Picture>,
    out: &mut Vec<Attachment>,
) {
    let kind = m.ctype.mimetype.as_str();
    if kind.starts_with("multipart/") {
        for part in &m.subparts {
            collect_attachments(part, html, pictures, out);
        }
    } else if let Some(p) = picture(m, html) {
        pictures.push(p);
    } else if is_attachment(m) || !matches!(kind, "text/plain" | "text/html") {
        let d = m.get_content_disposition();
        let given = d.params.get("filename").or(m.ctype.params.get("name"));
        let name = given.map_or_else(
            || {
                let extension = match kind.split_once('/') {
                    Some(("message", "rfc822")) => "eml",
                    Some(("text", "calendar")) => "ics",
                    Some(("application", "pdf")) => "pdf",
                    Some(("image", "jpeg")) => "jpg",
                    Some(("image", "svg+xml")) => "svg",
                    Some(("image", other)) => other,
                    _ => "bin",
                };
                format!("adjunto-{}.{extension}", out.len() + 1)
            },
            Clone::clone,
        );
        out.push(Attachment {
            name: safe_name(&name),
            // Sin datos si llega dañado: la interfaz lo enseña, pero no deja abrirlo.
            data: m.get_body_raw().unwrap_or_default(),
        });
    }
}

// El nombre lo elige quien envía. Se quitan rutas, caracteres de control y los que
// cambian el sentido de la escritura, que hacen pasar un programa por un documento.
fn safe_name(raw: &str) -> String {
    let clean: String = raw
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or_default()
        .chars()
        .filter(|c| {
            !c.is_control()
                && !matches!(c, '\u{200B}'..='\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2060}'..='\u{2069}' | '\u{FEFF}')
        })
        .map(|c| if "<>:\"|?*".contains(c) { '_' } else { c })
        .collect();
    let clean = clean.trim_matches(['.', ' ']);
    let (stem, extension) = match clean.rsplit_once('.') {
        Some((stem, e)) if e.len() <= 20 => (stem, format!(".{e}")),
        _ => (clean, String::new()),
    };
    // Los discos no admiten nombres de más de 255 bytes.
    let mut stem = stem.to_owned();
    while stem.len() + extension.len() > 200 {
        stem.pop();
    }
    if stem.is_empty() {
        stem.push_str("adjunto");
    }
    stem + &extension
}

pub fn read(
    user: &str,
    password: &str,
    folder: &str,
    uid: u32,
    validity: u32,
) -> Result<Content, String> {
    let mut s = connect(user, password)?;
    let text = read_in(&mut s, folder, uid, validity)?;
    let _ = s.logout();
    Ok(text)
}

// Abre la carpeta con permiso de escritura y comprueba que el mensaje sigue siendo el mismo.
fn open<T: Read + Write>(
    s: &mut imap::Session<T>,
    folder: &str,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    if s.select(folder).map_err(|_| NETWORK)?.uid_validity != Some(validity) || uid == 0 {
        return Err(CHANGED.into());
    }
    Ok(())
}

fn read_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    folder: &str,
    uid: u32,
    validity: u32,
) -> Result<Content, String> {
    open(s, folder, uid, validity)?;
    let rows = s
        .uid_fetch(uid.to_string(), "(UID RFC822.SIZE)")
        .map_err(|_| NETWORK)?;
    let size = rows
        .iter()
        .find(|r| r.uid == Some(uid))
        .and_then(|r| r.size)
        .ok_or(CHANGED)?;
    if size > LIMIT {
        return Err("El mensaje supera los 40 MiB. Ábrelo en el correo web.".into());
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
    let text = plain(&parsed).unwrap_or_default();
    let html = rich(&parsed).unwrap_or_default();
    let (mut pictures, mut attachments) = (vec![], vec![]);
    collect_attachments(&parsed, &html, &mut pictures, &mut attachments);
    if text.is_empty() && html.is_empty() && attachments.is_empty() {
        return Err(
            "Este mensaje no tiene nada que Buzón pueda mostrar. Ábrelo en el correo web.".into(),
        );
    }
    // Solo cuando ya hay algo que enseñar. Si falla, el mensaje se puede leer igual.
    let _ = s.uid_store(uid.to_string(), "+FLAGS.SILENT (\\Seen)");
    Ok(Content {
        text,
        html,
        pictures,
        attachments,
    })
}

pub fn mark_unread(
    user: &str,
    password: &str,
    folder: &str,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    let mut s = connect(user, password)?;
    mark_unread_in(&mut s, folder, uid, validity)?;
    let _ = s.logout();
    Ok(())
}

fn mark_unread_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    folder: &str,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    open(s, folder, uid, validity)?;
    s.uid_store(uid.to_string(), "-FLAGS.SILENT (\\Seen)")
        .map_err(|_| "No se ha podido marcar como no leído. Inténtalo de nuevo.")?;
    Ok(())
}

pub fn move_message(
    user: &str,
    password: &str,
    folder: &str,
    uid: u32,
    validity: u32,
    to: &str,
) -> Result<(), String> {
    let mut s = connect(user, password)?;
    move_in(&mut s, folder, uid, validity, to)?;
    let _ = s.logout();
    Ok(())
}

fn move_in<T: Read + Write>(
    s: &mut imap::Session<T>,
    folder: &str,
    uid: u32,
    validity: u32,
    to: &str,
) -> Result<(), String> {
    let failed = |_| "No se ha podido mover el mensaje. Actualiza la lista antes de repetirlo.";
    if to.is_empty() || to == folder || to.contains(['\r', '\n', '\0']) {
        return Err("Carpeta de destino no válida.".into());
    }
    open(s, folder, uid, validity)?;
    let (can_move, can_expunge) = {
        let c = s.capabilities().map_err(|_| NETWORK)?;
        (c.has_str("MOVE"), c.has_str("UIDPLUS"))
    };
    let uid = uid.to_string();
    if can_move {
        s.uid_mv(uid, to).map_err(failed)?;
    } else if can_expunge {
        // Copiar y borrar el original. `uid_copy` no entrecomilla el destino.
        let quoted = to.replace('\\', "\\\\").replace('"', "\\\"");
        s.uid_copy(&uid, format!("\"{quoted}\"")).map_err(failed)?;
        s.uid_store(&uid, "+FLAGS.SILENT (\\Deleted)")
            .map_err(failed)?;
        s.uid_expunge(&uid).map_err(failed)?;
    } else {
        // Un EXPUNGE sin UID borraría también otros mensajes marcados.
        return Err(
            "El servidor no permite mover mensajes desde Buzón. Hazlo en el correo web.".into(),
        );
    }
    Ok(())
}

// Mensaje completo, listo para enviar y para guardar en Enviados.
fn addresses(list: &[String]) -> Result<Vec<Mailbox>, String> {
    list.iter()
        .map(|a| match a.trim().parse::<lettre::Address>() {
            Ok(address) => Ok(address.into()),
            Err(_) => Err("Hay una dirección de correo que no es válida.".into()),
        })
        .collect()
}

// Tipo de los archivos corrientes, para que quien lo reciba en el móvil pueda abrirlos.
fn content_type(name: &str) -> ContentType {
    let extension = name.rsplit_once('.').map(|(_, e)| e.to_lowercase());
    let kind = match extension.as_deref().unwrap_or_default() {
        "pdf" => "application/pdf",
        "txt" => "text/plain; charset=utf-8",
        "csv" => "text/csv; charset=utf-8",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "mp3" => "audio/mpeg",
        "mp4" => "video/mp4",
        "zip" => "application/zip",
        "odt" => "application/vnd.oasis.opendocument.text",
        "ods" => "application/vnd.oasis.opendocument.spreadsheet",
        "odp" => "application/vnd.oasis.opendocument.presentation",
        "doc" => "application/msword",
        "xls" => "application/vnd.ms-excel",
        "ppt" => "application/vnd.ms-powerpoint",
        "docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx" => "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        _ => "application/octet-stream",
    };
    ContentType::parse(kind).expect("los tipos de la lista son válidos")
}

fn build(user: &str, draft: Draft) -> Result<Message, String> {
    let Draft {
        subject,
        body,
        attachments,
        ..
    } = draft;
    if subject.contains(['\r', '\n', '\0'])
        || subject.trim().is_empty()
        || (body.trim().is_empty() && attachments.is_empty())
    {
        return Err("Revisa el asunto y el texto.".into());
    }
    let from = format!("{user}@educa.madrid.org")
        .parse()
        .map_err(|_| "Usuario no válido.")?;
    let ids = message_ids(&draft.thread);
    let mut message = Message::builder()
        .message_id(Some(new_message_id()))
        .from(from)
        .subject(subject);
    if let Some(parent) = ids.last() {
        message = message
            .in_reply_to(parent.clone())
            .references(ids.join(" "));
    }
    for a in addresses(&draft.to)? {
        message = message.to(a);
    }
    for a in addresses(&draft.cc)? {
        message = message.cc(a);
    }
    // Solo sirve para la entrega: la biblioteca quita la cabecera del mensaje que sale.
    for a in addresses(&draft.bcc)? {
        message = message.bcc(a);
    }
    if attachments.is_empty() {
        message.header(ContentType::TEXT_PLAIN).body(body)
    } else {
        let mut parts = MultiPart::mixed().singlepart(SinglePart::plain(body));
        for a in attachments {
            let name = safe_name(&a.name);
            let kind = content_type(&name);
            parts = parts.singlepart(FilePart::new(name).body(a.data, kind));
        }
        message.multipart(parts)
    }
    .map_err(|_| "Revisa los destinatarios y el mensaje.".into())
}

// En la copia de Enviados sí consta a quién fue con copia oculta. Nadie más la ve.
fn sent_copy(message: &Message, bcc: &[String]) -> Vec<u8> {
    let mut copy = vec![];
    // Ya validadas en `build`: no pueden traer saltos de línea.
    let bcc: Vec<_> = bcc.iter().map(|a| a.trim()).collect();
    if !bcc.is_empty() {
        copy.extend(format!("Bcc: {}\r\n", bcc.join(",\r\n ")).bytes());
    }
    copy.extend(message.formatted());
    copy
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
    let _ = conn.set_timeout(Some(DELIVERY));
    conn.send(message.envelope(), &message.formatted())
        .map_err(|e| {
            if e.is_permanent() || e.is_transient() || e.is_client() {
                not_sent(
                    &e,
                    "el servidor ha rechazado el mensaje. Revisa los destinatarios y el tamaño de los adjuntos.",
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

pub fn send(user: &str, password: &str, draft: Draft) -> Result<bool, String> {
    validate(user, password)?;
    let bcc = draft.bcc.clone();
    let message = build(user, draft)?;
    let tls = TlsParameters::new(SMTP_HOST.into()).map_err(|_| NETWORK)?;
    deliver((SMTP_HOST, 465), Some(&tls), user, password, &message)?;
    // The SMTP transaction has succeeded. Never signal that it should be retried if APPEND fails.
    let Ok(mut s) = connect(user, password) else {
        return Ok(false);
    };
    let all = folders_in(&mut s).unwrap_or_default();
    let sent = all.iter().find(|f| f.kind == FolderKind::Sent);
    let saved = sent.is_some_and(|f| {
        s.append_with_flags(
            &f.path,
            sent_copy(&message, &bcc),
            &[imap::types::Flag::Seen],
        )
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
    fn borrador(thread: &str) -> Draft {
        Draft {
            to: vec!["b@example.org".into()],
            cc: vec![],
            bcc: vec![],
            subject: "x".into(),
            body: "hola".into(),
            thread: thread.into(),
            attachments: vec![],
        }
    }
    fn enviado(thread: &str) -> String {
        let m = build("ficticio", borrador(thread)).unwrap();
        String::from_utf8(m.formatted()).unwrap()
    }
    #[test]
    fn varios_destinatarios_y_copia_oculta() {
        let mut d = borrador("");
        d.to.push("c@example.org".into());
        d.cc = vec!["d@example.org".into()];
        d.bcc = vec!["oculta@example.org".into(), "otra@example.org".into()];
        let bcc = d.bcc.clone();
        let m = build("ficticio", d).unwrap();
        // Llega a todos, pero en el mensaje que sale no consta la copia oculta.
        let to: Vec<_> = m.envelope().to().iter().map(|a| a.to_string()).collect();
        assert_eq!(to.len(), 5);
        assert!(to.contains(&"oculta@example.org".to_string()));
        let text = String::from_utf8(m.formatted()).unwrap();
        assert_eq!(
            cabecera(&text, "To").unwrap(),
            "b@example.org, c@example.org"
        );
        assert_eq!(cabecera(&text, "Cc").unwrap(), "d@example.org");
        assert!(!text.contains("oculta@") && !text.contains("Bcc"));
        // En la copia de Enviados, sí.
        let copy = String::from_utf8(sent_copy(&m, &bcc)).unwrap();
        assert_eq!(
            cabecera(&copy, "Bcc").unwrap(),
            "oculta@example.org, otra@example.org"
        );
        assert!(copy.ends_with(&text));
        assert_eq!(sent_copy(&m, &[]), m.formatted());
        let a = summary(copy.as_bytes(), 1, true, true).unwrap();
        assert_eq!(a["bcc"][1]["email"], "otra@example.org");
        assert_eq!(a["cc"][0]["email"], "d@example.org");
        // Las sugerencias salen de `people`: ahí no entra la copia oculta.
        assert_eq!(a["people"].as_array().unwrap().len(), 3);
        assert!(HEADERS.contains(" BCC "));
    }
    #[test]
    fn sin_destinatarios_o_con_uno_malo_no_se_envia() {
        let mut d = borrador("");
        d.to.clear();
        assert!(build("ficticio", d).is_err());
        for bad in [
            "",
            "ana",
            "a@example.org, b@example.org",
            "a@example.org\r\nX: y",
        ] {
            for field in 0..3 {
                let mut d = borrador("");
                [&mut d.to, &mut d.cc, &mut d.bcc][field].push(bad.into());
                assert!(build("ficticio", d).is_err(), "{bad:?} {field}");
            }
        }
        let mut d = borrador("");
        d.to.clear();
        d.bcc = vec!["b@example.org".into()];
        assert!(build("ficticio", d).is_ok());
    }
    #[test]
    fn los_adjuntos_enviados_se_leen_igual() {
        let mut d = borrador("");
        d.body = "Va el acta.\nUn saludo, Íñigo".into();
        let binary: Vec<u8> = (0..=255).cycle().take(5000).collect();
        let names = [
            "Acta de evaluación nº 3.pdf",
            "notas.csv",
            "a\"b\r\nBcc: malo@example.net.txt",
            "sin extensión",
        ];
        for name in names {
            d.attachments.push(Attachment {
                name: name.into(),
                data: binary.clone(),
            });
        }
        let raw = build("ficticio", d).unwrap().formatted();
        assert!(raw.split(|b| *b == b'\n').all(|l| l.len() < 998));
        let parsed = mailparse::parse_mail(&raw).unwrap();
        assert!(parsed.headers.get_first_value("Bcc").is_none());
        assert!(plain(&parsed).unwrap().contains("Un saludo, Íñigo"));
        let mut read = vec![];
        collect_attachments(&parsed, "", &mut vec![], &mut read);
        assert_eq!(read.len(), 4);
        assert_eq!(read[0].name, names[0]);
        assert_eq!(read[3].name, names[3]);
        assert!(read.iter().all(|a| a.data == binary));
        assert_eq!(parsed.subparts[1].ctype.mimetype, "application/pdf");
        assert_eq!(
            parsed.subparts[4].ctype.mimetype,
            "application/octet-stream"
        );
    }
    #[test]
    fn con_adjuntos_el_texto_puede_ir_vacio() {
        let mut d = borrador("");
        d.body.clear();
        assert!(build("ficticio", d).is_err());
        let mut d = borrador("");
        d.body.clear();
        d.attachments.push(Attachment {
            name: "a.txt".into(),
            data: vec![1],
        });
        assert!(build("ficticio", d).is_ok());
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
        // La interfaz busca este texto (`deniedText`) para dejar de intentarlo.
        assert!(entrar(Some("NO [AUTHENTICATIONFAILED] no"), 0)
            .contains("ha rechazado el usuario o la contraseña"));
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
        buzon_que_sabe("MOVE UIDPLUS", mail, work)
    }
    fn buzon_que_sabe<R>(
        capabilities: &'static str,
        mail: &'static str,
        work: impl FnOnce(&mut imap::Session<TcpStream>) -> R,
    ) -> (R, Vec<String>) {
        let (addr, task) = servidor("* OK listo\r\n", move |line| {
            let (tag, order) = line.split_once(' ')?;
            let data = if order.starts_with("SELECT") || order.starts_with("EXAMINE") {
                "* 1 EXISTS\r\n* OK [UIDVALIDITY 7] bien\r\n".into()
            } else if order == "CAPABILITY" {
                format!("* CAPABILITY IMAP4rev1 {capabilities}\r\n")
            } else if order.starts_with("LIST") {
                mail.into()
            } else if order.contains("HEADER.FIELDS") {
                format!(
                    "* 1 FETCH (UID 5 FLAGS () BODY[HEADER.FIELDS (SUBJECT)] {{{}}}\r\n{mail})\r\n",
                    mail.len()
                )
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
    fn carpetas(list: &'static str) -> Vec<(String, String, FolderKind)> {
        let (all, _) = buzon(list, folders_in);
        let all = all.unwrap().into_iter();
        all.map(|f| (f.path, f.name, f.kind)).collect()
    }
    fn carpeta(path: &str, name: &str, kind: FolderKind) -> (String, String, FolderKind) {
        (path.into(), name.into(), kind)
    }
    #[test]
    fn las_carpetas_se_reconocen_por_su_uso() {
        use FolderKind::*;
        // El servidor manda: aquí «Enviados» es una carpeta cualquiera.
        let list = "* LIST (\\HasNoChildren \\Trash) \"/\" \"Basura\"\r\n* LIST () \"/\" \"Enviados\"\r\n* LIST (\\Sent) \"/\" \"Salida\"\r\n* LIST (\\Noselect) \"/\" \"Cursos\"\r\n* LIST () \"/\" \"Cursos/2.&AKo- ESO\"\r\n* LIST () \"/\" \"INBOX\"\r\n";
        assert_eq!(
            carpetas(list),
            [
                carpeta("INBOX", "INBOX", Inbox),
                carpeta("Salida", "Salida", Sent),
                carpeta("Cursos/2.&AKo- ESO", "Cursos / 2.ª ESO", Other),
                carpeta("Enviados", "Enviados", Other),
                carpeta("Basura", "Basura", Trash),
            ]
        );
    }
    #[test]
    fn sin_ayuda_del_servidor_se_reconocen_por_el_nombre() {
        use FolderKind::*;
        let list = "* LIST () \".\" \"INBOX\"\r\n* LIST () \".\" \"INBOX.Papelera\"\r\n* LIST () \".\" \"INBOX.Archivo\"\r\n* LIST () \".\" \"INBOX.Sent\"\r\n* LIST () \".\" \"INBOX.Curso.Archivo\"\r\n";
        assert_eq!(
            carpetas(list),
            [
                carpeta("INBOX", "INBOX", Inbox),
                carpeta("INBOX.Sent", "Sent", Sent),
                carpeta("INBOX.Archivo", "Archivo", Archive),
                carpeta("INBOX.Curso.Archivo", "Curso / Archivo", Other),
                carpeta("INBOX.Papelera", "Papelera", Trash),
            ]
        );
    }
    #[test]
    fn nombres_con_tildes_y_mal_codificados() {
        assert_eq!(
            decode_name("Programaci&APM-n &- actas"),
            "Programación & actas"
        );
        assert_eq!(decode_name("&ZeVnLIqe-"), "日本語");
        for wrong in ["&sin cerrar", "&*-", "&2D0-"] {
            assert_eq!(decode_name(wrong), wrong);
        }
    }
    #[test]
    fn cada_carpeta_se_abre_por_su_ruta() {
        let (items, orders) = buzon(TEXTO, |s| list_in(s, "Cursos/2.&AKo- ESO", false));
        assert!(items.unwrap().contains("\"uid\":5"));
        assert!(
            orders[1].ends_with("EXAMINE \"Cursos/2.&AKo- ESO\""),
            "{orders:?}"
        );
        let (text, orders) = buzon(TEXTO, |s| read_in(s, "Papelera", 5, 7));
        assert!(text.is_ok());
        assert!(orders[1].ends_with("SELECT \"Papelera\""), "{orders:?}");
    }
    #[test]
    fn se_leen_los_adjuntos_y_el_texto() {
        let mail = "Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nVa el acta\r\n--x\r\nContent-Type: application/pdf; name=\"=?UTF-8?Q?Acta_reuni=C3=B3n.pdf?=\"\r\nContent-Transfer-Encoding: base64\r\nContent-Disposition: attachment; filename=\"=?UTF-8?Q?Acta_reuni=C3=B3n.pdf?=\"\r\n\r\nSG9s\r\nYQ==\r\n--x\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: attachment; filename*=UTF-8''lista%20ni%C3%B1os.txt\r\n\r\nuno\r\n--x\r\nContent-Type: message/rfc822\r\n\r\nSubject: dentro\r\n\r\nReenviado\r\n--x--\r\n";
        let (content, orders) = buzon(mail, |s| read_in(s, "INBOX", 5, 7));
        let content = content.unwrap();
        assert_eq!(content.text.trim(), "Va el acta");
        let names: Vec<_> = content
            .attachments
            .iter()
            .map(|a| a.name.as_str())
            .collect();
        assert_eq!(
            names,
            ["Acta reunión.pdf", "lista niños.txt", "adjunto-3.eml"]
        );
        assert_eq!(content.attachments[0].data, b"Hola");
        assert_eq!(content.attachments[1].data.trim_ascii_end(), b"uno");
        assert!(content.attachments[2].data.starts_with(b"Subject: dentro"));
        assert!(orders.iter().any(|o| o.contains("+FLAGS.SILENT")));
    }
    #[test]
    fn un_mensaje_solo_con_adjunto_se_puede_abrir() {
        let mail = "Content-Type: application/pdf; name=a.pdf\r\nContent-Transfer-Encoding: base64\r\n\r\nSG9sYQ==\r\n";
        let content = buzon(mail, |s| read_in(s, "INBOX", 5, 7)).0.unwrap();
        assert_eq!((content.text.as_str(), content.attachments.len()), ("", 1));
    }
    #[test]
    fn el_nombre_de_un_adjunto_no_engana_ni_sale_de_la_carpeta() {
        for (raw, expected) in [
            ("../../.bashrc", "bashrc"),
            ("C:\\Users\\x\\nota.txt", "nota.txt"),
            ("factura\u{202E}fdp.exe", "facturafdp.exe"),
            ("a\r\nb\0.pdf", "ab.pdf"),
            ("¿Qué? 1:2.pdf", "¿Qué_ 1_2.pdf"),
            ("..", "adjunto"),
            ("", "adjunto"),
        ] {
            assert_eq!(safe_name(raw), expected);
        }
        let long = safe_name(&format!("{}.pdf", "ñ".repeat(500)));
        assert!(long.len() <= 200 && long.ends_with("ñ.pdf"));
    }
    #[test]
    #[ignore = "mide un mensaje de 30 MB"]
    fn un_mensaje_grande_se_lee_en_un_tiempo_razonable() {
        let data = "QUJD".repeat(19) + "\r\n";
        let mail: String =
            "Content-Type: application/pdf; name=a.pdf\r\nContent-Transfer-Encoding: base64\r\n\r\n"
                .to_owned() + &data.repeat(390_000);
        let start = std::time::Instant::now();
        let content = buzon(mail.leak(), |s| read_in(s, "INBOX", 5, 7)).0.unwrap();
        println!(
            "{} bytes en {:?}",
            content.attachments[0].data.len(),
            start.elapsed()
        );
    }
    #[test]
    fn mover_no_borra_nada_mas() {
        let work = |s: &mut imap::Session<TcpStream>| move_in(s, "INBOX", 5, 7, "Mis \"cosas\"");
        let (result, orders) = buzon(TEXTO, work);
        assert_eq!(result, Ok(()));
        assert!(
            orders[3].ends_with(r#"UID MOVE 5 "Mis \"cosas\"""#),
            "{orders:?}"
        );
        assert!(!orders.iter().any(|o| o.contains("EXPUNGE")));

        let (result, orders) = buzon_que_sabe("UIDPLUS", TEXTO, work);
        assert_eq!(result, Ok(()));
        let orders: Vec<_> = orders.iter().filter_map(|o| o.split_once(' ')).collect();
        let orders: Vec<_> = orders.iter().map(|(_, order)| *order).collect();
        assert_eq!(
            orders[3..6],
            [
                r#"UID COPY 5 "Mis \"cosas\"""#,
                "UID STORE 5 +FLAGS.SILENT (\\Deleted)",
                "UID EXPUNGE 5",
            ]
        );
    }
    #[test]
    fn si_no_se_puede_mover_con_seguridad_no_se_toca() {
        let safe = |orders: Vec<String>| {
            !orders.iter().any(|o| {
                ["MOVE", "COPY", "STORE", "EXPUNGE"]
                    .iter()
                    .any(|w| o.contains(w))
            })
        };
        let (result, orders) =
            buzon_que_sabe("IDLE", TEXTO, |s| move_in(s, "INBOX", 5, 7, "Trash"));
        assert!(result.unwrap_err().contains("correo web") && safe(orders));
        let (result, orders) = buzon(TEXTO, |s| move_in(s, "INBOX", 5, 8, "Trash"));
        assert!(result == Err(CHANGED.into()) && safe(orders));
        let (result, orders) = buzon(TEXTO, |s| move_in(s, "INBOX", 5, 7, "INBOX"));
        assert!(result.is_err() && safe(orders));
    }
    const TEXTO: &str = "Subject: x\r\n\r\nHola\r\n";
    #[test]
    fn abrir_un_mensaje_lo_marca_como_leido() {
        let (text, orders) = buzon(TEXTO, |s| read_in(s, "INBOX", 5, 7));
        assert_eq!(text.unwrap().text.trim(), "Hola");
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
        let (result, orders) = buzon(TEXTO, |s| mark_unread_in(s, "INBOX", 5, 7));
        assert_eq!(result, Ok(()));
        assert!(
            orders
                .iter()
                .any(|o| o.ends_with("UID STORE 5 -FLAGS.SILENT (\\Seen)")),
            "{orders:?}"
        );
        let (result, orders) = buzon(TEXTO, |s| mark_unread_in(s, "INBOX", 5, 8));
        assert_eq!(result, Err(CHANGED.into()));
        assert!(!orders.iter().any(|o| o.contains("STORE")), "{orders:?}");
    }
    #[test]
    fn lo_que_no_se_ha_podido_leer_sigue_sin_leer() {
        let empty = "Content-Type: text/html\r\n\r\n<p>&nbsp;</p>\r\n";
        for (mail, validity) in [(empty, 7), (TEXTO, 8)] {
            let (text, orders) = buzon(mail, |s| read_in(s, "INBOX", 5, validity));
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
        let message = build("ficticio", borrador("")).unwrap();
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
    fn un_boletin_con_codigo_en_la_version_de_texto_usa_la_otra() {
        let mail = |html: &str| {
            let plain = "Novedades <table><tr><td>Uno</td></tr></table><p>Dos</p>";
            format!("Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\n{plain}\r\n--x\r\nContent-Type: text/html\r\n\r\n{html}\r\n--x--\r\n")
        };
        let text = |m: String| plain(&mailparse::parse_mail(m.as_bytes()).unwrap()).unwrap();
        assert_eq!(
            text(mail("<p>Novedades</p><p>Uno</p>")).trim(),
            "Novedades\n\nUno"
        );
        // Si el mensaje trata de código o la otra versión no sirve, no se cambia nada.
        for html in ["", "<pre>&lt;b>a&lt;/b>&lt;i>b&lt;/i>&lt;u>c&lt;/u></pre>"] {
            assert!(text(mail(html)).starts_with("Novedades <table>"));
        }
    }
    #[test]
    fn alternativa_y_related_muestran_una_sola_version() {
        let raw = b"Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nHola\r\n--x\r\nContent-Type: text/plain\r\n\r\nHola otra vez\r\n--x--\r\n";
        assert_eq!(cuerpo(raw).unwrap(), "Hola");
        let raw = b"Content-Type: multipart/related; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nCuerpo\r\n--x\r\nContent-Type: text/plain\r\nContent-ID: <estilo>\r\n\r\nRecurso\r\n--x--\r\n";
        assert_eq!(cuerpo(raw).unwrap(), "Cuerpo");
    }
    fn formato(raw: &str) -> Option<String> {
        rich(&mailparse::parse_mail(raw.as_bytes()).unwrap())
    }
    #[test]
    fn se_entrega_la_version_con_formato() {
        let both = "Content-Type: multipart/alternative; boundary=x\r\n\r\n--x\r\nContent-Type: text/plain\r\n\r\nHola\r\n--x\r\nContent-Type: text/html\r\n\r\n<b>Hola</b>\r\n--x--\r\n";
        assert_eq!(formato(both).unwrap().trim(), "<b>Hola</b>");
        for none in [
            "Content-Type: text/plain\r\n\r\nHola",
            // Vacío a la vista: vale más la otra versión, si la hay.
            "Content-Type: text/html\r\n\r\n<title>x</title><style>p{}</style><!-- a --><p>&nbsp;</p>",
            "Content-Type: text/html; name=a.html\r\nContent-Disposition: attachment; filename=a.html\r\n\r\n<b>a</b>",
        ] {
            assert!(formato(none).is_none(), "{none}");
        }
        assert!(formato("Content-Type: text/html\r\n\r\n<img src='x'>").is_some());
    }
    #[test]
    fn el_pie_de_una_lista_de_correo_no_se_pierde_ni_se_interpreta() {
        let raw = "Content-Type: multipart/mixed; boundary=x\r\n\r\n--x\r\nContent-Type: text/html\r\n\r\n<p>Hola</p>\r\n--x\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nLista <b> & más\r\nBaja\r\n--x--\r\n";
        let html = formato(raw).unwrap();
        assert!(html.contains("<p>Hola</p>"));
        assert!(html.contains("Lista &lt;b&gt; &amp; más"), "{html}");
    }
    #[test]
    fn un_html_que_atascaria_la_aplicacion_no_se_dibuja() {
        let html = |body: String| format!("Content-Type: text/html\r\n\r\n{body}");
        let start = std::time::Instant::now();
        for body in [
            "<div>".repeat(50_000) + "x",
            // Cerrar otra etiqueta no disimula el anidamiento.
            "<b></i>".repeat(50_000) + "x",
            "<table><tr><td>".repeat(TABLES + 1) + "x",
            "<".repeat(1_000_000),
            "<style>".repeat(100_000),
        ] {
            let raw = html(body);
            assert!(formato(&raw).is_none());
        }
        assert!(start.elapsed().as_secs() < 2, "{:?}", start.elapsed());
        // Muchas etiquetas seguidas: sin formato, pero con su texto.
        let long = html("<i>a</i> ".repeat(TAGS));
        assert!(formato(&long).is_none());
        assert!(cuerpo(long.as_bytes()).is_some());
        // Lo que escriben los programas de correo sí pasa.
        let word = "<!--[if mso]><table><tr><td><![endif]-->".repeat(2_000);
        assert!(formato(&html(format!("{word}{}", "<p>a<li>b".repeat(2_000)))).is_some());
    }
    #[test]
    fn las_imagenes_del_texto_no_salen_como_adjuntos() {
        let image = |id: &str, name: &str| {
            format!("--x\r\nContent-Type: image/png; name={name}\r\nContent-ID: <{id}>\r\nContent-Transfer-Encoding: base64\r\n\r\nAQID\r\n")
        };
        let raw = format!("Content-Type: multipart/related; boundary=x\r\n\r\n--x\r\nContent-Type: text/html\r\n\r\n<p>Hola <img src=\"cid:logo%401\"></p>\r\n{}{}--x--\r\n", image("logo@1", "logo.png"), image("logo", "foto.png"));
        let (content, _) = buzon(raw.leak(), |s| read_in(s, "INBOX", 5, 7));
        let content = content.map_err(|e| panic!("{e}")).unwrap();
        assert_eq!(content.pictures.len(), 1);
        assert_eq!(content.pictures[0].id, "logo@1");
        assert_eq!(content.pictures[0].data, [1, 2, 3]);
        assert_eq!(content.attachments.len(), 1);
        assert_eq!(content.attachments[0].name, "foto.png");
    }
}
