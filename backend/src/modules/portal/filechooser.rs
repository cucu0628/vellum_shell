//! FileChooser: a megnyitas es mentes ablakat a shell rajzolja.
//!
//! A Flatpak dokumentum-portal exportjat a frontend vegzi: mi csak `file://`
//! URI-kat adunk vissza. Shell nelkul a hivas valtozatlanul a GTK-hoz kerul.

use super::{
    Check, FALLBACK_NOTE, Portal, RESPONSE_SUCCESS, Refusal, Vardict, authorize, file_uri, forward,
    home_dir, insert, option, parse_radix, percent_decode,
};
use serde::Serialize;
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet, VecDeque};
use std::ffi::OsStr;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use zbus::message::Header;
use zbus::zvariant::OwnedObjectPath;

const CHOOSER_IFACE: &str = "org.freedesktop.impl.portal.FileChooser";

/// `(sa(us))`: nev, es (0 = glob | 1 = MIME, minta) parok.
type Filter = (String, Vec<(u32, String)>);
/// `(ssa(ss)s)`: azonosito, felirat, (azonosito, felirat) lehetosegek, kezdo
/// ertek. Ures lehetoseglista = jelolonegyzet ("true" / "false").
pub(super) type Choice = (String, String, Vec<(String, String)>, String);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
enum Kind {
    Open,
    Save,
    SaveFiles,
}

impl Kind {
    fn method(self) -> &'static str {
        match self {
            Kind::Open => "OpenFile",
            Kind::Save => "SaveFile",
            Kind::SaveFiles => "SaveFiles",
        }
    }
}

/// A portal-hivas valtozatlan argumentumai: a GTK-nak igy adjuk tovabb.
struct Call {
    kind: Kind,
    handle: OwnedObjectPath,
    app_id: String,
    parent_window: String,
    title: String,
    options: Vardict,
}

/// A hivas `options` szotaranak ertelmezett alakja. D-Bus nelkuli, tesztelheto.
#[derive(Debug, Default, Clone, PartialEq)]
struct Options {
    accept_label: Option<String>,
    multiple: bool,
    directory: bool,
    filters: Vec<Filter>,
    current_filter: Option<Filter>,
    choices: Vec<Choice>,
    current_folder: Option<PathBuf>,
    current_name: Option<String>,
    current_file: Option<PathBuf>,
    /// SaveFiles: a mentendo fajlok nevei.
    files: Vec<String>,
}

impl Options {
    fn read(options: &Vardict) -> Self {
        Self {
            accept_label: option(options, "accept_label"),
            multiple: option(options, "multiple").unwrap_or(false),
            directory: option(options, "directory").unwrap_or(false),
            filters: option(options, "filters").unwrap_or_default(),
            current_filter: option(options, "current_filter"),
            choices: option(options, "choices").unwrap_or_default(),
            current_folder: option::<Vec<u8>>(options, "current_folder").and_then(path_from_bytes),
            current_name: option(options, "current_name"),
            current_file: option::<Vec<u8>>(options, "current_file").and_then(path_from_bytes),
            files: option::<Vec<Vec<u8>>>(options, "files")
                .unwrap_or_default()
                .into_iter()
                .filter_map(path_from_bytes)
                .filter_map(|path| Some(path.file_name()?.to_string_lossy().into_owned()))
                .collect(),
        }
    }
}

/// `ay`: fajlrendszer-kodolasu, NUL-lal lezart utvonal.
fn path_from_bytes(mut bytes: Vec<u8>) -> Option<PathBuf> {
    while bytes.last() == Some(&0) {
        bytes.pop();
    }
    (!bytes.is_empty()).then(|| PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
struct FilterView {
    name: String,
    /// A fajlnev-mintak; a MIME tipusokat mar globokra forditottuk.
    patterns: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct ChoiceOption {
    id: String,
    label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct ChoiceView {
    id: String,
    label: String,
    /// Ures: jelolonegyzet, az erteke "true" vagy "false".
    options: Vec<ChoiceOption>,
    selected: String,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
struct Place {
    name: String,
    path: String,
    /// "home" | "desktop" | "documents" | "downloads" | "music" | "pictures" |
    /// "videos" | "bookmark" | "drive" | "root"
    kind: &'static str,
}

/// Ami a valaszto ablakba kerul.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
struct Prompt {
    kind: Kind,
    app_id: String,
    title: String,
    accept_label: String,
    multiple: bool,
    directory: bool,
    filters: Vec<FilterView>,
    /// A kezdetben kivalasztott szuro indexe; -1, ha nincs szuro.
    current_filter: i64,
    choices: Vec<ChoiceView>,
    /// A kezdo mappa.
    folder: String,
    /// Mentesnel a javasolt fajlnev.
    name: String,
    /// SaveFiles: a mentendo fajlok nevei.
    files: Vec<String>,
    places: Vec<Place>,
}

/// A valaszhoz kellenek az eredeti szurok es valasztomezok.
struct Spec {
    filters: Vec<Filter>,
    choices: Vec<Choice>,
}

fn build(
    kind: Kind,
    app_id: &str,
    title: &str,
    options: Options,
    start: PathBuf,
) -> (Prompt, Spec) {
    let mime = MimeDb::shared();
    let mut filters = options.filters;
    let mut current = -1;
    if let Some(wanted) = options.current_filter {
        match filters.iter().position(|filter| *filter == wanted) {
            Some(index) => current = index as i64,
            // Szurolista nelkul a kert szuro feltetel nelkul ervenyes.
            None if filters.is_empty() => {
                filters.push(wanted);
                current = 0;
            }
            None => {}
        }
    }
    if current < 0 && !filters.is_empty() {
        current = 0;
    }

    let views = filters
        .iter()
        .map(|(name, patterns)| FilterView { name: name.clone(), patterns: mime.globs(patterns) })
        .collect();
    let choices = choice_views(&options.choices);
    let name = options
        .current_name
        .clone()
        .or_else(|| {
            Some(options.current_file.as_ref()?.file_name()?.to_string_lossy().into_owned())
        })
        .unwrap_or_default();

    let prompt = Prompt {
        kind,
        app_id: app_id.to_string(),
        title: title.to_string(),
        accept_label: options.accept_label.as_deref().map(strip_mnemonic).unwrap_or_default(),
        multiple: kind == Kind::Open && options.multiple,
        directory: kind == Kind::Open && options.directory,
        filters: views,
        current_filter: current,
        choices,
        folder: start.to_string_lossy().into_owned(),
        name,
        files: options.files,
        places: Vec::new(),
    };
    (prompt, Spec { filters, choices: options.choices })
}

/// Honnan induljon a valaszto: a kert mappa, mentesnel a letezo fajl mappaja,
/// az alkalmazas legutobbi mappaja, vegul a home.
fn start_folder(options: &Options, remembered: Option<&Path>, home: &Path) -> PathBuf {
    let current_parent = options.current_file.as_deref().and_then(Path::parent);
    [options.current_folder.as_deref(), current_parent, remembered]
        .into_iter()
        .flatten()
        .find(|path| path.is_absolute() && path.is_dir())
        .unwrap_or(home)
        .to_path_buf()
}

/// A valasztomezok a shell szamara (a FileChooser es az Access kozos alakja).
pub(super) fn choice_views(choices: &[Choice]) -> Vec<ChoiceView> {
    choices
        .iter()
        .map(|(id, label, options, initial)| ChoiceView {
            id: id.clone(),
            label: strip_mnemonic(label),
            options: options
                .iter()
                .map(|(id, label)| ChoiceOption { id: id.clone(), label: strip_mnemonic(label) })
                .collect(),
            selected: choice_default(options, initial),
        })
        .collect()
}

/// A shell valasztasai a kert valasztomezokre, ervenytelen vagy hianyzo
/// ertek helyett a kezdo ertekkel: `a(ss)`.
pub(super) fn chosen(
    choices: &[Choice],
    picked: &HashMap<String, String>,
) -> Vec<(String, String)> {
    choices
        .iter()
        .map(|(id, _, options, initial)| {
            let value = picked
                .get(id)
                .filter(|value| choice_valid(options, value))
                .cloned()
                .unwrap_or_else(|| choice_default(options, initial));
            (id.clone(), value)
        })
        .collect()
}

/// A JSON `{ azonosito: ertek }` objektum, csak a szoveges ertekekkel.
pub(super) fn picked_choices(params: &Value) -> HashMap<String, String> {
    params
        .get("choices")
        .and_then(Value::as_object)
        .map(|object| {
            object
                .iter()
                .filter_map(|(key, value)| Some((key.clone(), value.as_str()?.to_string())))
                .collect()
        })
        .unwrap_or_default()
}

/// "_Open" -> "Open"; a dupla alahuzas egy alahuzas marad.
pub(super) fn strip_mnemonic(label: &str) -> String {
    let mut out = String::with_capacity(label.len());
    let mut chars = label.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '_' {
            if chars.peek() == Some(&'_') {
                chars.next();
                out.push('_');
            }
            continue;
        }
        out.push(c);
    }
    out
}

fn choice_default(options: &[(String, String)], initial: &str) -> String {
    if choice_valid(options, initial) {
        return initial.to_string();
    }
    options.first().map(|(id, _)| id.clone()).unwrap_or_else(|| "false".to_string())
}

fn choice_valid(options: &[(String, String)], value: &str) -> bool {
    if options.is_empty() {
        value == "true" || value == "false"
    } else {
        options.iter().any(|(id, _)| id == value)
    }
}

/// A shelltol kapott valasztas, mar ellenorizve.
struct Selection {
    paths: Vec<PathBuf>,
    choices: HashMap<String, String>,
    filter: Option<usize>,
}

impl Selection {
    /// A shell valasza (`respond` parameterei) ellenorzes utan.
    fn to_json(&self) -> Value {
        json!({
            "paths": self.paths.iter().map(|path| path.to_string_lossy()).collect::<Vec<_>>(),
            "choices": self.choices,
            "filter": self.filter,
        })
    }

    fn from_json(value: &Value) -> Self {
        Self {
            paths: value
                .get("paths")
                .and_then(Value::as_array)
                .map(|paths| paths.iter().filter_map(Value::as_str).map(PathBuf::from).collect())
                .unwrap_or_default(),
            choices: picked_choices(value),
            filter: value.get("filter").and_then(Value::as_u64).map(|index| index as usize),
        }
    }
}

fn results(selection: &Selection, spec: &Spec) -> Vardict {
    let mut out = Vardict::new();
    let uris: Vec<String> = selection.paths.iter().map(|path| file_uri(path)).collect();
    insert(&mut out, "uris", uris);
    if !spec.choices.is_empty() {
        insert(&mut out, "choices", chosen(&spec.choices, &selection.choices));
    }
    if let Some(filter) = selection.filter.and_then(|index| spec.filters.get(index)) {
        insert(&mut out, "current_filter", filter.clone());
    }
    out
}

/// Elutasitott valasz. Az `Exists` nem hiba: a shell megerositest ker.
#[derive(Debug, PartialEq)]
enum Rejection {
    Invalid(String),
    Exists(Vec<String>),
}

fn display_name(path: &Path) -> String {
    path.file_name().unwrap_or(path.as_os_str()).to_string_lossy().into_owned()
}

/// Ellenorzi a shell valaszat a keres fajtaja szerint, es visszaadja a
/// visszakuldendo utvonalakat.
fn validate(prompt: &Prompt, paths: &[PathBuf], replace: bool) -> Result<Vec<PathBuf>, Rejection> {
    let invalid = |message: &str| Err(Rejection::Invalid(message.to_string()));
    if paths.is_empty() {
        return invalid("Nothing is selected.");
    }
    if paths.iter().any(|path| !path.is_absolute()) {
        return invalid("The selection is not an absolute path.");
    }
    match prompt.kind {
        Kind::Open => {
            if !prompt.multiple && paths.len() > 1 {
                return invalid("Select a single item.");
            }
            for path in paths {
                let Ok(metadata) = std::fs::metadata(path) else {
                    return Err(Rejection::Invalid(format!(
                        "“{}” does not exist.",
                        display_name(path)
                    )));
                };
                if prompt.directory && !metadata.is_dir() {
                    return invalid("Select a folder.");
                }
                if !prompt.directory && metadata.is_dir() {
                    return invalid("Select a file, not a folder.");
                }
            }
            Ok(paths.to_vec())
        }
        Kind::Save => {
            let [path] = paths else { return invalid("Enter a single file name.") };
            if path.file_name().is_none() {
                return invalid("Enter a file name.");
            }
            if !path.parent().is_some_and(Path::is_dir) {
                return invalid("The folder does not exist.");
            }
            if path.is_dir() {
                return invalid("A folder with this name already exists.");
            }
            if path.exists() && !replace {
                return Err(Rejection::Exists(vec![display_name(path)]));
            }
            Ok(vec![path.clone()])
        }
        Kind::SaveFiles => {
            let [folder] = paths else { return invalid("Select a single folder.") };
            if !folder.is_dir() {
                return invalid("Select a folder.");
            }
            let targets: Vec<PathBuf> = prompt.files.iter().map(|name| folder.join(name)).collect();
            let existing: Vec<String> = targets
                .iter()
                .filter(|path| path.exists())
                .map(|path| display_name(path))
                .collect();
            if !existing.is_empty() && !replace {
                return Err(Rejection::Exists(existing));
            }
            Ok(targets)
        }
    }
}

/// Melyik mappat jegyezzuk meg az alkalmazasnak a sikeres valasztas utan.
fn chosen_folder(kind: Kind, directory: bool, paths: &[PathBuf]) -> Option<PathBuf> {
    let first = paths.first()?;
    match kind {
        Kind::Open if directory => Some(first.clone()),
        _ => first.parent().map(Path::to_path_buf),
    }
}

/// Lexikalis normalizalas (`.` es `..`), a fajlrendszer erintese nelkul: a
/// szimbolikus linkek neve igy megmarad.
fn normalize(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for component in path.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            other => out.push(other.as_os_str()),
        }
    }
    if out.as_os_str().is_empty() { PathBuf::from("/") } else { out }
}

/// Beirt utvonal: `~` a home, a relativ utvonal a `base`-hez kepest ertendo.
fn expand(text: &str, base: Option<&Path>, home: &Path) -> PathBuf {
    let path = if text == "~" {
        home.to_path_buf()
    } else if let Some(rest) = text.strip_prefix("~/") {
        home.join(rest)
    } else {
        let path = PathBuf::from(text);
        if path.is_absolute() { path } else { base.unwrap_or(home).join(path) }
    };
    normalize(&path)
}

fn config_dir(home: &Path) -> PathBuf {
    std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .unwrap_or_else(|| home.join(".config"))
}

/// Az oldalsav helyei: home, XDG mappak, GTK konyvjelzok, csatolt meghajtok.
fn places(home: &Path) -> Vec<Place> {
    let mut out = vec![Place {
        name: "Home".to_string(),
        path: home.to_string_lossy().into_owned(),
        kind: "home",
    }];
    let config = config_dir(home);
    if let Ok(text) = std::fs::read_to_string(config.join("user-dirs.dirs")) {
        out.extend(user_dirs(&text, home));
    }
    if let Ok(text) = std::fs::read_to_string(config.join("gtk-3.0/bookmarks")) {
        out.extend(bookmarks(&text));
    }
    if let Ok(text) = std::fs::read_to_string("/proc/self/mounts") {
        out.extend(mounts(&text));
    }
    out.push(Place { name: "File system".to_string(), path: "/".to_string(), kind: "root" });

    let mut seen = HashSet::new();
    out.retain(|place| Path::new(&place.path).is_dir() && seen.insert(place.path.clone()));
    out
}

fn user_dirs(text: &str, home: &Path) -> Vec<Place> {
    const KINDS: &[(&str, &str)] = &[
        ("XDG_DESKTOP_DIR", "desktop"),
        ("XDG_DOCUMENTS_DIR", "documents"),
        ("XDG_DOWNLOAD_DIR", "downloads"),
        ("XDG_MUSIC_DIR", "music"),
        ("XDG_PICTURES_DIR", "pictures"),
        ("XDG_VIDEOS_DIR", "videos"),
    ];
    let mut found: HashMap<&str, PathBuf> = HashMap::new();
    for line in text.lines() {
        let Some((key, value)) = line.trim().split_once('=') else { continue };
        let value = value.trim().trim_matches('"');
        let path = match value.strip_prefix("$HOME") {
            Some(rest) => home.join(rest.trim_start_matches('/')),
            None => PathBuf::from(value),
        };
        // A home-ra allitott XDG mappa "kikapcsolt" mappat jelent.
        if path.is_absolute() && path != home {
            found.insert(key.trim(), path);
        }
    }
    KINDS
        .iter()
        .filter_map(|(key, kind)| {
            let path = found.remove(key)?;
            Some(Place {
                name: display_name(&path),
                path: path.to_string_lossy().into_owned(),
                kind,
            })
        })
        .collect()
}

fn bookmarks(text: &str) -> Vec<Place> {
    text.lines()
        .filter_map(|line| {
            let (uri, label) = match line.trim().split_once(' ') {
                Some((uri, label)) => (uri, label.trim()),
                None => (line.trim(), ""),
            };
            let raw = uri.strip_prefix("file://")?;
            let path = PathBuf::from(OsStr::from_bytes(&percent_decode(raw)));
            if !path.is_absolute() {
                return None;
            }
            let name = if label.is_empty() { display_name(&path) } else { label.to_string() };
            Some(Place { name, path: path.to_string_lossy().into_owned(), kind: "bookmark" })
        })
        .collect()
}

/// Az /proc/self/mounts csatolasi pontjai a cserelheto es kezi helyeken.
fn mounts(text: &str) -> Vec<Place> {
    text.lines()
        .filter_map(|line| {
            let point = unescape_mount(line.split_whitespace().nth(1)?);
            let path = PathBuf::from(OsStr::from_bytes(&point));
            let removable = ["/run/media/", "/media/", "/mnt/"]
                .iter()
                .any(|prefix| path.as_os_str().as_bytes().starts_with(prefix.as_bytes()));
            removable.then(|| Place {
                name: display_name(&path),
                path: path.to_string_lossy().into_owned(),
                kind: "drive",
            })
        })
        .collect()
}

/// A mounts fajl oktalis kodjai (`\040` = szokoz).
fn unescape_mount(field: &str) -> Vec<u8> {
    let bytes = field.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'\\'
            && let Some(byte) = bytes.get(i + 1..i + 4).and_then(|digits| parse_radix(digits, 8))
        {
            out.push(byte);
            i += 4;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    out
}

/// A shared-mime-info adatbazis annyi resze, amennyi a MIME szurok globokra
/// forditasahoz kell: a QML mappalista csak fajlnev-mintakat ismer.
#[derive(Default)]
struct MimeDb {
    globs: HashMap<String, Vec<String>>,
    aliases: HashMap<String, String>,
    /// szulo -> kozvetlen leszarmazott tipusok
    children: HashMap<String, Vec<String>>,
}

impl MimeDb {
    fn shared() -> &'static MimeDb {
        static DB: OnceLock<MimeDb> = OnceLock::new();
        DB.get_or_init(MimeDb::load)
    }

    fn load() -> Self {
        let mut db = MimeDb::default();
        let home = home_dir();
        let data_home = std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".local/share"));
        let data_dirs = std::env::var("XDG_DATA_DIRS")
            .ok()
            .filter(|dirs| !dirs.is_empty())
            .unwrap_or_else(|| "/usr/local/share:/usr/share".to_string());
        let dirs = std::iter::once(data_home).chain(data_dirs.split(':').map(PathBuf::from));
        for dir in dirs {
            let mime = dir.join("mime");
            if let Ok(text) = std::fs::read_to_string(mime.join("globs2")) {
                db.add_globs(&text);
            }
            if let Ok(text) = std::fs::read_to_string(mime.join("aliases")) {
                db.add_aliases(&text);
            }
            if let Ok(text) = std::fs::read_to_string(mime.join("subclasses")) {
                db.add_subclasses(&text);
            }
        }
        db
    }

    /// `suly:tipus:glob[:jelzok]`
    fn add_globs(&mut self, text: &str) {
        for line in text.lines().filter(|line| !line.starts_with('#')) {
            let mut parts = line.splitn(4, ':');
            let (Some(_weight), Some(mime), Some(glob)) =
                (parts.next(), parts.next(), parts.next())
            else {
                continue;
            };
            let globs = self.globs.entry(mime.to_ascii_lowercase()).or_default();
            if !globs.iter().any(|existing| existing == glob) {
                globs.push(glob.to_string());
            }
        }
    }

    fn add_aliases(&mut self, text: &str) {
        for line in text.lines() {
            if let Some((alias, canonical)) = line.split_once(' ') {
                self.aliases
                    .entry(alias.to_ascii_lowercase())
                    .or_insert_with(|| canonical.trim().to_ascii_lowercase());
            }
        }
    }

    fn add_subclasses(&mut self, text: &str) {
        for line in text.lines() {
            if let Some((child, parent)) = line.split_once(' ') {
                let children = self.children.entry(parent.trim().to_ascii_lowercase()).or_default();
                let child = child.to_ascii_lowercase();
                if !children.contains(&child) {
                    children.push(child);
                }
            }
        }
    }

    /// Egy szuro mintai fajlnev-globokkent. Ha valamit nem tudunk leforditani,
    /// inkabb minden fajlt mutatunk, mint egyet sem.
    fn globs(&self, patterns: &[(u32, String)]) -> Vec<String> {
        let mut out: Vec<String> = Vec::new();
        let mut push = |glob: &str| {
            if !out.iter().any(|existing| existing == glob) {
                out.push(glob.to_string());
            }
        };
        for (kind, pattern) in patterns {
            match kind {
                0 => push(pattern),
                1 => match self.mime_globs(pattern) {
                    Some(globs) => globs.iter().for_each(|glob| push(glob)),
                    None => push("*"),
                },
                _ => {}
            }
        }
        if out.is_empty() || out.iter().any(|glob| glob == "*") {
            return vec!["*".to_string()];
        }
        out
    }

    /// `None`: minden fajl illeszkedik (vagy ismeretlen a tipus).
    fn mime_globs(&self, mime: &str) -> Option<Vec<String>> {
        let mime = mime.trim().to_ascii_lowercase();
        if mime == "*" || mime == "*/*" || mime == "application/octet-stream" {
            return None;
        }
        let mime = self.aliases.get(&mime).cloned().unwrap_or(mime);
        let mut out = Vec::new();
        if let Some(prefix) = mime.strip_suffix("/*") {
            let prefix = format!("{prefix}/");
            let mut keys: Vec<&String> =
                self.globs.keys().filter(|key| key.starts_with(&prefix)).collect();
            keys.sort();
            for key in keys {
                out.extend(self.globs[key].iter().cloned());
            }
        } else {
            // A tipus es minden leszarmazottja (text/plain -> text/x-csrc, ...),
            // ahogy a GTK `g_content_type_is_a` is.
            let mut seen = HashSet::from([mime.clone()]);
            let mut queue = VecDeque::from([mime]);
            while let Some(current) = queue.pop_front() {
                if let Some(globs) = self.globs.get(&current) {
                    out.extend(globs.iter().cloned());
                }
                for child in self.children.get(&current).into_iter().flatten() {
                    if seen.insert(child.clone()) {
                        queue.push_back(child.clone());
                    }
                }
            }
        }
        (!out.is_empty()).then_some(out)
    }
}

/// Alkalmazas -> a legutobb hasznalt mappa (csak a daemon eleteig).
#[derive(Default)]
pub(super) struct Recent(Mutex<HashMap<String, PathBuf>>);

impl Recent {
    fn get(&self, app_id: &str) -> Option<PathBuf> {
        self.0.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).get(app_id).cloned()
    }

    fn set(&self, app_id: &str, folder: PathBuf) {
        self.0
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(app_id.into(), folder);
    }
}

/// A shell valaszanak ellenorzese a kerdes ismereteben.
fn check(prompt: &Prompt, params: &Value) -> Result<Value, Refusal> {
    let paths: Vec<PathBuf> = params
        .get("paths")
        .and_then(Value::as_array)
        .ok_or_else(|| Refusal::Invalid("Nothing is selected.".into()))?
        .iter()
        .filter_map(Value::as_str)
        .map(|path| normalize(Path::new(path)))
        .collect();
    let replace = params.get("replace").and_then(Value::as_bool).unwrap_or(false);
    let filter = params.get("filter").and_then(Value::as_u64).map(|index| index as usize);
    match validate(prompt, &paths, replace) {
        Ok(paths) => Ok(Selection { paths, choices: picked_choices(params), filter }.to_json()),
        Err(Rejection::Exists(names)) => Err(Refusal::Retry(json!({ "exists": names }))),
        Err(Rejection::Invalid(message)) => Err(Refusal::Invalid(message)),
    }
}

async fn serve(portal: &Arc<Portal>, bus: &zbus::Connection, call: Call) -> (u32, Vardict) {
    let options = Options::read(&call.options);
    let directory = options.directory;
    let home = home_dir();
    let remembered = portal.files.get(&call.app_id);
    let start = start_folder(&options, remembered.as_deref(), &home);
    let kind = call.kind;
    let app_id = call.app_id.clone();
    let title = call.title.clone();
    // A `build` (MimeDb elso betoltes) es a `places` (mounts/bookmarks/stat)
    // szinkron fajlrendszer-muveletek: ne allitsak meg az egyszalu futtatot.
    let Ok((prompt, spec)) = tokio::task::spawn_blocking(move || {
        let (mut prompt, spec) = build(kind, &app_id, &title, options, start);
        prompt.places = places(&home);
        (prompt, spec)
    })
    .await
    else {
        return (super::RESPONSE_OTHER, Vardict::new());
    };
    let view = serde_json::to_value(&prompt).unwrap_or(Value::Null);
    let check: Check = Arc::new(move |_view: &Value, params: &Value| check(&prompt, params));

    let kind = call.kind;
    let app_id = call.app_id.clone();
    let done = |value: Value| {
        let selection = Selection::from_json(&value);
        if let Some(folder) = chosen_folder(kind, directory, &selection.paths) {
            portal.files.set(&app_id, folder);
        }
        (RESPONSE_SUCCESS, results(&selection, &spec))
    };
    let fallback = || async {
        tracing::debug!(method = kind.method(), "{FALLBACK_NOTE}");
        let body = (&call.handle, &call.app_id, &call.parent_window, &call.title, &call.options);
        forward(bus, CHOOSER_IFACE, kind.method(), &body).await
    };
    portal.prompt(bus, &call.handle, "file", view, check, done, fallback).await
}

/// A D-Bus objektum, amit a portal-frontend hiv.
pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

impl Iface {
    #[allow(clippy::too_many_arguments)]
    async fn handle(
        &self,
        bus: &zbus::Connection,
        header: &Header<'_>,
        kind: Kind,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, header).await?;
        let call = Call { kind, handle, app_id, parent_window, title, options };
        Ok(serve(&self.portal, bus, call).await)
    }
}

#[zbus::interface(name = "org.freedesktop.impl.portal.FileChooser")]
impl Iface {
    // A D-Bus alairas kotott: a frontend ot argumentumot kuld.
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn open_file(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        self.handle(bus, &header, Kind::Open, handle, app_id, parent_window, title, options).await
    }

    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn save_file(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        self.handle(bus, &header, Kind::Save, handle, app_id, parent_window, title, options).await
    }

    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn save_files(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        self.handle(bus, &header, Kind::SaveFiles, handle, app_id, parent_window, title, options)
            .await
    }
}

/// Beirt utvonal kiertekelese a valaszto ablaknak (`resolve` metodus).
pub(super) fn resolve(params: &Value) -> Option<Value> {
    let text = params.get("path").and_then(Value::as_str)?;
    let base = params.get("base").and_then(Value::as_str).map(PathBuf::from);
    let path = expand(text.trim(), base.as_deref(), &home_dir());
    let metadata = std::fs::metadata(&path).ok();
    Some(json!({
        "path": path.to_string_lossy(),
        "exists": metadata.is_some(),
        "dir": metadata.is_some_and(|metadata| metadata.is_dir()),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use zbus::zvariant::OwnedValue;

    fn owned<'a>(value: impl Into<zbus::zvariant::Value<'a>>) -> OwnedValue {
        OwnedValue::try_from(value.into()).unwrap()
    }

    fn scratch(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("vellum-filechooser-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn mime_db() -> MimeDb {
        let mut db = MimeDb::default();
        db.add_globs(
            "# comment\n50:image/png:*.png\n50:image/jpeg:*.jpg\n50:image/jpeg:*.jpeg\n\
             50:text/plain:*.txt\n50:text/x-csrc:*.c:cs\n50:text/markdown:*.md\n",
        );
        db.add_aliases("image/jpg image/jpeg\n");
        db.add_subclasses("text/x-csrc text/plain\ntext/markdown text/plain\n");
        db
    }

    #[test]
    fn options_are_read_from_the_vardict() {
        let filters: Vec<Filter> = vec![
            ("Images".into(), vec![(1, "image/png".into()), (0, "*.webp".into())]),
            ("All".into(), vec![(0, "*".into())]),
        ];
        let choices: Vec<Choice> = vec![(
            "encoding".into(),
            "Encoding".into(),
            vec![("utf8".into(), "UTF-8".into())],
            "utf8".into(),
        )];
        let vardict = Vardict::from([
            ("accept_label".to_string(), owned("_Open")),
            ("multiple".to_string(), owned(true)),
            ("filters".to_string(), owned(filters.clone())),
            ("current_filter".to_string(), owned(filters[1].clone())),
            ("choices".to_string(), owned(choices.clone())),
            ("current_folder".to_string(), owned(b"/tmp\0".to_vec())),
            ("files".to_string(), owned(vec![b"a.txt\0".to_vec(), b"../b.txt\0".to_vec()])),
        ]);
        let options = Options::read(&vardict);
        assert_eq!(options.accept_label.as_deref(), Some("_Open"));
        assert!(options.multiple);
        assert!(!options.directory);
        assert_eq!(options.filters, filters);
        assert_eq!(options.current_filter, Some(filters[1].clone()));
        assert_eq!(options.choices, choices);
        assert_eq!(options.current_folder, Some(PathBuf::from("/tmp")));
        assert_eq!(options.files, vec!["a.txt".to_string(), "b.txt".to_string()]);
    }

    #[test]
    fn mime_filters_become_globs() {
        let db = mime_db();
        assert_eq!(db.globs(&[(1, "image/png".into())]), vec!["*.png"]);
        assert_eq!(db.globs(&[(1, "image/jpg".into())]), vec!["*.jpg", "*.jpeg"]);
        assert_eq!(db.globs(&[(1, "image/*".into())]), vec!["*.jpg", "*.jpeg", "*.png"]);
        // A leszarmazott tipusok is illeszkednek.
        assert_eq!(db.globs(&[(1, "text/plain".into())]), vec!["*.txt", "*.c", "*.md"]);
        assert_eq!(
            db.globs(&[(0, "*.webp".into()), (1, "image/png".into())]),
            vec!["*.webp", "*.png"]
        );
        // Ismeretlen tipus: inkabb minden fajl latszik.
        assert_eq!(db.globs(&[(1, "application/x-unknown".into())]), vec!["*"]);
        assert_eq!(db.globs(&[(1, "application/octet-stream".into())]), vec!["*"]);
    }

    #[test]
    fn the_requested_filter_is_selected_or_added() {
        let png: Filter = ("PNG".into(), vec![(0, "*.png".into())]);
        let all: Filter = ("All".into(), vec![(0, "*".into())]);

        let options = Options {
            filters: vec![png.clone(), all.clone()],
            current_filter: Some(all.clone()),
            ..Options::default()
        };
        let (prompt, spec) = build(Kind::Open, "app", "", options, PathBuf::from("/"));
        assert_eq!(prompt.current_filter, 1);
        assert_eq!(spec.filters.len(), 2);

        let options = Options { current_filter: Some(png.clone()), ..Options::default() };
        let (prompt, spec) = build(Kind::Open, "app", "", options, PathBuf::from("/"));
        assert_eq!(prompt.current_filter, 0);
        assert_eq!(spec.filters, vec![png]);

        let (prompt, _) = build(Kind::Open, "app", "", Options::default(), PathBuf::from("/"));
        assert_eq!(prompt.current_filter, -1);
    }

    #[test]
    fn save_prompts_suggest_a_name_and_drop_open_flags() {
        let options = Options {
            multiple: true,
            directory: true,
            current_file: Some(PathBuf::from("/tmp/report.odt")),
            accept_label: Some("_Save".into()),
            ..Options::default()
        };
        let (prompt, _) = build(Kind::Save, "app", "Save As", options, PathBuf::from("/tmp"));
        assert_eq!(prompt.name, "report.odt");
        assert_eq!(prompt.accept_label, "Save");
        assert!(!prompt.multiple);
        assert!(!prompt.directory);
    }

    #[test]
    fn mnemonics_are_removed_from_labels() {
        assert_eq!(strip_mnemonic("_Open"), "Open");
        assert_eq!(strip_mnemonic("Save __as"), "Save _as");
        assert_eq!(strip_mnemonic("Plain"), "Plain");
    }

    #[test]
    fn the_start_folder_falls_back_in_order() {
        let dir = scratch("start");
        let home = Path::new("/");
        let missing = dir.join("missing");
        let options = Options { current_folder: Some(missing.clone()), ..Options::default() };
        assert_eq!(start_folder(&options, Some(&dir), home), dir);
        assert_eq!(start_folder(&options, None, home), home);

        let options = Options { current_file: Some(dir.join("file.txt")), ..Options::default() };
        assert_eq!(start_folder(&options, None, home), dir);
    }

    #[test]
    fn uris_are_percent_encoded() {
        assert_eq!(file_uri(Path::new("/home/a b/ű.txt")), "file:///home/a%20b/%C5%B1.txt");
        assert_eq!(file_uri(Path::new("/x/y-z_1.~")), "file:///x/y-z_1.~");
        assert_eq!(percent_decode("/home/a%20b/%C5%B1"), "/home/a b/ű".as_bytes());
        assert_eq!(percent_decode("50%"), b"50%");
    }

    #[test]
    fn typed_paths_are_expanded_and_normalized() {
        let home = Path::new("/home/me");
        assert_eq!(expand("~", None, home), PathBuf::from("/home/me"));
        assert_eq!(expand("~/Docs/../Pics", None, home), PathBuf::from("/home/me/Pics"));
        assert_eq!(expand("sub/./x", Some(Path::new("/srv")), home), PathBuf::from("/srv/sub/x"));
        assert_eq!(expand("/../..", None, home), PathBuf::from("/"));
    }

    #[test]
    fn places_parse_user_dirs_bookmarks_and_mounts() {
        let home = Path::new("/home/me");
        let dirs = user_dirs(
            "# x\nXDG_DESKTOP_DIR=\"$HOME/Desktop\"\nXDG_MUSIC_DIR=\"$HOME/\"\n\
             XDG_DOWNLOAD_DIR=\"/data/dl\"\n",
            home,
        );
        assert_eq!(dirs.len(), 2);
        assert_eq!(dirs[0].path, "/home/me/Desktop");
        assert_eq!(dirs[0].kind, "desktop");
        assert_eq!(dirs[1].path, "/data/dl");
        assert_eq!(dirs[1].name, "dl");

        let marks = bookmarks("file:///home/me/My%20Stuff Stuff\nfile:///srv\nsftp://host/x\n");
        assert_eq!(marks.len(), 2);
        assert_eq!(marks[0].path, "/home/me/My Stuff");
        assert_eq!(marks[0].name, "Stuff");
        assert_eq!(marks[1].name, "srv");

        let drives =
            mounts("/dev/sda1 / ext4 rw 0 0\n/dev/sdb1 /run/media/me/USB\\040Disk vfat rw 0 0\n");
        assert_eq!(drives.len(), 1);
        assert_eq!(drives[0].path, "/run/media/me/USB Disk");
        assert_eq!(drives[0].name, "USB Disk");
    }

    fn prompt(kind: Kind) -> Prompt {
        build(kind, "app", "", Options::default(), PathBuf::from("/")).0
    }

    #[test]
    fn open_answers_are_checked() {
        let dir = scratch("open");
        let file = dir.join("a.txt");
        std::fs::write(&file, "x").unwrap();

        let open = prompt(Kind::Open);
        assert_eq!(validate(&open, std::slice::from_ref(&file), false), Ok(vec![file.clone()]));
        assert!(matches!(validate(&open, &[], false), Err(Rejection::Invalid(_))));
        assert!(matches!(
            validate(&open, &[file.clone(), file.clone()], false),
            Err(Rejection::Invalid(_))
        ));
        assert!(matches!(
            validate(&open, std::slice::from_ref(&dir), false),
            Err(Rejection::Invalid(_))
        ));
        assert!(matches!(
            validate(&open, &[PathBuf::from("a.txt")], false),
            Err(Rejection::Invalid(_))
        ));

        let folders = Prompt { directory: true, ..prompt(Kind::Open) };
        assert_eq!(validate(&folders, std::slice::from_ref(&dir), false), Ok(vec![dir.clone()]));
        assert!(matches!(validate(&folders, &[file], false), Err(Rejection::Invalid(_))));
    }

    #[test]
    fn save_answers_ask_before_replacing() {
        let dir = scratch("save");
        let existing = dir.join("old.txt");
        std::fs::write(&existing, "x").unwrap();
        let fresh = dir.join("new.txt");

        let save = prompt(Kind::Save);
        assert_eq!(validate(&save, std::slice::from_ref(&fresh), false), Ok(vec![fresh]));
        assert_eq!(
            validate(&save, std::slice::from_ref(&existing), false),
            Err(Rejection::Exists(vec!["old.txt".into()]))
        );
        assert_eq!(
            validate(&save, std::slice::from_ref(&existing), true),
            Ok(vec![existing.clone()])
        );
        assert!(matches!(
            validate(&save, &[dir.join("missing/new.txt")], false),
            Err(Rejection::Invalid(_))
        ));

        let many =
            Prompt { files: vec!["old.txt".into(), "b.txt".into()], ..prompt(Kind::SaveFiles) };
        assert_eq!(
            validate(&many, std::slice::from_ref(&dir), false),
            Err(Rejection::Exists(vec!["old.txt".into()]))
        );
        assert_eq!(
            validate(&many, std::slice::from_ref(&dir), true),
            Ok(vec![existing, dir.join("b.txt")])
        );
    }

    #[test]
    fn results_carry_uris_choices_and_the_filter() {
        let spec = Spec {
            filters: vec![("Text".into(), vec![(0, "*.txt".into())])],
            choices: vec![
                (
                    "enc".into(),
                    "Encoding".into(),
                    vec![("a".into(), "A".into()), ("b".into(), "B".into())],
                    "".into(),
                ),
                ("strip".into(), "Strip".into(), Vec::new(), "true".into()),
            ],
        };
        let selection = Selection {
            paths: vec![PathBuf::from("/tmp/a b.txt")],
            choices: HashMap::from([("enc".into(), "b".into()), ("strip".into(), "bogus".into())]),
            filter: Some(0),
        };
        let out = results(&selection, &spec);
        let uris: Vec<String> = out["uris"].try_clone().unwrap().try_into().unwrap();
        assert_eq!(uris, vec!["file:///tmp/a%20b.txt"]);
        let choices: Vec<(String, String)> =
            out["choices"].try_clone().unwrap().try_into().unwrap();
        assert_eq!(choices, vec![("enc".into(), "b".into()), ("strip".into(), "true".into())]);
        let filter: Filter = out["current_filter"].try_clone().unwrap().try_into().unwrap();
        assert_eq!(filter, spec.filters[0]);
    }
}
