//! Inhibit: az alkalmazasok gatolhatjak az alvast es a tetlenseget.
//!
//! - alvas (4): logind "sleep" block inhibitor;
//! - tetlenseg (8): logind "idle" block inhibitor, es a `portal` topic
//!   `idleInhibited` mezoje -- a shell kepernyovedoje es automatikus zarolasa
//!   ezt figyeli, mert a compositor idle-ertesitese a logind-ot nem latja;
//! - kijelentkezes (1) es felhasznalovaltas (2): csak nyilvantartjuk, a
//!   Hyprland munkamenetnek nincs ilyen lekerdezese.
//!
//! A gatlas az alkalmazas `Request.Close` hivasaig (vagy a frontend
//! ujraindulasaig) el. A `CreateMonitor` munkamenete a zarolas allapotat
//! (`screensaver-active`) a logind `LockedHint`-bol kapja.

use super::{PORTAL_PATH, Portal, Vardict, app_name, authorize, option};
use crate::login::{self, LoginManagerProxy};
use futures_util::StreamExt;
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::os::fd::OwnedFd;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;
use zbus::message::Header;
use zbus::object_server::SignalEmitter;
use zbus::zvariant::{ObjectPath, OwnedObjectPath, Value as DValue};

const LOGOUT: u32 = 1;
const USER_SWITCH: u32 = 2;
const SUSPEND: u32 = 4;
const IDLE: u32 = 8;

/// A munkamenet allapota a monitoroknak: 1 = fut.
const SESSION_RUNNING: u32 = 1;
/// A `CreateMonitor` valasza utan kuldjuk az elso allapotot: a frontend addig
/// meg nem ismeri a munkamenetet.
const FIRST_STATE_DELAY: Duration = Duration::from_millis(100);

#[derive(Default)]
pub(super) struct Registry(Mutex<Inner>);

#[derive(Default)]
struct Inner {
    /// Request-utvonal -> gatlas.
    inhibitors: BTreeMap<String, Inhibitor>,
    /// A `CreateMonitor` munkamenetei.
    monitors: BTreeSet<String>,
    locked: bool,
}

struct Inhibitor {
    app_id: String,
    /// Az alkalmazas olvashato neve (a `.desktop` fajlbol).
    name: String,
    reason: String,
    flags: u32,
    /// A logind inhibitorok leiroi: a lezarasuk engedi el a gatlast.
    _locks: Vec<OwnedFd>,
}

impl Registry {
    fn inner(&self) -> MutexGuard<'_, Inner> {
        self.0.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// (van-e idle-gatlas, a gatlasok listaja a topichoz).
    pub(super) fn view(&self) -> (bool, Value) {
        let inner = self.inner();
        let idle = inner.inhibitors.values().any(|inhibitor| inhibitor.flags & IDLE != 0);
        let list: Vec<Value> = inner
            .inhibitors
            .values()
            .map(|inhibitor| {
                json!({
                    "appId": inhibitor.app_id,
                    "name": inhibitor.name,
                    "reason": inhibitor.reason,
                    "idle": inhibitor.flags & IDLE != 0,
                    "suspend": inhibitor.flags & SUSPEND != 0,
                    "logout": inhibitor.flags & LOGOUT != 0,
                    "userSwitch": inhibitor.flags & USER_SWITCH != 0,
                })
            })
            .collect();
        (idle, Value::Array(list))
    }

    fn add(&self, handle: &str, inhibitor: Inhibitor) {
        self.inner().inhibitors.insert(handle.to_string(), inhibitor);
    }

    fn remove(&self, handle: &str) -> bool {
        self.inner().inhibitors.remove(handle).is_some()
    }

    /// Minden gatlas es monitor elengedese, a D-Bus objektumaikkal egyutt.
    pub(super) async fn clear(&self, bus: &zbus::Connection) {
        let (handles, monitors) = {
            let mut inner = self.inner();
            let handles: Vec<String> = std::mem::take(&mut inner.inhibitors).into_keys().collect();
            let monitors: Vec<String> = std::mem::take(&mut inner.monitors).into_iter().collect();
            (handles, monitors)
        };
        let server = bus.object_server();
        for handle in handles {
            let _ = server.remove::<InhibitRequest, _>(handle.as_str()).await;
        }
        for monitor in monitors {
            let _ = server.remove::<MonitorSession, _>(monitor.as_str()).await;
        }
    }

    /// A kapcsolat megszunt: az objektumok vele tuntek el.
    pub(super) fn forget(&self) {
        let mut inner = self.inner();
        inner.inhibitors.clear();
        inner.monitors.clear();
    }

    fn set_locked(&self, locked: bool) -> Option<Vec<String>> {
        let mut inner = self.inner();
        if inner.locked == locked {
            return None;
        }
        inner.locked = locked;
        Some(inner.monitors.iter().cloned().collect())
    }
}

/// logind block inhibitorok a kert gatlasokhoz. A logind hianya nem hiba: a
/// shell idle-gatlasa nelkule is mukodik.
async fn logind_locks(flags: u32, who: &str, why: &str) -> Vec<OwnedFd> {
    let what: Vec<&str> = [(SUSPEND, "sleep"), (IDLE, "idle")]
        .into_iter()
        .filter(|(flag, _)| flags & flag != 0)
        .map(|(_, what)| what)
        .collect();
    if what.is_empty() {
        return Vec::new();
    }
    let manager = async {
        let system = crate::dbus::system().await?;
        anyhow::Ok(LoginManagerProxy::new(&system).await?)
    };
    let manager = match manager.await {
        Ok(manager) => manager,
        Err(err) => {
            tracing::warn!(%err, "a logind nem erheto el; csak a shell idle-gatlasa el");
            return Vec::new();
        }
    };
    let mut locks = Vec::new();
    for what in what {
        match manager.inhibit(what, who, why, "block").await {
            Ok(fd) => locks.push(fd.into()),
            Err(err) => tracing::warn!(%err, what, "a logind inhibitor nem veheto fel"),
        }
    }
    locks
}

async fn emit_state(bus: &zbus::Connection, session: &str, locked: bool) {
    let Ok(emitter) = SignalEmitter::new(bus, PORTAL_PATH) else { return };
    let Ok(session) = ObjectPath::try_from(session) else { return };
    let state = HashMap::from([
        ("screensaver-active", DValue::Bool(locked)),
        ("session-state", DValue::U32(SESSION_RUNNING)),
    ]);
    if let Err(err) = Iface::state_changed(&emitter, session, state).await {
        tracing::debug!(%err, "a StateChanged nem kuldheto");
    }
}

pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Inhibit")]
impl Iface {
    #[allow(clippy::too_many_arguments)]
    async fn inhibit(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        _window: String,
        flags: u32,
        options: Vardict,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        let reason: String = option(&options, "reason").unwrap_or_default();
        let name = app_name(&app_id);
        let who = if name.is_empty() { "Application" } else { &name };
        let why = if reason.is_empty() { "Requested through the desktop portal" } else { &reason };
        let locks = logind_locks(flags, who, why).await;
        tracing::info!(app_id, flags, "portal-gatlas");

        let request = InhibitRequest { portal: Arc::clone(&self.portal), path: handle.clone() };
        if let Err(err) = bus.object_server().at(&handle, request).await {
            tracing::warn!(%err, "a gatlas Request objektuma nem exportalhato");
            return Err(zbus::fdo::Error::Failed("the inhibitor could not be registered".into()));
        }
        let inhibitor = Inhibitor { app_id, name, reason, flags, _locks: locks };
        self.portal.inhibitors.add(handle.as_str(), inhibitor);
        self.portal.publish();
        Ok(())
    }

    #[zbus(out_args("response"))]
    async fn create_monitor(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        _handle: OwnedObjectPath,
        session_handle: OwnedObjectPath,
        _app_id: String,
        _window: String,
    ) -> zbus::fdo::Result<u32> {
        authorize(bus, &header).await?;
        let session =
            MonitorSession { portal: Arc::clone(&self.portal), path: session_handle.clone() };
        if !bus.object_server().at(&session_handle, session).await.unwrap_or(false) {
            return Ok(super::RESPONSE_OTHER);
        }
        let locked = {
            let mut inner = self.portal.inhibitors.inner();
            inner.monitors.insert(session_handle.to_string());
            inner.locked
        };
        let bus = bus.clone();
        tokio::spawn(async move {
            tokio::time::sleep(FIRST_STATE_DELAY).await;
            emit_state(&bus, session_handle.as_str(), locked).await;
        });
        Ok(super::RESPONSE_SUCCESS)
    }

    async fn query_end_response(&self, _session_handle: OwnedObjectPath) {}

    #[zbus(signal)]
    async fn state_changed(
        emitter: &SignalEmitter<'_>,
        session_handle: ObjectPath<'_>,
        state: HashMap<&str, DValue<'_>>,
    ) -> zbus::Result<()>;
}

/// Egy gatlas `Request` objektuma: a `Close` engedi el.
struct InhibitRequest {
    portal: Arc<Portal>,
    path: OwnedObjectPath,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Request")]
impl InhibitRequest {
    async fn close(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        if self.portal.inhibitors.remove(self.path.as_str()) {
            self.portal.publish();
        }
        // A sajat hivasunk kozben nem vesszuk ki magunkat: kulon feladat teszi.
        let (bus, path) = (bus.clone(), self.path.clone());
        tokio::spawn(async move {
            let _ = bus.object_server().remove::<InhibitRequest, _>(&path).await;
        });
        Ok(())
    }
}

/// A `CreateMonitor` munkamenete.
struct MonitorSession {
    portal: Arc<Portal>,
    path: OwnedObjectPath,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Session")]
impl MonitorSession {
    async fn close(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        self.portal.inhibitors.inner().monitors.remove(self.path.as_str());
        let (bus, path) = (bus.clone(), self.path.clone());
        tokio::spawn(async move {
            let _ = bus.object_server().remove::<MonitorSession, _>(&path).await;
        });
        Ok(())
    }

    #[zbus(signal)]
    async fn closed(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(property, name = "version")]
    fn version(&self) -> u32 {
        1
    }
}

/// A zarolas allapota a logind `LockedHint`-bol, a monitoroknak.
pub(super) async fn watch(portal: &Arc<Portal>, bus: &zbus::Connection) {
    let session = async {
        let system = crate::dbus::system().await?;
        let manager = LoginManagerProxy::new(&system).await?;
        login::graphical_session(&system, &manager).await
    };
    let session = match session.await {
        Ok(session) => session,
        Err(err) => {
            tracing::debug!(%err, "a zarolas allapota nem figyelheto");
            return std::future::pending().await;
        }
    };
    let mut changes = session.receive_locked_hint_changed().await;
    if let Ok(locked) = session.locked_hint().await {
        portal.inhibitors.set_locked(locked);
    }
    while let Some(change) = changes.next().await {
        let Ok(locked) = change.get().await else { continue };
        for monitor in portal.inhibitors.set_locked(locked).unwrap_or_default() {
            emit_state(bus, &monitor, locked).await;
        }
    }
    std::future::pending().await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn idle_inhibitors_reach_the_topic() {
        let registry = Registry::default();
        assert_eq!(registry.view(), (false, json!([])));
        registry.add(
            "/r/1",
            Inhibitor {
                app_id: "org.vlc".into(),
                name: "VLC".into(),
                reason: "Playing".into(),
                flags: SUSPEND | IDLE,
                _locks: Vec::new(),
            },
        );
        registry.add(
            "/r/2",
            Inhibitor {
                app_id: String::new(),
                name: String::new(),
                reason: String::new(),
                flags: LOGOUT,
                _locks: Vec::new(),
            },
        );
        let (idle, list) = registry.view();
        assert!(idle);
        assert_eq!(list[0]["appId"], "org.vlc");
        assert_eq!(list[0]["name"], "VLC");
        assert_eq!(list[0]["suspend"], true);
        assert_eq!(list[1]["logout"], true);
        assert!(registry.remove("/r/1"));
        assert!(!registry.view().0);
        assert!(!registry.remove("/r/1"));
    }

    #[test]
    fn lock_changes_reach_every_monitor_once() {
        let registry = Registry::default();
        registry.inner().monitors.insert("/s/1".into());
        assert_eq!(registry.set_locked(false), None);
        assert_eq!(registry.set_locked(true), Some(vec!["/s/1".to_string()]));
        assert_eq!(registry.set_locked(true), None);
    }
}
