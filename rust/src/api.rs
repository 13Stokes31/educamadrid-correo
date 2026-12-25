// FRB executes these blocking calls on its worker pool. No credentials in errors.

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
    crate::mail::folders(&user, &password)
}
pub fn mailbox(
    user: String,
    password: String,
    folder: String,
    outgoing: bool,
) -> Result<String, String> {
    crate::mail::list(&user, &password, &folder, outgoing)
}
pub fn read_message(
    user: String,
    password: String,
    folder: String,
    uid: u32,
    validity: u32,
) -> Result<String, String> {
    crate::mail::read(&user, &password, &folder, uid, validity)
}
pub fn mark_unread(
    user: String,
    password: String,
    folder: String,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    crate::mail::mark_unread(&user, &password, &folder, uid, validity)
}
pub fn send_message(
    user: String,
    password: String,
    to: String,
    subject: String,
    body: String,
    thread: String,
) -> Result<bool, String> {
    crate::mail::send(&user, &password, &to, &subject, body, &thread)
}
