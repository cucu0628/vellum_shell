//! Notification: a portal-ertesiteseket a munkamenet ertesitesi szerverenek
//! (`org.freedesktop.Notifications`, a shell) adjuk tovabb.
//!
//! A portal az ertesitest `(app_id, id)` parral azonositja, a szerver egy
//! szammal: a kettot itt parositjuk. A gombok es az alapertelmezett muvelet a
//! szervernel `portal-N` / `default` kulcsot kapnak; a szerver `ActionInvoked`
//! jelzesebol a portal `ActionInvoked` jelzese lesz, a cellal (`target`) es az
//! XDG aktivacios tokennel egyutt.

use super::{
    PORTAL_PATH, Portal, Vardict, app_name, authorize, option, runtime_image, unwrap_variant,
};
use futures_util::StreamExt;
use std::collections::HashMap;
use std::io::{Read, Seek};
use std::os::fd::AsFd;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use zbus::message::Header;
use zbus::object_server::SignalEmitter;
use zbus::zvariant::{OwnedValue, Value};

const SERVER: &str = "org.freedesktop.Notifications";
const SERVER_PATH: &str = "/org/freedesktop/Notifications";
/// Egy ertesites ikonjanak felso hatara.
const ICON_LIMIT: u64 = 4 * 1024 * 1024;

#[derive(Default)]
pub(super) struct Registry(Mutex<Notes>);

#[derive(Default)]
struct Notes {
    /// (app_id, id) -> a szerver azonositoja.
    ids: HashMap<(String, String), u32>,
    entries: HashMap<u32, Entry>,
    /// Az `ActionInvoked` elott erkezo aktivacios token.
    tokens: HashMap<u32, String>,
}

struct Entry {
    app_id: String,
    id: String,
    /// Szerver-kulcs -> (portal-muvelet, cel).
    actions: HashMap<String, (String, Option<OwnedValue>)>,
    icon: Option<PathBuf>,
}

impl Drop for Entry {
    fn drop(&mut self) {
        if let Some(icon) = self.icon.take() {
            let _ = std::fs::remove_file(icon);
        }
    }
}

/// Egy kivaltott muvelet, a portal jelzesehez.
struct Invoked {
    app_id: String,
    id: String,
    action: String,
    target: Option<OwnedValue>,
    token: Option<String>,
}

impl Registry {
    fn notes(&self) -> MutexGuard<'_, Notes> {
        self.0.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn lookup(&self, app_id: &str, id: &str) -> Option<u32> {
        self.notes().ids.get(&(app_id.to_string(), id.to_string())).copied()
    }

    fn insert(&self, server_id: u32, entry: Entry) {
        let mut notes = self.notes();
        let key = (entry.app_id.clone(), entry.id.clone());
        if let Some(old) = notes.ids.insert(key, server_id)
            && old != server_id
        {
            notes.entries.remove(&old);
        }
        notes.entries.insert(server_id, entry);
    }

    fn remove(&self, server_id: u32) {
        let mut notes = self.notes();
        notes.tokens.remove(&server_id);
        if let Some(entry) = notes.entries.remove(&server_id) {
            let key = (entry.app_id.clone(), entry.id.clone());
            if notes.ids.get(&key) == Some(&server_id) {
                notes.ids.remove(&key);
            }
        }
    }

    fn token(&self, server_id: u32, token: String) {
        let mut notes = self.notes();
        if notes.entries.contains_key(&server_id) {
            notes.tokens.insert(server_id, token);
        }
    }

    fn invoked(&self, server_id: u32, key: &str) -> Option<Invoked> {
        let mut notes = self.notes();
        let token = notes.tokens.remove(&server_id);
        let entry = notes.entries.get(&server_id)?;
        let (action, target) = entry.actions.get(key)?;
        Some(Invoked {
            app_id: entry.app_id.clone(),
            id: entry.id.clone(),
            action: action.clone(),
            target: target.as_ref().and_then(|target| target.try_clone().ok()),
            token,
        })
    }

    pub(super) fn clear(&self) {
        *self.notes() = Notes::default();
    }
}

enum Icon {
    None,
    Themed(String),
    Bytes(Vec<u8>),
}

struct Button {
    label: String,
    action: String,
    target: Option<OwnedValue>,
}

/// A portal-ertesites, a szervernek mar szukseges alakban.
struct Note {
    title: String,
    body: String,
    /// Igaz, ha a `body` mar a portal `markup-body` jeloleset hordozza.
    markup: bool,
    icon: Icon,
    urgency: u8,
    category: Option<String>,
    default_action: Option<(String, Option<OwnedValue>)>,
    buttons: Vec<Button>,
    silent: bool,
    transient: bool,
    resident: bool,
}

impl Note {
    fn read(notification: &Vardict) -> Self {
        let markup_body: Option<String> = option(notification, "markup-body");
        let body: Option<String> = option(notification, "body");
        let hints: Vec<String> = option(notification, "display-hint").unwrap_or_default();
        let urgency = match option::<String>(notification, "priority").as_deref() {
            Some("low") => 0,
            Some("urgent") => 2,
            _ => 1,
        };
        let target = |key: &str| notification.get(key).and_then(|value| value.try_clone().ok());
        let buttons = option::<Vec<HashMap<String, OwnedValue>>>(notification, "buttons")
            .unwrap_or_default()
            .iter()
            .filter_map(|button| {
                Some(Button {
                    label: option(button, "label")?,
                    action: option(button, "action")?,
                    target: button.get("target").and_then(|value| value.try_clone().ok()),
                })
            })
            .collect();
        let silent = option::<String>(notification, "sound").as_deref() == Some("silent");
        Self {
            title: option(notification, "title").unwrap_or_default(),
            markup: markup_body.is_some(),
            body: markup_body.or(body).unwrap_or_default(),
            icon: notification.get("icon").map(read_icon).unwrap_or(Icon::None),
            urgency,
            category: option(notification, "category"),
            default_action: option::<String>(notification, "default-action")
                .map(|action| (action, target("default-action-target"))),
            buttons,
            silent,
            transient: hints.iter().any(|hint| hint == "transient"),
            resident: hints.iter().any(|hint| hint == "persistent"),
        }
    }
}

/// `(sv)`: `("themed", as)`, `("bytes", ay)` vagy `("file-descriptor", h)`.
fn read_icon(value: &OwnedValue) -> Icon {
    let Ok(value) = value.try_clone() else { return Icon::None };
    let Value::Structure(structure) = unwrap_variant(Value::from(value)) else {
        return Icon::None;
    };
    let [Value::Str(kind), data] = structure.fields() else { return Icon::None };
    let Ok(data) = data.try_clone() else { return Icon::None };
    let data = unwrap_variant(data);
    match kind.as_str() {
        "themed" => Vec::<String>::try_from(data)
            .ok()
            .and_then(|names| names.into_iter().next())
            .map_or(Icon::None, Icon::Themed),
        "bytes" => Vec::<u8>::try_from(data).map_or(Icon::None, Icon::Bytes),
        "file-descriptor" => match data {
            Value::Fd(fd) => read_fd(fd.as_fd()).map_or(Icon::None, Icon::Bytes),
            _ => Icon::None,
        },
        _ => Icon::None,
    }
}

fn read_fd(fd: std::os::fd::BorrowedFd<'_>) -> Option<Vec<u8>> {
    let mut file = std::fs::File::from(fd.try_clone_to_owned().ok()?);
    let _ = file.rewind();
    let mut bytes = Vec::new();
    file.take(ICON_LIMIT).read_to_end(&mut bytes).ok()?;
    (!bytes.is_empty()).then_some(bytes)
}

/// A portal jelolese (b, i, u, a) egyszeru szovegge, a szerver kepessege
/// szerint. Jeloles nelkuli szervernek a cimkek eltunnek, az entitasok
/// feloldodnak; jelolest ertonek a sima szoveg escape-elve megy.
fn body_text(body: &str, markup: bool, server_markup: bool) -> String {
    match (markup, server_markup) {
        (true, false) => strip_markup(body),
        (false, true) => escape_markup(body),
        _ => body.to_string(),
    }
}

fn strip_markup(text: &str) -> String {
    let mut plain = String::with_capacity(text.len());
    let mut in_tag = false;
    for c in text.chars() {
        match c {
            '<' => in_tag = true,
            '>' if in_tag => in_tag = false,
            _ if !in_tag => plain.push(c),
            _ => {}
        }
    }
    unescape_entities(&plain)
}

fn unescape_entities(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(start) = rest.find('&') {
        out.push_str(&rest[..start]);
        rest = &rest[start..];
        let decoded = rest.find(';').filter(|end| *end <= 10).and_then(|end| {
            let entity = &rest[1..end];
            let c = match entity {
                "amp" => '&',
                "lt" => '<',
                "gt" => '>',
                "quot" => '"',
                "apos" => '\'',
                _ => {
                    let code = match entity.strip_prefix("#x").or_else(|| entity.strip_prefix("#X"))
                    {
                        Some(hex) => u32::from_str_radix(hex, 16).ok()?,
                        None => entity.strip_prefix('#')?.parse().ok()?,
                    };
                    char::from_u32(code)?
                }
            };
            Some((c, end))
        });
        match decoded {
            Some((c, end)) => {
                out.push(c);
                rest = &rest[end + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

fn escape_markup(text: &str) -> String {
    text.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;")
}

pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

impl Iface {
    async fn add(
        &self,
        bus: &zbus::Connection,
        app_id: String,
        id: String,
        notification: Vardict,
    ) -> zbus::Result<()> {
        let note = Note::read(&notification);
        let capabilities: Vec<String> = bus
            .call_method(Some(SERVER), SERVER_PATH, Some(SERVER), "GetCapabilities", &())
            .await
            .and_then(|reply| reply.body().deserialize())
            .unwrap_or_default();
        let server_markup = capabilities.iter().any(|capability| capability == "body-markup");
        let body = body_text(&note.body, note.markup, server_markup);

        let mut actions = Vec::new();
        let mut map = HashMap::new();
        if let Some((action, target)) = note.default_action {
            actions.extend(["default".to_string(), String::new()]);
            map.insert("default".to_string(), (action, target));
        }
        for (index, button) in note.buttons.into_iter().enumerate() {
            let key = format!("portal-{index}");
            actions.extend([key.clone(), button.label]);
            map.insert(key, (button.action, button.target));
        }

        let mut hints: HashMap<&str, Value<'_>> = HashMap::new();
        hints.insert("urgency", Value::U8(note.urgency));
        if !app_id.is_empty() {
            hints.insert("desktop-entry", Value::from(app_id.as_str()));
        }
        if let Some(category) = note.category.as_deref() {
            hints.insert("category", Value::from(category));
        }
        if note.silent {
            hints.insert("suppress-sound", Value::Bool(true));
        }
        if note.transient {
            hints.insert("transient", Value::Bool(true));
        }
        if note.resident {
            hints.insert("resident", Value::Bool(true));
        }

        let mut icon_file = None;
        let app_icon = match note.icon {
            Icon::Themed(name) => name,
            Icon::Bytes(bytes) => {
                icon_file = runtime_image("notification", &bytes);
                match icon_file.as_ref() {
                    Some(path) => {
                        let path = path.to_string_lossy().into_owned();
                        hints.insert("image-path", Value::from(path.clone()));
                        path
                    }
                    None => app_id.clone(),
                }
            }
            Icon::None => app_id.clone(),
        };

        let replaces = self.portal.notifications.lookup(&app_id, &id).unwrap_or(0);
        let call = (app_name(&app_id), replaces, app_icon, note.title, body, actions, hints, -1i32);
        let reply = bus.call_method(Some(SERVER), SERVER_PATH, Some(SERVER), "Notify", &call).await;
        let server_id: u32 = match reply.and_then(|reply| reply.body().deserialize()) {
            Ok(server_id) => server_id,
            Err(err) => {
                if let Some(path) = icon_file {
                    let _ = std::fs::remove_file(path);
                }
                return Err(err);
            }
        };
        self.portal
            .notifications
            .insert(server_id, Entry { app_id, id, actions: map, icon: icon_file });
        Ok(())
    }
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Notification")]
impl Iface {
    async fn add_notification(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        app_id: String,
        id: String,
        notification: Vardict,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        self.add(bus, app_id, id, notification).await.map_err(|err| {
            tracing::warn!(%err, "az ertesites nem tovabbithato");
            zbus::fdo::Error::Failed("the notification server is not available".into())
        })
    }

    async fn remove_notification(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        app_id: String,
        id: String,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        if let Some(server_id) = self.portal.notifications.lookup(&app_id, &id) {
            self.portal.notifications.remove(server_id);
            let _ = bus
                .call_method(
                    Some(SERVER),
                    SERVER_PATH,
                    Some(SERVER),
                    "CloseNotification",
                    &server_id,
                )
                .await;
        }
        Ok(())
    }

    #[zbus(signal)]
    async fn action_invoked(
        emitter: &SignalEmitter<'_>,
        app_id: &str,
        id: &str,
        action: &str,
        parameter: Vec<OwnedValue>,
    ) -> zbus::Result<()>;

    #[zbus(property)]
    fn supported_options(&self) -> HashMap<String, OwnedValue> {
        HashMap::new()
    }

    #[zbus(property, name = "version")]
    fn version(&self) -> u32 {
        2
    }
}

/// A portal `ActionInvoked` parametere: a cel (ha van), majd a platform-adat
/// az aktivacios tokennel.
fn parameter(target: Option<OwnedValue>, token: Option<String>) -> Vec<OwnedValue> {
    let mut parameter: Vec<OwnedValue> = target.into_iter().collect();
    let mut platform: HashMap<String, Value<'_>> = HashMap::new();
    if let Some(token) = token {
        platform.insert("activation-token".into(), Value::from(token));
    }
    if let Ok(platform) = OwnedValue::try_from(Value::from(platform)) {
        parameter.push(platform);
    }
    parameter
}

/// A szerver jelzesei: muvelet, aktivacios token, bezaras.
pub(super) async fn watch(portal: &Arc<Portal>, bus: &zbus::Connection) {
    let stream = async {
        let rule = zbus::MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .interface(SERVER)?
            .path(SERVER_PATH)?
            .build();
        zbus::MessageStream::for_match_rule(rule, bus, Some(64)).await
    };
    let (Ok(mut stream), Ok(emitter)) = (stream.await, SignalEmitter::new(bus, PORTAL_PATH)) else {
        tracing::warn!("az ertesitesi szerver jelzesei nem figyelhetok");
        return std::future::pending().await;
    };
    while let Some(Ok(message)) = stream.next().await {
        let header = message.header();
        let Some(member) = header.member() else { continue };
        let body = message.body();
        match member.as_str() {
            "ActivationToken" => {
                if let Ok((server_id, token)) = body.deserialize::<(u32, String)>() {
                    portal.notifications.token(server_id, token);
                }
            }
            "ActionInvoked" => {
                let Ok((server_id, key)) = body.deserialize::<(u32, String)>() else { continue };
                let Some(invoked) = portal.notifications.invoked(server_id, &key) else { continue };
                let parameter = parameter(invoked.target, invoked.token);
                if let Err(err) = Iface::action_invoked(
                    &emitter,
                    &invoked.app_id,
                    &invoked.id,
                    &invoked.action,
                    parameter,
                )
                .await
                {
                    tracing::debug!(%err, "az ActionInvoked nem kuldheto");
                }
            }
            "NotificationClosed" => {
                if let Ok((server_id, _reason)) = body.deserialize::<(u32, u32)>() {
                    portal.notifications.remove(server_id);
                }
            }
            _ => {}
        }
    }
    std::future::pending().await
}

#[cfg(test)]
mod tests {
    use super::*;

    fn owned<'a>(value: impl Into<Value<'a>>) -> OwnedValue {
        OwnedValue::try_from(value.into()).unwrap()
    }

    #[test]
    fn notifications_are_read_with_buttons_and_hints() {
        let button = HashMap::from([
            ("label".to_string(), owned("Reply")),
            ("action".to_string(), owned("app.reply")),
            ("target".to_string(), owned(7u32)),
        ]);
        let icon = zbus::zvariant::StructureBuilder::new()
            .add_field("themed")
            .append_field(Value::new(vec!["mail-unread", "mail"]))
            .build()
            .unwrap();
        let notification = Vardict::from([
            ("title".to_string(), owned("Hi")),
            ("body".to_string(), owned("a < b")),
            ("priority".to_string(), owned("urgent")),
            ("default-action".to_string(), owned("app.open")),
            ("buttons".to_string(), owned(vec![button])),
            ("icon".to_string(), owned(icon)),
            ("sound".to_string(), owned("silent")),
            ("display-hint".to_string(), owned(vec!["transient"])),
        ]);
        let note = Note::read(&notification);
        assert_eq!(note.title, "Hi");
        assert_eq!(note.urgency, 2);
        assert!(note.silent && note.transient && !note.resident);
        assert!(matches!(note.icon, Icon::Themed(ref name) if name == "mail-unread"));
        assert_eq!(
            note.default_action.as_ref().map(|(action, _)| action.as_str()),
            Some("app.open")
        );
        assert_eq!(note.buttons.len(), 1);
        assert_eq!(note.buttons[0].target, Some(owned(7u32)));
        assert_eq!(body_text(&note.body, note.markup, true), "a &lt; b");
        assert_eq!(body_text(&note.body, note.markup, false), "a < b");
        assert_eq!(body_text("<b>x</b>", true, false), "x");
    }

    #[test]
    fn markup_is_flattened_for_plain_servers() {
        assert_eq!(
            strip_markup("<b>Bold</b> &amp; <a href=\"x\">link</a> &#233;"),
            "Bold & link é"
        );
        assert_eq!(unescape_entities("AT&T &bogus; &lt;"), "AT&T &bogus; <");
    }

    #[test]
    fn actions_map_back_to_the_portal() {
        let registry = Registry::default();
        let actions = HashMap::from([
            ("default".to_string(), ("app.open".to_string(), None)),
            ("portal-0".to_string(), ("app.reply".to_string(), Some(owned(7u32)))),
        ]);
        registry.insert(5, Entry { app_id: "org.x".into(), id: "n1".into(), actions, icon: None });
        assert_eq!(registry.lookup("org.x", "n1"), Some(5));
        registry.token(5, "tok".into());
        let invoked = registry.invoked(5, "portal-0").unwrap();
        assert_eq!((invoked.app_id.as_str(), invoked.action.as_str()), ("org.x", "app.reply"));
        assert_eq!(invoked.token.as_deref(), Some("tok"));
        let parameter = parameter(invoked.target, invoked.token);
        assert_eq!(parameter.len(), 2);
        assert_eq!(parameter[0], owned(7u32));

        // Ujrakuldes uj szerver-azonositoval: a regi bejegyzes eltunik.
        registry.insert(
            6,
            Entry { app_id: "org.x".into(), id: "n1".into(), actions: HashMap::new(), icon: None },
        );
        assert!(registry.invoked(5, "default").is_none());
        registry.remove(6);
        assert_eq!(registry.lookup("org.x", "n1"), None);
    }
}
