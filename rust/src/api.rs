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

/// Persona de una cabecera. El nombre puede faltar.
#[derive(Clone, Debug, PartialEq)]
pub struct Address {
    pub name: String,
    pub email: String,
}

/// Mensaje de una lista. `people` es quien lo envía o, en los propios, quien lo recibe.
/// `time` son los segundos desde 1970 y `thread`, los identificadores de la conversación.
/// `clip`: lleva adjuntos. `glimpse`: cómo empieza el texto; vacío si no se sabe.
#[derive(Clone)]
pub struct Summary {
    pub uid: u32,
    pub seen: bool,
    pub answered: bool,
    pub flagged: bool,
    pub clip: bool,
    pub glimpse: String,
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
/// servidor vuelve a numerarlos: hay que darlo al abrir o mover uno. `older`: hay más.
/// `unread`: los que están sin leer en toda la carpeta, aunque no vayan aquí.
pub struct Listing {
    pub validity: u32,
    pub items: Vec<Summary>,
    pub older: bool,
    pub unread: u32,
}

/// Mensaje con la carpeta en la que está, para juntar los de varias.
#[derive(Clone)]
pub struct Found {
    pub folder: String,
    pub validity: u32,
    pub item: Summary,
}

/// Cuántos mensajes hay en una carpeta de la copia.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Tally {
    pub folder: String,
    pub all: u32,
    pub unread: u32,
    pub flagged: u32,
}

/// Lo que ocupa el buzón en el servidor y lo que cabe en él, en bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Quota {
    pub used: i64,
    pub limit: i64,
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
    /// Cómo se llama quien envía, o vacío si no se sabe.
    pub name: String,
    pub to: Vec<Address>,
    pub cc: Vec<Address>,
    pub bcc: Vec<Address>,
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

/// Cómo está un mensaje de la bandeja de salida. `Waiting`: saldrá solo cuando se pueda.
/// `Refused`: no ha salido y hay que hacer algo. `Unsure`: no se sabe si ha salido.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SendState {
    Waiting,
    Sending,
    Refused,
    Unsure,
    Sent,
}

/// Mensaje de la bandeja de salida. `note` explica por qué sigue ahí.
pub struct Outgoing {
    pub id: String,
    pub people: Vec<Address>,
    pub subject: String,
    pub state: SendState,
    pub note: String,
    /// Cuándo se escribió, en segundos desde 1970.
    pub time: i64,
}

/// Cómo ha acabado un envío. Si ha salido, `note` está vacío salvo que falte la copia.
#[derive(Debug, PartialEq, Eq)]
pub struct Sent {
    pub state: SendState,
    pub note: String,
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

/// El texto de un HTML corto, como el de una firma, sin formato.
#[frb(sync)]
pub fn plain_text(html: String) -> String {
    crate::mail::signature(&html)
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

    /// Los `most` mensajes más nuevos de la copia.
    pub fn listing(&self, folder: String, most: u32) -> Result<Listing, String> {
        self.0.listing(&folder, most)
    }

    /// Descarga más mensajes antiguos de una carpeta.
    pub fn more(&self, folder: String) -> Result<(), String> {
        self.0.more(&folder)
    }

    /// Descarga poco a poco también el contenido, hasta ocupar `mebibytes`. Solo si la copia
    /// se guarda en este equipo. Con cero se deja de descargar.
    pub fn prefetch(&self, mebibytes: u32) -> Result<(), String> {
        self.0.prefetch(u64::from(mebibytes) * 1024 * 1024)
    }

    /// Busca en el servidor, en los mensajes enteros de una carpeta.
    pub fn search(&self, folder: String, text: String) -> Result<Listing, String> {
        self.0.search(&folder, &text)
    }

    pub fn sync(&self, folder: String, asked: bool) -> Result<(), String> {
        self.0.sync(&folder, who(asked))
    }

    pub fn read(&self, folder: String, uid: u32, validity: u32) -> Result<Content, String> {
        self.0.read(&folder, uid, validity)
    }

    /// Marca como leídos o no leídos. Sin red, el servidor se entera más tarde.
    pub fn mark(
        &self,
        folder: String,
        uids: Vec<u32>,
        validity: u32,
        seen: bool,
    ) -> Result<(), String> {
        self.0.mark(&folder, &uids, validity, seen)
    }

    /// Pone o quita la bandera. Sin red, el servidor se entera más tarde.
    pub fn flag(
        &self,
        folder: String,
        uids: Vec<u32>,
        validity: u32,
        on: bool,
    ) -> Result<(), String> {
        self.0.flag(&folder, &uids, validity, on)
    }

    /// Los mensajes sin leer de todas las carpetas, salvo lo no deseado y la papelera. Con
    /// `flagged`, los que tienen bandera. Del más nuevo al más antiguo.
    pub fn gather(&self, flagged: bool, most: u32) -> Result<Vec<Found>, String> {
        self.0.gather(flagged, most)
    }

    /// La conversación de un mensaje, contándolo a él, del más antiguo al más nuevo.
    pub fn talk(&self, folder: String, uid: u32) -> Result<Vec<Found>, String> {
        self.0.talk(&folder, uid)
    }

    pub fn tally(&self) -> Result<Vec<Tally>, String> {
        self.0.tally()
    }

    /// Nada si el servidor no pone límite o no lo dice.
    pub fn quota(&self) -> Result<Option<Quota>, String> {
        self.0.quota()
    }

    /// Lo que ocupan los mensajes guardados enteros, en bytes.
    pub fn used(&self) -> Result<i64, String> {
        self.0.used()
    }

    pub fn move_messages(
        &self,
        folder: String,
        uids: Vec<u32>,
        validity: u32,
        to: String,
    ) -> Result<(), String> {
        self.0.move_messages(&folder, &uids, validity, &to)
    }

    /// Elimina del todo unos mensajes. Solo en la papelera.
    pub fn erase(&self, folder: String, uids: Vec<u32>, validity: u32) -> Result<(), String> {
        self.0.erase(&folder, &uids, validity)
    }

    /// Vacía la papelera hasta el mensaje `last`, el más nuevo que se estaba viendo.
    pub fn empty(&self, folder: String, last: u32, validity: u32) -> Result<(), String> {
        self.0.empty(&folder, last, validity)
    }

    /// Deja un mensaje en la bandeja de salida. Durante `hold` segundos se puede deshacer.
    /// `id` es el de su borrador, que se quita cuando el mensaje sale.
    pub fn post(&self, draft: Draft, id: String, hold: u32) -> Result<(), String> {
        self.0.post(draft, &id, hold)
    }

    pub fn outbox(&self) -> Result<Vec<Outgoing>, String> {
        self.0.outbox()
    }

    /// Saca un mensaje de la salida para seguir escribiéndolo.
    pub fn unpost(&self, id: String) -> Result<OpenDraft, String> {
        self.0.unpost(&id)
    }

    /// Entrega un mensaje de la salida. `asked`: lo pide quien usa la aplicación. Si no, solo
    /// sale lo que se puede repetir sin peligro.
    pub fn flush(&self, id: String, asked: bool) -> Result<Sent, String> {
        self.0.flush(&id, asked)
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
