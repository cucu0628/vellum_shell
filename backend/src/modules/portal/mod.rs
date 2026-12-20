//! xdg-desktop-portal backend.
//!
//! Az alkalmazasok a `org.freedesktop.portal.*` feluleteket hivjak; a
//! portal-frontend (`xdg-desktop-portal`) a `portals.conf` alapjan egy
//! backendnek adja tovabb a kerest. Ez a modul ilyen backend: a
//! `org.freedesktop.impl.portal.desktop.vellum` nevet foglalja, es igy a
//! `xdg-desktop-portal-gtk` helyett a shell valaszol:
//!
//! - FileChooser, AppChooser, Access, Account, DynamicLauncher, Wallpaper:
//!   parbeszedablakok, amiket a shell rajzol (a `portal` topic `request`
//!   mezojen at);
//! - Settings: a Vellum paletta (`org.freedesktop.appearance`) es a
//!   gsettings-kulcsok, amiket a Flatpak GTK appok olvasnak;
//! - Notification: a shell ertesitesi szerverenek adjuk tovabb;
//! - Inhibit: logind inhibitorok, es az idle-gatlas a shell felugyelo-
//!   jenek (`idleInhibited`);
//! - Email: `xdg-email`, sajat systemd scope-ban;
//! - Print: valtozatlanul a GTK-hoz kerul, de csak hivaskor indul el.
//!
//! Eletciklus: a frontend a backendet indulaskor, statikusan valasztja ki --
//! futas kozben nem lep tovabb a `portals.conf` listajan, ha mi nem
//! valaszolunk. Ezert a nevet a daemon egesz eletere fogjuk (`always_on`), es
//! ha a shell nem iratkozott fel (nem fut, ujratolt, osszeomlott), a
//! parbeszedeket valtozatlanul a GTK backendnek adjuk tovabb. Egy mar nyitott
//! kerdes is a GTK-hoz kerul, ha a shell kozben elmegy. Minden felulet ugyanazon
//! a kapcsolaton el, es a nevet csak a regisztralasuk utan kerjuk: a frontend
//! igy sosem lat felig kesz backendet.
//!
//! Biztonsag: csak a portal-frontend aktualis busz-nevetol fogadunk hivast. A
//! sandboxolt alkalmazasok amugy sem erik el az `impl` neveket; ez a tobbi
//! munkamenet-folyamatot tartja tavol attol, hogy kizarolagos
//! billentyuzet-fokuszu ablakot nyisson.

mod dialogs;
mod email;
mod filechooser;
mod gvariant;
mod inhibit;
mod notification;
mod print;
mod settings;
mod wallpaper;

use crate::module::{MethodDescription, Module, ModuleDescription, ModuleError, StateSink};
use anyhow::{Result, anyhow};
use async_trait::async_trait;
use futures_util::StreamExt;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::future::Future;
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};
use tokio::sync::oneshot;
use zbus::message::Header;
use zbus::zvariant::{self, OwnedObjectPath, OwnedValue};

const BUS_NAME: &str = "org.freedesktop.impl.portal.desktop.vellum";
const PORTAL_PATH: &str = "/org/freedesktop/portal/desktop";
const FRONTEND: &str = "org.freedesktop.portal.Desktop";
/// Ide kerul a parbeszed, ha a shell nem fut.
const FALLBACK: &str = "org.freedesktop.impl.portal.desktop.gtk";
const FALLBACK_NOTE: &str = "a keres a GTK backendhez kerul";
const REQUEST_IFACE: &str = "org.freedesktop.impl.portal.Request";

const RESPONSE_SUCCESS: u32 = 0;
const RESPONSE_CANCELLED: u32 = 1;
const RESPONSE_OTHER: u32 = 2;

type Vardict = HashMap<String, OwnedValue>;

/// Egy kulcs erteke a szotarbol, a kert tipusra alakitva.
fn option<T>(options: &Vardict, key: &str) -> Option<T>
where
    T: TryFrom<zvariant::Value<'static>>,
{
    let value = options.get(key)?.try_clone().ok()?;
    T::try_from(unwrap_variant(zvariant::Value::from(value))).ok()
}

/// Egyes kliensek meg egy variansba csomagoljak az erteket.
fn unwrap_variant(value: zvariant::Value<'_>) -> zvariant::Value<'_> {
    match value {
        zvariant::Value::Value(inner) => *inner,
        other => other,
    }
}

fn insert<'a, V: Into<zvariant::Value<'a>>>(out: &mut Vardict, key: &str, value: V) {
    if let Ok(value) = OwnedValue::try_from(value.into()) {
        out.insert(key.to_string(), value);
    }
}

/// `file://` URI, a fenntartott bajtok szazalekos kodolasaval.
fn file_uri(path: &Path) -> String {
    let mut uri = String::from("file://");
    for &byte in path.as_os_str().as_bytes() {
        if byte.is_ascii_alphanumeric() || b"-._~/".contains(&byte) {
            uri.push(byte as char);
        } else {
            uri.push_str(&format!("%{byte:02X}"));
        }
    }
    uri
}

/// Helyi `file://` URI utvonala; mas sema (vagy tavoli gep) `None`.
fn uri_path(uri: &str) -> Option<PathBuf> {
    let rest = uri.strip_prefix("file://")?;
    let rest = rest.strip_prefix("localhost").unwrap_or(rest);
    if !rest.starts_with('/') {
        return None;
    }
    let bytes = percent_decode(rest.split(['?', '#']).next().unwrap_or(rest));
    Some(PathBuf::from(std::ffi::OsStr::from_bytes(&bytes)))
}

fn percent_decode(text: &str) -> Vec<u8> {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && let Some(byte) = bytes.get(i + 1..i + 3).and_then(|digits| parse_radix(digits, 16))
        {
            out.push(byte);
            i += 3;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    out
}

fn parse_radix(digits: &[u8], radix: u32) -> Option<u8> {
    let text = std::str::from_utf8(digits).ok()?;
    u8::from_str_radix(text, radix).ok()
}

fn home_dir() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"))
}

/// Az XDG adatkonyvtarak, a Flatpak exportokkal egyutt: a szolgaltatas
/// kornyezeteben az `XDG_DATA_DIRS` szukebb lehet, mint a munkameneteben.
fn data_dirs() -> Vec<PathBuf> {
    let home = home_dir();
    let mut dirs = vec![
        std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
            .unwrap_or_else(|| home.join(".local/share")),
    ];
    let system = std::env::var("XDG_DATA_DIRS")
        .ok()
        .filter(|value| !value.is_empty())
        .unwrap_or_else(|| "/usr/local/share:/usr/share".to_string());
    dirs.extend(system.split(':').filter(|dir| dir.starts_with('/')).map(PathBuf::from));
    dirs.push(home.join(".local/share/flatpak/exports/share"));
    dirs.push(PathBuf::from("/var/lib/flatpak/exports/share"));
    dirs.dedup();
    dirs
}

/// Az alkalmazas olvashato neve a `.desktop` fajlbol; ha nincs, az azonosito.
fn app_name(app_id: &str) -> String {
    if app_id.is_empty() || app_id.contains('/') {
        return app_id.to_string();
    }
    for dir in data_dirs() {
        let path = dir.join("applications").join(format!("{app_id}.desktop"));
        let Ok(text) = std::fs::read_to_string(&path) else { continue };
        if let Some(name) = desktop_name(&text) {
            return name;
        }
    }
    app_id.to_string()
}

/// A `[Desktop Entry]` szakasz forditatlan `Name=` kulcsa.
fn desktop_name(text: &str) -> Option<String> {
    let mut in_entry = false;
    for line in text.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            in_entry = line == "[Desktop Entry]";
            continue;
        }
        if in_entry && let Some(name) = line.strip_prefix("Name=") {
            let name = name.trim();
            if !name.is_empty() {
                return Some(name.to_string());
            }
        }
    }
    None
}

/// Egy kepet a futasideju konyvtarba ir, hogy a shell (es az ertesitesi
/// szerver) utvonalkent megnyithassa. A kiterjesztes a tartalombol jon.
fn runtime_image(prefix: &str, bytes: &[u8]) -> Option<PathBuf> {
    let dir = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("vellum-portal");
    std::fs::create_dir_all(&dir).ok()?;
    let extension = image_extension(bytes)?;
    static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
    let serial = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let path = dir.join(format!("{prefix}-{}-{serial}.{extension}", std::process::id()));
    let mut file = std::fs::File::create(&path).ok()?;
    file.write_all(bytes).ok()?;
    Some(path)
}

fn image_extension(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(b"\x89PNG") {
        Some("png")
    } else if bytes.starts_with(&[0xff, 0xd8]) {
        Some("jpg")
    } else if bytes.starts_with(b"GIF8") {
        Some("gif")
    } else if bytes.len() > 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        Some("webp")
    } else {
        let head = String::from_utf8_lossy(&bytes[..bytes.len().min(512)]);
        (head.contains("<svg")).then_some("svg")
    }
}

/// Mit kezd a shell valaszaval egy parbeszed. A kerdes aktualis nezetet es a
/// `respond` parametereit kapja; az ervenyes valaszt normalizalt alakban adja
/// vissza.
type Check = Arc<dyn Fn(&Value, &Value) -> Result<Value, Refusal> + Send + Sync>;

/// Elutasitott valasz: a kerdes nyitva marad.
#[derive(Debug, PartialEq)]
enum Refusal {
    /// Hibauzenet a shellnek.
    Invalid(String),
    /// Megerositest kero valasz (pl. letezo fajl felulirasa); a mezoi a
    /// `respond` eredmenyebe kerulnek.
    Retry(Value),
}

enum Answer {
    Done(Value),
    Cancelled,
    /// Az alkalmazas zarta be a kerest (`Request.Close`).
    Closed,
    /// Nincs shell, vagy elment: a GTK veszi at.
    ShellGone,
}

struct Pending {
    id: u64,
    /// A `Request` objektum utvonala (pl. az AppChooser.UpdateChoices-hoz).
    handle: String,
    view: Value,
    check: Check,
    reply: oneshot::Sender<Answer>,
}

#[derive(Default)]
struct Dialogs {
    next_id: u64,
    pending: Vec<Pending>,
    /// Feliratkozott-e a shell a topicra.
    present: bool,
}

pub struct Portal {
    dialogs: Mutex<Dialogs>,
    sink: Mutex<Option<StateSink>>,
    files: filechooser::Recent,
    inhibitors: inhibit::Registry,
    notifications: notification::Registry,
    settings: settings::Store,
}

impl Default for Portal {
    fn default() -> Self {
        Self::new()
    }
}

impl Portal {
    pub fn new() -> Self {
        Self {
            dialogs: Mutex::new(Dialogs::default()),
            sink: Mutex::new(None),
            files: filechooser::Recent::default(),
            inhibitors: inhibit::Registry::default(),
            notifications: notification::Registry::default(),
            settings: settings::Store::default(),
        }
    }

    fn dialogs(&self) -> MutexGuard<'_, Dialogs> {
        self.dialogs.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn publish(&self) {
        let (request, queued) = {
            let dialogs = self.dialogs();
            (dialogs.pending.first().map(|pending| pending.view.clone()), dialogs.pending.len())
        };
        let (idle, inhibitors) = self.inhibitors.view();
        let sink = self.sink.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).clone();
        if let Some(sink) = sink {
            sink.push(json!({
                "available": true,
                "request": request,
                "queued": queued,
                "idleInhibited": idle,
                "inhibitors": inhibitors,
            }));
        }
    }

    fn next_id(&self) -> u64 {
        let mut dialogs = self.dialogs();
        dialogs.next_id += 1;
        dialogs.next_id
    }

    fn present(&self) -> bool {
        self.dialogs().present
    }

    /// Kiveszi a kerest a sorbol; `None`, ha mar nincs benne.
    fn take(&self, id: u64) -> Option<Pending> {
        let mut dialogs = self.dialogs();
        let index = dialogs.pending.iter().position(|pending| pending.id == id)?;
        Some(dialogs.pending.remove(index))
    }

    /// Lezar egy fuggo kerdest; hamis, ha mar nem volt a sorban.
    fn settle(&self, id: u64, answer: Answer) -> bool {
        let Some(pending) = self.take(id) else { return false };
        let _ = pending.reply.send(answer);
        self.publish();
        true
    }

    /// Egy nyitott kerdes nezetenek modositasa; hamis, ha nem a mienk.
    fn update(&self, handle: &str, change: impl FnOnce(&mut Value)) -> bool {
        {
            let mut dialogs = self.dialogs();
            let Some(pending) = dialogs.pending.iter_mut().find(|pending| pending.handle == handle)
            else {
                return false;
            };
            change(&mut pending.view);
        }
        self.publish();
        true
    }

    /// Feltesszi a kerdest a shellnek, es megvarja a valaszt. A jelenletet a
    /// sor zarja alatt nezzuk, igy egy kozben tavozo shell nem hagyhat itt
    /// gazdatlan kerdest.
    async fn ask(
        self: &Arc<Self>,
        id: u64,
        handle: &str,
        dialog: &str,
        mut view: Value,
        check: Check,
    ) -> Answer {
        if let Some(object) = view.as_object_mut() {
            object.insert("id".into(), json!(id));
            object.insert("dialog".into(), json!(dialog));
        }
        let (reply, answer) = oneshot::channel();
        {
            let mut dialogs = self.dialogs();
            if !dialogs.present {
                return Answer::ShellGone;
            }
            dialogs.pending.push(Pending { id, handle: handle.to_string(), view, check, reply });
        }
        let _guard = PendingGuard { owner: Arc::clone(self), id };
        self.publish();
        answer.await.unwrap_or(Answer::ShellGone)
    }

    /// Egy parbeszed teljes eletciklusa: a `Request` objektum, a shell kerdese,
    /// es ha a shell nincs jelen, a `fallback` (tobbnyire a GTK backend).
    #[allow(clippy::too_many_arguments)]
    async fn prompt<D, F, Fut>(
        self: &Arc<Self>,
        bus: &zbus::Connection,
        handle: &OwnedObjectPath,
        dialog: &'static str,
        view: Value,
        check: Check,
        done: D,
        fallback: F,
    ) -> (u32, Vardict)
    where
        D: FnOnce(Value) -> (u32, Vardict),
        F: FnOnce() -> Fut,
        Fut: Future<Output = (u32, Vardict)>,
    {
        let id = self.next_id();
        let body = async {
            if !self.present() {
                return fallback().await;
            }
            match self.ask(id, handle.as_str(), dialog, view, check).await {
                Answer::Done(value) => done(value),
                Answer::Cancelled => (RESPONSE_CANCELLED, Vardict::new()),
                Answer::Closed => (RESPONSE_OTHER, Vardict::new()),
                Answer::ShellGone => fallback().await,
            }
        };
        self.with_request(bus, handle, id, body).await
    }

    /// A hivas idejere a `handle` utvonalon exportalt Request objektum: ezen at
    /// zarhatja be az alkalmazas a meg nyitott parbeszedet.
    async fn with_request<Fut: Future>(
        self: &Arc<Self>,
        bus: &zbus::Connection,
        handle: &OwnedObjectPath,
        id: u64,
        body: Fut,
    ) -> Fut::Output {
        let server = bus.object_server();
        let object = RequestHandle { owner: Arc::clone(self), id, path: handle.clone() };
        let exported = match server.at(handle, object).await {
            Ok(added) => added,
            Err(err) => {
                tracing::debug!(%err, "a Request objektum nem exportalhato");
                false
            }
        };
        let output = body.await;
        if exported {
            let _ = server.remove::<RequestHandle, _>(handle).await;
        }
        output
    }

    /// A frontend ujraindult (vagy leallt): a regi kereseinek nincs gazdaja.
    async fn frontend_gone(&self, bus: &zbus::Connection) {
        let pending = std::mem::take(&mut self.dialogs().pending);
        for pending in pending {
            let _ = pending.reply.send(Answer::Closed);
        }
        self.inhibitors.clear(bus).await;
        self.publish();
    }

    fn respond(&self, params: &Value) -> Result<Value> {
        let id = request_id(params)?;
        let gone = || ModuleError::not_found("this request is no longer pending");
        let (view, check) = {
            let dialogs = self.dialogs();
            let pending =
                dialogs.pending.iter().find(|pending| pending.id == id).ok_or_else(gone)?;
            (pending.view.clone(), Arc::clone(&pending.check))
        };
        match check(&view, params) {
            Ok(value) => {
                if !self.settle(id, Answer::Done(value)) {
                    return Err(gone().into());
                }
                Ok(json!({ "accepted": true }))
            }
            Err(Refusal::Retry(extra)) => {
                let mut out = json!({ "accepted": false });
                if let (Some(out), Value::Object(extra)) = (out.as_object_mut(), extra) {
                    out.extend(extra);
                }
                Ok(out)
            }
            // A `failed` uzenete elotag nelkul jut el az ablakig.
            Err(Refusal::Invalid(message)) => Err(ModuleError::failed(message).into()),
        }
    }
}

struct PendingGuard {
    owner: Arc<Portal>,
    id: u64,
}

impl Drop for PendingGuard {
    fn drop(&mut self) {
        if self.owner.take(self.id).is_some() {
            self.owner.publish();
        }
    }
}

/// A hurok leallasakor a fuggo kerdesek elmaradnak, az inhibitorok
/// elengedodnek: a kapcsolattal egyutt a Request objektumaik is eltuntek.
struct ClearOnDrop(Arc<Portal>);

impl Drop for ClearOnDrop {
    fn drop(&mut self) {
        self.0.dialogs().pending.clear();
        self.0.inhibitors.forget();
        self.0.notifications.clear();
    }
}

/// A hivas valtozatlan tovabbadasa a GTK backendnek.
async fn forward<B>(bus: &zbus::Connection, iface: &str, method: &str, body: &B) -> (u32, Vardict)
where
    B: serde::Serialize + zvariant::DynamicType,
{
    let reply = bus.call_method(Some(FALLBACK), PORTAL_PATH, Some(iface), method, body).await;
    match reply.and_then(|message| message.body().deserialize::<(u32, Vardict)>()) {
        Ok(result) => result,
        Err(err) => {
            tracing::warn!(%err, method, "a GTK portal nem erheto el");
            (RESPONSE_OTHER, Vardict::new())
        }
    }
}

/// Csak a portal-frontend aktualis peldanya hivhat minket.
async fn authorize(bus: &zbus::Connection, header: &Header<'_>) -> zbus::fdo::Result<()> {
    let denied =
        || zbus::fdo::Error::AccessDenied("only xdg-desktop-portal may call this backend".into());
    let sender = header.sender().ok_or_else(denied)?;
    // Kozvetlen GetNameOwner hivas DBusProxy nelkul: elkeruli a hivasokenti
    // AddMatch/GetAll/RemoveMatch forgalmat.
    let reply = bus
        .call_method(
            Some("org.freedesktop.DBus"),
            "/org/freedesktop/DBus",
            Some("org.freedesktop.DBus"),
            "GetNameOwner",
            &(FRONTEND,),
        )
        .await
        .map_err(|_| denied())?;
    let owner: String = reply.body().deserialize().map_err(|_| denied())?;
    if owner != sender.as_str() {
        tracing::warn!(%sender, "idegen folyamat hivta a portal-backendet");
        return Err(denied());
    }
    Ok(())
}

/// A parbeszedek `Request` objektuma.
struct RequestHandle {
    owner: Arc<Portal>,
    id: u64,
    path: OwnedObjectPath,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Request")]
impl RequestHandle {
    async fn close(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        if self.owner.settle(self.id, Answer::Closed) {
            return Ok(());
        }
        // Nincs a sorban: vagy mar lezarult, vagy a GTK kezeli.
        let path = self.path.clone().into_inner();
        if let Err(err) =
            bus.call_method(Some(FALLBACK), path, Some(REQUEST_IFACE), "Close", &()).await
        {
            tracing::debug!(%err, "a GTK keres nem zarhato be");
        }
        Ok(())
    }
}

/// Figyeli a portal-frontend busz-nevet: ha uj peldany veszi at, a regi
/// kereseket es inhibitorokat elengedjuk.
async fn watch_frontend(portal: &Arc<Portal>, bus: &zbus::Connection) {
    let changes = async {
        let dbus = zbus::fdo::DBusProxy::new(bus).await?;
        dbus.receive_name_owner_changed_with_args(&[(0, FRONTEND)]).await
    };
    let mut changes = match changes.await {
        Ok(changes) => changes,
        Err(err) => {
            tracing::warn!(%err, "a portal-frontend nem figyelheto");
            return std::future::pending().await;
        }
    };
    while let Some(signal) = changes.next().await {
        let Ok(args) = signal.args() else { continue };
        if args.old_owner().is_some() {
            tracing::info!("a portal-frontend ujraindult");
            portal.frontend_gone(bus).await;
        }
    }
    std::future::pending().await
}

async fn name_lost(bus: &zbus::Connection) -> Result<()> {
    let dbus = zbus::fdo::DBusProxy::new(bus).await?;
    let mut lost = dbus.receive_name_lost().await?;
    while let Some(signal) = lost.next().await {
        if signal.args()?.name().as_str() == BUS_NAME {
            return Err(anyhow!("elvesztettuk a {BUS_NAME} nevet"));
        }
    }
    Err(anyhow!("a NameLost jelfolyam lezarult"))
}

#[async_trait]
impl Module for Portal {
    fn name(&self) -> &'static str {
        "portal"
    }

    fn describe(&self) -> ModuleDescription {
        ModuleDescription {
            topic: "portal",
            summary: "xdg-desktop-portal backend: a parbeszedeket (fajl, alkalmazas, hozzaferes, \
                      fiok, indito, hatterkep) a shell rajzolja; plusz az idle-gatlasok.",
            streams: true,
            methods: vec![
                MethodDescription::new("respond", "Valasz egy fuggo parbeszedre.")
                    .param("id", "number", true, "A keres azonositoja a topicbol.")
                    .param(
                        "paths",
                        "array",
                        false,
                        "Fajl: abszolut utvonalak; mentesnel a cel, SaveFiles-nal a mappa.",
                    )
                    .param("choices", "object", false, "Valasztomezo-azonosito -> ertek.")
                    .param("filter", "number", false, "Fajl: a kivalasztott szuro indexe.")
                    .param("replace", "bool", false, "Fajl: letezo fajl felulirasa jovahagyva.")
                    .param("choice", "string", false, "Alkalmazas: a valasztott desktop ID.")
                    .param("grant", "bool", false, "Hozzaferes: megadva vagy elutasitva.")
                    .param("name", "string", false, "Indito: a (szerkesztett) nev."),
                MethodDescription::new("cancel", "Egy fuggo parbeszed elvetese.").param(
                    "id",
                    "number",
                    true,
                    "A keres azonositoja a topicbol.",
                ),
                MethodDescription::new("resolve", "Beirt utvonal kiertekelese (~, relativ, ..).")
                    .param("path", "string", true, "A beirt utvonal.")
                    .param("base", "string", false, "A relativ utvonal kiindulo mappaja."),
            ],
        }
    }

    fn always_on(&self) -> bool {
        // A frontend statikusan valaszt backendet: a nevnek mindig elnie kell.
        true
    }

    fn subscribers_changed(&self, subscribers: usize) {
        let gone = {
            let mut dialogs = self.dialogs();
            dialogs.present = subscribers > 0;
            if dialogs.present {
                return;
            }
            std::mem::take(&mut dialogs.pending)
        };
        if !gone.is_empty() {
            for pending in gone {
                let _ = pending.reply.send(Answer::ShellGone);
            }
            self.publish();
        }
    }

    async fn run(self: Arc<Self>, sink: StateSink) -> Result<()> {
        *self.sink.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(sink);
        let _clear = ClearOnDrop(Arc::clone(&self));
        self.publish();
        // A beallitasok a nev elott kellenek: a frontend az elso pillanattol olvas.
        self.settings.load().await;

        // Sajat kapcsolat: a bezarasa egyben a nev elengedese.
        let portal = || Arc::clone(&self);
        let connection = zbus::connection::Builder::session()?
            .serve_at(PORTAL_PATH, filechooser::Iface { portal: portal() })?
            .serve_at(PORTAL_PATH, settings::Iface { portal: portal() })?
            .serve_at(PORTAL_PATH, notification::Iface { portal: portal() })?
            .serve_at(PORTAL_PATH, inhibit::Iface { portal: portal() })?
            .serve_at(PORTAL_PATH, dialogs::AppChooser { portal: portal() })?
            .serve_at(PORTAL_PATH, dialogs::Access { portal: portal() })?
            .serve_at(PORTAL_PATH, dialogs::Account { portal: portal() })?
            .serve_at(PORTAL_PATH, dialogs::Launcher { portal: portal() })?
            .serve_at(PORTAL_PATH, wallpaper::Iface { portal: portal() })?
            .serve_at(PORTAL_PATH, email::Iface)?
            .serve_at(PORTAL_PATH, print::Iface { portal: portal() })?
            .name(BUS_NAME)?
            .build()
            .await?;
        tracing::info!("a portal-backend fut");

        let watchers = async {
            tokio::join!(
                settings::watch(&self, &connection),
                notification::watch(&self, &connection),
                inhibit::watch(&self, &connection),
                watch_frontend(&self, &connection),
            );
        };
        tokio::select! {
            result = name_lost(&connection) => result,
            () = watchers => Err(anyhow!("a portal figyeloi lealltak")),
        }
    }

    async fn call(
        self: Arc<Self>,
        method: &str,
        params: Value,
        _sink: &StateSink,
    ) -> Result<Value> {
        match method {
            "respond" => self.respond(&params),
            "cancel" => {
                self.settle(request_id(&params)?, Answer::Cancelled);
                Ok(Value::Null)
            }
            "resolve" => filechooser::resolve(&params)
                .ok_or_else(|| ModuleError::invalid_params("a `path` kotelezo szoveg").into()),
            other => Err(ModuleError::UnknownMethod(other.to_string()).into()),
        }
    }
}

fn request_id(params: &Value) -> Result<u64> {
    params
        .get("id")
        .and_then(Value::as_u64)
        .ok_or_else(|| ModuleError::invalid_params("az `id` kotelezo szam").into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn accept_all() -> Check {
        Arc::new(|_view: &Value, params: &Value| Ok(params.clone()))
    }

    #[test]
    fn uris_round_trip_through_percent_encoding() {
        let path = Path::new("/tmp/a b/ő#1.txt");
        let uri = file_uri(path);
        assert_eq!(uri, "file:///tmp/a%20b/%C5%91%231.txt");
        assert_eq!(uri_path(&uri).as_deref(), Some(path));
        assert_eq!(uri_path("file://localhost/x%2Fy").as_deref(), Some(Path::new("/x/y")));
        assert_eq!(uri_path("https://example.com/a.png"), None);
        assert_eq!(uri_path("file://server/share"), None);
    }

    #[test]
    fn desktop_names_come_from_the_entry_section() {
        let text = "[Desktop Action new]\nName=New\n[Desktop Entry]\nName[hu]=Ize\nName=Thing\n";
        assert_eq!(desktop_name(text).as_deref(), Some("Thing"));
        assert_eq!(desktop_name("[Other]\nName=X\n"), None);
    }

    #[test]
    fn images_are_recognized_by_content() {
        assert_eq!(image_extension(b"\x89PNG\r\n"), Some("png"));
        assert_eq!(image_extension(&[0xff, 0xd8, 0xff]), Some("jpg"));
        assert_eq!(image_extension(b"<?xml version='1.0'?><svg/>"), Some("svg"));
        assert_eq!(image_extension(b"plain text"), None);
    }

    #[test]
    fn a_missing_shell_hands_the_request_on() {
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        let portal = Arc::new(Portal::new());

        let answer = runtime.block_on(portal.ask(1, "/r/1", "file", json!({}), accept_all()));
        assert!(matches!(answer, Answer::ShellGone));

        portal.subscribers_changed(1);
        let answer = runtime.block_on(async {
            let waiting = Arc::clone(&portal);
            let task = tokio::spawn(async move {
                waiting.ask(2, "/r/2", "file", json!({}), accept_all()).await
            });
            tokio::task::yield_now().await;
            assert_eq!(portal.dialogs().pending.len(), 1);
            portal.subscribers_changed(0);
            task.await.unwrap()
        });
        assert!(matches!(answer, Answer::ShellGone));
        assert!(portal.dialogs().pending.is_empty());
    }

    #[test]
    fn answers_are_checked_before_the_request_closes() {
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        let portal = Arc::new(Portal::new());
        portal.subscribers_changed(1);
        let check: Check = Arc::new(|view: &Value, params: &Value| {
            let choice = params.get("choice").and_then(Value::as_str).unwrap_or_default();
            let known = view["choices"]
                .as_array()
                .is_some_and(|choices| choices.iter().any(|known| known.as_str() == Some(choice)));
            if choice == "ask" {
                return Err(Refusal::Retry(json!({ "confirm": true })));
            }
            if known { Ok(json!({ "choice": choice })) } else { Err(Refusal::Invalid("no".into())) }
        });
        let answer = runtime.block_on(async {
            let waiting = Arc::clone(&portal);
            let view = json!({ "choices": ["a", "b"] });
            let task =
                tokio::spawn(
                    async move { waiting.ask(7, "/r/7", "appChooser", view, check).await },
                );
            tokio::task::yield_now().await;

            let request = portal.dialogs().pending[0].view.clone();
            assert_eq!(request["id"], 7);
            assert_eq!(request["dialog"], "appChooser");

            assert!(portal.respond(&json!({ "id": 7, "choice": "z" })).is_err());
            let retry = portal.respond(&json!({ "id": 7, "choice": "ask" })).unwrap();
            assert_eq!(retry, json!({ "accepted": false, "confirm": true }));
            assert!(portal.update("/r/7", |view| view["choices"] = json!(["a", "b", "z"])));
            let done = portal.respond(&json!({ "id": 7, "choice": "z" })).unwrap();
            assert_eq!(done, json!({ "accepted": true }));
            task.await.unwrap()
        });
        assert!(matches!(answer, Answer::Done(value) if value == json!({ "choice": "z" })));
        assert!(portal.respond(&json!({ "id": 7, "choice": "a" })).is_err());
    }
}
