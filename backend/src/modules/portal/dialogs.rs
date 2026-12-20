//! A kisebb parbeszedek: AppChooser, Access, Account, DynamicLauncher.
//!
//! Mindegyik a shellnek kerdez (a `portal` topic `request` mezojen, a
//! `dialog` kulccsal megkulonboztetve), es a shell nelkul a GTK backendhez
//! kerul.

use super::filechooser::{Choice, choice_views, chosen, picked_choices, strip_mnemonic};
use super::{
    Check, FALLBACK, FALLBACK_NOTE, PORTAL_PATH, Portal, RESPONSE_CANCELLED, RESPONSE_SUCCESS,
    Refusal, Vardict, authorize, file_uri, forward, home_dir, insert, option, runtime_image,
    unwrap_variant,
};
use serde_json::{Value, json};
use std::ffi::CStr;
use std::path::PathBuf;
use std::sync::Arc;
use zbus::message::Header;
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value as DValue};

const APP_CHOOSER_IFACE: &str = "org.freedesktop.impl.portal.AppChooser";
const ACCESS_IFACE: &str = "org.freedesktop.impl.portal.Access";
const ACCOUNT_IFACE: &str = "org.freedesktop.impl.portal.Account";
const LAUNCHER_IFACE: &str = "org.freedesktop.impl.portal.DynamicLauncher";

/// A DynamicLauncher indito-tipusai: 1 = alkalmazas, 2 = webalkalmazas.
const LAUNCHER_TYPES: u32 = 1 | 2;

fn accept_any() -> Check {
    Arc::new(|_view: &Value, _params: &Value| Ok(json!({})))
}

// --- AppChooser ---------------------------------------------------------

pub(super) struct AppChooser {
    pub(super) portal: Arc<Portal>,
}

fn check_choice(view: &Value, params: &Value) -> Result<Value, Refusal> {
    let choice = params.get("choice").and_then(Value::as_str).unwrap_or_default();
    let listed = view["choices"]
        .as_array()
        .is_some_and(|choices| choices.iter().any(|known| known.as_str() == Some(choice)));
    if listed {
        Ok(json!({ "choice": choice }))
    } else {
        Err(Refusal::Invalid("Choose one of the listed applications.".into()))
    }
}

#[zbus::interface(name = "org.freedesktop.impl.portal.AppChooser")]
impl AppChooser {
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn choose_application(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        choices: Vec<String>,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let view = json!({
            "appId": app_id,
            "choices": choices,
            "lastChoice": option::<String>(&options, "last_choice").unwrap_or_default(),
            "contentType": option::<String>(&options, "content_type").unwrap_or_default(),
            "uri": option::<String>(&options, "uri").unwrap_or_default(),
            "filename": option::<String>(&options, "filename").unwrap_or_default(),
        });
        let done = |value: Value| {
            let mut results = Vardict::new();
            insert(
                &mut results,
                "choice",
                value["choice"].as_str().unwrap_or_default().to_string(),
            );
            (RESPONSE_SUCCESS, results)
        };
        let fallback = || async {
            tracing::debug!("{FALLBACK_NOTE}");
            let body = (&handle, &app_id, &parent_window, &choices, &options);
            forward(bus, APP_CHOOSER_IFACE, "ChooseApplication", &body).await
        };
        let check: Check = Arc::new(check_choice);
        Ok(self.portal.prompt(bus, &handle, "appChooser", view, check, done, fallback).await)
    }

    async fn update_choices(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        choices: Vec<String>,
    ) -> zbus::fdo::Result<()> {
        authorize(bus, &header).await?;
        let ours = self.portal.update(handle.as_str(), |view| view["choices"] = json!(choices));
        if !ours {
            let body = (&handle, &choices);
            let reply = bus
                .call_method(
                    Some(FALLBACK),
                    PORTAL_PATH,
                    Some(APP_CHOOSER_IFACE),
                    "UpdateChoices",
                    &body,
                )
                .await;
            if let Err(err) = reply {
                tracing::debug!(%err, "a GTK valaszto nem frissitheto");
            }
        }
        Ok(())
    }
}

// --- Access -------------------------------------------------------------

pub(super) struct Access {
    pub(super) portal: Arc<Portal>,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Access")]
impl Access {
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn access_dialog(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        subtitle: String,
        body: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let choices: Vec<Choice> = option(&options, "choices").unwrap_or_default();
        let label = |key: &str, default: &str| {
            option::<String>(&options, key)
                .map(|label| strip_mnemonic(&label))
                .filter(|label| !label.is_empty())
                .unwrap_or_else(|| default.to_string())
        };
        let view = json!({
            "appId": app_id,
            "title": title,
            "subtitle": subtitle,
            "body": body,
            "icon": option::<String>(&options, "icon").unwrap_or_default(),
            "grantLabel": label("grant_label", "Allow"),
            "denyLabel": label("deny_label", "Deny"),
            "choices": choice_views(&choices),
        });
        let check: Check = Arc::new(|_view: &Value, params: &Value| {
            let grant = params
                .get("grant")
                .and_then(Value::as_bool)
                .ok_or_else(|| Refusal::Invalid("Allow or deny the request.".into()))?;
            Ok(json!({ "grant": grant, "choices": picked_choices(params) }))
        });
        let done = |value: Value| {
            let mut results = Vardict::new();
            if !choices.is_empty() {
                insert(&mut results, "choices", chosen(&choices, &picked_choices(&value)));
            }
            let granted = value["grant"].as_bool().unwrap_or(false);
            (if granted { RESPONSE_SUCCESS } else { RESPONSE_CANCELLED }, results)
        };
        let fallback = || async {
            tracing::debug!("{FALLBACK_NOTE}");
            let call = (&handle, &app_id, &parent_window, &title, &subtitle, &body, &options);
            forward(bus, ACCESS_IFACE, "AccessDialog", &call).await
        };
        Ok(self.portal.prompt(bus, &handle, "access", view, check, done, fallback).await)
    }
}

// --- Account ------------------------------------------------------------

pub(super) struct Account {
    pub(super) portal: Arc<Portal>,
}

/// A felhasznalo adatai a passwd-bejegyzesbol es a profilkepbol.
#[derive(Debug, Clone, PartialEq)]
struct UserInfo {
    id: String,
    name: String,
    /// `file://` URI, vagy ures.
    image: String,
}

fn user_info() -> UserInfo {
    let (login, gecos) = passwd_entry().unwrap_or_default();
    let login = if login.is_empty() { std::env::var("USER").unwrap_or_default() } else { login };
    let name = gecos.split(',').next().unwrap_or_default().trim().to_string();
    let name = if name.is_empty() { login.clone() } else { name };
    let candidates =
        [PathBuf::from("/var/lib/AccountsService/icons").join(&login), home_dir().join(".face")];
    let image = candidates
        .iter()
        .find(|path| {
            std::fs::File::open(path).is_ok_and(|file| file.metadata().is_ok_and(|m| m.is_file()))
        })
        .map(|path| file_uri(path))
        .unwrap_or_default();
    UserInfo { id: login, name, image }
}

/// (felhasznalonev, GECOS) a sajat UID-hoz.
fn passwd_entry() -> Option<(String, String)> {
    let mut buffer = vec![0u8; 16 * 1024];
    // SAFETY: a passwd szerkezetet a getpwuid_r tolti ki a pufferbol; minden
    // mutato a hivas utan a `buffer` elettartamaig ervenyes.
    unsafe {
        let mut entry: libc::passwd = std::mem::zeroed();
        let mut result: *mut libc::passwd = std::ptr::null_mut();
        let status = libc::getpwuid_r(
            libc::getuid(),
            &mut entry,
            buffer.as_mut_ptr().cast(),
            buffer.len(),
            &mut result,
        );
        if status != 0 || result.is_null() {
            return None;
        }
        let text = |pointer: *const libc::c_char| {
            if pointer.is_null() {
                String::new()
            } else {
                CStr::from_ptr(pointer).to_string_lossy().into_owned()
            }
        };
        Some((text(entry.pw_name), text(entry.pw_gecos)))
    }
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Account")]
impl Account {
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn get_user_information(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        window: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let user = tokio::task::spawn_blocking(user_info).await.unwrap_or_else(|_| UserInfo {
            id: String::new(),
            name: String::new(),
            image: String::new(),
        });
        let view = json!({
            "appId": app_id,
            "reason": option::<String>(&options, "reason").unwrap_or_default(),
            "user": { "id": user.id, "name": user.name, "image": user.image },
        });
        let done = |_value: Value| {
            let mut results = Vardict::new();
            insert(&mut results, "id", user.id.clone());
            insert(&mut results, "name", user.name.clone());
            insert(&mut results, "image", user.image.clone());
            (RESPONSE_SUCCESS, results)
        };
        let fallback = || async {
            tracing::debug!("{FALLBACK_NOTE}");
            let body = (&handle, &app_id, &window, &options);
            forward(bus, ACCOUNT_IFACE, "GetUserInformation", &body).await
        };
        Ok(self.portal.prompt(bus, &handle, "account", view, accept_any(), done, fallback).await)
    }
}

// --- DynamicLauncher ----------------------------------------------------

pub(super) struct Launcher {
    pub(super) portal: Arc<Portal>,
}

/// A `g_icon_serialize()` alak (`('bytes', <ay>)`) kepe, ha van.
fn icon_bytes(icon: &OwnedValue) -> Option<Vec<u8>> {
    let DValue::Structure(structure) = unwrap_variant(DValue::from(icon.try_clone().ok()?)) else {
        return None;
    };
    let [DValue::Str(kind), data] = structure.fields() else { return None };
    if kind.as_str() != "bytes" {
        return None;
    }
    Vec::<u8>::try_from(unwrap_variant(data.try_clone().ok()?)).ok()
}

fn check_name(view: &Value, params: &Value) -> Result<Value, Refusal> {
    if !view["editableName"].as_bool().unwrap_or(false) {
        return Ok(json!({ "name": view["name"] }));
    }
    let name = params.get("name").and_then(Value::as_str).unwrap_or_default().trim();
    if name.is_empty() {
        return Err(Refusal::Invalid("Enter a name for the launcher.".into()));
    }
    Ok(json!({ "name": name }))
}

#[zbus::interface(name = "org.freedesktop.impl.portal.DynamicLauncher")]
impl Launcher {
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn prepare_install(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        name: String,
        icon_v: OwnedValue,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let preview = icon_bytes(&icon_v).and_then(|bytes| runtime_image("launcher", &bytes));
        let view = json!({
            "appId": app_id,
            "name": name,
            "icon": preview.as_deref().map(file_uri).unwrap_or_default(),
            "launcherType": option::<u32>(&options, "launcher_type").unwrap_or(1),
            "target": option::<String>(&options, "target").unwrap_or_default(),
            "editableName": option::<bool>(&options, "editable_name").unwrap_or(true),
        });
        let done = |value: Value| {
            let mut results = Vardict::new();
            insert(&mut results, "name", value["name"].as_str().unwrap_or(&name).to_string());
            // Az `icon` maga is variant (`v`): a szotar erteke egy variansba
            // csomagolt variant.
            if let Ok(icon) = icon_v.try_clone() {
                insert(&mut results, "icon", DValue::Value(Box::new(DValue::from(icon))));
            }
            (RESPONSE_SUCCESS, results)
        };
        let fallback = || async {
            tracing::debug!("{FALLBACK_NOTE}");
            let body = (&handle, &app_id, &parent_window, &name, &icon_v, &options);
            forward(bus, LAUNCHER_IFACE, "PrepareInstall", &body).await
        };
        let check: Check = Arc::new(check_name);
        let result =
            self.portal.prompt(bus, &handle, "launcher", view, check, done, fallback).await;
        if let Some(preview) = preview {
            let _ = std::fs::remove_file(preview);
        }
        Ok(result)
    }

    /// Parbeszed nelkuli telepites: senkinek sem engedjuk.
    #[zbus(out_args("response"))]
    async fn request_install_token(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        app_id: String,
        _options: Vardict,
    ) -> zbus::fdo::Result<u32> {
        authorize(bus, &header).await?;
        tracing::info!(app_id, "parbeszed nelkuli indito-telepites elutasitva");
        Ok(super::RESPONSE_OTHER)
    }

    #[zbus(property)]
    fn supported_launcher_types(&self) -> u32 {
        LAUNCHER_TYPES
    }

    #[zbus(property, name = "version")]
    fn version(&self) -> u32 {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use zbus::zvariant::StructureBuilder;

    #[test]
    fn only_listed_applications_can_be_chosen() {
        let view = json!({ "choices": ["org.a", "org.b"] });
        assert_eq!(
            check_choice(&view, &json!({ "choice": "org.b" })),
            Ok(json!({ "choice": "org.b" }))
        );
        assert!(check_choice(&view, &json!({ "choice": "org.c" })).is_err());
        assert!(check_choice(&view, &json!({})).is_err());
    }

    #[test]
    fn launcher_names_are_required_only_when_editable() {
        let editable = json!({ "name": "Site", "editableName": true });
        assert_eq!(
            check_name(&editable, &json!({ "name": "  Mine " })),
            Ok(json!({ "name": "Mine" }))
        );
        assert!(check_name(&editable, &json!({ "name": " " })).is_err());
        let fixed = json!({ "name": "Site", "editableName": false });
        assert_eq!(check_name(&fixed, &json!({ "name": "Other" })), Ok(json!({ "name": "Site" })));
    }

    #[test]
    fn serialized_bytes_icons_are_previewed() {
        let icon = StructureBuilder::new()
            .add_field("bytes")
            .append_field(DValue::new(vec![0x89u8, b'P', b'N', b'G']))
            .build()
            .unwrap();
        let icon = OwnedValue::try_from(DValue::from(icon)).unwrap();
        assert_eq!(icon_bytes(&icon), Some(vec![0x89, b'P', b'N', b'G']));
        let themed = StructureBuilder::new()
            .add_field("themed")
            .append_field(DValue::new(vec!["web-browser"]))
            .build()
            .unwrap();
        assert_eq!(icon_bytes(&OwnedValue::try_from(DValue::from(themed)).unwrap()), None);
    }

    #[test]
    fn the_user_has_a_login_name() {
        let user = user_info();
        assert!(!user.id.is_empty());
        assert!(!user.name.is_empty());
        assert!(user.image.is_empty() || user.image.starts_with("file:///"));
    }
}
