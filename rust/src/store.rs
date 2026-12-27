// Copia local de una cuenta: carpetas, cabeceras, mensajes leídos y estados. En un equipo
// privado va a un archivo cifrado; en uno compartido vive en la memoria y no deja rastro.
// Solo es una copia: si no se puede abrir, se empieza otra y se vuelve a descargar.
use rusqlite::{
    params, Connection, ErrorCode, OptionalExtension, Transaction, TransactionBehavior,
};
use std::{
    collections::HashMap,
    fs, io, mem,
    ops::RangeInclusive,
    path::{Path, PathBuf},
    time::Duration,
};

use crate::{
    api::{Folder, FolderKind, Found, Listing, Outgoing, SendState, Summary, Tally},
    mail::{gist, place, summary, whole, Head, Mark, Marks},
};

// Si cambian las tablas, se sube y la copia se vuelve a descargar, menos la bandeja de salida.
const VERSION: i64 = 2;
// Lo que ocupan como mucho los mensajes guardados para leerlos sin conexión, salvo que se
// pida más.
const ROOM: i64 = 200 * 1024 * 1024;
// Segundos que tiene una ventana de Buzón para entregar un mensaje. Si pasan sin decir nada,
// es que se cerró a medias.
const LEASE: i64 = 300;
// Identificadores que se siguen como mucho para juntar una conversación.
const TALK: usize = 100;
const KINDS: [FolderKind; 7] = [
    FolderKind::Inbox,
    FolderKind::Sent,
    FolderKind::Drafts,
    FolderKind::Archive,
    FolderKind::Other,
    FolderKind::Junk,
    FolderKind::Trash,
];
const TABLES: &str = "
    CREATE TABLE folders(
        path TEXT PRIMARY KEY, name TEXT NOT NULL, kind INTEGER NOT NULL,
        position INTEGER NOT NULL, validity INTEGER);
    CREATE TABLE messages(
        folder TEXT NOT NULL REFERENCES folders(path) ON DELETE CASCADE,
        uid INTEGER NOT NULL, seen INTEGER NOT NULL, answered INTEGER NOT NULL,
        flagged INTEGER NOT NULL, header BLOB NOT NULL,
        -- Sacado de la cabecera: cuándo se escribió, su identificador y el del primero de su
        -- conversación.
        time INTEGER NOT NULL, own TEXT NOT NULL, root TEXT NOT NULL,
        -- Si lleva adjuntos y cómo empieza el texto.
        clip INTEGER NOT NULL, glimpse TEXT NOT NULL,
        opened INTEGER, body BLOB, PRIMARY KEY(folder, uid));
    CREATE INDEX by_own ON messages(own);
    CREATE INDEX by_root ON messages(root);
    -- Marcas puestas aquí que el servidor todavía no conoce. `mark`: posición en `Mark::ALL`.
    CREATE TABLE pending(
        folder TEXT NOT NULL, uid INTEGER NOT NULL, mark INTEGER NOT NULL, value INTEGER NOT NULL,
        PRIMARY KEY(folder, uid, mark),
        FOREIGN KEY(folder, uid) REFERENCES messages(folder, uid) ON DELETE CASCADE);
";
// Bandeja de salida: lo que falta por enviar. Es lo único que no está en el servidor, así
// que se conserva aunque cambie `VERSION`. `moment`: hasta cuándo se
// puede deshacer o, mientras se entrega, hasta cuándo se espera a quien lo está haciendo.
const OUTBOX: &str = "CREATE TABLE IF NOT EXISTS outbox(
    id TEXT PRIMARY KEY, letter BLOB NOT NULL, bcc TEXT NOT NULL,
    state INTEGER NOT NULL, moment INTEGER NOT NULL, note TEXT NOT NULL)";
// Estados de la salida.
const WAITING: u8 = 0;
// Reservado por una ventana, pero todavía sin mandar nada.
const TAKEN: u8 = 1;
// El servidor ya ha empezado a recibirlo.
const LEAVING: u8 = 2;
const REFUSED: u8 = 3;
const UNSURE: u8 = 4;

pub struct Store {
    db: Connection,
    place: Option<PathBuf>,
    room: i64,
}

// Lo que hay en el servidor y todavía no está aquí, y si ha cambiado algo.
pub struct Update {
    pub missing: Vec<u32>,
    pub changed: bool,
}

type Result<T> = rusqlite::Result<T>;

fn kind(number: u8) -> FolderKind {
    let found = KINDS.get(usize::from(number)).copied();
    found.unwrap_or(FolderKind::Other)
}

// Columnas de lo que se enseña en una lista, en el orden que espera `item`.
const ITEM: &str = "m.uid, m.seen, m.answered, m.flagged, m.clip, m.glimpse, m.header";

fn item(r: &rusqlite::Row<'_>, outgoing: bool) -> Result<Option<Summary>> {
    let found = summary(r.get_ref(6)?.as_blob()?, r.get(0)?, r.get(1)?, outgoing);
    let Some(found) = found else {
        return Ok(None);
    };
    Ok(Some(Summary {
        answered: r.get(2)?,
        flagged: r.get(3)?,
        clip: r.get(4)?,
        glimpse: r.get(5)?,
        ..found
    }))
}

fn column(mark: Mark) -> &'static str {
    match mark {
        Mark::Seen => "seen",
        Mark::Answered => "answered",
        Mark::Flagged => "flagged",
    }
}

fn erase(place: &Path) {
    for end in ["", "-wal", "-shm", "-journal"] {
        let mut file = place.as_os_str().to_owned();
        file.push(end);
        let _ = fs::remove_file(file);
    }
}

fn folder(dir: &Path) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(dir, fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

impl Store {
    // Nada sale de la memoria.
    pub fn in_memory() -> Result<Store> {
        let db = Connection::open_in_memory()?;
        Self::prepare(&db)?;
        Ok(Store {
            db,
            place: None,
            room: ROOM,
        })
    }

    // `key`: 32 bytes en hexadecimal.
    pub fn on_disk(place: &Path, key: &str) -> Result<Store> {
        if key.len() != 64 || !key.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(rusqlite::Error::InvalidQuery);
        }
        if place.parent().map(folder).is_none_or(|made| made.is_err()) {
            return Err(rusqlite::Error::InvalidPath(place.into()));
        }
        let open = || {
            let db = Connection::open(place)?;
            db.busy_timeout(Duration::from_secs(5))?;
            db.execute_batch(&format!("PRAGMA key = \"x'{key}'\""))?;
            // La primera lectura descubre si la clave es la buena.
            let version: i64 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
            let tables: i64 =
                db.query_row("SELECT count(*) FROM sqlite_master", [], |r| r.get(0))?;
            let old = tables > 0 && version != VERSION;
            if old {
                db.execute_batch(OUTBOX)?;
                let left: i64 = db.query_row("SELECT count(*) FROM outbox", [], |r| r.get(0))?;
                if left == 0 {
                    return Ok(None);
                }
                // Con algo por enviar no se tira el archivo: solo lo que está en el servidor.
                db.execute_batch(
                    "BEGIN; DROP TABLE IF EXISTS pending; DROP TABLE IF EXISTS messages;
                     DROP TABLE IF EXISTS folders; COMMIT",
                )?;
            }
            db.execute_batch("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")?;
            if tables == 0 || old {
                Self::prepare(&db)?;
            } else {
                db.execute_batch("PRAGMA foreign_keys = ON")?;
                db.execute_batch(OUTBOX)?;
            }
            Ok(Some(db))
        };
        let other_key = |e: &rusqlite::Error| {
            matches!(
                e.sqlite_error_code(),
                Some(ErrorCode::NotADatabase | ErrorCode::DatabaseCorrupt)
            )
        };
        let db = match open() {
            Ok(Some(db)) => db,
            Err(e) if !other_key(&e) => return Err(e),
            _ => {
                erase(place);
                open()?.ok_or(rusqlite::Error::InvalidQuery)?
            }
        };
        Ok(Store {
            db,
            place: Some(place.into()),
            room: ROOM,
        })
    }

    fn prepare(db: &Connection) -> Result<()> {
        db.execute_batch(&format!(
            "PRAGMA foreign_keys = ON; BEGIN; {TABLES} {OUTBOX}; PRAGMA user_version = {VERSION}; COMMIT"
        ))
    }

    // Pasa a disco lo que había en la memoria. Si no se puede, sigue en la memoria.
    pub fn settle(&mut self, place: &Path, key: &str) -> Result<()> {
        drop(Self::on_disk(place, key)?);
        // `on_disk` ya ha comprobado la clave.
        self.copy(place, key, "main", "disk")?;
        *self = Self::on_disk(place, key)?;
        Ok(())
    }

    // Al revés: lo guardado pasa a la memoria y el archivo se borra. Se borra aunque no
    // se pueda leer; entonces se empieza de cero.
    pub fn lift(&mut self, key: &str) {
        let Some(place) = self.place.clone() else {
            return;
        };
        let Ok(memory) = Self::in_memory() else {
            return erase(&place);
        };
        let _ = memory.copy(&place, key, "disk", "main");
        mem::replace(self, memory).erase();
    }

    // Copia todo entre esta base, `main`, y la del archivo, `disk`. Lo descargado sin abrir
    // no: en la memoria no cabría.
    fn copy(&self, place: &Path, key: &str, from: &str, to: &str) -> Result<()> {
        self.db.execute(
            &format!("ATTACH ?1 AS disk KEY \"x'{key}'\""),
            [place.to_string_lossy()],
        )?;
        let copied = self.db.execute_batch(&format!(
            "BEGIN;
             DELETE FROM {to}.folders;
             INSERT INTO {to}.folders SELECT * FROM {from}.folders;
             INSERT INTO {to}.messages SELECT folder, uid, seen, answered, flagged, header, time,
               own, root, clip, glimpse, opened, CASE WHEN opened > 0 THEN body END
               FROM {from}.messages;
             INSERT OR REPLACE INTO {to}.outbox SELECT * FROM {from}.outbox;
             INSERT INTO {to}.pending SELECT * FROM {from}.pending;
             COMMIT"
        ));
        if copied.is_err() {
            let _ = self.db.execute_batch("ROLLBACK");
        }
        self.db.execute_batch("DETACH disk")?;
        copied
    }

    // Reserva la escritura desde el principio. Si no, dos ventanas de Buzón abiertas a la
    // vez podrían leer lo mismo y chocar al escribir.
    fn write(&mut self) -> Result<Transaction<'_>> {
        self.db
            .transaction_with_behavior(TransactionBehavior::Immediate)
    }

    // Cierra la copia y la borra entera.
    pub fn erase(self) {
        drop(self.db);
        if let Some(place) = self.place {
            erase(&place);
        }
    }

    pub fn folders(&self) -> Result<Vec<Folder>> {
        let mut rows = self
            .db
            .prepare_cached("SELECT path, name, kind FROM folders ORDER BY position")?;
        let rows = rows.query_map([], |r| {
            Ok(Folder {
                path: r.get(0)?,
                name: r.get(1)?,
                kind: kind(r.get(2)?),
            })
        })?;
        rows.collect()
    }

    // Deja las carpetas como en el servidor. Dice si ha cambiado algo.
    pub fn set_folders(&mut self, all: &[Folder]) -> Result<bool> {
        let row = |f: &Folder| (f.path.clone(), f.name.clone(), f.kind);
        if self.folders()?.iter().map(row).eq(all.iter().map(row)) {
            return Ok(false);
        }
        let t = self.write()?;
        t.execute("UPDATE folders SET position = -1", [])?;
        for (i, f) in all.iter().enumerate() {
            let kind = KINDS.iter().position(|k| *k == f.kind).map(|k| k as u8);
            t.execute(
                "INSERT INTO folders(path, name, kind, position) VALUES(?1, ?2, ?3, ?4)
                 ON CONFLICT(path) DO UPDATE SET name = ?2, kind = ?3, position = ?4",
                params![f.path, f.name, kind, i as u32],
            )?;
        }
        t.execute("DELETE FROM folders WHERE position < 0", [])?;
        t.commit()?;
        Ok(true)
    }

    // Número de serie de la carpeta. Si el servidor lo cambia, los UID ya no valen.
    pub fn validity(&self, folder: &str) -> Result<Option<u32>> {
        let mut q = self
            .db
            .prepare_cached("SELECT validity FROM folders WHERE path = ?1")?;
        Ok(q.query_row([folder], |r| r.get(0)).optional()?.flatten())
    }

    // Si los mensajes de la carpeta son los propios: interesa a quién van.
    pub fn outgoing(&self, folder: &str) -> Result<bool> {
        let mut q = self
            .db
            .prepare_cached("SELECT kind FROM folders WHERE path = ?1")?;
        let found = q.query_row([folder], |r| r.get(0)).optional()?.map(kind);
        Ok(matches!(found, Some(FolderKind::Sent | FolderKind::Drafts)))
    }

    // Los `most` mensajes más nuevos de una carpeta.
    pub fn listing(&self, folder: &str, most: u32) -> Result<Listing> {
        let outgoing = self.outgoing(folder)?;
        let mut q = self.db.prepare_cached(&format!(
            "SELECT {ITEM} FROM messages m WHERE folder = ?1 ORDER BY uid DESC LIMIT ?2"
        ))?;
        let mut rows = q.query(params![folder, i64::from(most) + 1])?;
        let (mut items, mut count) = (vec![], 0);
        while let Some(r) = rows.next()? {
            count += 1;
            if count > most {
                break;
            }
            items.extend(item(r, outgoing)?);
        }
        Ok(Listing {
            validity: self.validity(folder)?.unwrap_or_default(),
            items,
            older: count > most,
            unread: self.db.query_row(
                "SELECT count(*) FROM messages WHERE folder = ?1 AND NOT seen",
                [folder],
                |r| r.get(0),
            )?,
        })
    }

    // Mensajes de varias carpetas. `which` es lo que va detrás de `WHERE`.
    fn across(&self, which: &str, values: impl rusqlite::Params) -> Result<Vec<Found>> {
        let mut q = self.db.prepare_cached(&format!(
            "SELECT {ITEM}, m.folder, f.validity, f.kind FROM messages m
             JOIN folders f ON f.path = m.folder WHERE f.validity IS NOT NULL AND {which}"
        ))?;
        let mut rows = q.query(values)?;
        let mut all = vec![];
        while let Some(r) = rows.next()? {
            let own = matches!(kind(r.get(9)?), FolderKind::Sent | FolderKind::Drafts);
            if let Some(item) = item(r, own)? {
                all.push(Found {
                    folder: r.get(7)?,
                    validity: r.get(8)?,
                    item,
                });
            }
        }
        Ok(all)
    }

    // Los que están sin leer, o los que tienen bandera, sin lo no deseado ni la papelera. Los
    // propios no cuentan como pendientes de leer.
    pub fn gather(&self, flagged: bool, most: u32) -> Result<Vec<Found>> {
        let which = if flagged {
            "m.flagged AND f.kind NOT IN (5, 6)"
        } else {
            "NOT m.seen AND f.kind IN (0, 3, 4)"
        };
        self.across(&format!("{which} ORDER BY m.time DESC LIMIT ?1"), [most])
    }

    // La conversación de un mensaje, del más antiguo al más nuevo. Se siguen los
    // identificadores de unos a otros, no el asunto. De los que están en dos carpetas, como lo
    // que uno se envía a sí mismo, sale uno.
    pub fn talk(&self, folder: &str, uid: u32) -> Result<Vec<Found>> {
        let mut start = self
            .db
            .prepare_cached("SELECT own, root FROM messages WHERE folder = ?1 AND uid = ?2")?;
        let ids = |r: &rusqlite::Row<'_>| Ok([r.get::<_, String>(0)?, r.get(1)?]);
        let Some(first) = start.query_row(params![folder, uid], ids).optional()? else {
            return Ok(vec![]);
        };
        let mut next = self
            .db
            .prepare_cached("SELECT own, root FROM messages WHERE own = ?1 OR root = ?1")?;
        let mut known: Vec<String> = vec![];
        let mut queue = first.to_vec();
        while let Some(id) = queue.pop() {
            if id.is_empty() || known.contains(&id) || known.len() >= TALK {
                continue;
            }
            for pair in next.query_map([&id], ids)? {
                queue.extend(pair?);
            }
            known.push(id);
        }
        let own = "m.folder = ?1 AND m.uid = ?2";
        let mut all = self.across(own, params![folder, uid])?;
        let mut taken: Vec<String> = first.into_iter().take(1).collect();
        for id in known {
            let which = "m.own = ?1 AND (f.kind NOT IN (2, 5, 6) OR m.folder = ?2)
                 ORDER BY m.folder <> ?2, f.position";
            if !taken.contains(&id) {
                all.extend(self.across(which, params![id, folder])?.into_iter().take(1));
                taken.push(id);
            }
        }
        all.sort_by_key(|m| m.item.time);
        Ok(all)
    }

    pub fn tally(&self) -> Result<Vec<Tally>> {
        let mut q = self.db.prepare_cached(
            "SELECT folder, count(*), sum(NOT seen), sum(flagged) FROM messages GROUP BY folder",
        )?;
        let rows = q.query_map([], |r| {
            Ok(Tally {
                folder: r.get(0)?,
                all: r.get(1)?,
                unread: r.get(2)?,
                flagged: r.get(3)?,
            })
        })?;
        rows.collect()
    }

    // Dónde están los mensajes con ese identificador: carpeta, UID y número de serie.
    pub fn whereabouts(&self, id: &str) -> Result<Vec<(String, u32, u32)>> {
        let mut q = self.db.prepare_cached(
            "SELECT m.folder, m.uid, f.validity FROM messages m JOIN folders f ON f.path = m.folder
             WHERE m.own = ?1 AND f.validity IS NOT NULL",
        )?;
        let rows = q.query_map([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
        rows.collect()
    }

    // Quita lo que ya no está en el servidor y pone al día las marcas. `rows` es lo que hay
    // allí entre los UID de `span`: el UID y sus marcas.
    pub fn update(
        &mut self,
        folder: &str,
        validity: u32,
        rows: &[(u32, Marks)],
        span: RangeInclusive<u32>,
    ) -> Result<Update> {
        let same = self.validity(folder)? == Some(validity);
        let t = self.write()?;
        let mut changed = !same;
        if !same {
            t.execute(
                "INSERT INTO folders(path, name, kind, position, validity) VALUES(?1, ?1, ?2, 0, ?3)
                 ON CONFLICT(path) DO UPDATE SET validity = ?3",
                params![folder, if folder == "INBOX" { 0 } else { 4 }, validity],
            )?;
            t.execute("DELETE FROM messages WHERE folder = ?1", [folder])?;
        }
        let mut known = HashMap::new();
        {
            // `waiting`: un bit por cada marca puesta aquí que el servidor no conoce.
            let mut q = t.prepare_cached(
                "SELECT m.uid, m.seen, m.answered, m.flagged, coalesce((SELECT sum(1 << p.mark)
                   FROM pending p WHERE p.folder = m.folder AND p.uid = m.uid), 0)
                 FROM messages m WHERE m.folder = ?1 AND m.uid BETWEEN ?2 AND ?3",
            )?;
            let mut all = q.query(params![folder, span.start(), span.end()])?;
            while let Some(r) = all.next()? {
                let marks = Marks {
                    seen: r.get(1)?,
                    answered: r.get(2)?,
                    flagged: r.get(3)?,
                };
                known.insert(r.get::<_, u32>(0)?, (marks, r.get::<_, u8>(4)?));
            }
        }
        let mut missing = vec![];
        for (uid, told) in rows {
            let Some((was, waiting)) = known.remove(uid) else {
                missing.push(*uid);
                continue;
            };
            // Lo que se ha marcado aquí manda hasta que se entere el servidor.
            let keep = |bit: u8, mine, theirs| {
                if waiting >> bit & 1 == 1 {
                    mine
                } else {
                    theirs
                }
            };
            let now = Marks {
                seen: keep(0, was.seen, told.seen),
                answered: keep(1, was.answered, told.answered),
                flagged: keep(2, was.flagged, told.flagged),
            };
            if now != was {
                changed = true;
                t.execute(
                    "UPDATE messages SET seen = ?3, answered = ?4, flagged = ?5
                     WHERE folder = ?1 AND uid = ?2",
                    params![folder, uid, now.seen, now.answered, now.flagged],
                )?;
            }
        }
        for uid in known.keys() {
            changed = true;
            t.execute(
                "DELETE FROM messages WHERE folder = ?1 AND uid = ?2",
                params![folder, uid],
            )?;
        }
        t.commit()?;
        // Primero lo más nuevo: es lo que se ve antes.
        missing.sort_unstable_by(|a, b| b.cmp(a));
        Ok(Update { missing, changed })
    }

    pub fn add(&mut self, folder: &str, rows: &[Head]) -> Result<()> {
        let t = self.write()?;
        for m in rows {
            let (time, own, root) = place(&m.raw);
            t.execute(
                "INSERT OR IGNORE INTO messages(folder, uid, seen, answered, flagged, header, time,
                   own, root, clip, glimpse) VALUES(?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                params![
                    folder,
                    m.uid,
                    m.marks.seen,
                    m.marks.answered,
                    m.marks.flagged,
                    m.raw,
                    time,
                    own,
                    root,
                    m.clip,
                    m.glimpse
                ],
            )?;
        }
        t.commit()
    }

    pub fn remove(&self, folder: &str, uids: RangeInclusive<u32>) -> Result<()> {
        self.db.execute(
            "DELETE FROM messages WHERE folder = ?1 AND uid BETWEEN ?2 AND ?3",
            params![folder, uids.start(), uids.end()],
        )?;
        Ok(())
    }

    pub fn body(&self, folder: &str, uid: u32) -> Result<Option<Vec<u8>>> {
        let mut q = self
            .db
            .prepare_cached("SELECT body FROM messages WHERE folder = ?1 AND uid = ?2")?;
        let body = q.query_row(params![folder, uid], |r| r.get(0));
        Ok(body.optional()?.flatten())
    }

    // Guarda un mensaje abierto. Si no caben, se van los que hace más que no se abren.
    pub fn keep(&mut self, folder: &str, uid: u32, body: &[u8]) -> Result<()> {
        self.keep_within(folder, uid, body, self.room)
    }

    fn keep_within(&mut self, folder: &str, uid: u32, body: &[u8], room: i64) -> Result<()> {
        let (glimpse, clip) = gist(body);
        let t = self.write()?;
        t.execute(
            "UPDATE messages SET body = ?3, glimpse = ?4, clip = ?5,
             opened = (SELECT coalesce(max(opened), 0) + 1 FROM messages)
             WHERE folder = ?1 AND uid = ?2",
            params![folder, uid, body, glimpse, clip],
        )?;
        t.execute(
            "UPDATE messages SET body = NULL, opened = NULL WHERE rowid IN (
               SELECT id FROM (
                 SELECT rowid AS id, sum(length(body)) OVER (ORDER BY opened DESC, uid DESC) AS total
                 FROM messages WHERE body IS NOT NULL)
               WHERE total > ?1)",
            [room],
        )?;
        t.commit()
    }

    // Lo que puede ocupar el contenido, en bytes. En la memoria, siempre lo mismo.
    pub fn grow(&mut self, room: i64) {
        if self.place.is_some() {
            self.room = room.max(ROOM);
        }
    }
    pub fn kept_on_disk(&self) -> bool {
        self.place.is_some()
    }
    // Lo que ocupan los mensajes guardados enteros.
    pub fn used(&self) -> Result<i64> {
        let sum = "SELECT coalesce(sum(length(body)), 0) FROM messages";
        self.db.query_row(sum, [], |r| r.get(0))
    }
    // Sitio que queda para contenido.
    pub fn space(&self) -> Result<i64> {
        Ok(self.room - self.used()?)
    }

    // El siguiente mensaje que falta por descargar entero: carpeta, UID y número de serie.
    // Primero Entrada, y de cada carpeta lo más nuevo. La papelera y lo no deseado no.
    pub fn bare(&self) -> Result<Option<(String, u32, u32)>> {
        let mut q = self.db.prepare_cached(
            "SELECT m.folder, m.uid, f.validity FROM folders f JOIN messages m ON m.folder = f.path
             WHERE m.body IS NULL AND m.opened IS NULL AND f.kind IN (0, 1, 3, 4)
               AND f.validity IS NOT NULL
             ORDER BY f.position, m.uid DESC LIMIT 1",
        )?;
        q.query_row([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .optional()
    }

    // Guarda un mensaje que nadie ha abierto: será de los primeros en irse. Sin contenido,
    // apunta que no hay que volver a pedirlo.
    pub fn stock(&self, folder: &str, uid: u32, body: Option<&[u8]>) -> Result<()> {
        let Some(body) = body else {
            self.db.execute(
                "UPDATE messages SET opened = -1 WHERE folder = ?1 AND uid = ?2 AND body IS NULL",
                params![folder, uid],
            )?;
            return Ok(());
        };
        let (glimpse, clip) = gist(body);
        self.db.execute(
            "UPDATE messages SET body = ?3, opened = 0, glimpse = ?4, clip = ?5
             WHERE folder = ?1 AND uid = ?2 AND body IS NULL",
            params![folder, uid, body, glimpse, clip],
        )?;
        Ok(())
    }

    // Deja un mensaje en la salida. Hasta `moment` no sale solo.
    pub fn post(&self, id: &str, letter: &[u8], bcc: &str, moment: i64) -> Result<()> {
        self.db.execute(
            "INSERT INTO outbox(id, letter, bcc, state, moment, note) VALUES(?1, ?2, ?3, ?4, ?5, '')",
            params![id, letter, bcc, WAITING, moment],
        )?;
        Ok(())
    }

    pub fn outbox(&self, now: i64) -> Result<Vec<Outgoing>> {
        let mut q = self.db.prepare_cached(
            "SELECT id, letter, bcc, state, moment, note FROM outbox ORDER BY rowid",
        )?;
        let rows = q.query_map([], |r| {
            let bcc: String = r.get(2)?;
            let head = summary(&whole(r.get_ref(1)?.as_blob()?, &bcc), 0, true, true);
            let held = r.get::<_, i64>(4)? > now;
            let mut note: String = r.get(5)?;
            let state = match r.get::<_, u8>(3)? {
                TAKEN | LEAVING if held => SendState::Sending,
                REFUSED => SendState::Refused,
                LEAVING | UNSURE => {
                    if note.is_empty() {
                        note = "Buzón se cerró mientras lo enviaba: puede que haya salido.".into();
                    }
                    SendState::Unsure
                }
                _ => SendState::Waiting,
            };
            let (people, subject, time) = head
                .map(|h| (h.people, h.subject, h.time))
                .unwrap_or_default();
            Ok(Outgoing {
                id: r.get(0)?,
                people,
                subject,
                state,
                note,
                time,
            })
        })?;
        rows.collect()
    }

    // Reserva un mensaje para entregarlo, y así no lo mandan dos ventanas a la vez. Sin
    // `asked` solo se lleva lo que se puede repetir sin peligro.
    pub fn claim(&self, id: &str, now: i64, asked: bool) -> Result<Option<(Vec<u8>, String)>> {
        let mut q = self.db.prepare_cached(
            "UPDATE outbox SET state = ?5, moment = ?2 + ?3, note = '' WHERE id = ?1 AND
               CASE WHEN ?4 THEN state NOT IN (?5, ?6) OR moment <= ?2
                    ELSE state IN (?7, ?5) AND moment <= ?2 END
             RETURNING letter, bcc",
        )?;
        let values = params![id, now, LEASE, asked, TAKEN, LEAVING, WAITING];
        q.query_row(values, |r| Ok((r.get(0)?, r.get(1)?)))
            .optional()
    }

    // Desde aquí, si Buzón se cierra no se sabrá si ha salido.
    pub fn leaving(&self, id: &str, now: i64) -> Result<()> {
        self.db.execute(
            "UPDATE outbox SET state = ?2, moment = ?3 WHERE id = ?1",
            params![id, LEAVING, now + LEASE],
        )?;
        Ok(())
    }

    // No se ha podido entregar.
    pub fn hold(&self, id: &str, state: SendState, now: i64, note: &str) -> Result<()> {
        let state = match state {
            SendState::Refused => REFUSED,
            SendState::Unsure => UNSURE,
            _ => WAITING,
        };
        self.db.execute(
            "UPDATE outbox SET state = ?2, moment = ?3, note = ?4 WHERE id = ?1",
            params![id, state, now, note],
        )?;
        Ok(())
    }

    // Saca un mensaje de la salida, si nadie lo está entregando.
    pub fn unpost(&self, id: &str, now: i64) -> Result<Option<Vec<u8>>> {
        let mut q = self.db.prepare_cached(
            "DELETE FROM outbox WHERE id = ?1 AND (state NOT IN (?3, ?4) OR moment <= ?2)
             RETURNING letter, bcc",
        )?;
        q.query_row(params![id, now, TAKEN, LEAVING], |r| {
            Ok(whole(r.get_ref(0)?.as_blob()?, &r.get::<_, String>(1)?))
        })
        .optional()
    }

    pub fn delivered(&self, id: &str) -> Result<()> {
        self.db.execute("DELETE FROM outbox WHERE id = ?1", [id])?;
        Ok(())
    }

    pub fn seen(&self, folder: &str, uid: u32) -> Result<Option<bool>> {
        let mut q = self
            .db
            .prepare_cached("SELECT seen FROM messages WHERE folder = ?1 AND uid = ?2")?;
        q.query_row(params![folder, uid], |r| r.get(0)).optional()
    }

    // `told`: el servidor ya lo sabe. Dice si el mensaje está en la copia.
    pub fn mark(
        &mut self,
        folder: &str,
        uid: u32,
        (mark, on): (Mark, bool),
        told: bool,
    ) -> Result<bool> {
        let t = self.write()?;
        let found = t.execute(
            &format!(
                "UPDATE messages SET {} = ?3 WHERE folder = ?1 AND uid = ?2",
                column(mark)
            ),
            params![folder, uid, on],
        )?;
        if told {
            t.execute(
                "DELETE FROM pending WHERE folder = ?1 AND uid = ?2 AND mark = ?3",
                params![folder, uid, mark as u8],
            )?;
        } else if found > 0 {
            t.execute(
                "INSERT OR REPLACE INTO pending(folder, uid, mark, value) VALUES(?1, ?2, ?3, ?4)",
                params![folder, uid, mark as u8, on],
            )?;
        }
        t.commit()?;
        Ok(found > 0)
    }

    pub fn pending(&self, folder: &str) -> Result<Vec<(u32, (Mark, bool))>> {
        let mut q = self.db.prepare_cached(
            "SELECT uid, mark, value FROM pending WHERE folder = ?1 ORDER BY uid",
        )?;
        let rows = q.query_map([folder], |r| {
            let mark = Mark::ALL.get(usize::from(r.get::<_, u8>(1)?));
            Ok((r.get(0)?, (*mark.unwrap_or(&Mark::Seen), r.get(2)?)))
        })?;
        rows.collect()
    }

    // Carpetas con marcas pendientes.
    pub fn waiting(&self) -> Result<Vec<String>> {
        let mut q = self
            .db
            .prepare_cached("SELECT DISTINCT folder FROM pending")?;
        let rows = q.query_map([], |r| r.get(0))?;
        rows.collect()
    }

    // El servidor ya sabe esa marca. Si entretanto ha cambiado, sigue pendiente.
    pub fn told(&self, folder: &str, uid: u32, (mark, on): (Mark, bool)) -> Result<()> {
        self.db.execute(
            "DELETE FROM pending WHERE folder = ?1 AND uid = ?2 AND mark = ?3 AND value = ?4",
            params![folder, uid, mark as u8, on],
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const KEY: &str = "2dd29ca851e7b56e4697b0e1f08507293d761a05ce4d1b628663f411a8086d99";
    const OTHER: &str = "0000000000000000000000000000000000000000000000000000000000000000";

    // Carpeta propia de cada prueba, dentro de la de compilación.
    fn place(name: &str) -> PathBuf {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let file = dir.join("target/pruebas").join(name).join("copia.db");
        erase(&file);
        file
    }
    fn head(uid: u32, seen: bool, raw: &[u8]) -> Head {
        Head {
            uid,
            marks: marks(seen),
            raw: raw.into(),
            glimpse: String::new(),
            clip: false,
        }
    }
    fn marks(seen: bool) -> Marks {
        Marks {
            seen,
            ..Marks::default()
        }
    }
    fn fill(store: &mut Store) {
        store.update("INBOX", 7, &[], 0..=u32::MAX).unwrap();
        let header = b"From: Uno <uno@example.org>\r\nSubject: Claustro\r\n\r\n";
        store
            .add("INBOX", &[head(1, false, header), head(2, true, header)])
            .unwrap();
    }

    #[test]
    fn la_copia_en_disco_va_cifrada_y_se_vuelve_a_abrir() {
        let place = place("cifrada");
        let mut store = Store::on_disk(&place, KEY).unwrap();
        fill(&mut store);
        store.keep("INBOX", 1, b"cuerpo secreto").unwrap();
        // Con la copia abierta, lo último puede estar todavía en el archivo auxiliar.
        for end in ["", "-wal"] {
            let file = format!("{}{end}", place.display());
            let bytes = fs::read(file).unwrap_or_default();
            for secret in ["Claustro", "uno@example.org", "secreto", "SQLite format"] {
                let found = bytes.windows(secret.len()).any(|w| w == secret.as_bytes());
                assert!(!found, "{secret} se lee en el archivo{end}");
            }
        }
        drop(store);
        let store = Store::on_disk(&place, KEY).unwrap();
        assert_eq!(
            store.listing("INBOX", 200).unwrap().items[1].subject,
            "Claustro"
        );
        assert_eq!(store.body("INBOX", 1).unwrap().unwrap(), b"cuerpo secreto");
        store.erase();
        assert!(!place.exists());
    }
    #[test]
    fn lo_que_estaba_en_la_memoria_pasa_a_disco() {
        let place = place("a-disco");
        // Lo que quedara de otra vez no se mezcla.
        let mut old = Store::on_disk(&place, KEY).unwrap();
        fill(&mut old);
        old.add("INBOX", &[head(9, true, b"Subject: viejo\r\n\r\n")])
            .unwrap();
        drop(old);
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store.keep("INBOX", 1, b"cuerpo").unwrap();
        store.mark("INBOX", 2, (Mark::Seen, false), false).unwrap();
        store.settle(&place, KEY).unwrap();
        store.mark("INBOX", 1, (Mark::Seen, true), true).unwrap();
        drop(store);
        let store = Store::on_disk(&place, KEY).unwrap();
        // Cuenta también los que no caben en la lista.
        assert_eq!(store.listing("INBOX", 0).unwrap().unread, 1);
        let items = store.listing("INBOX", 200).unwrap().items;
        assert_eq!(
            items.iter().map(|m| (m.uid, m.seen)).collect::<Vec<_>>(),
            [(2, false), (1, true)]
        );
        assert_eq!(store.validity("INBOX").unwrap(), Some(7));
        assert_eq!(store.body("INBOX", 1).unwrap().unwrap(), b"cuerpo");
        assert_eq!(store.pending("INBOX").unwrap(), [(2, (Mark::Seen, false))]);
    }
    #[test]
    fn lo_guardado_vuelve_a_la_memoria_y_el_archivo_se_borra() {
        let place = place("a-memoria");
        let mut store = Store::on_disk(&place, KEY).unwrap();
        fill(&mut store);
        store.keep("INBOX", 1, b"cuerpo").unwrap();
        store.mark("INBOX", 2, (Mark::Seen, false), false).unwrap();
        store.lift(KEY);
        assert!(!place.exists());
        assert_eq!(store.listing("INBOX", 200).unwrap().items.len(), 2);
        assert_eq!(store.validity("INBOX").unwrap(), Some(7));
        assert_eq!(store.body("INBOX", 1).unwrap().unwrap(), b"cuerpo");
        assert_eq!(store.pending("INBOX").unwrap(), [(2, (Mark::Seen, false))]);
        // Sigue sirviendo, y no vuelve a escribir en el disco.
        store.mark("INBOX", 1, (Mark::Seen, true), true).unwrap();
        assert!(!place.exists());
        // En la memoria no hay nada que mover.
        store.lift(KEY);
        assert_eq!(store.listing("INBOX", 200).unwrap().items.len(), 2);
    }
    #[test]
    fn el_archivo_se_borra_aunque_no_se_pueda_leer() {
        let place = place("a-memoria-otra-clave");
        let mut store = Store::on_disk(&place, KEY).unwrap();
        fill(&mut store);
        store.lift(OTHER);
        assert!(!place.exists());
        assert!(store.listing("INBOX", 200).unwrap().items.is_empty());
        store.set_folders(&[]).unwrap();
    }
    #[test]
    fn con_otra_clave_se_empieza_de_nuevo() {
        let place = place("otra-clave");
        fill(&mut Store::on_disk(&place, KEY).unwrap());
        let store = Store::on_disk(&place, OTHER).unwrap();
        assert!(store.listing("INBOX", 200).unwrap().items.is_empty());
    }
    #[test]
    fn dos_ventanas_pueden_usar_la_misma_copia_a_la_vez() {
        let place = place("dos-ventanas");
        fill(&mut Store::on_disk(&place, KEY).unwrap());
        let ready = std::sync::Barrier::new(2);
        let work = |odd: u32| {
            let mut store = Store::on_disk(&place, KEY).unwrap();
            ready.wait();
            for i in 0..500 {
                let rows = [(1, marks(i % 2 == odd)), (2, marks(i % 2 != odd))];
                store.update("INBOX", 7, &rows, 0..=u32::MAX).unwrap();
                store
                    .mark("INBOX", 1, (Mark::Seen, i % 2 == odd), true)
                    .unwrap();
            }
        };
        std::thread::scope(|s| {
            s.spawn(|| work(0));
            s.spawn(|| work(1));
        });
    }
    #[test]
    fn una_clave_mal_escrita_no_llega_a_la_base() {
        let place = place("clave-mala");
        assert!(Store::on_disk(&place, "x'; DROP TABLE messages; --").is_err());
        assert!(!place.exists());
    }
    #[test]
    fn si_no_caben_se_van_los_que_hace_mas_que_no_se_abren() {
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store.keep_within("INBOX", 2, &[1; 60], 100).unwrap();
        store.keep_within("INBOX", 1, &[2; 60], 100).unwrap();
        assert!(store.body("INBOX", 2).unwrap().is_none());
        assert!(store.body("INBOX", 1).unwrap().is_some());
        // El mensaje sigue en la lista.
        assert_eq!(store.listing("INBOX", 200).unwrap().items.len(), 2);
    }
    #[test]
    fn al_cambiar_las_tablas_se_conserva_lo_que_falta_por_enviar() {
        let place = place("version-anterior");
        for left in [true, false] {
            let mut old = Store::on_disk(&place, KEY).unwrap();
            fill(&mut old);
            if left {
                old.post("<a@b>", b"Subject: sale\r\n\r\n", "", 0).unwrap();
            } else {
                old.delivered("<a@b>").unwrap();
            }
            old.db
                .execute_batch(&format!("PRAGMA user_version = {}", VERSION - 1))
                .unwrap();
            drop(old);
            let store = Store::on_disk(&place, KEY).unwrap();
            assert!(store.listing("INBOX", 9).unwrap().items.is_empty());
            assert_eq!(store.outbox(1).unwrap().len(), usize::from(left));
        }
    }
    // Varias carpetas con sus mensajes: UID, si está leído y cabeceras.
    fn folders(all: &[(&str, FolderKind, &[(u32, bool, &str)])]) -> Store {
        let mut store = Store::in_memory().unwrap();
        let folder = |(path, kind, _): &(&str, FolderKind, _)| Folder {
            path: (*path).into(),
            name: (*path).into(),
            kind: *kind,
        };
        let known: Vec<_> = all.iter().map(folder).collect();
        store.set_folders(&known).unwrap();
        for (path, _, mails) in all {
            store.update(path, 7, &[], 0..=u32::MAX).unwrap();
            let rows: Vec<_> = mails
                .iter()
                .map(|(uid, seen, raw)| head(*uid, *seen, format!("{raw}\r\n\r\n").as_bytes()))
                .collect();
            store.add(path, &rows).unwrap();
        }
        store
    }
    fn places(all: Vec<Found>) -> Vec<(String, u32)> {
        all.into_iter().map(|m| (m.folder, m.item.uid)).collect()
    }
    fn at(folder: &str, uid: u32) -> (String, u32) {
        (folder.into(), uid)
    }
    #[test]
    fn se_juntan_los_que_estan_sin_leer_y_los_que_tienen_bandera() {
        let day = |d: u32| format!("Date: {d} Dec 2026 10:00:00 +0100");
        let (one, two, three, four) = (day(1), day(2), day(3), day(4));
        let mut store = folders(&[
            (
                "INBOX",
                FolderKind::Inbox,
                &[(1, false, &one), (2, true, &four)],
            ),
            ("Enviados", FolderKind::Sent, &[(1, false, &one)]),
            (
                "Viaje",
                FolderKind::Other,
                &[(5, false, &three), (6, true, &two)],
            ),
            ("Spam", FolderKind::Junk, &[(1, false, &one)]),
            ("Papelera", FolderKind::Trash, &[(1, false, &one)]),
        ]);
        let flag = |store: &mut Store, folder, uid| {
            store
                .mark(folder, uid, (Mark::Flagged, true), true)
                .unwrap()
        };
        assert!(flag(&mut store, "INBOX", 1));
        assert!(flag(&mut store, "Viaje", 6));
        assert!(flag(&mut store, "Papelera", 1));
        let unread = places(store.gather(false, 99).unwrap());
        assert_eq!(unread, [at("Viaje", 5), at("INBOX", 1)]);
        let flagged = store.gather(true, 99).unwrap();
        assert!(flagged.iter().all(|m| m.item.flagged && m.validity == 7));
        assert_eq!(places(flagged), [at("Viaje", 6), at("INBOX", 1)]);
        assert_eq!(places(store.gather(false, 1).unwrap()), [at("Viaje", 5)]);
        let tally = store.tally().unwrap();
        let inbox = tally.iter().find(|t| t.folder == "INBOX").unwrap();
        assert_eq!((inbox.all, inbox.unread, inbox.flagged), (2, 1, 1));
    }
    #[test]
    fn la_conversacion_se_junta_por_identificadores_y_no_por_asunto() {
        let store = folders(&[
            (
                "INBOX",
                FolderKind::Inbox,
                &[
                    (1, true, "Date: 1 Dec 2026 10:00:00 +0100\r\nSubject: Claustro\r\nMessage-ID: <a@x>"),
                    (2, true, "Date: 3 Dec 2026 10:00:00 +0100\r\nSubject: Otro asunto\r\nMessage-ID: <c@x>\r\nReferences: <a@x> <b@x>"),
                    // Mismo asunto, pero otra conversación.
                    (3, true, "Date: 2 Dec 2026 11:00:00 +0100\r\nSubject: Claustro\r\nMessage-ID: <z@x>"),
                    // Lo que uno se envía a sí mismo está dos veces.
                    (4, true, "Date: 2 Dec 2026 10:00:00 +0100\r\nMessage-ID: <b@x>\r\nIn-Reply-To: <a@x>"),
                    (5, true, "Subject: Sin identificador"),
                ],
            ),
            (
                "Enviados",
                FolderKind::Sent,
                &[
                    (8, true, "Date: 2 Dec 2026 10:00:00 +0100\r\nTo: ana@example.org\r\nMessage-ID: <b@x>\r\nIn-Reply-To: <a@x>"),
                    // Contesta solo al último, sin nombrar al primero.
                    (9, true, "Date: 4 Dec 2026 10:00:00 +0100\r\nTo: ana@example.org\r\nMessage-ID: <d@x>\r\nIn-Reply-To: <c@x>"),
                ],
            ),
            (
                "Papelera",
                FolderKind::Trash,
                &[(1, true, "Date: 5 Dec 2026 10:00:00 +0100\r\nMessage-ID: <e@x>\r\nReferences: <a@x>")],
            ),
        ]);
        let talk = |folder: &str, uid| places(store.talk(folder, uid).unwrap());
        let whole = [
            at("INBOX", 1),
            at("INBOX", 4),
            at("INBOX", 2),
            at("Enviados", 9),
        ];
        assert_eq!(talk("INBOX", 1), whole);
        assert_eq!(talk("INBOX", 2), whole);
        let own = [
            at("INBOX", 1),
            at("Enviados", 8),
            at("INBOX", 2),
            at("Enviados", 9),
        ];
        assert_eq!(talk("Enviados", 8), own);
        // En lo propio se ve a quién va, no de quién es.
        let sent = store.talk("INBOX", 1).unwrap().pop().unwrap();
        assert_eq!(sent.item.people[0].email, "ana@example.org");
        assert_eq!(talk("INBOX", 3), [at("INBOX", 3)]);
        assert_eq!(talk("INBOX", 5), [at("INBOX", 5)]);
        assert!(talk("INBOX", 77).is_empty());
        // Lo tirado solo sale desde la papelera.
        assert_eq!(talk("Papelera", 1).last(), Some(&at("Papelera", 1)));
    }
    #[test]
    fn cada_marca_pendiente_manda_sin_tapar_a_las_demas() {
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store
            .mark("INBOX", 1, (Mark::Flagged, true), false)
            .unwrap();
        // El servidor dice que está leído y todavía no sabe lo de la bandera.
        let told = [(1, marks(true)), (2, marks(true))];
        assert!(
            store
                .update("INBOX", 7, &told, 0..=u32::MAX)
                .unwrap()
                .changed
        );
        let items = store.listing("INBOX", 9).unwrap().items;
        assert!(items[1].seen && items[1].flagged);
        assert_eq!(
            store.pending("INBOX").unwrap(),
            [(1, (Mark::Flagged, true))]
        );
        store.told("INBOX", 1, (Mark::Flagged, true)).unwrap();
        // Quitada desde otro sitio.
        store.update("INBOX", 7, &told, 0..=u32::MAX).unwrap();
        assert!(!store.listing("INBOX", 9).unwrap().items[1].flagged);
    }
    #[test]
    fn una_marca_que_cambia_mientras_se_avisa_sigue_pendiente() {
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store.mark("INBOX", 1, (Mark::Seen, true), false).unwrap();
        // Una lista pedida antes no la pisa.
        store
            .update(
                "INBOX",
                7,
                &[(1, marks(false)), (2, marks(true))],
                0..=u32::MAX,
            )
            .unwrap();
        assert_eq!(store.seen("INBOX", 1).unwrap(), Some(true));
        store.mark("INBOX", 1, (Mark::Seen, false), false).unwrap();
        store.told("INBOX", 1, (Mark::Seen, true)).unwrap();
        assert_eq!(store.pending("INBOX").unwrap(), [(1, (Mark::Seen, false))]);
        store.told("INBOX", 1, (Mark::Seen, false)).unwrap();
        assert!(store.pending("INBOX").unwrap().is_empty());
    }
    #[test]
    fn una_carpeta_que_desaparece_se_lleva_sus_mensajes() {
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        let folder = |path: &str, kind| Folder {
            path: path.into(),
            name: path.into(),
            kind,
        };
        let inbox = folder("INBOX", FolderKind::Inbox);
        assert!(store
            .set_folders(&[inbox, folder("Viaje", FolderKind::Other)])
            .unwrap());
        store.update("Viaje", 3, &[], 0..=u32::MAX).unwrap();
        store
            .add("Viaje", &[head(1, true, b"Subject: x\r\n\r\n")])
            .unwrap();
        assert_eq!(store.listing("INBOX", 200).unwrap().items.len(), 2);
        let inbox = folder("INBOX", FolderKind::Inbox);
        assert!(store.set_folders(&[inbox]).unwrap());
        assert!(store.listing("Viaje", 200).unwrap().items.is_empty());
        let inbox = folder("INBOX", FolderKind::Inbox);
        assert!(!store.set_folders(&[inbox]).unwrap());
    }
}
