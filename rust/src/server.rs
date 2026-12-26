// Conexión con el servidor de correo: dónde está, en qué certificados se confía y qué
// ha pasado cuando algo falla.
use imap::extensions::idle::SetReadTimeout;
use rustls::{
    pki_types::{pem::PemObject, CertificateDer},
    ClientConfig, ClientConnection, RootCertStore, StreamOwned,
};
use std::{
    io::{self, Read, Write},
    net::{TcpStream, ToSocketAddrs},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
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
pub struct Line {
    stream: StreamOwned<ClientConnection, TcpStream>,
    broken: Arc<AtomicBool>,
}

impl Line {
    fn watch<T>(&self, result: io::Result<T>) -> io::Result<T> {
        if result.is_err() {
            self.broken.store(true, Ordering::Relaxed);
        }
        result
    }
}

impl Read for Line {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let result = self.stream.read(buf);
        if matches!(result, Ok(0)) && !buf.is_empty() {
            self.broken.store(true, Ordering::Relaxed);
        }
        self.watch(result)
    }
}

impl Write for Line {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let result = self.stream.write(buf);
        self.watch(result)
    }
    fn flush(&mut self) -> io::Result<()> {
        let result = self.stream.flush();
        self.watch(result)
    }
}

impl SetReadTimeout for Line {
    // La biblioteca quita el límite al terminar de esperar correo. Aquí nunca se quita:
    // se vuelve al de siempre.
    fn set_read_timeout(&mut self, timeout: Option<Duration>) -> imap::error::Result<()> {
        let timeout = Some(timeout.unwrap_or(WAIT));
        Ok(self.stream.sock.set_read_timeout(timeout)?)
    }
}

// Sesión ya iniciada.
pub struct Open {
    pub session: imap::Session<Line>,
    // Para cortar desde otro hilo.
    pub socket: Arc<TcpStream>,
    broken: Arc<AtomicBool>,
    pub used: Instant,
}

impl Open {
    pub fn broken(&self) -> bool {
        self.broken.load(Ordering::Relaxed)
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

// Llega hasta el servidor, sin entrar todavía.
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
    let line = Line {
        stream: StreamOwned::new(tls, socket),
        broken: Arc::default(),
    };
    Ok((line, other))
}

pub fn enter(
    (line, socket): (Line, TcpStream),
    user: &str,
    password: &str,
) -> Result<Open, String> {
    let broken = line.broken.clone();
    Ok(Open {
        session: login(line, user, password)?,
        socket: Arc::new(socket),
        broken,
        used: Instant::now(),
    })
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
