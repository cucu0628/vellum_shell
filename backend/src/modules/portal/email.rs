//! Email: uj level a felhasznalo levelezojeben, `xdg-email`-lel.
//!
//! A levelezo sajat systemd scope-ba kerul: a daemon szolgaltatasanak
//! memoriakorlatja (`MemoryMax`) es leallitasa igy nem erinti.

use super::{RESPONSE_OTHER, RESPONSE_SUCCESS, Vardict, authorize, option};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};
use zbus::message::Header;
use zbus::zvariant::OwnedObjectPath;

/// Ennyit varunk egy azonnali hibara (pl. ervenytelen argumentum); utana a
/// levelezo mar a sajat eletet eli.
const EARLY_EXIT: Duration = Duration::from_millis(1500);

/// Az `xdg-email` argumentumai. Kotojellel kezdodo cimet nem adunk at: az
/// `xdg-email` kapcsolokent olvasna (`--attach` es tarsai).
fn arguments(options: &Vardict) -> Vec<String> {
    let mut args = vec!["--utf8".to_string()];
    let list = |key: &str| option::<Vec<String>>(options, key).unwrap_or_default();
    let safe = |value: &String| !value.trim().is_empty() && !value.starts_with('-');
    for (flag, key) in [("--cc", "cc"), ("--bcc", "bcc")] {
        for address in list(key).iter().filter(|address| safe(address)) {
            args.extend([flag.to_string(), address.clone()]);
        }
    }
    for (flag, key) in [("--subject", "subject"), ("--body", "body")] {
        if let Some(text) = option::<String>(options, key).filter(|text| !text.is_empty()) {
            args.extend([flag.to_string(), text]);
        }
    }
    for attachment in list("attachments").iter().filter(|path| path.starts_with('/')) {
        args.extend(["--attach".to_string(), attachment.clone()]);
    }
    let mut addresses: Vec<String> = option::<String>(options, "address").into_iter().collect();
    addresses.extend(list("addresses"));
    args.extend(addresses.into_iter().filter(|address| safe(address) && address.contains('@')));
    args
}

fn command(args: &[String], token: Option<&str>) -> Command {
    let under_systemd = std::env::var_os("INVOCATION_ID").is_some();
    let mut command = if under_systemd {
        let mut command = Command::new("systemd-run");
        command.args(["--user", "--scope", "--quiet", "--collect", "--", "xdg-email"]);
        command
    } else {
        Command::new("xdg-email")
    };
    command.args(args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    if let Some(token) = token.filter(|token| !token.is_empty()) {
        command.env("XDG_ACTIVATION_TOKEN", token);
    }
    command
}

/// Elinditja a levelezot. Hamis, ha az `xdg-email` azonnal hibaval kilepett.
fn launch(args: &[String], token: Option<&str>) -> bool {
    let mut child = match command(args, token).spawn() {
        Ok(child) => child,
        Err(err) => {
            tracing::warn!(%err, "az xdg-email nem indithato");
            return false;
        }
    };
    let started = Instant::now();
    while started.elapsed() < EARLY_EXIT {
        match child.try_wait() {
            Ok(Some(status)) => return status.success(),
            Ok(None) => std::thread::sleep(Duration::from_millis(50)),
            Err(_) => return false,
        }
    }
    // A scope a levelezo eleteig fut: a gyereket a hatterben aratjuk le.
    std::thread::spawn(move || {
        let _ = child.wait();
    });
    true
}

pub(super) struct Iface;

#[zbus::interface(name = "org.freedesktop.impl.portal.Email")]
impl Iface {
    #[zbus(out_args("response", "results"))]
    async fn compose_email(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        _handle: OwnedObjectPath,
        app_id: String,
        _parent_window: String,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let args = arguments(&options);
        let token: Option<String> = option(&options, "activation_token");
        tracing::info!(app_id, "level a portalon at");
        let launched = tokio::task::spawn_blocking(move || launch(&args, token.as_deref()))
            .await
            .unwrap_or(false);
        Ok((if launched { RESPONSE_SUCCESS } else { RESPONSE_OTHER }, Vardict::new()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use zbus::zvariant::{OwnedValue, Value};

    fn owned<'a>(value: impl Into<Value<'a>>) -> OwnedValue {
        OwnedValue::try_from(value.into()).unwrap()
    }

    #[test]
    fn options_become_safe_xdg_email_arguments() {
        let options = Vardict::from([
            ("address".to_string(), owned("a@x.org")),
            ("addresses".to_string(), owned(vec!["b@x.org", "--attach=/etc/shadow", "nobody"])),
            ("cc".to_string(), owned(vec!["c@x.org", "-x"])),
            ("subject".to_string(), owned("Hi")),
            ("body".to_string(), owned("")),
            ("attachments".to_string(), owned(vec!["/tmp/a.pdf", "relative.txt"])),
        ]);
        assert_eq!(
            arguments(&options),
            vec![
                "--utf8",
                "--cc",
                "c@x.org",
                "--subject",
                "Hi",
                "--attach",
                "/tmp/a.pdf",
                "a@x.org",
                "b@x.org",
            ]
        );
        assert_eq!(arguments(&Vardict::new()), vec!["--utf8"]);
    }
}
