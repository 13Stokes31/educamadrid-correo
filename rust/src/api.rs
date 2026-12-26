// FRB executes these blocking calls on its worker pool. No credentials in errors.
use crate::server::educamadrid;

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

pub fn folders(user: String, password: String) -> Result<Vec<Folder>, String> {
    crate::mail::folders(&educamadrid(), &user, &password)
}
pub fn mailbox(
    user: String,
    password: String,
    folder: String,
    outgoing: bool,
) -> Result<String, String> {
    crate::mail::list(&educamadrid(), &user, &password, &folder, outgoing)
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

pub fn read_message(
    user: String,
    password: String,
    folder: String,
    uid: u32,
    validity: u32,
) -> Result<Content, String> {
    crate::mail::read(&educamadrid(), &user, &password, &folder, uid, validity)
}
pub fn mark_unread(
    user: String,
    password: String,
    folder: String,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    crate::mail::mark_unread(&educamadrid(), &user, &password, &folder, uid, validity)
}
pub fn move_message(
    user: String,
    password: String,
    folder: String,
    uid: u32,
    validity: u32,
    to: String,
) -> Result<(), String> {
    crate::mail::move_message(
        &educamadrid(),
        &user,
        &password,
        &folder,
        uid,
        validity,
        &to,
    )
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

pub fn send_message(user: String, password: String, draft: Draft) -> Result<bool, String> {
    crate::mail::send(&educamadrid(), &user, &password, draft)
}
