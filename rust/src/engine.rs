// Motor de una cuenta. Mantiene una sesión abierta para las órdenes y otra a la espera de
// correo nuevo, y guarda lo descargado en la copia local, que es lo único que lee la
// interfaz. Cuando la copia cambia, avisa.
use imap::types::UnsolicitedResponse;
use std::{
    collections::{HashMap, VecDeque},
    net::{Shutdown, TcpStream},
    path::Path,
    sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError, Weak},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use crate::{
    api::{
        Content, Draft, Folder, FolderKind, Found, Listing, News, NewsKind, OpenDraft, Outgoing,
        Quota, SendState, Sent, Server, Tally,
    },
    mail::{self, Fault, Head, Mark, Marks, CHANGED, HEADERS},
    server::{enter, reach, validate, Line, Open, DENIED, NETWORK},
    store::Store,
};

// Los mensajes más nuevos de cada carpeta, que son los que se miran cada vez. Los demás se
// repasan poco a poco, de tantos en tantos, y vuelven a mirarse pasado un tiempo.
const WINDOW: u32 = 200;
const STEP: u32 = 100;
const AGAIN: Duration = Duration::from_secs(3600);
// Lo que se descansa entre un paso y otro, y lo que se espera si alguien está usando Buzón.
const PAUSE: Duration = Duration::from_millis(if cfg!(test) { 1 } else { 500 });
const QUIET: Duration = Duration::from_millis(if cfg!(test) { 0 } else { 3_000 });
// Lo que pasa de aquí no se descarga hasta que se abre.
const BIG: u32 = 20 * 1024 * 1024;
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
// Tras un corte, cuánto se espera para volver a intentarlo. Si no se llega al servidor, se
// prueba siempre así de seguido: no gasta entradas y se nota enseguida que ha vuelto la red.
// Si lo que falla es el servidor ya dentro, cada vez se espera el doble.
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

// Por dónde va el repaso de una carpeta, de lo más nuevo a lo más antiguo.
#[derive(Clone, Copy)]
struct Walk {
    validity: u32,
    // Posición en la carpeta del siguiente que toca. Con cero, ya está entera.
    next: u32,
    // UID más bajo de lo repasado.
    floor: u32,
    since: Instant,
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
    walks: Mutex<HashMap<String, Walk>>,
    // Si se descarga también el contenido, y la última vez que alguien pidió algo.
    contents: Mutex<bool>,
    asked: Mutex<Option<Instant>>,
}

fn epoch() -> i64 {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    now.map_or(0, |t| t.as_secs() as i64)
}

// UID y marcas de los mensajes entre dos posiciones de la carpeta abierta.
fn states(s: &mut Session, first: u32, last: u32) -> Result<Vec<(u32, Marks)>, String> {
    if last < first {
        return Ok(vec![]);
    }
    let rows = s
        .fetch(format!("{first}:{last}"), "(UID FLAGS)")
        .map_err(|_| NETWORK)?;
    Ok(rows
        .iter()
        .filter_map(|r| Some((r.uid?, Marks::of(r.flags()))))
        .collect())
}

// Desde qué UID cubren esas filas, si empiezan en la posición `first`.
fn lowest(rows: &[(u32, Marks)], first: u32, before: u32) -> u32 {
    if first <= 1 {
        return 0;
    }
    rows.iter().map(|r| r.0).min().unwrap_or(before)
}

fn put(s: &mut Session, uids: &[u32], (mark, on): (Mark, bool)) -> Result<(), String> {
    let order = format!(
        "{}FLAGS.SILENT ({})",
        if on { '+' } else { '-' },
        mark.name()
    );
    s.uid_store(mail::set(uids), order)
        .map(|_| ())
        .map_err(|_| NETWORK.into())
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
            walks: Mutex::default(),
            contents: Mutex::default(),
            asked: Mutex::default(),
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
        self.with_open(who, again, |o| work(&mut o.session))
    }

    fn with_open<R>(
        &self,
        who: Who,
        again: bool,
        mut work: impl FnMut(&mut Open) -> Result<R, String>,
    ) -> Result<R, String> {
        if who != Who::Alone {
            *lock(&self.asked) = Some(Instant::now());
        }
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
        let mut result = work(&mut open);
        if result.is_err() && open.broken() && reused && again {
            open = self.enter(who)?;
            result = work(&mut open);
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

    // Los `most` más nuevos. `older`: hay más, aquí o por descargar.
    pub fn listing(&self, folder: &str, most: u32) -> Result<Listing, String> {
        let mut list = self.with_store(|s| s.listing(folder, most))?;
        list.older |= lock(&self.walks).get(folder).is_some_and(|w| w.next > 0);
        Ok(list)
    }

    pub fn gather(&self, flagged: bool, most: u32) -> Result<Vec<Found>, String> {
        self.with_store(|s| s.gather(flagged, most))
    }

    pub fn talk(&self, folder: &str, uid: u32) -> Result<Vec<Found>, String> {
        self.with_store(|s| s.talk(folder, uid))
    }

    pub fn tally(&self) -> Result<Vec<Tally>, String> {
        self.with_store(|s| s.tally())
    }

    // Lo que ocupa el buzón en el servidor, con todas sus carpetas, y lo que cabe.
    pub fn quota(&self) -> Result<Option<Quota>, String> {
        let found = self.with_open(Who::Alone, true, |o| o.quota())?;
        Ok(found.map(|(used, limit)| Quota { used, limit }))
    }

    pub fn used(&self) -> Result<i64, String> {
        self.with_store(|s| s.used())
    }

    // Deja la copia de una carpeta como está en el servidor: lo nuevo, lo que se ha ido
    // y lo leído. Lo descargado queda guardado aunque la conexión se corte después. De lo
    // antiguo se encarga el repaso, que si se ha pedido actualizar empieza de nuevo.
    pub fn sync(&self, folder: &str, who: Who) -> Result<(), String> {
        self.with_session(who, true, |s| self.sync_in(s, folder, who == Who::Retry))
    }

    fn sync_in(&self, s: &mut Session, folder: &str, anew: bool) -> Result<(), String> {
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
        let first = info.exists.saturating_sub(WINDOW - 1).max(1);
        let rows = states(s, first, info.exists)?;
        let floor = lowest(&rows, first, 0);
        let update = self.with_store(|c| c.update(folder, validity, &rows, floor..=u32::MAX))?;
        {
            let mut walks = lock(&self.walks);
            let done = |w: &Walk| w.next == 0 && (anew || w.since.elapsed() > AGAIN);
            if walks
                .get(folder)
                .is_none_or(|w| w.validity != validity || done(w))
            {
                walks.insert(
                    folder.into(),
                    Walk {
                        validity,
                        next: first - 1,
                        floor,
                        since: Instant::now(),
                    },
                );
            }
        }
        if update.changed {
            self.tell(NewsKind::Mail, folder);
        }
        self.fetch_heads(s, folder, &update.missing, true)
    }

    // Descarga las cabeceras de unos mensajes de la carpeta abierta. Con `tell` avisa de
    // cada tanda.
    fn fetch_heads(
        &self,
        s: &mut Session,
        folder: &str,
        missing: &[u32],
        tell: bool,
    ) -> Result<(), String> {
        let mut added = 0;
        for part in missing.chunks(BATCH) {
            let rows = s.uid_fetch(mail::set(part), HEADERS).map_err(|_| NETWORK)?;
            let rows: Vec<_> = rows.iter().filter_map(Head::of).collect();
            added += rows.len();
            self.with_store(|c| c.add(folder, &rows))?;
            if tell {
                self.tell(NewsKind::Mail, folder);
            }
        }
        if added == 0 && !missing.is_empty() {
            return Err("No se pudieron leer las cabeceras.".into());
        }
        Ok(())
    }

    // Repasa los siguientes mensajes de una carpeta, hacia los más antiguos.
    fn walk(&self, folder: &str, who: Who) -> Result<(), String> {
        self.with_session(who, true, |s| {
            let walk = lock(&self.walks).get(folder).copied();
            let Some(walk) = walk.filter(|w| w.next > 0) else {
                return Ok(());
            };
            let info = s.examine(folder).map_err(|_| NETWORK)?;
            if info.uid_validity != Some(walk.validity) {
                lock(&self.walks).remove(folder);
                return Ok(());
            }
            // Si entretanto se ha borrado algo, las posiciones bajan: se repite alguno, pero
            // no se salta ninguno.
            let top = walk.next.min(info.exists);
            let first = top.saturating_sub(STEP - 1).max(1);
            let mut rows = states(s, first, top)?;
            rows.retain(|r| r.0 < walk.floor);
            let floor = lowest(&rows, first, walk.floor);
            if walk.floor > 0 {
                let span = floor..=walk.floor - 1;
                let update = self.with_store(|c| c.update(folder, walk.validity, &rows, span))?;
                if update.changed {
                    self.tell(NewsKind::Mail, folder);
                }
                self.fetch_heads(s, folder, &update.missing, false)?;
            }
            if let Some(w) = lock(&self.walks).get_mut(folder) {
                *w = Walk {
                    next: first - 1,
                    floor,
                    since: Instant::now(),
                    ..walk
                };
            }
            // Ya está entera: los números de sin leer y con bandera pueden haber cambiado.
            if first == 1 {
                self.tell(NewsKind::Mail, folder);
            }
            Ok(())
        })
    }

    // Trae más mensajes antiguos de una carpeta: se ha llegado al final de lo que había.
    pub fn more(&self, folder: &str) -> Result<(), String> {
        let known = lock(&self.walks).contains_key(folder);
        if known {
            self.walk(folder, Who::Person)
        } else {
            self.sync(folder, Who::Person)
        }
    }

    // Descarga también el contenido, hasta ocupar `room` bytes. Solo si la copia se queda en
    // este equipo: en la memoria no cabría. Con cero, se deja de descargar.
    pub fn prefetch(&self, room: u64) -> Result<(), String> {
        let disk = self.with_store(|c| {
            c.grow(i64::try_from(room).unwrap_or(i64::MAX));
            Ok(c.kept_on_disk())
        })?;
        *lock(&self.contents) = disk && room > 0;
        Ok(())
    }

    // Un paso de lo que se baja poco a poco: primero las listas enteras y después el
    // contenido. Dice si queda algo.
    fn step(&self) -> Result<bool, String> {
        for f in self.with_store(|c| c.folders())? {
            let left = lock(&self.walks).get(&f.path).map(|w| w.next);
            let done = match left {
                None => self.sync(&f.path, Who::Alone),
                Some(0) => continue,
                Some(_) => self.walk(&f.path, Who::Alone),
            };
            if done.is_err() && lock(&self.session).is_some() {
                // No es la red: esa carpeta no se puede leer. Se deja para no atascarse.
                let skip = Walk {
                    validity: 0,
                    next: 0,
                    floor: 0,
                    since: Instant::now(),
                };
                lock(&self.walks).insert(f.path, skip);
                return Ok(true);
            }
            return done.map(|()| true);
        }
        if !*lock(&self.contents) {
            return Ok(false);
        }
        // Un mensaje grande tarda en bajar: que no haga esperar a quien está usando Buzón.
        if lock(&self.asked).is_some_and(|t| t.elapsed() < QUIET) {
            return Ok(true);
        }
        let next = self.with_store(|c| {
            let fits = c.kept_on_disk() && c.space()? > i64::from(BIG);
            if fits {
                c.bare()
            } else {
                Ok(None)
            }
        })?;
        let Some((folder, uid, validity)) = next else {
            return Ok(false);
        };
        let raw = self.with_session(Who::Alone, true, |s| {
            mail::fetch_in(s, &folder, uid, validity, BIG)
        });
        if raw.is_err() && lock(&self.session).is_none() {
            return raw.map(|_| true);
        }
        let raw = raw.ok();
        self.with_store(|c| c.stock(&folder, uid, raw.as_deref()))?;
        Ok(true)
    }

    // Baja lo que falta hasta que toque volver a preguntar por el correo nuevo.
    fn fill(&self) {
        let start = Instant::now();
        let mut busy = true;
        while self.mode() == Mode::Awake {
            let left = ROUND.saturating_sub(start.elapsed());
            if left.is_zero() {
                return;
            }
            busy = busy && self.step().unwrap_or(false);
            self.sleep(if busy { PAUSE.min(left) } else { left }, false);
        }
    }

    // Busca en el servidor, dentro de los mensajes enteros de una carpeta. Con `older`, hay
    // más de los que se enseñan.
    pub fn search(&self, folder: &str, text: &str) -> Result<Listing, String> {
        let outgoing = self.with_store(|c| c.outgoing(folder))?;
        let (validity, older, mut rows) =
            self.with_session(Who::Person, true, |s| mail::search_in(s, folder, text))?;
        rows.sort_unstable_by_key(|r| std::cmp::Reverse(r.uid));
        let items = rows.iter().filter_map(|r| r.summary(outgoing));
        Ok(Listing {
            validity,
            items: items.collect(),
            older,
            // Aquí no se cuentan.
            unread: 0,
        })
    }

    // Cuenta al servidor lo que se ha marcado aquí. La carpeta ya está abierta.
    fn tell_server(&self, s: &mut Session, folder: &str) -> Result<(), String> {
        let all = self.with_store(|c| c.pending(folder))?;
        for mark in Mark::ALL.into_iter().flat_map(|m| [(m, true), (m, false)]) {
            let uids: Vec<u32> = all.iter().filter(|p| p.1 == mark).map(|p| p.0).collect();
            for part in uids.chunks(BATCH) {
                put(s, part, mark)?;
                for uid in part {
                    self.with_store(|c| c.told(folder, *uid, mark))?;
                }
            }
        }
        Ok(())
    }

    // Lo que no se ha descargado aún se comprueba en el servidor.
    fn check(&self, folder: &str, validity: u32) -> Result<(), String> {
        match self.with_store(|c| c.validity(folder))? {
            Some(v) if v != validity => Err(CHANGED.into()),
            _ => Ok(()),
        }
    }

    // Marca aquí y, en cuanto se pueda, en el servidor. Sin red queda pendiente, salvo los
    // mensajes que no están en la copia, como los que salen al buscar.
    pub fn mark(
        &self,
        folder: &str,
        uids: &[u32],
        validity: u32,
        seen: bool,
    ) -> Result<(), String> {
        self.set(folder, uids, validity, (Mark::Seen, seen))
    }

    pub fn flag(&self, folder: &str, uids: &[u32], validity: u32, on: bool) -> Result<(), String> {
        self.set(folder, uids, validity, (Mark::Flagged, on))
    }

    fn set(
        &self,
        folder: &str,
        uids: &[u32],
        validity: u32,
        mark: (Mark, bool),
    ) -> Result<(), String> {
        self.check(folder, validity)?;
        let mut away = vec![];
        for uid in uids {
            if !self.with_store(|c| c.mark(folder, *uid, mark, false))? {
                away.push(*uid);
            }
        }
        self.tell(NewsKind::Mail, folder);
        let told = self.with_session(Who::Person, true, |s| {
            if s.select(folder).map_err(|_| NETWORK)?.uid_validity != Some(validity) {
                return Err(CHANGED.into());
            }
            self.tell_server(s, folder)?;
            away.chunks(BATCH).try_for_each(|part| put(s, part, mark))
        });
        if away.is_empty() {
            Ok(())
        } else {
            told
        }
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
                thread::spawn(move || me.mark(&folder, &[uid], validity, true));
            }
            return Ok(content);
        }
        let (raw, content) = self.with_session(Who::Person, true, |s| {
            mail::read_in(s, folder, uid, validity)
        })?;
        self.with_store(|c| {
            c.mark(folder, uid, (Mark::Seen, true), true)?;
            c.keep(folder, uid, &raw)
        })?;
        self.tell(NewsKind::Mail, folder);
        Ok(content)
    }

    pub fn move_messages(
        &self,
        folder: &str,
        uids: &[u32],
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
            mail::move_in(s, folder, uids, validity, to)
        })?;
        self.forget(folder, uids)?;
        self.tell(NewsKind::Mail, folder);
        Ok(())
    }

    // Quita de la copia lo que ya no está en la carpeta.
    fn forget(&self, folder: &str, uids: &[u32]) -> Result<(), String> {
        self.with_store(|c| {
            uids.iter()
                .try_for_each(|uid| c.remove(folder, *uid..=*uid))
        })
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
            mail::open(s, folder, &[1], validity)?;
            mail::erase_in(s, set)
        })
    }

    pub fn erase(&self, folder: &str, uids: &[u32], validity: u32) -> Result<(), String> {
        self.erase_set(folder, &mail::set(uids), validity)?;
        self.forget(folder, uids)?;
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

    // Deja un mensaje en la bandeja de salida. Durante `hold` segundos se puede deshacer.
    // `id` es también el de su borrador, que se quita cuando el mensaje sale.
    pub fn post(&self, draft: Draft, id: &str, hold: u32) -> Result<(), String> {
        let (letter, bcc) = mail::letter(&self.user, draft, id)?;
        self.with_store(|c| c.post(id, &letter, &bcc, epoch() + i64::from(hold)))
    }

    pub fn outbox(&self) -> Result<Vec<Outgoing>, String> {
        self.with_store(|c| c.outbox(epoch()))
    }

    // Saca un mensaje de la salida para seguir escribiéndolo.
    pub fn unpost(&self, id: &str) -> Result<OpenDraft, String> {
        match self.with_store(|c| c.unpost(id, epoch()))? {
            Some(raw) => mail::open_draft(&raw),
            None => Err("Ya se ha enviado o se está enviando.".into()),
        }
    }

    // Entrega un mensaje de la salida. `asked`: lo pide quien usa la aplicación. Si no, solo
    // sale lo que se puede repetir sin peligro.
    pub fn flush(&self, id: &str, asked: bool) -> Result<Sent, String> {
        let Some((letter, bcc)) = self.with_store(|c| c.claim(id, epoch(), asked))? else {
            // Lo lleva otra ventana, o ya no está.
            return Ok(Sent {
                state: SendState::Sending,
                note: String::new(),
            });
        };
        let gone = mail::send(
            &self.server,
            &self.user,
            &self.password,
            &letter,
            &bcc,
            || self.with_store(|c| c.leaving(id, epoch())),
        );
        let (state, note) = match gone {
            Ok(()) => {
                // El mensaje ya ha salido: un fallo desde aquí no debe invitar a repetirlo.
                self.with_store(|c| c.delivered(id))?;
                let copy = mail::whole(&letter, &bcc);
                let saved = self.with_session(Who::Person, false, |s| mail::save_sent(s, &copy));
                let left = self.drop_draft(id, None).is_err();
                self.answered(&letter);
                let note = if !saved.unwrap_or(false) {
                    "Enviado, pero falta la copia en Enviados. No repitas el envío."
                } else if left {
                    "Enviado, pero su borrador sigue en Borradores: no lo envíes otra vez."
                } else {
                    ""
                };
                return Ok(Sent {
                    state: SendState::Sent,
                    note: note.into(),
                });
            }
            Err(Fault::Later(note)) => (SendState::Waiting, note),
            Err(Fault::Refused(note)) => (SendState::Refused, note),
            Err(Fault::Unsure(note)) => (SendState::Unsure, note),
        };
        self.with_store(|c| c.hold(id, state, epoch(), &note))?;
        Ok(Sent { state, note })
    }

    // Marca como respondido el mensaje al que contesta esa carta. Si no se puede, no importa.
    fn answered(&self, letter: &[u8]) {
        let Some(id) = mail::answers(letter) else {
            return;
        };
        for (folder, uid, validity) in self.with_store(|c| c.whereabouts(&id)).unwrap_or_default() {
            let _ = self.set(&folder, &[uid], validity, (Mark::Answered, true));
        }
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
                let _ = self.sync_in(s, &folder, false);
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
                mail::fetch_in(s, folder, uid, validity, mail::LIMIT)
            })?,
        };
        mail::open_draft(&raw)
    }

    pub fn drop_draft(&self, id: &str, to: Option<&str>) -> Result<(), String> {
        self.with_draft(id, Who::Person, |s, folder, validity, old| match to {
            None => mail::erase_in(s, &mail::set(old)),
            Some(_) if old.is_empty() => Ok(()),
            Some(to) => mail::move_in(s, folder, old, validity, to),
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
            let entry = || lock(&self.gate).logins.back().copied();
            let before = entry();
            match self.look(&mut last) {
                Ok(()) => {
                    pause = RETRY;
                    if !online {
                        online = true;
                        self.tell(NewsKind::Online, "");
                    }
                    self.fill();
                }
                Err(_) if self.mode() == Mode::Closed => return,
                Err(e) => {
                    if online && e != DENIED && e != BUSY {
                        online = false;
                        self.tell(NewsKind::Offline, "");
                    }
                    pause = if entry() == before { RETRY } else { pause };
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
        let list = e.listing("INBOX", 999).unwrap();
        list.items.into_iter().map(|m| m.subject).collect()
    }
    // Manda un mensaje, que tiene que salir y quedar en Enviados.
    fn send(e: &Engine, draft: Draft) {
        e.post(draft, ID, 0).unwrap();
        let sent = e.flush(ID, true).unwrap();
        assert_eq!((sent.state, sent.note.as_str()), (SendState::Sent, ""));
        assert!(e.outbox().unwrap().is_empty());
    }
    fn place(name: &str) -> PathBuf {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let file = dir.join("target/pruebas").join(name).join("copia.db");
        // Lo que dejara una prueba que falló.
        for end in ["", "-wal", "-shm"] {
            let _ = std::fs::remove_file(format!("{}{end}", file.display()));
        }
        file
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
        let seen: Vec<_> = e.listing("INBOX", 999).unwrap().items;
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
    // Todas las listas al día, como cuando Buzón lleva un rato abierto.
    fn whole(e: &Engine) {
        for _ in 0..500 {
            if !e.step().unwrap() {
                return;
            }
        }
        panic!("no acaba nunca");
    }
    #[test]
    fn primero_llega_lo_nuevo_y_despues_todo_lo_demas() {
        let fake = server(WINDOW as usize + 250);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        let all = e.listing("INBOX", 999).unwrap();
        assert_eq!(all.items.len(), WINDOW as usize);
        assert_eq!(all.items[0].subject, "m450");
        assert!(all.older);
        // Al llegar al final de la lista se pide un poco más.
        e.more("INBOX").unwrap();
        let all = e.listing("INBOX", 999).unwrap();
        assert_eq!(all.items.len(), (WINDOW + STEP) as usize);
        assert_eq!(all.items[299].subject, "m151");
        whole(&e);
        let all = e.listing("INBOX", 999).unwrap();
        assert_eq!((all.items.len(), all.older), (450, false));
        assert_eq!(all.items[449].subject, "m1");
        // Se enseña por partes, sin pedir nada al servidor.
        let some = e.listing("INBOX", 60).unwrap();
        assert_eq!((some.items.len(), some.older), (60, true));
        assert_eq!(fake.state().logins, 1);
    }
    #[test]
    fn al_acabar_de_bajar_lo_antiguo_se_avisa() {
        let fake = server(WINDOW as usize + 250);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        // En segundo plano no baja nada por su cuenta: aquí se le va pidiendo.
        e.rest(true);
        let (tx, rx) = mpsc::channel();
        e.listen(move |n| drop(tx.send((n.kind, n.folder))));
        thread::sleep(Duration::from_millis(300));
        while rx.try_recv().is_ok() {}
        whole(&e);
        // Una vez, y no con cada tanda: hay que volver a contar, no volver a pintar.
        let told = rx.try_iter().filter(|n| n.1 == "INBOX").count();
        assert_eq!(told, 1);
    }
    #[test]
    fn lo_que_cambia_en_lo_antiguo_se_ve_al_actualizar() {
        let fake = server(WINDOW as usize + 150);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        whole(&e);
        fake.change(|s| {
            let inbox = s.mailbox("INBOX");
            inbox.mails.retain(|m| m.uid != 40);
            inbox.mails[0].seen = true;
            s.orders.clear();
        });
        // Mirar solo lo nuevo no quita lo antiguo.
        e.sync("INBOX", Who::Alone).unwrap();
        assert_eq!(subjects(&e).len(), 350);
        e.sync("INBOX", Who::Retry).unwrap();
        whole(&e);
        let all = e.listing("INBOX", 999).unwrap().items;
        assert_eq!(all.len(), 349);
        assert!(all.iter().all(|m| m.uid != 40) && all[348].seen);
        // Sin volver a descargar ninguna cabecera.
        assert_eq!(fake.state().count("HEADER.FIELDS"), 0);
    }
    #[test]
    fn si_se_borra_algo_durante_el_repaso_no_se_salta_ninguno() {
        let fake = server(WINDOW as usize + 300);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.more("INBOX").unwrap();
        // Bajan las posiciones de lo ya visto y de lo que falta por ver.
        fake.change(|s| {
            s.mailbox("INBOX")
                .mails
                .retain(|m| ![450, 250, 120, 7].contains(&m.uid));
        });
        whole(&e);
        e.sync("INBOX", Who::Retry).unwrap();
        whole(&e);
        let here: Vec<u32> = e
            .listing("INBOX", 999)
            .unwrap()
            .items
            .iter()
            .map(|m| m.uid)
            .collect();
        let there: Vec<u32> = fake
            .state()
            .mailbox("INBOX")
            .mails
            .iter()
            .rev()
            .map(|m| m.uid)
            .collect();
        assert_eq!(here, there);
    }
    #[test]
    fn el_contenido_se_descarga_solo_si_se_guarda_en_el_equipo() {
        let fake = server(3);
        fake.change(|s| {
            s.mailbox("Papelera").add(letter("basura"), true);
            s.mailbox("Archivo").add(letter("antiguo"), true);
        });
        let place = place("contenido");
        let e = open(&fake, Some((&place, KEY)));
        e.sync_folders(Who::Retry).unwrap();
        e.prefetch(500 * 1024 * 1024).unwrap();
        whole(&e);
        // Bajarlo no es leerlo.
        assert!(fake.state().mailbox("INBOX").mails.iter().all(|m| !m.seen));
        fake.state().down = true;
        thread::sleep(Duration::from_millis(60));
        assert_eq!(e.read("INBOX", 2, 7).unwrap().text.trim(), "Texto de m2");
        assert_eq!(
            e.read("Archivo", 1, 7).unwrap().text.trim(),
            "Texto de antiguo"
        );
        assert!(e.read("Papelera", 1, 7).is_err());
        e.close(true);

        fake.state().down = false;
        fake.state().orders.clear();
        let e = open(&fake, None);
        e.sync_folders(Who::Retry).unwrap();
        e.prefetch(500 * 1024 * 1024).unwrap();
        whole(&e);
        assert_eq!(fake.state().count("BODY.PEEK[]"), 0);
    }
    #[test]
    fn sin_sitio_se_deja_de_descargar() {
        let fake = server(3);
        let place = place("sin-sitio");
        let e = open(&fake, Some((&place, KEY)));
        e.sync_folders(Who::Retry).unwrap();
        e.prefetch(1).unwrap();
        // Lo mínimo son 200 MB, y se guarda margen para un mensaje grande.
        e.with_store(|c| {
            let marks = Marks::default();
            c.update("INBOX", 7, &[(900, marks)], 900..=900)?;
            let raw = b"Subject: x\r\n\r\n".to_vec();
            let (uid, glimpse, clip) = (900, String::new(), false);
            c.add(
                "INBOX",
                &[Head {
                    uid,
                    marks,
                    raw,
                    glimpse,
                    clip,
                }],
            )?;
            c.stock("INBOX", 900, Some(&vec![0; 185 * 1024 * 1024]))
        })
        .unwrap();
        lock(&e.walks).clear();
        for f in ["INBOX", "Enviados", "Borradores", "Archivo", "Papelera"] {
            let done = Walk {
                validity: 7,
                next: 0,
                floor: 0,
                since: Instant::now(),
            };
            lock(&e.walks).insert(f.into(), done);
        }
        assert!(!e.step().unwrap());
        assert_eq!(fake.state().count("BODY.PEEK[]"), 0);
        e.close(true);
    }
    #[test]
    fn varios_mensajes_se_mueven_y_se_marcan_de_una_vez() {
        let fake = server(6);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.mark("INBOX", &[1, 2, 3], 7, true).unwrap();
        assert_eq!(fake.state().count("UID STORE 1,2,3 "), 1);
        for capabilities in ["IMAP4rev1 UIDPLUS", "IMAP4rev1 MOVE UIDPLUS"] {
            fake.state().capabilities = capabilities;
            let left = subjects(&e).len();
            let top = e.listing("INBOX", 999).unwrap().items[0].uid;
            e.move_messages("INBOX", &[top, top - 1], 7, "Archivo")
                .unwrap();
            assert_eq!(subjects(&e).len(), left - 2);
        }
        assert_eq!(subjects(&e), ["m2", "m1"]);
        assert_eq!(fake.state().mailbox("INBOX").mails.len(), 2);
        assert_eq!(fake.state().mailbox("Archivo").mails.len(), 4);
        assert!(e.move_messages("INBOX", &[], 7, "Archivo").is_err());
    }
    #[test]
    fn se_busca_dentro_de_los_mensajes_de_cualquier_carpeta() {
        let fake = server(3);
        fake.change(|s| {
            s.mailbox("Archivo").add(letter("Evaluación final"), false);
        });
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        // Está en el texto y no en el asunto, y tienen que salir todas las palabras.
        let found = e.search("INBOX", "texto M2").unwrap();
        assert_eq!(found.items.len(), 1);
        assert_eq!(
            (found.items[0].uid, found.validity, found.older),
            (2, 7, false)
        );
        assert!(e.search("INBOX", "texto nada").unwrap().items.is_empty());
        // Una carpeta que nunca se ha abierto: se puede leer, marcar y mover lo que sale.
        let found = e.search("Archivo", "evaluación").unwrap();
        assert_eq!(found.items[0].subject, "Evaluación final");
        assert_eq!(fake.state().count("CHARSET UTF-8 TEXT \"evaluación\""), 1);
        e.read("Archivo", 1, 7).unwrap();
        assert!(fake.state().mailbox("Archivo").mails[0].seen);
        e.mark("Archivo", &[1], 7, false).unwrap();
        assert!(!fake.state().mailbox("Archivo").mails[0].seen);
        assert!(e.mark("Archivo", &[1], 8, false).is_err());
        e.move_messages("Archivo", &[1], 7, "INBOX").unwrap();
        assert!(fake.state().mailbox("Archivo").mails.is_empty());
        // Las comillas no se salen de la búsqueda.
        assert!(e
            .search("INBOX", "a\" DELETED \"")
            .unwrap()
            .items
            .is_empty());
        assert!(e.search("INBOX", " \" ").is_err());
    }
    #[test]
    fn todo_va_por_la_misma_sesion() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        e.sync_folders(Who::Retry).unwrap();
        assert_eq!(e.folders().unwrap().len(), 5);
        assert_eq!(e.read("INBOX", 1, 7).unwrap().text.trim(), "Texto de m1");
        e.mark("INBOX", &[1], 7, false).unwrap();
        e.move_messages("INBOX", &[2], 7, "Archivo").unwrap();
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
        assert!(e.move_messages("INBOX", &[1], 7, "Papelera").is_err());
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
        assert!(e.listing("INBOX", 999).is_err());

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
        e.mark("INBOX", &[1], 7, false).unwrap();
        assert!(!e.listing("INBOX", 999).unwrap().items[1].seen);
        fake.state().down = false;
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(!e.listing("INBOX", 999).unwrap().items[1].seen);
        assert!(!fake.state().mailbox("INBOX").mails[0].seen);
        // Ya no está pendiente: lo que se marque después en otro sitio manda.
        fake.change(|s| s.mailbox("INBOX").mails[0].seen = true);
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(e.listing("INBOX", 999).unwrap().items[1].seen);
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
        e.move_messages("INBOX", &[1], 7, "Archivo").unwrap();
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
        until("leído fuera", || {
            e.listing("INBOX", 999).unwrap().items[1].seen
        });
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
    fn sin_red_se_prueba_a_menudo_para_notar_que_vuelve() {
        let fake = server(1);
        let e = open(&fake, None);
        let (tx, rx) = mpsc::channel();
        e.listen(move |n| tx.send(n.kind).unwrap_or(()));
        until("la primera mirada", || subjects(&e).len() == 1);
        fake.state().down = true;
        assert!(rx.iter().any(|kind| kind == NewsKind::Offline));
        fake.state().knocks = 0;
        thread::sleep(Duration::from_millis(1_000));
        // Doblando la espera cada vez serían cinco o seis.
        let knocks = fake.state().knocks;
        assert!(knocks > 12, "{knocks}");
        // Probar así no gasta entradas.
        assert_eq!(fake.state().logins, 1);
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
        e.move_messages("INBOX", &[1], 7, "Archivo").unwrap();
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
        e.mark("Archivo", &[1], 7, true).unwrap();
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
            name: String::new(),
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
        send(&e, draft());
        assert_eq!(fake.state().delivered.len(), 1);
        // Sin cifrado no se manda ni la contraseña ni el mensaje.
        fake.change(|s| {
            s.late = Some(false);
            s.orders.clear();
        });
        e.post(draft(), ID, 0).unwrap();
        assert_eq!(e.flush(ID, true).unwrap().state, SendState::Waiting);
        let state = fake.state();
        assert_eq!(state.delivered.len(), 1);
        assert_eq!(state.count("AUTH"), 0, "{:?}", state.orders);
    }
    #[test]
    fn un_mensaje_enviado_queda_en_enviados() {
        let fake = server(0);
        let e = open(&fake, None);
        let draft = Draft {
            name: String::new(),
            to: vec!["b@example.org".into()],
            cc: vec![],
            bcc: vec!["oculta@example.org".into()],
            subject: "Prueba".into(),
            body: "hola".into(),
            thread: String::new(),
            attachments: vec![],
        };
        send(&e, draft);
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
            name: String::new(),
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

    fn message(body: &str) -> Draft {
        Draft {
            to: vec!["b@example.org".into()],
            bcc: vec!["oculta@example.org".into()],
            ..draft(body)
        }
    }
    fn state(e: &Engine) -> (SendState, String) {
        let all = e.outbox().unwrap();
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].subject, "Reunión");
        assert_eq!(all[0].people[0].email, "b@example.org");
        (all[0].state, all[0].note.clone())
    }
    #[test]
    fn un_envio_se_puede_deshacer_y_seguir_escribiendo() {
        let fake = server(0);
        let e = open(&fake, None);
        e.post(message("hola\n\nadiós\n"), ID, 60).unwrap();
        // Durante ese rato no sale solo.
        assert_eq!(e.flush(ID, false).unwrap().state, SendState::Sending);
        let back = e.unpost(ID).unwrap();
        assert_eq!((back.id.as_str(), back.formatted), (ID, false));
        assert_eq!(back.draft.body.trim_end(), "hola\n\nadiós");
        assert_eq!(back.draft.bcc[0].email, "oculta@example.org");
        assert!(e.outbox().unwrap().is_empty());
        assert!(e.unpost(ID).is_err());
        assert!(fake.state().delivered.is_empty());
    }
    #[test]
    fn al_salir_un_mensaje_desaparece_su_borrador() {
        let fake = server(0);
        fake.change(|s| s.mailbox("Borradores").add(letter("ajeno"), true));
        let e = open(&fake, None);
        e.save_draft(draft("a medias"), ID, Who::Person).unwrap();
        send(&e, message("entero"));
        assert_eq!(bodies(&fake, "Borradores"), ["Texto de ajeno"]);
        assert_eq!(bodies(&fake, "Enviados"), ["entero"]);
        assert_eq!(fake.state().delivered.len(), 1);
    }
    #[test]
    fn al_contestar_se_marca_el_mensaje_como_respondido() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        let answer = Draft {
            thread: "<viejo@example.org> <m1@example.org>".into(),
            ..message("De acuerdo")
        };
        send(&e, answer);
        let items = e.listing("INBOX", 9).unwrap().items;
        assert!(items[1].answered && !items[0].answered);
        assert!(fake.state().mailbox("INBOX").mails[0].answered);
        // También se ve si se contesta desde la web, y si se le pone una bandera.
        fake.change(|s| {
            let m = &mut s.mailbox("INBOX").mails[1];
            (m.answered, m.flagged) = (true, true);
        });
        e.sync("INBOX", Who::Retry).unwrap();
        let items = e.listing("INBOX", 9).unwrap().items;
        assert!(items[0].answered && items[0].flagged && !items[1].flagged);
    }
    #[test]
    fn la_bandera_puesta_sin_red_llega_despues_y_se_ve_en_marcados() {
        let fake = server(2);
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        fake.state().down = true;
        e.flag("INBOX", &[1], 7, true).unwrap();
        let flagged = e.gather(true, 9).unwrap();
        assert_eq!((flagged.len(), flagged[0].item.uid), (1, 1));
        fake.state().down = false;
        e.sync("INBOX", Who::Retry).unwrap();
        assert!(fake.state().mailbox("INBOX").mails[0].flagged);
        // Leerlo no se la quita.
        e.mark("INBOX", &[1], 7, true).unwrap();
        e.flag("INBOX", &[1], 7, false).unwrap();
        let state = fake.state().mailbox("INBOX").mails[0].clone();
        assert!(state.seen && !state.flagged);
        assert!(e.gather(true, 9).unwrap().is_empty());
    }
    #[test]
    fn se_sabe_cuanto_ocupa_el_buzon_y_la_sesion_sigue_valiendo() {
        let fake = server(2);
        let e = open(&fake, None);
        // Sin límite, no hay nada que decir.
        assert_eq!(e.quota().unwrap(), None);
        fake.state().quota = Some((561_023, 5_242_880));
        let quota = Quota {
            used: 561_023 * 1024,
            limit: 5 << 30,
        };
        assert_eq!(e.quota().unwrap(), Some(quota));
        // La respuesta se ha leído entera: la orden siguiente recibe la suya.
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(e.tally().unwrap()[0].all, 2);
        assert_eq!(e.quota().unwrap(), Some(quota));
        assert_eq!(fake.state().logins, 1);
        // Si se corta a la mitad, se vuelve a preguntar con otra conexión.
        fake.state().cut = Some(("GETQUOTAROOT", 20));
        assert_eq!(e.quota().unwrap(), Some(quota));
        e.sync("INBOX", Who::Retry).unwrap();
        assert_eq!(fake.state().logins, 2);
    }
    #[test]
    fn la_lista_dice_como_empieza_el_texto_y_si_lleva_adjuntos() {
        let fake = server(1);
        let filler = "A".repeat(4000);
        let part =
            |kind: &str, body: &str| format!("--f\r\nContent-Type: {kind}\r\n\r\n{body}\r\n");
        let mail = |parts: String| {
            format!("From: uno@example.org\r\nContent-Type: multipart/mixed; boundary=f\r\n\r\n{parts}--f--\r\n")
        };
        let clip = part("application/pdf; name=a.pdf", "x");
        fake.change(|s| {
            let inbox = s.mailbox("INBOX");
            inbox.add(
                mail(
                    part(
                        "text/plain; charset=utf-8",
                        "Hola,\r\n\r\n  os paso el acta.",
                    ) + &clip,
                ),
                true,
            );
            // El adjunto queda más allá de lo que se pide.
            inbox.add(mail(part("text/plain", &filler) + &clip), true);
            inbox.add(
                mail(part("text/plain; charset=utf-8", "Sin nada más")),
                true,
            );
        });
        let e = open(&fake, None);
        e.sync("INBOX", Who::Retry).unwrap();
        let items = e.listing("INBOX", 9).unwrap().items;
        let clips: Vec<_> = items.iter().map(|m| m.clip).collect();
        assert_eq!(clips, [false, true, true, false]);
        assert_eq!(items[0].glimpse, "Sin nada más");
        assert_eq!(items[2].glimpse, "Hola, os paso el acta.");
        assert_eq!(items[3].glimpse, "Texto de m1");
    }
    #[test]
    fn sin_red_espera_en_la_salida_aunque_se_cierre_buzon() {
        let fake = server(0);
        let place = place("salida");
        let e = open(&fake, Some((&place, KEY)));
        fake.state().down = true;
        e.post(message("hola"), ID, 0).unwrap();
        assert_eq!(e.flush(ID, false).unwrap().state, SendState::Waiting);
        assert_eq!(
            state(&e),
            (
                SendState::Waiting,
                "No hay conexión con el servidor.".into()
            )
        );
        e.close(false);
        fake.state().down = false;
        let e = open(&fake, Some((&place, KEY)));
        assert_eq!(state(&e).0, SendState::Waiting);
        assert_eq!(e.flush(ID, false).unwrap().state, SendState::Sent);
        assert_eq!(fake.state().delivered.len(), 1);
        assert!(e.outbox().unwrap().is_empty());
        e.close(true);
    }
    #[test]
    fn un_envio_dudoso_no_se_repite_solo() {
        let fake = server(0);
        let place = place("dudoso");
        let e = open(&fake, Some((&place, KEY)));
        e.post(message("hola"), ID, 0).unwrap();
        // Buzón se cierra cuando el servidor ya lo estaba recibiendo.
        e.with_store(|c| {
            c.claim(ID, epoch() - 1000, false)?;
            c.leaving(ID, epoch() - 1000)
        })
        .unwrap();
        let (now, note) = state(&e);
        assert!(now == SendState::Unsure && note.contains("puede que haya salido"));
        assert_eq!(e.flush(ID, false).unwrap().state, SendState::Sending);
        assert!(fake.state().delivered.is_empty());
        // Solo si se pide.
        assert_eq!(e.flush(ID, true).unwrap().state, SendState::Sent);
        assert_eq!(fake.state().delivered.len(), 1);
        e.close(true);
    }
    #[test]
    fn dos_ventanas_no_envian_dos_veces_lo_mismo() {
        let fake = server(0);
        let place = place("dos-envios");
        let e = open(&fake, Some((&place, KEY)));
        let other = open(&fake, Some((&place, KEY)));
        e.post(message("hola"), ID, 0).unwrap();
        thread::scope(|s| {
            s.spawn(|| e.flush(ID, true).unwrap());
            s.spawn(|| other.flush(ID, true).unwrap());
        });
        assert_eq!(fake.state().delivered.len(), 1);
        other.close(false);
        e.close(true);
    }

    #[test]
    fn un_borrador_sustituye_a_su_version_anterior_y_a_nadie_mas() {
        let fake = server(0);
        fake.change(|s| s.mailbox("Borradores").add(letter("ajeno"), true));
        let e = open(&fake, None);
        e.save_draft(draft("uno"), ID, Who::Person).unwrap();
        // Sin haber abierto la carpeta no hace falta ponerla al día.
        assert!(e.listing("Borradores", 999).unwrap().items.is_empty());
        e.sync("Borradores", Who::Person).unwrap();
        e.save_draft(draft("uno y dos"), ID, Who::Person).unwrap();
        assert_eq!(bodies(&fake, "Borradores"), ["Texto de ajeno", "uno y dos"]);
        // La lista ya está al día y desde ella se puede seguir escribiendo.
        let list = e.listing("Borradores", 999).unwrap();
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
        let inbox = e.listing("INBOX", 999).unwrap();
        // Ni un mensaje ni una carpeta que no sean de la papelera.
        assert!(e
            .erase("INBOX", &[inbox.items[0].uid], inbox.validity)
            .is_err());
        assert!(e.empty("INBOX", 99, inbox.validity).is_err());
        assert_eq!(fake.state().mailbox("INBOX").mails.len(), 2);

        let trash = e.listing("Papelera", 999).unwrap();
        e.erase("Papelera", &[2], trash.validity).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["Texto de uno", "Texto de tres"]);
        assert_eq!(e.listing("Papelera", 999).unwrap().items.len(), 2);
        // Con otra numeración, ese número puede ser de otro mensaje.
        assert!(e.erase("Papelera", &[1], trash.validity + 1).is_err());
        // Lo que llega después de haberla visto no se elimina al vaciarla.
        fake.state().mailbox("Papelera").add(letter("cuatro"), true);
        e.empty("Papelera", 3, trash.validity).unwrap();
        assert_eq!(bodies(&fake, "Papelera"), ["Texto de cuatro"]);
        assert!(e
            .listing("Papelera", 999)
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
        let validity = e.listing("Papelera", 999).unwrap().validity;
        fake.state().cut = Some(("UID EXPUNGE", 0));
        e.erase("Papelera", &[1], validity).unwrap();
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
