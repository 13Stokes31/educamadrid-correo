// Servidor IMAP y SMTP falso para las pruebas. Vive en este equipo, guarda los mensajes
// en memoria y nunca habla con nadie de fuera. Solo entiende las órdenes que usa Buzón.
use crate::api::Server;
use rustls::{
    pki_types::{pem::PemObject, CertificateDer, PrivateKeyDer},
    ServerConfig, ServerConnection, StreamOwned,
};
use std::{
    io::{ErrorKind, Read, Write},
    net::{Shutdown, SocketAddr, TcpListener, TcpStream},
    sync::{Arc, Mutex, MutexGuard},
    thread,
    time::{Duration, Instant},
};

// Certificado de usar y tirar. Solo vale para este equipo y solo lo aceptan las pruebas.
pub const CERTIFICATE: &str = include_str!("../pruebas/servidor.pem");
const KEY: &str = include_str!("../pruebas/servidor.key");

#[derive(Clone)]
pub struct Stored {
    pub uid: u32,
    pub seen: bool,
    pub answered: bool,
    pub flagged: bool,
    pub deleted: bool,
    pub raw: Vec<u8>,
}

pub struct Mailbox {
    pub path: String,
    pub attributes: &'static str,
    pub validity: u32,
    pub mails: Vec<Stored>,
    next: u32,
}

impl Mailbox {
    pub fn add(&mut self, raw: impl Into<Vec<u8>>, seen: bool) -> u32 {
        let uid = self.next;
        self.next += 1;
        self.mails.push(Stored {
            uid,
            seen,
            answered: false,
            flagged: false,
            deleted: false,
            raw: raw.into(),
        });
        uid
    }
}

pub struct State {
    pub password: String,
    pub capabilities: &'static str,
    pub mailboxes: Vec<Mailbox>,
    // Órdenes IMAP recibidas, sin su etiqueta y sin la contraseña.
    pub orders: Vec<String>,
    // Veces que alguien ha intentado entrar por IMAP.
    pub logins: usize,
    // Mensajes entregados por SMTP: destinatarios y contenido.
    pub delivered: Vec<(Vec<String>, String)>,
    // Corta la conexión al recibir una orden con ese texto, después de mandar tantos
    // bytes de la respuesta. Solo una vez.
    pub cut: Option<(&'static str, usize)>,
    // Sin red: cierra las conexiones y no acepta otras. Cuántas se han intentado así.
    pub down: bool,
    pub knocks: usize,
    // Corta a quien pase este tiempo sin decir nada.
    pub patience: Option<Duration>,
    // Al enviar, saluda sin cifrar y espera STARTTLS, como hace EducaMadrid cuando el primer
    // dato le llega tarde. Con `Some(false)`, ni siquiera ofrece cifrar.
    pub late: Option<bool>,
    // Lo que ocupa el buzón y lo que cabe, en kibibytes.
    pub quota: Option<(u32, u32)>,
}

impl State {
    pub fn mailbox(&mut self, path: &str) -> &mut Mailbox {
        let found = self.mailboxes.iter_mut().find(|m| m.path == path);
        found.expect("la carpeta existe en el servidor falso")
    }

    pub fn count(&self, text: &str) -> usize {
        self.orders.iter().filter(|o| o.contains(text)).count()
    }
}

#[derive(Clone)]
pub struct Fake {
    state: Arc<Mutex<State>>,
    pub imap: u16,
    pub smtp: u16,
}

pub fn letter(subject: &str) -> String {
    format!(
        "From: Uno <uno@example.org>\r\nTo: ficticio@educa.madrid.org\r\nSubject: {subject}\r\nMessage-ID: <{subject}@example.org>\r\nDate: Thu, 24 Dec 2026 10:00:00 +0100\r\n\r\nTexto de {subject}\r\n"
    )
}

impl Fake {
    // Con los puertos a cero, el sistema elige dos libres.
    pub fn start(address: &str, imap: u16, smtp: u16) -> Fake {
        let bind = |port| TcpListener::bind((address, port)).expect("puerto libre");
        let (imap, smtp) = (bind(imap), bind(smtp));
        let port = |l: &TcpListener| l.local_addr().map(|a: SocketAddr| a.port()).unwrap();
        let mailbox = |path: &str, attributes| Mailbox {
            path: path.into(),
            attributes,
            validity: 7,
            mails: vec![],
            next: 1,
        };
        let fake = Fake {
            imap: port(&imap),
            smtp: port(&smtp),
            state: Arc::new(Mutex::new(State {
                password: "ficticia".into(),
                capabilities: "IMAP4rev1 MOVE UIDPLUS",
                mailboxes: vec![
                    mailbox("INBOX", ""),
                    mailbox("Enviados", "\\Sent"),
                    mailbox("Borradores", "\\Drafts"),
                    mailbox("Archivo", "\\Archive"),
                    mailbox("Papelera", "\\Trash"),
                ],
                orders: vec![],
                logins: 0,
                delivered: vec![],
                cut: None,
                down: false,
                knocks: 0,
                patience: None,
                late: None,
                quota: None,
            })),
        };
        let config =
            ServerConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
                .with_safe_default_protocol_versions()
                .unwrap()
                .with_no_client_auth()
                .with_single_cert(
                    vec![CertificateDer::from_pem_slice(CERTIFICATE.as_bytes()).unwrap()],
                    PrivateKeyDer::from_pem_slice(KEY.as_bytes()).unwrap(),
                )
                .unwrap();
        let config = Arc::new(config);
        for (listener, serve) in [
            (imap, Client::imap as fn(&mut Client) -> Option<()>),
            (smtp, Client::smtp),
        ] {
            let (fake, config) = (fake.clone(), config.clone());
            let sending = listener.local_addr().unwrap().port() == fake.smtp;
            thread::spawn(move || {
                for socket in listener.incoming().flatten() {
                    let mut state = fake.state();
                    if state.down {
                        state.knocks += 1;
                        continue;
                    }
                    drop(state);
                    let (fake, config) = (fake.clone(), config.clone());
                    thread::spawn(move || {
                        let (mut tls, mut socket) =
                            (ServerConnection::new(config).unwrap(), socket);
                        let wait = |s: &TcpStream, ms| {
                            let _ = s.set_read_timeout(Some(Duration::from_millis(ms)));
                        };
                        // Ponerse de acuerdo en el cifrado puede tardar.
                        wait(&socket, 5_000);
                        let late = fake.state().late.filter(|_| sending);
                        if late.is_some_and(|offer| starttls(&fake, &mut socket, offer).is_none()) {
                            return;
                        }
                        while tls.is_handshaking() {
                            if tls.complete_io(&mut socket).is_err() {
                                return;
                            }
                        }
                        // Corto, para enterarse pronto de los cambios.
                        wait(&socket, 10);
                        let mut client = Client {
                            fake,
                            stream: StreamOwned::new(tls, socket),
                            buffer: vec![],
                            inside: None,
                            limit: None,
                            greeted: late.is_some(),
                        };
                        serve(&mut client);
                        if client.limit.is_none() {
                            // Un servidor de verdad se despide antes de cerrar.
                            client.stream.conn.send_close_notify();
                            let _ = client.stream.flush();
                        }
                        let _ = client.stream.sock.shutdown(Shutdown::Both);
                    });
                }
            });
        }
        fake
    }

    pub fn server(&self) -> Server {
        Server {
            imap: "127.0.0.1".into(),
            imap_port: self.imap,
            smtp: "127.0.0.1".into(),
            smtp_port: self.smtp,
            certificate: Some(CERTIFICATE.into()),
        }
    }

    pub fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    // Cambia algo en el servidor, como si se hiciera desde otro sitio.
    pub fn change<R>(&self, work: impl FnOnce(&mut State) -> R) -> R {
        let mut state = self.state();
        work(&mut state)
    }
}

struct Client {
    fake: Fake,
    stream: StreamOwned<ServerConnection, TcpStream>,
    buffer: Vec<u8>,
    // Carpeta abierta.
    inside: Option<String>,
    // Bytes que quedan por mandar antes de cortar.
    limit: Option<usize>,
    // Ya se ha saludado antes de cifrar.
    greeted: bool,
}

// Lo que se habla sin cifrar antes de STARTTLS. Apunta las órdenes recibidas.
fn starttls(fake: &Fake, socket: &mut TcpStream, offer: bool) -> Option<()> {
    socket.write_all(b"220 falso\r\n").ok()?;
    loop {
        let mut line = vec![];
        while !line.ends_with(b"\r\n") {
            let mut byte = [0];
            socket.read_exact(&mut byte).ok()?;
            line.push(byte[0]);
            // Un saludo cifrado, cuando ya no se esperaba.
            if line[0] == 0x16 {
                return None;
            }
        }
        let line = String::from_utf8_lossy(&line).trim().to_owned();
        let order = line.split(' ').next()?.to_owned();
        fake.state().orders.push(line);
        let answer = match order.as_str() {
            "EHLO" if offer => "250-falso\r\n250 STARTTLS\r\n",
            "EHLO" => "250-falso\r\n250 AUTH PLAIN\r\n",
            "STARTTLS" if offer => "220 adelante\r\n",
            _ => "502 no\r\n",
        };
        socket.write_all(answer.as_bytes()).ok()?;
        if order == "STARTTLS" && offer {
            return Some(());
        }
    }
}

impl Client {
    // Espera a que haya `enough` y lo saca del buffer.
    fn take(&mut self, enough: impl Fn(&[u8]) -> Option<usize>) -> Option<Vec<u8>> {
        let start = Instant::now();
        loop {
            if let Some(end) = enough(&self.buffer) {
                return Some(self.buffer.drain(..end).collect());
            }
            let mut chunk = [0; 4096];
            match self.stream.read(&mut chunk) {
                Ok(0) => return None,
                Ok(n) => self.buffer.extend(&chunk[..n]),
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                    let state = self.fake.state();
                    if state.down || state.patience.is_some_and(|p| start.elapsed() > p) {
                        return None;
                    }
                }
                Err(_) => return None,
            }
        }
    }

    fn line(&mut self) -> Option<String> {
        let line = self.take(|b| b.windows(2).position(|w| w == b"\r\n").map(|i| i + 2))?;
        Some(String::from_utf8_lossy(&line[..line.len() - 2]).into_owned())
    }

    fn send(&mut self, data: impl AsRef<[u8]>) -> Option<()> {
        let mut data = data.as_ref();
        if let Some(left) = self.limit {
            data = &data[..left.min(data.len())];
        }
        self.stream.write_all(data).ok()?;
        self.stream.flush().ok()?;
        // Se corta aquí, con la respuesta a medias.
        self.limit.is_none().then_some(())
    }

    fn imap(&mut self) -> Option<()> {
        self.send("* OK listo\r\n")?;
        let mut entered = false;
        loop {
            let line = self.line()?;
            let (tag, order) = line.split_once(' ')?;
            {
                let mut state = self.fake.state();
                let shown = if order.starts_with("LOGIN") {
                    "LOGIN"
                } else {
                    order
                };
                state.orders.push(shown.into());
                if state.cut.is_some_and(|(text, _)| order.contains(text)) {
                    self.limit = state.cut.take().map(|(_, bytes)| bytes);
                }
            }
            let (data, end) = if order.starts_with("LOGIN") {
                let mut state = self.fake.state();
                state.logins += 1;
                entered = order.ends_with(&format!("\"{}\"", state.password));
                let end = if entered {
                    "OK dentro"
                } else {
                    "NO [AUTHENTICATIONFAILED] no"
                };
                (vec![], end)
            } else if order == "LOGOUT" {
                self.send(format!("* BYE adios\r\n{tag} OK fin\r\n"))?;
                return None;
            } else if order == "CAPABILITY" {
                let known = self.fake.state().capabilities;
                (format!("* CAPABILITY {known}\r\n").into(), "OK bien")
            } else if !entered {
                (vec![], "BAD antes hay que entrar")
            } else if order.starts_with("APPEND") {
                let path = order.split('"').nth(1)?.to_owned();
                let size: usize = order
                    .rsplit('{')
                    .next()?
                    .trim_end_matches('}')
                    .parse()
                    .ok()?;
                self.send("+ sigue\r\n")?;
                let raw = self.take(|b| (b.len() >= size + 2).then_some(size + 2))?;
                let mut state = self.fake.state();
                state.mailbox(&path).add(&raw[..size], true);
                (vec![], "OK guardado")
            } else {
                match self.answer(order) {
                    Some(data) => (data, "OK bien"),
                    None => (vec![], "NO eso no se puede"),
                }
            };
            self.send([&data[..], format!("{tag} {end}\r\n").as_bytes()].concat())?;
        }
    }

    // Órdenes que solo miran o cambian la memoria.
    fn answer(&mut self, order: &str) -> Option<Vec<u8>> {
        let mut state = self.fake.state();
        let mut out = vec![];
        let (verb, rest) = order.split_once(' ').unwrap_or((order, ""));
        if verb == "NOOP" {
            return Some(out);
        }
        if verb == "GETQUOTAROOT" {
            let (used, limit) = state.quota?;
            return Some(
                format!("* QUOTAROOT \"INBOX\" \"ROOT\"\r\n* QUOTA \"ROOT\" (STORAGE {used} {limit} MESSAGE 2 500000000)\r\n")
                    .into(),
            );
        }
        if verb == "LIST" {
            for m in &state.mailboxes {
                out.extend(format!("* LIST ({}) \"/\" \"{}\"\r\n", m.attributes, m.path).bytes());
            }
            return Some(out);
        }
        if verb == "STATUS" {
            let path = rest.split('"').nth(1)?;
            let m = state.mailboxes.iter().find(|m| m.path == path)?;
            let new = m.mails.iter().filter(|m| !m.seen).count();
            let (n, next) = (m.mails.len(), m.next);
            return Some(
                format!("* STATUS \"{path}\" (MESSAGES {n} UIDNEXT {next} UNSEEN {new})\r\n")
                    .into(),
            );
        }
        if verb == "SELECT" || verb == "EXAMINE" {
            let path = rest.trim_matches('"');
            let m = state.mailboxes.iter().find(|m| m.path == path)?;
            self.inside = Some(path.into());
            let (n, validity) = (m.mails.len(), m.validity);
            return Some(format!("* {n} EXISTS\r\n* OK [UIDVALIDITY {validity}] bien\r\n").into());
        }
        let path = self.inside.clone()?;
        let (by_uid, verb, rest) = match verb {
            "UID" => {
                let (verb, rest) = rest.split_once(' ')?;
                (true, verb, rest)
            }
            _ => (false, verb, rest),
        };
        let (set, what) = rest.split_once(' ').unwrap_or((rest, ""));
        let chosen: Vec<(usize, Stored)> = {
            let mails = &state.mailbox(&path).mails;
            let numbered = mails.iter().cloned().enumerate();
            numbered
                .filter(|(i, m)| belongs(set, if by_uid { m.uid } else { *i as u32 + 1 }))
                .collect()
        };
        let uids: Vec<u32> = chosen.iter().map(|(_, m)| m.uid).collect();
        match verb {
            "SEARCH" => {
                // Busca por identificador, `HEADER Message-ID "<...>"`, o en todo el mensaje,
                // `TEXT "una" TEXT "otra"`.
                let head = order.contains("HEADER Message-ID");
                let words: Vec<_> = order.split('"').skip(1).step_by(2).collect();
                let has = |raw: &[u8]| {
                    let raw = String::from_utf8_lossy(raw);
                    words.iter().all(|w| {
                        if head {
                            raw.contains(&format!("Message-ID: {w}"))
                        } else {
                            raw.to_lowercase().contains(&w.to_lowercase())
                        }
                    })
                };
                out.extend(b"* SEARCH");
                for m in &state.mailbox(&path).mails {
                    if has(&m.raw) {
                        out.extend(format!(" {}", m.uid).bytes());
                    }
                }
                out.extend(b"\r\n");
            }
            "FETCH" => {
                for (i, m) in chosen {
                    let flags: Vec<_> = [
                        (m.seen, "\\Seen"),
                        (m.answered, "\\Answered"),
                        (m.flagged, "\\Flagged"),
                    ]
                    .into_iter()
                    .filter_map(|(on, name)| on.then_some(name))
                    .collect();
                    let flags = flags.join(" ");
                    let start = format!("* {} FETCH (UID {}", i + 1, m.uid);
                    let head = m.raw.windows(4).position(|w| w == b"\r\n\r\n");
                    let (head, text) = m.raw.split_at(head.map_or(m.raw.len(), |i| i + 4));
                    out.extend(start.bytes());
                    if what.contains("FLAGS") {
                        out.extend(format!(" FLAGS ({flags})").bytes());
                    }
                    if what.contains("RFC822.SIZE") {
                        out.extend(format!(" RFC822.SIZE {}", m.raw.len()).bytes());
                    }
                    if what.contains("HEADER.FIELDS") {
                        let name = "BODY[HEADER.FIELDS (SUBJECT)]";
                        out.extend(format!(" {name} {{{}}}\r\n", head.len()).bytes());
                        out.extend(head);
                    }
                    if what.contains("BODY.PEEK[TEXT]<0.3000>") {
                        let text = &text[..text.len().min(3000)];
                        out.extend(format!(" BODY[TEXT]<0> {{{}}}\r\n", text.len()).bytes());
                        out.extend(text);
                    }
                    if what.contains("BODY.PEEK[]") {
                        out.extend(format!(" BODY[] {{{}}}\r\n", m.raw.len()).bytes());
                        out.extend(&m.raw);
                    }
                    out.extend(b")\r\n");
                }
            }
            "STORE" => {
                for m in &mut state.mailbox(&path).mails {
                    if uids.contains(&m.uid) {
                        let on = what.starts_with('+');
                        if what.contains("\\Seen") {
                            m.seen = on;
                        }
                        if what.contains("\\Answered") {
                            m.answered = on;
                        }
                        if what.contains("\\Flagged") {
                            m.flagged = on;
                        }
                        if what.contains("\\Deleted") {
                            m.deleted = on;
                        }
                    }
                }
            }
            "MOVE" | "COPY" => {
                let to = what.trim_matches('"');
                state.mailboxes.iter().find(|m| m.path == to)?;
                for (_, m) in chosen {
                    state.mailbox(to).add(m.raw, m.seen);
                    let copy = state.mailbox(to).mails.last_mut()?;
                    (copy.answered, copy.flagged) = (m.answered, m.flagged);
                }
                if verb == "MOVE" {
                    state
                        .mailbox(&path)
                        .mails
                        .retain(|m| !uids.contains(&m.uid));
                }
            }
            "EXPUNGE" => {
                let mails = &mut state.mailbox(&path).mails;
                mails.retain(|m| !(m.deleted && uids.contains(&m.uid)));
            }
            _ => return None,
        }
        Some(out)
    }

    fn smtp(&mut self) -> Option<()> {
        if !self.greeted {
            self.send("220 falso\r\n")?;
        }
        let mut to = vec![];
        loop {
            let line = self.line()?;
            match line.split([' ', ':']).next()? {
                "EHLO" => self.send("250-falso\r\n250 AUTH PLAIN\r\n")?,
                "AUTH" => self.send("235 dentro\r\n")?,
                "RCPT" => {
                    to.push(line.split(['<', '>']).nth(1)?.to_owned());
                    self.send("250 bien\r\n")?;
                }
                "DATA" => {
                    self.send("354 sigue\r\n")?;
                    let end = b"\r\n.\r\n";
                    let whole = |b: &[u8]| {
                        let i = b.windows(end.len()).position(|w| w == end);
                        i.map(|i| i + end.len())
                    };
                    let data = self.take(whole)?;
                    let text = String::from_utf8_lossy(&data[..data.len() - 3]).into_owned();
                    self.fake
                        .state()
                        .delivered
                        .push((std::mem::take(&mut to), text));
                    self.send("250 entregado\r\n")?;
                }
                "QUIT" => return None,
                _ => self.send("250 bien\r\n")?,
            }
        }
    }
}

// Conjuntos de IMAP: `3`, `2:5`, `4:*`, `1,7`.
fn belongs(set: &str, n: u32) -> bool {
    let number = |s: &str| s.parse().unwrap_or(u32::MAX);
    set.split(',').any(|part| match part.split_once(':') {
        Some((a, b)) => (number(a)..=number(b)).contains(&n),
        None => number(part) == n,
    })
}
