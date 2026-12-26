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
    api::{Folder, FolderKind, Listing},
    mail::summary,
};

// Si cambian las tablas, se sube y la copia se vuelve a descargar.
const VERSION: i64 = 1;
// Lo que ocupan como mucho los mensajes guardados para leerlos sin conexión.
const ROOM: i64 = 200 * 1024 * 1024;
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
        uid INTEGER NOT NULL, seen INTEGER NOT NULL, header BLOB NOT NULL,
        opened INTEGER, body BLOB, PRIMARY KEY(folder, uid));
    -- Marcas de leído puestas aquí que el servidor todavía no conoce.
    CREATE TABLE pending(
        folder TEXT NOT NULL, uid INTEGER NOT NULL, seen INTEGER NOT NULL,
        PRIMARY KEY(folder, uid),
        FOREIGN KEY(folder, uid) REFERENCES messages(folder, uid) ON DELETE CASCADE);
";

pub struct Store {
    db: Connection,
    place: Option<PathBuf>,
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
        Ok(Store { db, place: None })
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
            if tables > 0 && version != VERSION {
                return Ok(None);
            }
            db.execute_batch("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")?;
            if tables == 0 {
                Self::prepare(&db)?;
            } else {
                db.execute_batch("PRAGMA foreign_keys = ON")?;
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
        })
    }

    fn prepare(db: &Connection) -> Result<()> {
        db.execute_batch(&format!(
            "PRAGMA foreign_keys = ON; BEGIN; {TABLES} PRAGMA user_version = {VERSION}; COMMIT"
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

    // Copia todo entre esta base, `main`, y la del archivo, `disk`.
    fn copy(&self, place: &Path, key: &str, from: &str, to: &str) -> Result<()> {
        self.db.execute(
            &format!("ATTACH ?1 AS disk KEY \"x'{key}'\""),
            [place.to_string_lossy()],
        )?;
        let copied = self.db.execute_batch(&format!(
            "BEGIN;
             DELETE FROM {to}.folders;
             INSERT INTO {to}.folders SELECT * FROM {from}.folders;
             INSERT INTO {to}.messages SELECT * FROM {from}.messages;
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

    pub fn listing(&self, folder: &str) -> Result<Listing> {
        let mut q = self
            .db
            .prepare_cached("SELECT kind FROM folders WHERE path = ?1")?;
        let found = q.query_row([folder], |r| r.get(0)).optional()?.map(kind);
        let outgoing = matches!(found, Some(FolderKind::Sent | FolderKind::Drafts));
        let mut q = self.db.prepare_cached(
            "SELECT uid, seen, header FROM messages WHERE folder = ?1 ORDER BY uid DESC",
        )?;
        let mut rows = q.query([folder])?;
        let mut items = vec![];
        while let Some(r) = rows.next()? {
            let header = r.get_ref(2)?.as_blob()?;
            items.extend(summary(header, r.get(0)?, r.get(1)?, outgoing));
        }
        Ok(Listing {
            validity: self.validity(folder)?.unwrap_or_default(),
            items,
        })
    }

    // Quita lo que ya no está en el servidor y pone al día lo leído. `rows` es lo que
    // hay allí: UID y si está leído.
    pub fn update(&mut self, folder: &str, validity: u32, rows: &[(u32, bool)]) -> Result<Update> {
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
            // Lo que se ha marcado aquí manda hasta que se entere el servidor.
            let mut q = t.prepare_cached(
                "SELECT m.uid, m.seen, p.uid IS NOT NULL FROM messages m
                 LEFT JOIN pending p ON p.folder = m.folder AND p.uid = m.uid
                 WHERE m.folder = ?1",
            )?;
            let mut all = q.query([folder])?;
            while let Some(r) = all.next()? {
                known.insert(
                    r.get::<_, u32>(0)?,
                    (r.get::<_, bool>(1)?, r.get::<_, bool>(2)?),
                );
            }
        }
        let mut missing = vec![];
        for (uid, seen) in rows {
            match known.remove(uid) {
                None => missing.push(*uid),
                Some((was, waiting)) if was != *seen && !waiting => {
                    changed = true;
                    t.execute(
                        "UPDATE messages SET seen = ?3 WHERE folder = ?1 AND uid = ?2",
                        params![folder, uid, seen],
                    )?;
                }
                _ => {}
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

    pub fn add(&mut self, folder: &str, rows: &[(u32, bool, &[u8])]) -> Result<()> {
        let t = self.write()?;
        for (uid, seen, header) in rows {
            t.execute(
                "INSERT OR IGNORE INTO messages(folder, uid, seen, header) VALUES(?1, ?2, ?3, ?4)",
                params![folder, uid, seen, header],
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
        self.keep_within(folder, uid, body, ROOM)
    }

    fn keep_within(&mut self, folder: &str, uid: u32, body: &[u8], room: i64) -> Result<()> {
        let t = self.write()?;
        t.execute(
            "UPDATE messages SET body = ?3,
             opened = (SELECT coalesce(max(opened), 0) + 1 FROM messages)
             WHERE folder = ?1 AND uid = ?2",
            params![folder, uid, body],
        )?;
        t.execute(
            "UPDATE messages SET body = NULL, opened = NULL WHERE rowid IN (
               SELECT id FROM (
                 SELECT rowid AS id, sum(length(body)) OVER (ORDER BY opened DESC) AS total
                 FROM messages WHERE body IS NOT NULL)
               WHERE total > ?1)",
            [room],
        )?;
        t.commit()
    }

    pub fn seen(&self, folder: &str, uid: u32) -> Result<Option<bool>> {
        let mut q = self
            .db
            .prepare_cached("SELECT seen FROM messages WHERE folder = ?1 AND uid = ?2")?;
        q.query_row(params![folder, uid], |r| r.get(0)).optional()
    }

    // `told`: el servidor ya lo sabe.
    pub fn mark(&mut self, folder: &str, uid: u32, seen: bool, told: bool) -> Result<()> {
        let t = self.write()?;
        let found = t.execute(
            "UPDATE messages SET seen = ?3 WHERE folder = ?1 AND uid = ?2",
            params![folder, uid, seen],
        )?;
        if told {
            t.execute(
                "DELETE FROM pending WHERE folder = ?1 AND uid = ?2",
                params![folder, uid],
            )?;
        } else if found > 0 {
            t.execute(
                "INSERT OR REPLACE INTO pending(folder, uid, seen) VALUES(?1, ?2, ?3)",
                params![folder, uid, seen],
            )?;
        }
        t.commit()
    }

    pub fn pending(&self, folder: &str) -> Result<Vec<(u32, bool)>> {
        let mut q = self
            .db
            .prepare_cached("SELECT uid, seen FROM pending WHERE folder = ?1 ORDER BY uid")?;
        let rows = q.query_map([folder], |r| Ok((r.get(0)?, r.get(1)?)))?;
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
    pub fn told(&self, folder: &str, uid: u32, seen: bool) -> Result<()> {
        self.db.execute(
            "DELETE FROM pending WHERE folder = ?1 AND uid = ?2 AND seen = ?3",
            params![folder, uid, seen],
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
    fn fill(store: &mut Store) {
        store.update("INBOX", 7, &[]).unwrap();
        let header = b"From: Uno <uno@example.org>\r\nSubject: Claustro\r\n\r\n";
        store
            .add("INBOX", &[(1, false, header), (2, true, header)])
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
        assert_eq!(store.listing("INBOX").unwrap().items[1].subject, "Claustro");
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
        old.add("INBOX", &[(9, true, b"Subject: viejo\r\n\r\n")])
            .unwrap();
        drop(old);
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store.keep("INBOX", 1, b"cuerpo").unwrap();
        store.mark("INBOX", 2, false, false).unwrap();
        store.settle(&place, KEY).unwrap();
        store.mark("INBOX", 1, true, true).unwrap();
        drop(store);
        let store = Store::on_disk(&place, KEY).unwrap();
        let items = store.listing("INBOX").unwrap().items;
        assert_eq!(
            items.iter().map(|m| (m.uid, m.seen)).collect::<Vec<_>>(),
            [(2, false), (1, true)]
        );
        assert_eq!(store.validity("INBOX").unwrap(), Some(7));
        assert_eq!(store.body("INBOX", 1).unwrap().unwrap(), b"cuerpo");
        assert_eq!(store.pending("INBOX").unwrap(), [(2, false)]);
    }
    #[test]
    fn lo_guardado_vuelve_a_la_memoria_y_el_archivo_se_borra() {
        let place = place("a-memoria");
        let mut store = Store::on_disk(&place, KEY).unwrap();
        fill(&mut store);
        store.keep("INBOX", 1, b"cuerpo").unwrap();
        store.mark("INBOX", 2, false, false).unwrap();
        store.lift(KEY);
        assert!(!place.exists());
        assert_eq!(store.listing("INBOX").unwrap().items.len(), 2);
        assert_eq!(store.validity("INBOX").unwrap(), Some(7));
        assert_eq!(store.body("INBOX", 1).unwrap().unwrap(), b"cuerpo");
        assert_eq!(store.pending("INBOX").unwrap(), [(2, false)]);
        // Sigue sirviendo, y no vuelve a escribir en el disco.
        store.mark("INBOX", 1, true, true).unwrap();
        assert!(!place.exists());
        // En la memoria no hay nada que mover.
        store.lift(KEY);
        assert_eq!(store.listing("INBOX").unwrap().items.len(), 2);
    }
    #[test]
    fn el_archivo_se_borra_aunque_no_se_pueda_leer() {
        let place = place("a-memoria-otra-clave");
        let mut store = Store::on_disk(&place, KEY).unwrap();
        fill(&mut store);
        store.lift(OTHER);
        assert!(!place.exists());
        assert!(store.listing("INBOX").unwrap().items.is_empty());
        store.set_folders(&[]).unwrap();
    }
    #[test]
    fn con_otra_clave_se_empieza_de_nuevo() {
        let place = place("otra-clave");
        fill(&mut Store::on_disk(&place, KEY).unwrap());
        let store = Store::on_disk(&place, OTHER).unwrap();
        assert!(store.listing("INBOX").unwrap().items.is_empty());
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
                let rows = [(1, i % 2 == odd), (2, i % 2 != odd)];
                store.update("INBOX", 7, &rows).unwrap();
                store.mark("INBOX", 1, i % 2 == odd, true).unwrap();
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
        assert_eq!(store.listing("INBOX").unwrap().items.len(), 2);
    }
    #[test]
    fn una_marca_que_cambia_mientras_se_avisa_sigue_pendiente() {
        let mut store = Store::in_memory().unwrap();
        fill(&mut store);
        store.mark("INBOX", 1, true, false).unwrap();
        // Una lista pedida antes no la pisa.
        store.update("INBOX", 7, &[(1, false), (2, true)]).unwrap();
        assert_eq!(store.seen("INBOX", 1).unwrap(), Some(true));
        store.mark("INBOX", 1, false, false).unwrap();
        store.told("INBOX", 1, true).unwrap();
        assert_eq!(store.pending("INBOX").unwrap(), [(1, false)]);
        store.told("INBOX", 1, false).unwrap();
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
        store.update("Viaje", 3, &[]).unwrap();
        store
            .add("Viaje", &[(1, true, b"Subject: x\r\n\r\n")])
            .unwrap();
        assert_eq!(store.listing("INBOX").unwrap().items.len(), 2);
        let inbox = folder("INBOX", FolderKind::Inbox);
        assert!(store.set_folders(&[inbox]).unwrap());
        assert!(store.listing("Viaje").unwrap().items.is_empty());
        let inbox = folder("INBOX", FolderKind::Inbox);
        assert!(!store.set_folders(&[inbox]).unwrap());
    }
}
