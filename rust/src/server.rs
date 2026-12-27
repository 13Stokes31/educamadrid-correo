// Conexión con el servidor de correo: dónde está, en qué certificados se confía y qué
// ha pasado cuando algo falla.
use rustls::{
    pki_types::{pem::PemObject, CertificateDer},
    ClientConfig, ClientConnection, RootCertStore, StreamOwned,
};
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    net::{TcpStream, ToSocketAddrs},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, PoisonError,
    },
    time::{Duration, Instant},
};

use crate::api::Server;

pub const NETWORK: &str = "No se pudo acceder al buzón. Comprueba la red y el acceso desde España.";
pub const DENIED: &str =
    "El servidor ha rechazado el usuario o la contraseña. Revísalos y comprueba que el acceso IMAP está activado.";
pub const SLOW: &str = "El servidor tarda demasiado en responder. Inténtalo de nuevo más tarde.";
pub const CUT: &str =
    "Se ha cortado la conexión con el servidor. Comprueba la red e inténtalo de nuevo.";
pub const WAIT: Duration = Duration::from_secs(20);

pub fn educamadrid() -> Server {
    Server {
        imap: "imap.educa.madrid.org".into(),
        imap_port: 993,
        smtp: "smtp01.educa.madrid.org".into(),
        smtp_port: 465,
        certificate: None,
    }
}

pub fn validate(user: &str, password: &str) -> Result<(), String> {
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

// Conexión cifrada que recuerda si se ha roto. Tras un corte o una espera agotada no se
// puede reutilizar: la siguiente respuesta podría ser la de otra orden.
#[derive(Clone)]
pub struct Line {
    stream: Arc<Mutex<StreamOwned<ClientConnection, TcpStream>>>,
    broken: Arc<AtomicBool>,
}

impl Line {
    fn with<R>(&self, work: impl FnOnce(&mut StreamOwned<ClientConnection, TcpStream>) -> R) -> R {
        work(&mut self.stream.lock().unwrap_or_else(PoisonError::into_inner))
    }

    fn watch<T>(&self, result: io::Result<T>) -> io::Result<T> {
        if result.is_err() {
            self.broken.store(true, Ordering::Relaxed);
        }
        result
    }
}

impl Read for Line {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let result = self.with(|s| s.read(buf));
        if matches!(result, Ok(0)) && !buf.is_empty() {
            self.broken.store(true, Ordering::Relaxed);
        }
        self.watch(result)
    }
}

impl Write for Line {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let result = self.with(|s| s.write(buf));
        self.watch(result)
    }
    fn flush(&mut self) -> io::Result<()> {
        let result = self.with(|s| s.flush());
        self.watch(result)
    }
}

// Sesión ya iniciada.
pub struct Open {
    pub session: imap::Session<Line>,
    // Para cortar desde otro hilo.
    pub socket: Arc<TcpStream>,
    // La misma conexión, sin pasar por la biblioteca de IMAP.
    line: Line,
    pub used: Instant,
}

impl Open {
    pub fn broken(&self) -> bool {
        self.line.broken.load(Ordering::Relaxed)
    }

    // Cuánto ocupa el buzón y cuánto cabe, en bytes. Nada si el servidor no lo dice. La
    // biblioteca de IMAP no conoce esta respuesta y se quedaría a la mitad, dejando el resto
    // para la orden siguiente. Por eso se lee aquí entera.
    pub fn quota(&mut self) -> Result<Option<(i64, i64)>, String> {
        const TAG: &str = "espacio";
        let result = (|| {
            write!(self.line, "{TAG} GETQUOTAROOT INBOX\r\n")?;
            self.line.flush()?;
            // De uno en uno, para no llevarse nada de lo que venga después.
            let mut lines = BufReader::with_capacity(1, &mut self.line).take(1 << 16);
            let mut said = String::new();
            loop {
                let mut line = vec![];
                if lines.read_until(b'\n', &mut line)? == 0 {
                    return Err(io::ErrorKind::UnexpectedEof.into());
                }
                let line = String::from_utf8_lossy(&line);
                if let Some(end) = line.strip_prefix(TAG) {
                    return Ok(end.trim_start().starts_with("OK").then_some(said));
                }
                said += &line;
            }
        })();
        match result {
            Ok(said) => Ok(said.and_then(|s| fullest(&s))),
            Err(e) => {
                // Lo que quede por llegar no puede leerse como la respuesta de otra orden.
                self.line.broken.store(true, Ordering::Relaxed);
                Err(cause(&e).into())
            }
        }
    }

    // Comprueba con poca espera que sigue viva. En el móvil la red puede cambiar sin
    // que la conexión se entere.
    pub fn alive(&mut self) -> bool {
        let _ = self.socket.set_read_timeout(Some(Duration::from_secs(5)));
        let alive = self.session.noop().is_ok() && !self.broken();
        let _ = self.socket.set_read_timeout(Some(WAIT));
        alive
    }
}

// De una respuesta como `* QUOTA "ROOT" (STORAGE 561023 5242880)`, en kibibytes. Si hay
// varios límites, cuenta el que está más cerca.
fn fullest(said: &str) -> Option<(i64, i64)> {
    let words: Vec<_> = said
        .split(|c: char| c.is_whitespace() || "()".contains(c))
        .filter(|w| !w.is_empty())
        .collect();
    words
        .windows(3)
        .filter(|w| w[0].eq_ignore_ascii_case("STORAGE"))
        .filter_map(|w| Some((w[1].parse::<i64>().ok()?, w[2].parse::<i64>().ok()?)))
        .filter(|(used, limit)| *used >= 0 && *limit > 0)
        .map(|(used, limit)| (used.saturating_mul(1024), limit.saturating_mul(1024)))
        .min_by_key(|(used, limit)| limit - used)
}

// Llega hasta el servidor y se pone de acuerdo en el cifrado, sin entrar todavía.
pub fn reach(server: &Server) -> Result<(Line, TcpStream), String> {
    let socket = (server.imap.as_str(), server.imap_port)
        .to_socket_addrs()
        .map_err(|_| NETWORK)?
        .find_map(|addr| TcpStream::connect_timeout(&addr, WAIT).ok())
        .ok_or(NETWORK)?;
    socket.set_read_timeout(Some(WAIT)).map_err(|_| NETWORK)?;
    socket.set_write_timeout(Some(WAIT)).map_err(|_| NETWORK)?;
    let roots = match &server.certificate {
        Some(pem) => {
            let mut roots = RootCertStore::empty();
            let own = CertificateDer::from_pem_slice(pem.as_bytes()).map_err(|_| NETWORK)?;
            roots.add(own).map_err(|_| NETWORK)?;
            roots
        }
        None => RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned()),
    };
    let config =
        ClientConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
            .with_safe_default_protocol_versions()
            .map_err(|_| NETWORK)?
            .with_root_certificates(roots)
            .with_no_client_auth();
    let name = server.imap.clone().try_into().map_err(|_| NETWORK)?;
    let tls = ClientConnection::new(Arc::new(config), name).map_err(|_| NETWORK)?;
    let other = socket.try_clone().map_err(|_| NETWORK)?;
    let mut stream = StreamOwned::new(tls, socket);
    stream
        .conn
        .complete_io(&mut stream.sock)
        .map_err(|e| cause(&e))?;
    let line = Line {
        stream: Arc::new(Mutex::new(stream)),
        broken: Arc::default(),
    };
    Ok((line, other))
}

pub fn enter(
    (line, socket): (Line, TcpStream),
    user: &str,
    password: &str,
) -> Result<Open, String> {
    Ok(Open {
        session: login(line.clone(), user, password)?,
        socket: Arc::new(socket),
        line,
        used: Instant::now(),
    })
}

fn cause(e: &io::Error) -> &'static str {
    use io::ErrorKind::*;
    match e.kind() {
        TimedOut | WouldBlock => SLOW,
        UnexpectedEof | ConnectionReset | ConnectionAborted | BrokenPipe => CUT,
        _ => NETWORK,
    }
}

// Causa del fallo al entrar. Solo un «NO» del servidor habla de la contraseña.
fn access_error(e: &imap::Error) -> &'static str {
    match e {
        // El servidor avisa así de que el fallo es suyo y pasajero (RFC 5530).
        imap::Error::No(text) if text.contains("[UNAVAILABLE]") => SLOW,
        imap::Error::No(_) => DENIED,
        imap::Error::ConnectionLost => CUT,
        imap::Error::Io(e) => cause(e),
        _ => NETWORK,
    }
}

// Separado de `enter` para poder probarlo sin cifrado.
pub fn login<T: Read + Write>(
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
