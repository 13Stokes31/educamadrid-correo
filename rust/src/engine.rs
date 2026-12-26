// Motor de una cuenta. Mantiene una sesión abierta para las órdenes y otra a la espera de
// correo nuevo, y guarda lo descargado en la copia local, que es lo único que lee la
// interfaz. Cuando la copia cambia, avisa.
use imap::types::UnsolicitedResponse;
use std::{
    collections::VecDeque,
    net::{Shutdown, TcpStream},
    path::Path,
    sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError, Weak},
    thread,
    time::{Duration, Instant},
};

use crate::{
    api::{Content, Draft, Folder, FolderKind, Listing, News, NewsKind, OpenDraft, Server},
    mail::{self, CHANGED, HEADERS},
    server::{enter, reach, validate, Line, Open, DENIED, NETWORK},
    store::Store,
};

// Mensajes de cada carpeta que se tienen a mano.
const WINDOW: u32 = 200;
// Cabeceras que se piden de una vez. Cada tanda queda guardada aunque luego se corte.
const BATCH: usize = 50;
// Como mucho, estas entradas en este tiempo. Los servidores bloquean a quien abusa. La
// aplicación sola se queda antes, para no gastar las de quien la usa.
const LOGINS: usize = 40;
const ALONE: usize = 20;
const PERIOD: Duration = Duration::from_secs(600);
// Con la contraseña rechazada solo se prueba si se pide, y no antes de este tiempo.
const PENANCE: Duration = Duration::from_secs(30);
// Cada cuánto se pregunta si hay correo nuevo. EducaMadrid corta la conexión a los 30 s de
// silencio y no avisa antes aunque se espere con IDLE (medido el 26-12-2026). Preguntar
// así de seguido mantiene además abierta la única sesión.
const ROUND: Duration = Duration::from_millis(if cfg!(test) { 20 } else { 20_000 });
// Sin usarla durante este tiempo, antes de una orden se comprueba que sigue viva.
const STALE: Duration = Duration::from_secs(25);
// Tras un corte, cuánto se espera para volver a intentarlo. Después se va doblando.
const RETRY: Duration = Duration::from_millis(if cfg!(test) { 20 } else { 5_000 });
const BUSY: &str = "Demasiadas conexiones seguidas. Espera unos minutos.";
const CLOSED: &str = "Esta cuenta ya está cerrada.";
const BROKEN: &str = "No se puede usar la copia de los correos en este equipo.";

type Session = imap::Session<Line>;

// Quién necesita entrar en el servidor.
#[derive(Clone, Copy, PartialEq)]
pub enum Who {
    // La aplicación por su cuenta.
    Alone,
    // Quien la usa, al abrir, mover o enviar algo.
    Person,
    // Quien la usa, al pedir que se actualice o al entrar: puede haber corregido la
    // contraseña.
    Retry,
}

// Decide si se puede entrar en el servidor.
#[derive(Default)]
struct Gate {
    logins: VecDeque<Instant>,
    denied: Option<Instant>,
}

impl Gate {
    fn check(&mut self, now: Instant, who: Who) -> Result<(), &'static str> {
        if self
            .denied
            .is_some_and(|t| who != Who::Retry || now.duration_since(t) < PENANCE)
        {
            return Err(DENIED);
        }
        while self
            .logins
            .front()
            .is_some_and(|t| now.duration_since(*t) >= PERIOD)
        {
            self.logins.pop_front();
        }
        let most = if who == Who::Alone { ALONE } else { LOGINS };
        if self.logins.len() >= most {
            return Err(BUSY);
        }
        Ok(())
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Awake,
    // En segundo plano: no hace falta preguntar por el correo.
    Resting,
    Closed,
}

pub struct Engine {
    server: Server,
    user: String,
    password: String,
    // Vacía cuando la cuenta se ha cerrado.
    store: Mutex<Option<Store>>,
    // Sesión para las órdenes. Falta si todavía no se ha abierto o si se ha cortado.
    session: Mutex<Option<Open>>,
    gate: Mutex<Gate>,
    mode: Mutex<Mode>,
    awake: Condvar,
    // La conexión abierta, para poder cortarla al cerrar.
    socket: Mutex<Weak<TcpStream>>,
    news: Mutex<Option<Box<dyn Fn(News) + Send>>>,
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Engine {
    // `copy`: archivo y clave de la copia cifrada. Sin ella no se guarda nada en disco.
    pub fn open(
        server: Server,
        user: String,
        password: String,
        copy: Option<(&Path, &str)>,
    ) -> Result<Arc<Engine>, String> {
        validate(&user, &password)?;
        let store = match copy {
            Some((place, key)) => Store::on_disk(place, key),
            None => Store::in_memory(),
        }
        .map_err(|_| BROKEN)?;
        Ok(Arc::new(Engine {
            server,
            user,
            password,
            store: Mutex::new(Some(store)),
            session: Mutex::default(),
            gate: Mutex::default(),
            mode: Mutex::new(Mode::Awake),
            awake: Condvar::new(),
            socket: Mutex::default(),
            news: Mutex::default(),
        }))
    }

    // Empieza a avisar de los cambios y a preguntar por el correo nuevo.
    pub fn listen(self: &Arc<Self>, news: impl Fn(News) + Send + 'static) {
        if lock(&self.news).replace(Box::new(news)).is_none() {
            let me = self.clone();
            thread::spawn(move || me.watch());
        }
    }

    fn tell(&self, kind: NewsKind, folder: &str) {
        if let Some(news) = &*lock(&self.news) {
            news(News {
                kind,
                folder: folder.into(),
            });
        }
    }

    fn with_store<R>(
        &self,
        work: impl FnOnce(&mut Store) -> rusqlite::Result<R>,
    ) -> Result<R, String> {
        let mut store = lock(&self.store);
        work(store.as_mut().ok_or(CLOSED)?).map_err(|_| BROKEN.into())
    }

    fn mode(&self) -> Mode {
        *lock(&self.mode)
    }

    pub fn close(&self, erase: bool) {
        *lock(&self.mode) = Mode::Closed;
        self.awake.notify_all();
        lock(&self.news).take();
        if let Some(socket) = lock(&self.socket).upgrade() {
            let _ = socket.shutdown(Shutdown::Both);
        }
        if let Some(store) = lock(&self.store).take().filter(|_| erase) {
            store.erase();
        }
    }

    // En el móvil, al dejar la aplicación en segundo plano y al volver.
    pub fn rest(&self, resting: bool) {
        let mut mode = lock(&self.mode);
        if *mode != Mode::Closed {
            *mode = if resting { Mode::Resting } else { Mode::Awake };
        }
        drop(mode);
        self.awake.notify_all();
    }

    fn enter(&self, who: Who) -> Result<Open, String> {
        lock(&self.gate).check(Instant::now(), who)?;
        // Lo que falla antes de dar la contraseña no cuenta como una entrada.
        let line = reach(&self.server)?;
        lock(&self.gate).logins.push_back(Instant::now());
        let open = match enter(line, &self.user, &self.password) {
            Ok(open) => open,
            Err(e) => {
                if e == DENIED {
                    lock(&self.gate).denied = Some(Instant::now());
                    self.tell(NewsKind::Denied, "");
                }
                return Err(e);
            }
        };
        lock(&self.gate).denied = None;
        *lock(&self.socket) = Arc::downgrade(&open.socket);
        if self.mode() == Mode::Closed {
            let _ = open.socket.shutdown(Shutdown::Both);
            return Err(CLOSED.into());
        }
        Ok(open)
    }

    // Hace un trabajo en la sesión abierta y, si hace falta, la abre. `again`: se puede
    // repetir sin peligro si la conexión se corta a la mitad.
    fn with_session<R>(
        &self,
        who: Who,
        again: bool,
        mut work: impl FnMut(&mut Session) -> Result<R, String>,
    ) -> Result<R, String> {
        let mut place = lock(&self.session);
        // Fuera de su sitio mientras se usa: si algo falla, no se reutiliza.
        let mut old = place.take().filter(|o| !o.broken());
        if let Some(open) = &mut old {
            if (!again || open.used.elapsed() > STALE) && !open.alive() {
                old = None;
            }
        }
        let reused = old.is_some();
        let mut open = match old {
            Some(open) => open,
            None => self.enter(who)?,
        };
        let mut result = work(&mut open.session);
        if result.is_err() && open.broken() && reused && again {
            open = self.enter(who)?;
            result = work(&mut open.session);
        }
        while open.session.unsolicited_responses.try_recv().is_ok() {}
        if !open.broken() {
            open.used = Instant::now();
            *place = Some(open);
        }
        result
    }

    // Guarda desde ahora la copia en este equipo, cifrada.
    pub fn keep(&self, place: &Path, key: &str) -> Result<(), String> {
        self.with_store(|s| s.settle(place, key))
    }

    pub fn lift(&self, key: &str) -> Result<(), String> {
        self.with_store(|s| {
            s.lift(key);
            Ok(())
        })
    }

    pub fn folders(&self) -> Result<Vec<Folder>, String> {
        self.with_store(|s| s.folders())
    }

    pub fn sync_folders(&self, who: Who) -> Result<(), String> {
        let all = self.with_session(who, true, mail::folders_in)?;
        if self.with_store(|s| s.set_folders(&all))? {
            self.tell(NewsKind::Folders, "");
        }
        Ok(())
    }

    pub fn listing(&self, folder: &str) -> Result<Listing, String> {
        self.with_store(|s| s.listing(folder))
    }

    // Deja la copia de una carpeta como está en el servidor: lo nuevo, lo que se ha ido
    // y lo leído. Lo descargado queda guardado aunque la conexión se corte después.
    pub fn sync(&self, folder: &str, who: Who) -> Result<(), String> {
        self.with_session(who, true, |s| self.sync_in(s, folder))
    }

    fn sync_in(&self, s: &mut Session, folder: &str) -> Result<(), String> {
        let waiting = !self.with_store(|c| c.pending(folder))?.is_empty();
        let info = if waiting {
            s.select(folder)
        } else {
            s.examine(folder)
        }
        .map_err(|_| NETWORK)?;
        let validity = info.uid_validity.ok_or(CHANGED)?;
        if waiting && self.with_store(|c| c.validity(folder))? == Some(validity) {
            self.tell_server(s, folder)?;
        }
        let rows: Vec<(u32, bool)> = if info.exists == 0 {
            vec![]
        } else {
            let first = info.exists.saturating_sub(WINDOW - 1).max(1);
            let rows = s
                .fetch(format!("{first}:{}", info.exists), "(UID FLAGS)")
                .map_err(|_| NETWORK)?;
            rows.iter()
                .filter_map(|r| Some((r.uid?, r.flags().contains(&imap::types::Flag::Seen))))
                .collect()
        };
        let update = self.with_store(|c| c.update(folder, validity, &rows))?;
        if update.changed {
            self.tell(NewsKind::Mail, folder);
        }
        let mut added = 0;
        for part in update.missing.chunks(BATCH) {
            let set: Vec<_> = part.iter().map(u32::to_string).collect();
            let rows = s.uid_fetch(set.join(","), HEADERS).map_err(|_| NETWORK)?;
            let rows: Vec<_> = rows
                .iter()
                .filter_map(|r| {
                    let seen = r.flags().contains(&imap::types::Flag::Seen);
                    Some((r.uid?, seen, r.header()?))
                })
                .collect();
            added += rows.len();
            self.with_store(|c| c.add(folder, &rows))?;
            self.tell(NewsKind::Mail, folder);
        }
        if added == 0 && !update.missing.is_empty() {
            return Err("No se pudieron leer las cabeceras.".into());
        }
        Ok(())
    }

    // Cuenta al servidor lo que se ha marcado aquí. La carpeta ya está abierta.
    fn tell_server(&self, s: &mut Session, folder: &str) -> Result<(), String> {
        for (uid, seen) in self.with_store(|c| c.pending(folder))? {
            let sign = if seen { '+' } else { '-' };
            s.uid_store(uid.to_string(), format!("{sign}FLAGS.SILENT (\\Seen)"))
                .map_err(|_| NETWORK)?;
            self.with_store(|c| c.told(folder, uid, seen))?;
        }
        Ok(())
    }

    fn check(&self, folder: &str, validity: u32) -> Result<(), String> {
        match self.with_store(|c| c.validity(folder))? {
            Some(v) if v == validity => Ok(()),
            _ => Err(CHANGED.into()),
        }
    }

    // Marca aquí y, en cuanto se pueda, en el servidor. Sin red queda pendiente.
    pub fn mark(&self, folder: &str, uid: u32, validity: u32, seen: bool) -> Result<(), String> {
        self.check(folder, validity)?;
        self.with_store(|c| c.mark(folder, uid, seen, false))?;
        self.tell(NewsKind::Mail, folder);
        let _ = self.with_session(Who::Person, true, |s| {
            if s.select(folder).map_err(|_| NETWORK)?.uid_validity == Some(validity) {
                self.tell_server(s, folder)?;
            }
            Ok(())
        });
        Ok(())
    }

    // Un mensaje ya abierto se lee de la copia, sin esperar al servidor.
    pub fn read(
        self: &Arc<Self>,
        folder: &str,
        uid: u32,
        validity: u32,
    ) -> Result<Content, String> {
        self.check(folder, validity)?;
        if let Some(raw) = self.with_store(|c| c.body(folder, uid))? {
            let content = mail::content(&raw)?;
            if self.with_store(|c| c.seen(folder, uid))? == Some(false) {
                let (me, folder) = (self.clone(), folder.to_owned());
                thread::spawn(move || me.mark(&folder, uid, validity, true));
            }
            return Ok(content);
        }
        let (raw, content) = self.with_session(Who::Person, true, |s| {
            mail::read_in(s, folder, uid, validity)
        })?;
        self.with_store(|c| {
            c.mark(folder, uid, true, true)?;
            c.keep(folder, uid, &raw)
        })?;
        self.tell(NewsKind::Mail, folder);
        Ok(content)
    }

    pub fn move_message(
        &self,
        folder: &str,
        uid: u32,
        validity: u32,
        to: &str,
    ) -> Result<(), String> {
        self.check(folder, validity)?;
        // Sin repetir: no se sabría si el primer intento llegó a mover o a copiar.
        self.with_session(Who::Person, false, |s| {
            if !self.with_store(|c| c.pending(folder))?.is_empty() {
                s.select(folder).map_err(|_| NETWORK)?;
                self.tell_server(s, folder)?;
            }
            mail::move_in(s, folder, uid, validity, to)
        })?;
        self.with_store(|c| c.remove(folder, uid..=uid))?;
        self.tell(NewsKind::Mail, folder);
        Ok(())
    }

    // Eliminar del todo solo se puede en la papelera.
    fn erase_set(&self, folder: &str, set: &str, validity: u32) -> Result<(), String> {
        self.check(folder, validity)?;
        let trash = |f: &Folder| f.path == folder && f.kind == FolderKind::Trash;
        // Repetirlo tras un corte solo afecta a esos mismos mensajes.
        self.with_session(Who::Person, true, |s| {
            let known = self.with_store(|c| c.folders())?;
            if !known.iter().any(trash) && !mail::folders_in(s)?.iter().any(trash) {
                return Err("Solo se puede eliminar del todo desde la papelera.".into());
            }
            mail::open(s, folder, 1, validity)?;
            mail::erase_in(s, set)
        })
    }

    pub fn erase(&self, folder: &str, uid: u32, validity: u32) -> Result<(), String> {
        self.erase_set(folder, &uid.to_string(), validity)?;
        self.with_store(|c| c.remove(folder, uid..=uid))?;
        self.tell(NewsKind::Mail, folder);
        Ok(())
    }

    // Vacía la papelera hasta el mensaje `last`, el más nuevo que se estaba viendo: lo que
    // haya llegado después se queda.
    pub fn empty(&self, folder: &str, last: u32, validity: u32) -> Result<(), String> {
        self.erase_set(folder, &format!("1:{last}"), validity)?;
        self.with_store(|c| c.remove(folder, 1..=last))?;
        self.tell(NewsKind::Mail, folder);
        Ok(())
    }

    // Dice si la copia ha quedado en Enviados.
    pub fn send(&self, draft: Draft) -> Result<bool, String> {
        let copy = mail::send(&self.server, &self.user, &self.password, draft)?;
        // El mensaje ya ha salido: un fallo desde aquí no debe invitar a repetirlo.
        let saved = self.with_session(Who::Person, false, |s| mail::save_sent(s, &copy));
        Ok(saved.unwrap_or(false))
    }

    fn drafts(&self, s: &mut Session) -> Result<String, String> {
        let mut all = self.with_store(|c| c.folders())?;
        if !all.iter().any(|f| f.kind == FolderKind::Drafts) {
            // Todavía no se habían pedido las carpetas.
            all = mail::folders_in(s)?;
        }
        let found = all.into_iter().find(|f| f.kind == FolderKind::Drafts);
        found
            .map(|f| f.path)
            .ok_or_else(|| "Tu cuenta no tiene carpeta de borradores.".into())
    }

    // Trabaja con las versiones que haya de un borrador y pone al día su carpeta, si ya se
    // ha abierto. Se puede repetir: lo que dejara a medias se arregla la vez siguiente.
    fn with_draft(
        &self,
        id: &str,
        who: Who,
        mut work: impl FnMut(&mut Session, &str, u32, &[u32]) -> Result<(), String>,
    ) -> Result<(), String> {
        self.with_session(who, true, |s| {
            let folder = self.drafts(s)?;
            let (validity, old) = mail::versions_in(s, &folder, id)?;
            work(s, &folder, validity, &old)?;
            if self.with_store(|c| c.validity(&folder))?.is_some() {
                let _ = self.sync_in(s, &folder);
            }
            Ok(())
        })
    }

    pub fn save_draft(&self, draft: Draft, id: &str, who: Who) -> Result<(), String> {
        let letter = mail::draft_letter(&self.user, draft, id)?;
        self.with_draft(id, who, |s, folder, _, old| {
            // Sin poder quitar la anterior, cada vez que se guardara habría una más.
            if !old.is_empty() {
                mail::can_erase(s)?;
            }
            // Primero la nueva: si algo falla, no se queda sin ninguna.
            mail::add_draft_in(s, folder, &letter)?;
            let _ = mail::erase_in(s, &mail::set(old));
            Ok(())
        })
    }

    pub fn open_draft(&self, folder: &str, uid: u32, validity: u32) -> Result<OpenDraft, String> {
        self.check(folder, validity)?;
        let raw = match self.with_store(|c| c.body(folder, uid))? {
            Some(raw) => raw,
            None => self.with_session(Who::Person, true, |s| {
                mail::fetch_in(s, folder, uid, validity)
            })?,
        };
        mail::open_draft(&raw)
    }

    pub fn drop_draft(&self, id: &str, to: Option<&str>) -> Result<(), String> {
        self.with_draft(id, Who::Person, |s, folder, validity, old| match to {
            None => mail::erase_in(s, &mail::set(old)),
            Some(to) => old
                .iter()
                .try_for_each(|uid| mail::move_in(s, folder, *uid, validity, to)),
        })
    }

    // Hilo que pregunta por el correo nuevo mientras la cuenta está abierta.
    fn watch(&self) {
        let mut pause = RETRY;
        let mut online = true;
        let mut last = String::new();
        loop {
            match self.mode() {
                Mode::Closed => return,
                Mode::Resting => {
                    self.sleep(PERIOD, true);
                    continue;
                }
                Mode::Awake => {}
            }
            match self.look(&mut last) {
                Ok(()) => {
                    pause = RETRY;
                    if !online {
                        online = true;
                        self.tell(NewsKind::Online, "");
                    }
                    self.sleep(ROUND, false);
                }
                Err(_) if self.mode() == Mode::Closed => return,
                Err(e) => {
                    if online && e != DENIED && e != BUSY {
                        online = false;
                        self.tell(NewsKind::Offline, "");
                    }
                    self.sleep(pause, false);
                    pause = (pause * 2).min(Duration::from_secs(60));
                }
            }
        }
    }

    // Mira cuántos mensajes hay en Entrada y cuántos sin leer. Solo si algo ha cambiado
    // desde la última vez pide la lista.
    fn look(&self, last: &mut String) -> Result<(), String> {
        let now = self.with_session(Who::Alone, true, |s| {
            // Si Entrada es la carpeta abierta, sin esto se contestaría con lo que ya se sabía.
            s.noop().map_err(|_| NETWORK)?;
            s.status("INBOX", "(MESSAGES UIDNEXT UNSEEN)")
                .map_err(|_| NETWORK)?;
            let mut now = None;
            while let Ok(said) = s.unsolicited_responses.try_recv() {
                if let UnsolicitedResponse::Status { attributes, .. } = said {
                    now = Some(format!("{attributes:?}"));
                }
            }
            now.ok_or_else(|| NETWORK.into())
        })?;
        if now != *last {
            self.sync("INBOX", Who::Alone)?;
            *last = now;
        }
        // Lo que se marcó sin red, también en las carpetas que no están a la vista. Si una
        // ya no existe en el servidor, no importa.
        for folder in self.with_store(|c| c.waiting())? {
            let _ = self.sync(&folder, Who::Alone);
        }
        Ok(())
    }

    // Se despierta antes si cambia el modo. `resting`: solo mientras siga en reposo.
    fn sleep(&self, time: Duration, resting: bool) {
        let mode = lock(&self.mode);
        let before = *mode;
        if resting && before != Mode::Resting {
            return;
        }
        let _ = self
            .awake
            .wait_timeout_while(mode, time, |now| *now == before);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::fake::{letter, Fake};
    use std::{path::PathBuf, sync::mpsc};

    const KEY: &str = "2dd29ca851e7b56e4697b0e1f08507293d761a05ce4d1b628663f411a8086d99";

    // Servidor falso con tantos mensajes en Entrada: «m1», «m2»…
    fn server(mails: usize) -> Fake {
        let fake = Fake::start("127.0.0.1", 0, 0);
        fake.change(|s| {
            for i in 1..=mails {
                s.mailbox("INBOX").add(letter(&format!("m{i}")), false);
            }
        });
        fake
    }
    fn open(fake: &Fake, copy: Option<(&Path, &str)>) -> Arc<Engine> {
        Engine::open(fake.server(), "ficticio".into(), "ficticia".into(), copy).unwrap()
    }
    fn subjects(e: &Engine) -> Vec<String> {
        let list = e.listing("INBOX").unwrap();
        list.items.into_iter().map(|m| m.subject).collect()
    }
    fn place(name: &str) -> PathBuf {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        dir.join("target/pruebas").join(name).join("copia.db")
    }
    fn until(what: &str, mut done: impl FnMut() -> bool) {
        let start = Instant::now();
        while !done() {
            assert!(start.elapsed() < Duration::from_secs(5), "no llega: {what}");
            thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn se_ponen_al_dia_altas_bajas_y_leidos_sin_repetir_descargas() {
        let fake = server(3);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(subjects(&e), ["m3", "m2", "m1"]);
        fake.change(|s| {
            let inbox = s.mailbox("INBOX");
            inbox.mails.retain(|m| m.uid != 2);
            inbox.mails[0].seen = true;
            inbox.add(letter("m4"), false);
            s.orders.clear();
        });
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(subjects(&e), ["m4", "m3", "m1"]);
        let seen: Vec<_> = e.listing("INBOX").unwrap().items;
        assert_eq!(
            seen.iter().map(|m| m.seen).collect::<Vec<_>>(),
            [false, false, true]
        );
        // Solo se ha pedido la cabecera nueva.
        assert_eq!(fake.state().count("HEADER.FIELDS"), 1);
        assert_eq!(fake.state().count("UID FETCH 4 "), 1);
        fake.change(|s| s.mailbox("INBOX").mails.clear());
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(subjects(&e).is_empty());
    }
    #[test]
    fn un_corte_a_mitad_de_la_descarga_conserva_lo_descargado() {
        let fake = server(120);
        let e = open(&fake, None);
        // La segunda tanda llega a medias.
        fake.state().cut = Some(("UID FETCH 70,", 900));
        assert!(e.sync("INBOX", Who::Retry).is_err());
        assert_eq!(subjects(&e).len(), 50);
        assert_eq!(subjects(&e)[0], "m120");
        fake.state().orders.clear();
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(subjects(&e).len(), 120);
        assert_eq!(subjects(&e)[119], "m1");
        // Sigue por donde iba: lo que ya estaba no se vuelve a pedir.
        assert_eq!(fake.state().count("UID FETCH 120,"), 0);
        assert_eq!(fake.state().count("HEADER.FIELDS"), 2);
    }
    #[test]
    fn solo_se_tienen_a_mano_los_ultimos() {
        let fake = server(WINDOW as usize + 5);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        let all = subjects(&e);
        assert_eq!(all.len(), WINDOW as usize);
        assert_eq!((all[0].as_str(), all[199].as_str()), ("m205", "m6"));
    }
    #[test]
    fn todo_va_por_la_misma_sesion() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.sync_folders(Who::Retry).unwrap();
        assert_eq!(e.folders().unwrap().len(), 5);
        assert_eq!(e.read("INBOX", 1, 7).unwrap().text.trim(), "Texto de m1");
        e.mark("INBOX", 1, 7, false).unwrap();
        e.move_message("INBOX", 2, 7, "Archivo").unwrap();
        assert_eq!(subjects(&e), ["m1"]);
        let mut state = fake.state();
        assert_eq!(state.logins, 1);
        assert!(!state.mailbox("INBOX").mails[0].seen);
        assert_eq!(state.mailbox("Archivo").mails.len(), 1);
    }
    #[test]
    fn si_se_corta_la_sesion_se_abre_otra_y_se_repite() {
        let fake = server(1);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        fake.state().cut = Some(("EXAMINE", 0));
        fake.change(|s| s.mailbox("INBOX").add(letter("m2"), false));
        e.sync("INBOX", Who::Alone).unwrap();
        assert_eq!(subjects(&e), ["m2", "m1"]);
        assert_eq!(fake.state().logins, 2);
    }
    #[test]
    fn mover_no_se_repite_si_no_se_sabe_que_ha_pasado() {
        let fake = server(1);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        // El servidor lo mueve, pero la respuesta no llega.
        fake.state().cut = Some(("UID MOVE", 0));
        assert!(e.move_message("INBOX", 1, 7, "Papelera").is_err());
        assert_eq!(fake.state().count("UID MOVE"), 1);
        assert_eq!(subjects(&e), ["m1"]);
        // Al actualizar se ve lo que ha pasado de verdad.
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(subjects(&e).is_empty());
        assert_eq!(fake.state().mailbox("Papelera").mails.len(), 1);
    }
    #[test]
    fn sin_red_se_abre_lo_ultimo_descargado_y_se_releen_los_mensajes() {
        let fake = server(2);
        let place = place("sin-red");
        let e = open(&fake, Some((&place, KEY)));
        e.sync("INBOX", Who::Retry).unwrap();
        e.sync_folders(Who::Retry).unwrap();
        e.read("INBOX", 1, 7).unwrap();
        e.close(false);
        assert!(e.listing("INBOX").is_err());

        fake.state().down = true;
        let e = open(&fake, Some((&place, KEY)));
        assert_eq!(e.folders().unwrap().len(), 5);
        assert_eq!(subjects(&e), ["m2", "m1"]);
        assert_eq!(e.read("INBOX", 1, 7).unwrap().text.trim(), "Texto de m1");
        // El que nunca se abrió no está, y se dice por qué.
        assert!(e.read("INBOX", 2, 7).is_err());
        assert!(e.sync("INBOX", Who::Retry).is_err());
        assert_eq!(subjects(&e), ["m2", "m1"]);
        // Al quitar la cuenta se borra entera.
        e.close(true);
        assert!(!place.exists());
    }
    #[test]
    fn lo_marcado_sin_red_llega_despues_al_servidor() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.read("INBOX", 1, 7).unwrap();
        assert!(fake.state().mailbox("INBOX").mails[0].seen);
        fake.state().down = true;
        e.mark("INBOX", 1, 7, false).unwrap();
        assert!(!e.listing("INBOX").unwrap().items[1].seen);
        fake.state().down = false;
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(!e.listing("INBOX").unwrap().items[1].seen);
        assert!(!fake.state().mailbox("INBOX").mails[0].seen);
        // Ya no está pendiente: lo que se marque después en otro sitio manda.
        fake.change(|s| s.mailbox("INBOX").mails[0].seen = true);
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(e.listing("INBOX").unwrap().items[1].seen);
        assert!(fake.state().mailbox("INBOX").mails[0].seen);
    }
    #[test]
    fn si_el_servidor_cierra_la_sesion_la_orden_siguiente_funciona() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        let close = || {
            fake.state().down = true;
            thread::sleep(Duration::from_millis(60));
            fake.state().down = false;
        };
        close();
        e.sync("INBOX", Who::Alone).unwrap();
        assert_eq!(fake.state().logins, 2);
        // Mover no se repite, así que antes se comprueba que la sesión sigue viva.
        close();
        e.move_message("INBOX", 1, 7, "Archivo").unwrap();
        assert_eq!(fake.state().logins, 3);
        assert_eq!(fake.state().mailbox("Archivo").mails.len(), 1);
    }
    #[test]
    fn si_el_servidor_vuelve_a_numerar_se_empieza_de_nuevo() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.read("INBOX", 1, 7).unwrap();
        fake.change(|s| {
            let inbox = s.mailbox("INBOX");
            inbox.validity = 8;
            inbox.mails.remove(0);
            inbox.mails[0].uid = 1;
        });
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(subjects(&e), ["m2"]);
        // El 1 de antes era otro mensaje.
        assert_eq!(e.read("INBOX", 1, 7).err().as_deref(), Some(CHANGED));
        assert_eq!(e.read("INBOX", 1, 8).unwrap().text.trim(), "Texto de m2");
    }
    #[test]
    fn el_correo_nuevo_aparece_sin_pedirlo() {
        let fake = server(1);
        let e = open(&fake, None);
        let (tx, rx) = mpsc::channel();
        e.listen(move |n| drop(tx.send((n.kind, n.folder))));
        until("la primera mirada", || subjects(&e).len() == 1);
        assert_eq!(subjects(&e), ["m1"]);
        while rx.try_recv().is_ok() {}
        fake.change(|s| s.mailbox("INBOX").add(letter("m2"), false));
        until("correo nuevo", || subjects(&e).len() == 2);
        assert!(rx.iter().any(|n| n == (NewsKind::Mail, "INBOX".into())));
        // Lo leído en otro sitio también se nota.
        fake.change(|s| s.mailbox("INBOX").mails[0].seen = true);
        until("leído fuera", || e.listing("INBOX").unwrap().items[1].seen);
        assert_eq!(fake.state().logins, 1);

        fake.state().down = true;
        assert!(rx.iter().any(|n| n.0 == NewsKind::Offline));
        fake.change(|s| s.mailbox("INBOX").add(letter("m3"), false));
        fake.state().down = false;
        assert!(rx.iter().any(|n| n.0 == NewsKind::Online));
        until("lo que llegó sin red", || subjects(&e).len() == 3);
        e.close(false);
    }
    #[test]
    fn preguntar_por_el_correo_mantiene_abierta_la_unica_sesion() {
        let fake = server(1);
        // Como EducaMadrid, que corta a quien calla.
        fake.state().patience = Some(Duration::from_millis(150));
        let e = open(&fake, None);
        e.listen(|_| {});
        thread::sleep(Duration::from_millis(500));
        e.move_message("INBOX", 1, 7, "Archivo").unwrap();
        assert_eq!(fake.state().logins, 1);
        // Sin novedades no se vuelve a pedir la lista.
        assert_eq!(fake.state().count("FETCH 1:1 (UID FLAGS)"), 1);
        e.close(false);
    }
    #[test]
    fn lo_marcado_sin_red_en_otra_carpeta_llega_solo() {
        let fake = server(1);
        fake.change(|s| s.mailbox("Archivo").add(letter("viejo"), false));
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.sync("Archivo", Who::Retry).unwrap();
        fake.state().down = true;
        thread::sleep(Duration::from_millis(60));
        e.mark("Archivo", 1, 7, true).unwrap();
        fake.state().down = false;
        e.listen(|_| {});
        until("la marca", || fake.state().mailbox("Archivo").mails[0].seen);
        e.close(false);
    }
    #[test]
    fn en_reposo_no_se_pregunta_y_al_volver_se_mira_enseguida() {
        let fake = server(1);
        let e = open(&fake, None);
        e.listen(|_| {});
        until("la primera mirada", || subjects(&e).len() == 1);
        e.rest(true);
        thread::sleep(ROUND * 3);
        let before = fake.state().count("STATUS");
        fake.change(|s| s.mailbox("INBOX").add(letter("m2"), false));
        thread::sleep(ROUND * 5);
        assert_eq!(fake.state().count("STATUS"), before);
        e.rest(false);
        until("lo de mientras", || subjects(&e).len() == 2);
        e.close(false);
    }
    #[test]
    fn al_cerrar_se_corta_la_conexion() {
        let fake = server(1);
        let e = open(&fake, None);
        e.listen(|_| {});
        until("la primera mirada", || subjects(&e).len() == 1);
        let weak = Arc::downgrade(&e);
        e.close(false);
        drop(e);
        until("el hilo termina", || weak.strong_count() == 0);
    }
    #[test]
    fn con_la_contrasena_rechazada_no_se_insiste() {
        let fake = server(1);
        fake.state().password = "otra".into();
        let e = open(&fake, None);
        assert_eq!(e.sync("INBOX", Who::Retry), Err(DENIED.into()));
        e.listen(|_| {});
        for _ in 0..5 {
            assert_eq!(e.sync("INBOX", Who::Alone), Err(DENIED.into()));
            assert_eq!(e.sync("INBOX", Who::Retry), Err(DENIED.into()));
        }
        thread::sleep(RETRY * 5);
        assert_eq!(fake.state().logins, 1);
        e.close(false);
    }
    #[test]
    fn dos_hilos_no_prueban_a_la_vez_una_contrasena_mala() {
        let fake = server(1);
        fake.state().password = "otra".into();
        let e = open(&fake, None);
        e.listen(|_| {});
        let _ = e.sync("INBOX", Who::Retry);
        thread::sleep(RETRY * 5);
        assert_eq!(fake.state().logins, 1);
        e.close(false);
    }
    #[test]
    fn hay_un_tope_de_entradas_y_un_castigo_por_contrasena() {
        let start = Instant::now();
        let after = |s| start + Duration::from_secs(s);
        let mut gate = Gate::default();
        for i in 0..LOGINS as u64 {
            let alone = gate.check(after(i), Who::Alone);
            assert_eq!(alone.is_ok(), i < ALONE as u64);
            assert_eq!(gate.check(after(i), Who::Person), Ok(()));
            gate.logins.push_back(after(i));
        }
        assert_eq!(gate.check(after(100), Who::Retry), Err(BUSY));
        assert_eq!(gate.check(after(650), Who::Retry), Ok(()));
        gate.denied = Some(after(700));
        assert_eq!(gate.check(after(710), Who::Retry), Err(DENIED));
        assert_eq!(gate.check(after(740), Who::Retry), Ok(()));
        assert_eq!(gate.check(after(99_999), Who::Person), Err(DENIED));
    }
    #[test]
    fn se_envia_aunque_el_servidor_salude_sin_cifrar() {
        let draft = || Draft {
            to: vec!["b@example.org".into()],
            cc: vec![],
            bcc: vec![],
            subject: "Prueba".into(),
            body: "hola".into(),
            thread: String::new(),
            attachments: vec![],
        };
        let fake = server(0);
        let e = open(&fake, None);
        fake.state().late = Some(true);
        assert_eq!(e.send(draft()), Ok(true));
        assert_eq!(fake.state().delivered.len(), 1);
        // Sin cifrado no se manda ni la contraseña ni el mensaje.
        fake.change(|s| {
            s.late = Some(false);
            s.orders.clear();
        });
        let error = e.send(draft()).unwrap_err();
        assert!(error.starts_with("No se ha enviado"), "{error}");
        let state = fake.state();
        assert_eq!(state.delivered.len(), 1);
        assert_eq!(state.count("AUTH"), 0, "{:?}", state.orders);
    }
    #[test]
    fn un_mensaje_enviado_queda_en_enviados() {
        let fake = server(0);
        let e = open(&fake, None);
        let draft = Draft {
            to: vec!["b@example.org".into()],
            cc: vec![],
            bcc: vec!["oculta@example.org".into()],
            subject: "Prueba".into(),
            body: "hola".into(),
            thread: String::new(),
            attachments: vec![],
        };
        assert_eq!(e.send(draft), Ok(true));
        let mut state = fake.state();
        let (to, text) = state.delivered[0].clone();
        assert_eq!(to, ["b@example.org", "oculta@example.org"]);
        assert!(!text.contains("oculta"), "{text}");
        let copy = state.mailbox("Enviados").mails[0].raw.clone();
        assert!(String::from_utf8(copy)
            .unwrap()
            .contains("Bcc: oculta@example.org"));
    }
    #[test]
    fn no_se_habla_con_un_servidor_que_no_demuestra_quien_es() {
        let fake = server(1);
        let server = Server {
            certificate: None,
            ..fake.server()
        };
        let e = Engine::open(server, "ficticio".into(), "ficticia".into(), None).unwrap();
        assert!(e.sync("INBOX", Who::Retry).is_err());
        // La contraseña no ha llegado a salir.
        assert_eq!(fake.state().logins, 0);
        assert!(fake.state().orders.is_empty());
    }

    const ID: &str = "<b1@educa.madrid.org>";
    fn draft(body: &str) -> Draft {
        Draft {
            to: vec![],
            cc: vec![],
            bcc: vec![],
            subject: "Reunión".into(),
            body: body.into(),
            thread: String::new(),
            attachments: vec![],
        }
    }
    fn bodies(fake: &Fake, path: &str) -> Vec<String> {
        let mut state = fake.state();
        let mails = state.mailbox(path).mails.iter();
        mails
            .map(|m| {
                mail::open_draft(&m.raw)
                    .unwrap()
                    .draft
                    .body
                    .trim()
                    .to_owned()
            })
            .collect()
    }

    #[test]
    fn un_borrador_sustituye_a_su_version_anterior_y_a_nadie_mas() {
        let fake = server(0);
        fake.change(|s| s.mailbox("Borradores").add(letter("ajeno"), true));
        let e = open(&fake, None);
        e.save_draft(draft("uno"), ID, Who::Person).unwrap();
        // Sin haber abierto la carpeta no hace falta ponerla al día.
        assert!(e.listing("Borradores").unwrap().items.is_empty());
        e.sync("Borradores", Who::Person).unwrap();
        e.save_draft(draft("uno y dos"), ID, Who::Person).unwrap();
        assert_eq!(bodies(&fake, "Borradores"), ["Texto de ajeno", "uno y dos"]);
        // La lista ya está al día y desde ella se puede seguir escribiendo.
        let list = e.listing("Borradores").unwrap();
        assert_eq!(list.items.len(), 2);
        let found = e
            .open_draft("Borradores", list.items[0].uid, list.validity)
            .unwrap();
        assert_eq!(
            (found.id.as_str(), found.draft.body.as_str()),
            (ID, "uno y dos")
        );
        assert_eq!(fake.state().logins, 1);
    }
    #[test]
    fn un_borrador_a_medio_guardar_no_se_pierde_ni_se_repite() {
        let fake = server(0);
        let e = open(&fake, None);
        e.save_draft(draft("uno"), ID, Who::Person).unwrap();
        // Se guarda, pero la confirmación no llega: se repite en otra sesión.
        fake.state().cut = Some(("APPEND", 0));
        e.save_draft(draft("dos"), ID, Who::Person).unwrap();
        assert_eq!(bodies(&fake, "Borradores"), ["dos"]);
        // Se corta antes de quitar la versión anterior: quedan las dos hasta la próxima.
        fake.state().cut = Some(("UID EXPUNGE", 0));
        let _ = e.save_draft(draft("tres"), ID, Who::Person);
        assert!(bodies(&fake, "Borradores").contains(&"tres".to_owned()));
        e.save_draft(draft("cuatro"), ID, Who::Person).unwrap();
        assert_eq!(bodies(&fake, "Borradores"), ["cuatro"]);
        fake.state().down = true;
        thread::sleep(Duration::from_millis(60));
        assert!(e.save_draft(draft("cinco"), ID, Who::Person).is_err());
        assert_eq!(bodies(&fake, "Borradores"), ["cuatro"]);
    }
    #[test]
    fn un_borrador_descartado_va_a_la_papelera_y_uno_enviado_desaparece() {
        let fake = server(0);
        let e = open(&fake, None);
        e.save_draft(draft("descartado"), ID, Who::Person).unwrap();
        e.drop_draft(ID, Some("Papelera")).unwrap();
        assert!(bodies(&fake, "Borradores").is_empty());
        assert_eq!(bodies(&fake, "Papelera"), ["descartado"]);
        e.save_draft(draft("enviado"), ID, Who::Person).unwrap();
        e.drop_draft(ID, None).unwrap();
        assert!(bodies(&fake, "Borradores").is_empty());
        // Quitarlo otra vez no es un error, y la papelera no se toca.
        e.drop_draft(ID, None).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["descartado"]);
    }

    #[test]
    fn solo_se_elimina_del_todo_desde_la_papelera() {
        let fake = server(2);
        for text in ["uno", "dos", "tres"] {
            fake.state().mailbox("Papelera").add(letter(text), true);
        }
        let e = open(&fake, None);
        e.sync("INBOX", Who::Person).unwrap();
        e.sync("Papelera", Who::Person).unwrap();
        let inbox = e.listing("INBOX").unwrap();
        // Ni un mensaje ni una carpeta que no sean de la papelera.
        assert!(e
            .erase("INBOX", inbox.items[0].uid, inbox.validity)
            .is_err());
        assert!(e.empty("INBOX", 99, inbox.validity).is_err());
        assert_eq!(fake.state().mailbox("INBOX").mails.len(), 2);

        let trash = e.listing("Papelera").unwrap();
        e.erase("Papelera", 2, trash.validity).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["Texto de uno", "Texto de tres"]);
        assert_eq!(e.listing("Papelera").unwrap().items.len(), 2);
        // Con otra numeración, ese número puede ser de otro mensaje.
        assert!(e.erase("Papelera", 1, trash.validity + 1).is_err());
        // Lo que llega después de haberla visto no se elimina al vaciarla.
        fake.state().mailbox("Papelera").add(letter("cuatro"), true);
        e.empty("Papelera", 3, trash.validity).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["Texto de cuatro"]);
        assert!(e
            .listing("Papelera")
            .unwrap()
            .items
            .iter()
            .all(|m| m.uid > 3));
        assert_eq!(fake.state().mailbox("INBOX").mails.len(), 2);
    }
    #[test]
    fn si_se_corta_al_eliminar_se_repite_sin_tocar_otros() {
        let fake = server(0);
        for text in ["uno", "dos"] {
            fake.state().mailbox("Papelera").add(letter(text), true);
        }
        let e = open(&fake, None);
        e.sync("Papelera", Who::Person).unwrap();
        let validity = e.listing("Papelera").unwrap().validity;
        fake.state().cut = Some(("UID EXPUNGE", 0));
        e.erase("Papelera", 1, validity).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["Texto de dos"]);
    }

    #[test]
    fn guardar_solo_no_insiste_con_una_contrasena_rechazada() {
        let fake = server(0);
        let e = open(&fake, None);
        fake.state().password = "otra".into();
        assert!(e.save_draft(draft("uno"), ID, Who::Alone).is_err());
        for _ in 0..5 {
            assert!(e.save_draft(draft("uno"), ID, Who::Alone).is_err());
        }
        assert_eq!(fake.state().logins, 1);
    }
}
