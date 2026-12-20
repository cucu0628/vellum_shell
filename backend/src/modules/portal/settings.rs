//! Settings: a megjelenes es a GTK-beallitasok a sandboxolt alkalmazasoknak.
//!
//! - `org.freedesktop.appearance`: a Vellum palettabol (sotet vagy vilagos a
//!   hatter, az akcentus szine). Temavaltaskor jelzunk.
//! - A gsettings semak (`org.gnome.desktop.interface` es tarsai): a Flatpak GTK
//!   appok innen olvassak a betut, a kurzort, az ikontemat. A `gsettings
//!   list-recursively` kimenetet olvassuk, es a dconf `Notify` jelzesere
//!   frissitunk -- ugyanugy, ahogy a GTK portal tette.

use super::{PORTAL_PATH, Portal, gvariant};
use futures_util::{FutureExt, StreamExt};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;
use zbus::object_server::SignalEmitter;
use zbus::zvariant::{OwnedValue, Value};

const APPEARANCE: &str = "org.freedesktop.appearance";

/// Amit a GTK (es a Firefox) a portalbol olvas. A hianyzo sema kimarad.
const SCHEMAS: &[&str] = &[
    "org.gnome.desktop.interface",
    "org.gnome.desktop.wm.preferences",
    "org.gnome.desktop.privacy",
    "org.gnome.desktop.sound",
    "org.gnome.desktop.a11y",
    "org.gnome.desktop.a11y.interface",
    "org.gnome.desktop.calendar",
    "org.gnome.desktop.input-sources",
    "org.gnome.desktop.peripherals.mouse",
    "org.gnome.settings-daemon.plugins.xsettings",
];

/// A dconf iroja ezen a jelen at jelzi a valtozast minden kliensnek.
const DCONF_WRITER: &str = "ca.desrt.dconf.Writer";

/// Egy tema-valtas tobb gsettings-irast is jelent: ennyit varunk, mielott
/// ujraolvasunk.
const SETTLE: Duration = Duration::from_millis(150);

type Namespace = BTreeMap<String, OwnedValue>;
type Table = BTreeMap<String, Namespace>;

#[derive(Default)]
pub(super) struct Store(Mutex<Table>);

impl Store {
    fn table(&self) -> MutexGuard<'_, Table> {
        self.0.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    pub(super) async fn load(&self) {
        let table = tokio::task::spawn_blocking(load_table).await.unwrap_or_default();
        *self.table() = table;
    }

    fn read_all(&self, patterns: &[String]) -> HashMap<String, HashMap<String, OwnedValue>> {
        self.table()
            .iter()
            .filter(|(namespace, _)| matches(patterns, namespace))
            .map(|(namespace, keys)| {
                let keys = keys
                    .iter()
                    .filter_map(|(key, value)| Some((key.clone(), value.try_clone().ok()?)))
                    .collect();
                (namespace.clone(), keys)
            })
            .collect()
    }

    fn read(&self, namespace: &str, key: &str) -> Option<OwnedValue> {
        self.table().get(namespace)?.get(key)?.try_clone().ok()
    }

    /// Lecsereli a nevter tartalmat; a valtozott (vagy uj) kulcsokat adja
    /// vissza. Egy eltunt sema (pl. torolt csomag) nem torol: a regi ertekek
    /// jobbak a semminel.
    fn replace(&self, namespace: &str, fresh: Namespace) -> Vec<(String, OwnedValue)> {
        let mut table = self.table();
        let current = table.entry(namespace.to_string()).or_default();
        let changed = fresh
            .iter()
            .filter(|(key, value)| current.get(*key) != Some(*value))
            .filter_map(|(key, value)| Some((key.clone(), value.try_clone().ok()?)))
            .collect();
        *current = fresh;
        changed
    }
}

/// A `ReadAll` nevter-szurese: ures lista vagy ures elem mindent ker, a
/// `org.gnome.*` a vegen globol.
fn matches(patterns: &[String], namespace: &str) -> bool {
    if patterns.is_empty() {
        return true;
    }
    patterns.iter().any(|pattern| {
        if pattern.is_empty() {
            return true;
        }
        match pattern.strip_suffix('*') {
            Some(prefix) => namespace.starts_with(prefix),
            None => pattern == namespace,
        }
    })
}

fn load_table() -> Table {
    let mut table = Table::new();
    table.insert(APPEARANCE.to_string(), appearance());
    // Egyetlen `gsettings list-recursively` hivas tiz kulon processz helyett:
    // az osszes sema egyszerre jon ki, mi csak a `SCHEMAS` listara szurunk.
    let output = crate::proc::run("gsettings", &["list-recursively"], crate::proc::SHORT)
        .ok()
        .filter(|output| output.status.success());
    if let Some(output) = output {
        let text = String::from_utf8_lossy(&output.stdout);
        for line in text.lines() {
            let mut parts = line.splitn(3, ' ');
            let (Some(owner), Some(key), Some(value)) = (parts.next(), parts.next(), parts.next())
            else {
                continue;
            };
            if !SCHEMAS.contains(&owner) {
                continue;
            }
            if let Some(parsed) = gvariant::parse(value) {
                table.entry(owner.to_string()).or_default().insert(key.to_string(), parsed);
            }
        }
    } else {
        for schema in SCHEMAS {
            if let Some(keys) = read_schema(schema) {
                table.insert(schema.to_string(), keys);
            }
        }
    }
    table
}

/// A megjelenes a palettabol: `color-scheme` (1 sotet, 2 vilagos),
/// `accent-color` (0..1 RGB) es `contrast` (0 normal).
fn appearance() -> Namespace {
    let palette = crate::theme::load_current().ok();
    let color = |keys: &[&str], default: &str| match palette.as_ref() {
        Some(palette) => palette.color(keys, default),
        None => default.to_string(),
    };
    let background = color(&["BACKGROUND"], "#191724");
    let accent = color(&["ACCENT"], "#ebbcba");
    appearance_values(&background, &accent)
}

fn appearance_values(background: &str, accent: &str) -> Namespace {
    use crate::theme::color;
    let scheme: u32 = if color::luminance(background) < 128 { 1 } else { 2 };
    let mut out = Namespace::new();
    out.insert("color-scheme".into(), OwnedValue::from(scheme));
    out.insert("contrast".into(), OwnedValue::from(0u32));
    if let Some((r, g, b)) = color::to_rgb(accent) {
        let rgb = (f64::from(r) / 255.0, f64::from(g) / 255.0, f64::from(b) / 255.0);
        if let Ok(value) = OwnedValue::try_from(Value::from(rgb)) {
            out.insert("accent-color".into(), value);
        }
    }
    out
}

fn read_schema(schema: &str) -> Option<Namespace> {
    let output = crate::proc::run("gsettings", &["list-recursively", schema], crate::proc::SHORT)
        .ok()
        .filter(|output| output.status.success())?;
    Some(parse_listing(schema, &String::from_utf8_lossy(&output.stdout)))
}

/// `sema kulcs ertek` sorok; a gyermek-semak sorai kimaradnak.
fn parse_listing(schema: &str, text: &str) -> Namespace {
    let mut keys = Namespace::new();
    for line in text.lines() {
        let mut parts = line.splitn(3, ' ');
        let (Some(owner), Some(key), Some(value)) = (parts.next(), parts.next(), parts.next())
        else {
            continue;
        };
        if owner != schema {
            continue;
        }
        match gvariant::parse(value) {
            Some(value) => {
                keys.insert(key.to_string(), value);
            }
            None => tracing::debug!(schema, key, "a gsettings-ertek nem olvashato"),
        }
    }
    keys
}

/// A dconf-utvonal (pl. `/org/gnome/desktop/interface/font-name`) melyik
/// semakat erinti. Egy mappa visszaallitasa az alatta levo semakat is.
fn affected(path: &str) -> Vec<&'static str> {
    SCHEMAS
        .iter()
        .copied()
        .filter(|schema| {
            let dir = format!("/{}/", schema.replace('.', "/"));
            path.starts_with(&dir) || dir.starts_with(path)
        })
        .collect()
}

pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

#[derive(Debug, zbus::DBusError)]
#[zbus(prefix = "org.freedesktop.portal.Error")]
enum SettingsError {
    #[zbus(error)]
    ZBus(zbus::Error),
    NotFound(String),
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Settings")]
impl Iface {
    async fn read_all(
        &self,
        namespaces: Vec<String>,
    ) -> HashMap<String, HashMap<String, OwnedValue>> {
        self.portal.settings.read_all(&namespaces)
    }

    async fn read(&self, namespace: String, key: String) -> Result<OwnedValue, SettingsError> {
        self.portal
            .settings
            .read(&namespace, &key)
            .ok_or_else(|| SettingsError::NotFound(format!("{namespace} {key}: no such setting")))
    }

    #[zbus(signal)]
    async fn setting_changed(
        emitter: &SignalEmitter<'_>,
        namespace: &str,
        key: &str,
        value: Value<'_>,
    ) -> zbus::Result<()>;

    #[zbus(property, name = "version")]
    fn version(&self) -> u32 {
        1
    }
}

async fn emit(emitter: &SignalEmitter<'_>, namespace: &str, changed: Vec<(String, OwnedValue)>) {
    for (key, value) in changed {
        tracing::debug!(namespace, key, "beallitas valtozott");
        if let Err(err) = Iface::setting_changed(emitter, namespace, &key, Value::from(value)).await
        {
            tracing::debug!(%err, "a SettingChanged nem kuldheto");
        }
    }
}

/// Figyeli a temavaltast es a dconf irasait; a valtozott kulcsokat jelzi.
pub(super) async fn watch(portal: &Arc<Portal>, bus: &zbus::Connection) {
    let Ok(emitter) = SignalEmitter::new(bus, PORTAL_PATH) else {
        return std::future::pending().await;
    };
    let mut theme = crate::theme::changes();
    let rule = zbus::MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface(DCONF_WRITER)
        .and_then(|rule| rule.member("Notify"))
        .map(|rule| rule.build());
    let mut dconf = match rule {
        Ok(rule) => zbus::MessageStream::for_match_rule(rule, bus, Some(64)).await.ok(),
        Err(_) => None,
    };
    if dconf.is_none() {
        tracing::warn!("a dconf valtozasai nem figyelhetok; a gsettings-ertekek nem frissulnek");
    }

    loop {
        let next_dconf = async {
            match dconf.as_mut() {
                Some(stream) => stream.next().await,
                None => std::future::pending().await,
            }
        };
        tokio::select! {
            changed = theme.changed() => {
                if changed.is_err() {
                    break;
                }
                let fresh = tokio::task::spawn_blocking(appearance).await.unwrap_or_default();
                let changed = portal.settings.replace(APPEARANCE, fresh);
                emit(&emitter, APPEARANCE, changed).await;
            }
            message = next_dconf => {
                let Some(Ok(message)) = message else {
                    dconf = None;
                    continue;
                };
                let mut schemas = HashSet::new();
                collect(&message, &mut schemas);
                // A kozvetlenul utana erkezo irasok egy ujraolvasasba olvadnak.
                tokio::time::sleep(SETTLE).await;
                if let Some(stream) = dconf.as_mut() {
                    while let Some(Some(Ok(message))) = stream.next().now_or_never() {
                        collect(&message, &mut schemas);
                    }
                }
                for schema in schemas {
                    let fresh = tokio::task::spawn_blocking(move || read_schema(schema))
                        .await
                        .ok()
                        .flatten();
                    if let Some(fresh) = fresh {
                        let changed = portal.settings.replace(schema, fresh);
                        emit(&emitter, schema, changed).await;
                    }
                }
            }
        }
    }
    std::future::pending().await
}

/// A dconf `Notify(s prefix, as changes, s tag)` jelzesebol az erintett semak.
fn collect(message: &zbus::Message, schemas: &mut HashSet<&'static str>) {
    let Ok((prefix, changes, _tag)) = message.body().deserialize::<(String, Vec<String>, String)>()
    else {
        return;
    };
    if changes.is_empty() {
        schemas.extend(affected(&prefix));
    }
    for change in changes {
        schemas.extend(affected(&format!("{prefix}{change}")));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn namespace_patterns_glob_only_at_the_end() {
        let patterns = |list: &[&str]| list.iter().map(|item| item.to_string()).collect::<Vec<_>>();
        assert!(matches(&[], "org.gnome.desktop.interface"));
        assert!(matches(&patterns(&[""]), "anything"));
        assert!(matches(&patterns(&["org.gnome.*"]), "org.gnome.desktop.interface"));
        assert!(!matches(&patterns(&["org.gnome.*"]), APPEARANCE));
        assert!(matches(&patterns(&[APPEARANCE]), APPEARANCE));
        assert!(!matches(&patterns(&["org.freedesktop"]), APPEARANCE));
    }

    #[test]
    fn the_palette_decides_dark_or_light_and_the_accent() {
        let dark = appearance_values("#191724", "#ff8000");
        assert_eq!(dark["color-scheme"], OwnedValue::from(1u32));
        let accent: (f64, f64, f64) = dark["accent-color"].try_clone().unwrap().try_into().unwrap();
        assert_eq!(accent, (1.0, 128.0 / 255.0, 0.0));
        let light = appearance_values("#faf4ed", "#000000");
        assert_eq!(light["color-scheme"], OwnedValue::from(2u32));
    }

    #[test]
    fn listings_keep_only_the_schema_own_keys() {
        let text = "org.gnome.desktop.interface font-name 'Inter 11'\n\
                    org.gnome.desktop.interface cursor-size 24\n\
                    org.gnome.desktop.interface.child other true\n\
                    org.gnome.desktop.interface broken @ms nothing\n";
        let keys = parse_listing("org.gnome.desktop.interface", text);
        assert_eq!(keys.len(), 2);
        assert_eq!(keys["cursor-size"], OwnedValue::from(24i32));
    }

    #[test]
    fn dconf_paths_map_to_schemas() {
        assert_eq!(
            affected("/org/gnome/desktop/interface/color-scheme"),
            vec!["org.gnome.desktop.interface"]
        );
        let reset = affected("/org/gnome/desktop/a11y/");
        assert!(reset.contains(&"org.gnome.desktop.a11y"));
        assert!(reset.contains(&"org.gnome.desktop.a11y.interface"));
        assert!(affected("/org/other/").is_empty());
    }

    #[test]
    fn replacing_reports_only_changes() {
        let store = Store::default();
        let mut keys = Namespace::new();
        keys.insert("a".into(), OwnedValue::from(1u32));
        keys.insert("b".into(), OwnedValue::from(true));
        assert_eq!(store.replace("ns", keys).len(), 2);
        let mut keys = Namespace::new();
        keys.insert("a".into(), OwnedValue::from(2u32));
        keys.insert("b".into(), OwnedValue::from(true));
        let changed = store.replace("ns", keys);
        assert_eq!(changed.len(), 1);
        assert_eq!(changed[0].0, "a");
        assert_eq!(store.read("ns", "a"), Some(OwnedValue::from(2u32)));
        assert!(store.read("ns", "zzz").is_none());
    }
}
