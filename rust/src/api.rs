// FRB executes these blocking calls on its worker pool. No credentials in errors.
use crate::{engine::Who, frb_generated::StreamSink, server::educamadrid};
use flutter_rust_bridge::frb;
use std::{path::Path, sync::Arc};

/// Servidor de correo. Con `certificate` (en PEM) solo se confía en ese: es para las
/// pruebas con un servidor local.
pub struct Server {
    pub imap: String,
    pub imap_port: u16,
    pub smtp: String,
    pub smtp_port: u16,
    pub certificate: Option<String>,
}

/// Para qué sirve cada carpeta, en el orden en que se enseñan.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum FolderKind {
    Inbox,
    Sent,
    Drafts,
    Archive,
    Other,
    Junk,
    Trash,
}

/// `path` es el nombre en el servidor y `name`, el que se puede leer.
pub struct Folder {
    pub path: String,
    pub name: String,
    pub kind: FolderKind,
}

/// Persona de una cabecera.
pub struct Address {
    pub name: String,
    pub email: String,
}

/// Mensaje de una lista. `people` es quien lo envía o, en los propios, quien lo recibe.
/// `time` son los segundos desde 1970 y `thread`, los identificadores de la conversación.
pub struct Summary {
    pub uid: u32,
    pub seen: bool,
    pub people: Vec<Address>,
    pub reply_to: Vec<Address>,
    pub to: Vec<Address>,
    pub cc: Vec<Address>,
    pub bcc: Vec<Address>,
    pub thread: String,
    pub time: i64,
    pub subject: String,
}

/// Mensajes de una carpeta, del más nuevo al más antiguo. `validity` cambia si el
/// servidor vuelve a numerarlos: hay que darlo al abrir o mover uno.
pub struct Listing {
    pub validity: u32,
    pub items: Vec<Summary>,
}

/// `data` llega vacío si el adjunto está dañado.
pub struct Attachment {
    pub name: String,
    pub data: Vec<u8>,
}

/// Imagen que viaja dentro del mensaje. El HTML la pide como `cid:` y su `id`.
pub struct Picture {
    pub id: String,
    pub data: Vec<u8>,
}

/// Lo que se enseña al abrir un mensaje. `text` puede estar vacío si trae adjuntos.
/// `html` está vacío si el mensaje no trae formato o no conviene dibujarlo.
pub struct Content {
    pub text: String,
    pub html: String,
    pub pictures: Vec<Picture>,
    pub attachments: Vec<Attachment>,
}

/// Mensaje por enviar. `thread` son los identificadores de la conversación a la que se
/// responde.
pub struct Draft {
    pub to: Vec<String>,
    pub cc: Vec<String>,
    pub bcc: Vec<String>,
    pub subject: String,
    pub body: String,
    pub thread: String,
    pub attachments: Vec<Attachment>,
}

/// Borrador guardado en el servidor, para seguir escribiéndolo. `id` es su Message-ID, y
/// está vacío si no lo tiene. `formatted`: traía formato, que aquí se pierde.
pub struct OpenDraft {
    pub id: String,
    pub draft: Draft,
    pub formatted: bool,
}

/// Archivo de la copia cifrada y su clave: 32 bytes en hexadecimal.
pub struct LocalCopy {
    pub path: String,
    pub key: String,
}

/// Lo que cuenta el motor sin que se le pregunte. `Mail`: ha cambiado la copia de
/// `folder`. `Online` y `Offline`: se ha recuperado o perdido la conexión. `Denied`: el
/// servidor rechaza la contraseña.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NewsKind {
    Mail,
    Folders,
    Online,
    Offline,
    Denied,
}

pub struct News {
    pub kind: NewsKind,
    pub folder: String,
}

/// Cuenta abierta. `folders` y `listing` leen la copia local, sin red; `sync` y
/// `sync_folders` la ponen al día. `asked`: lo ha pedido quien usa la aplicación.
#[frb(opaque)]
pub struct Engine(Arc<crate::engine::Engine>);

impl Engine {
    /// Sin `server` se usa EducaMadrid. Sin `copy` no se guarda nada en disco.
    pub fn open(
        server: Option<Server>,
        user: String,
        password: String,
        copy: Option<LocalCopy>,
    ) -> Result<Engine, String> {
        let server = server.unwrap_or_else(educamadrid);
        let copy = copy.as_ref().map(|c| (Path::new(&c.path), c.key.as_str()));
        crate::engine::Engine::open(server, user, password, copy).map(Engine)
    }

    /// Guarda desde ahora la copia en este equipo, cifrada.
    pub fn keep(&self, copy: LocalCopy) -> Result<(), String> {
        self.0.keep(Path::new(&copy.path), &copy.key)
    }

    /// Al revés que `keep`: la copia pasa a la memoria y se borra de este equipo.
    pub fn lift(&self, key: String) -> Result<(), String> {
        self.0.lift(&key)
    }

    /// Desde aquí se espera también el correo nuevo.
    pub fn news(&self, sink: StreamSink<News>) {
        self.0.listen(move |news| {
            let _ = sink.add(news);
        });
    }

    pub fn folders(&self) -> Result<Vec<Folder>, String> {
        self.0.folders()
    }

    pub fn sync_folders(&self, asked: bool) -> Result<(), String> {
        self.0.sync_folders(who(asked))
    }

    pub fn listing(&self, folder: String) -> Result<Listing, String> {
        self.0.listing(&folder)
    }

    pub fn sync(&self, folder: String, asked: bool) -> Result<(), String> {
        self.0.sync(&folder, who(asked))
    }

    pub fn read(&self, folder: String, uid: u32, validity: u32) -> Result<Content, String> {
        self.0.read(&folder, uid, validity)
    }

    /// Marca como leído o no leído. Sin red, el servidor se entera más tarde.
    pub fn mark(&self, folder: String, uid: u32, validity: u32, seen: bool) -> Result<(), String> {
        self.0.mark(&folder, uid, validity, seen)
    }

    pub fn move_message(
        &self,
        folder: String,
        uid: u32,
        validity: u32,
        to: String,
    ) -> Result<(), String> {
        self.0.move_message(&folder, uid, validity, &to)
    }

    /// Elimina del todo un mensaje. Solo en la papelera.
    pub fn erase(&self, folder: String, uid: u32, validity: u32) -> Result<(), String> {
        self.0.erase(&folder, uid, validity)
    }

    /// Vacía la papelera hasta el mensaje `last`, el más nuevo que se estaba viendo.
    pub fn empty(&self, folder: String, last: u32, validity: u32) -> Result<(), String> {
        self.0.empty(&folder, last, validity)
    }

    /// Dice si la copia ha quedado en Enviados.
    pub fn send(&self, draft: Draft) -> Result<bool, String> {
        self.0.send(draft)
    }

    /// Guarda un borrador en el servidor, en lugar de la versión que hubiera con ese `id`.
    /// `asked`: como en `sync`.
    pub fn save_draft(&self, draft: Draft, id: String, asked: bool) -> Result<(), String> {
        self.0
            .save_draft(draft, &id, if asked { Who::Person } else { Who::Alone })
    }

    pub fn open_draft(&self, folder: String, uid: u32, validity: u32) -> Result<OpenDraft, String> {
        self.0.open_draft(&folder, uid, validity)
    }

    /// Quita un borrador: a la carpeta `to` o, sin ella, del todo, porque ya se ha enviado.
    pub fn drop_draft(&self, id: String, to: Option<String>) -> Result<(), String> {
        self.0.drop_draft(&id, to.as_deref())
    }

    /// En segundo plano no se pregunta por el correo.
    pub fn rest(&self, resting: bool) {
        self.0.rest(resting);
    }

    /// Cierra las conexiones. Con `erase` borra también la copia local.
    pub fn close(&self, erase: bool) {
        self.0.close(erase);
    }
}

// Si Dart desaparece sin cerrar, como cuando Android se lleva la aplicación, no quedan ni
// la conexión ni la contraseña en marcha. Lo que se estuviera enviando termina antes.
impl Drop for Engine {
    fn drop(&mut self) {
        self.0.close(false);
    }
}

fn who(asked: bool) -> Who {
    if asked {
        Who::Retry
    } else {
        Who::Alone
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::fake::Fake;
    use std::time::{Duration, Instant};

    // Android puede llevarse la aplicación sin avisar y dejar el motor en marcha.
    #[test]
    fn si_dart_desaparece_el_motor_se_cierra() {
        let fake = Fake::start("127.0.0.1", 0, 0);
        let server = Some(fake.server());
        let e = Engine::open(server, "ficticio".into(), "ficticia".into(), None).unwrap();
        e.0.listen(|_| {});
        e.sync("INBOX".into(), true).unwrap();
        let inner = Arc::downgrade(&e.0);
        drop(e);
        let start = Instant::now();
        while inner.strong_count() > 0 {
            assert!(start.elapsed() < Duration::from_secs(5), "sigue abierto");
            std::thread::sleep(Duration::from_millis(5));
        }
    }
}
