//! Halozati allapot NetworkManager D-Bus-on keresztul.
//!
//! Ez valtja ki a `nmcli -t ... connection show --active` es az `ip -4 -j`
//! parost, amit a QML 300 masodpercenkent es minden eszkoz-esemenynel
//! ujrainditott, majd kezzel parsolt. Itt az adat a forrasabol jon, es a
//! valtozasrol maga a NetworkManager ertesit.

use crate::dbus;
use crate::module::{MethodDescription, Module, ModuleDescription, ModuleError, StateSink};
use crate::nm;
use crate::proc;
use anyhow::Result;
use async_trait::async_trait;
use futures_util::StreamExt;
use serde::Serialize;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

/// A QML oldal property-nevei, valtozatlanul.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NetworkState {
    pub connected: bool,
    /// "ethernet" | "wifi" | "offline"
    pub connection_type: String,
    pub connection_name: String,
    pub device: String,
    pub lan_ip: String,
    pub vpn_active: bool,
    pub vpn_name: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
struct WifiNetwork {
    active: bool,
    ssid: String,
    signal: u8,
    security: String,
    secure: bool,
    enterprise: bool,
    device: String,
}

pub struct Network;

impl Default for Network {
    fn default() -> Self {
        Self::new()
    }
}

impl Network {
    pub fn new() -> Self {
        Self
    }
}

#[async_trait]
impl Module for Network {
    fn name(&self) -> &'static str {
        "network"
    }

    fn describe(&self) -> ModuleDescription {
        ModuleDescription {
            topic: "network",
            summary: "Aktiv halozati kapcsolat, LAN cim es VPN allapot.",
            streams: true,
            methods: vec![
                MethodDescription::new("scan", "Wi-Fi radioallapot es elerheto halozatok."),
                MethodDescription::new("setWifiEnabled", "A Wi-Fi radio be- vagy kikapcsolasa.")
                    .param("enabled", "bool", true, "A kivant radioallapot."),
                MethodDescription::new("connect", "Csatlakozas egy Wi-Fi halozathoz.")
                    .param("ssid", "string", true, "A halozat neve.")
                    .param("secure", "bool", false, "Ker-e jelszot a halozat.")
                    .param("password", "string", false, "A jelszo; csak stdinre kerul."),
                MethodDescription::new("disconnect", "Wi-Fi eszkoz levalasztasa.").param(
                    "device",
                    "string",
                    true,
                    "A NetworkManager eszkoznev, peldaul wlan0.",
                ),
                MethodDescription::new(
                    "connectEnterprise",
                    "Csatlakozas egy 802.1X (WPA-Enterprise, pl. eduroam) Wi-Fi halozathoz.",
                )
                .param("ssid", "string", true, "A halozat neve.")
                .param("eap", "string", true, "peap vagy ttls.")
                .param("phase2", "string", false, "Belso hitelesites; ures = automatikus.")
                .param("identity", "string", true, "A felhasznaloi azonosito.")
                .param("anonymousIdentity", "string", false, "Kulso (nevtelen) azonosito.")
                .param("password", "string", true, "A jelszo; csak D-Bus-on megy tovabb.")
                .param("caMode", "string", false, "none, system vagy file.")
                .param("caCert", "string", false, "A CA tanusitvany utvonala (caMode=file).")
                .param("domain", "string", false, "A szerver tanusitvanyanak domainje.")
                .param("hidden", "bool", false, "Rejtett (nem sugarzott) halozat."),
                MethodDescription::new("connections", "A mentett kapcsolatprofilok listaja."),
                MethodDescription::new(
                    "connectionDetails",
                    "Egy profil IPv4/DNS beallitasai es az aktualis cimek.",
                )
                .param("uuid", "string", true, "A kapcsolatprofil UUID-ja."),
                MethodDescription::new("activate", "Egy mentett profil aktivalasa.").param(
                    "uuid",
                    "string",
                    true,
                    "A kapcsolatprofil UUID-ja.",
                ),
                MethodDescription::new("deactivate", "Egy aktiv profil bontasa.").param(
                    "uuid",
                    "string",
                    true,
                    "A kapcsolatprofil UUID-ja.",
                ),
                MethodDescription::new("forget", "Egy mentett profil torlese.").param(
                    "uuid",
                    "string",
                    true,
                    "A kapcsolatprofil UUID-ja.",
                ),
                MethodDescription::new(
                    "configure",
                    "Automatikus csatlakozas, IPv4 cim es DNS atallitasa.",
                )
                .param("uuid", "string", true, "A kapcsolatprofil UUID-ja.")
                .param("autoconnect", "bool", false, "Csatlakozzon-e magatol.")
                .param("ipv4Method", "string", false, "auto vagy manual.")
                .param("address", "string", false, "Kezi cim CIDR-ben, peldaul 192.168.1.20/24.")
                .param("gateway", "string", false, "Kezi atjaro.")
                .param(
                    "dns",
                    "string",
                    false,
                    "Vesszovel vagy szokozzel elvalasztott DNS-ek.",
                ),
            ],
        }
    }

    async fn run(self: Arc<Self>, sink: StateSink) -> Result<()> {
        let connection = dbus::system().await?;
        let manager = nm::NetworkManagerProxy::new(&connection).await?;

        // A NetworkManager sajat property-valtozasai fedik le a csatlakozast, a
        // bontast es a VPN fel-le allast.
        let mut active_changes = manager.receive_active_connections_changed().await;
        let mut state_changes = manager.receive_state_changed().await?;

        let mut last: Option<NetworkState> = None;
        let publish = |state: NetworkState, last: &mut Option<NetworkState>| {
            // Csak valodi valtozast tolunk ki: a NetworkManager sokszor ismetel.
            if last.as_ref() != Some(&state) {
                sink.push(json!(state));
                *last = Some(state);
            }
        };

        publish(read_state(&connection, &manager).await, &mut last);

        loop {
            // A backstop azert kell, mert a cim megvaltozasa (pl. uj DHCP lease)
            // nem feltetlenul jelenik meg a NetworkManager sajat property-in.
            let backstop = tokio::time::sleep(Duration::from_secs(60));

            tokio::select! {
                _ = active_changes.next() => {}
                _ = state_changes.next() => {}
                () = backstop => {}
            }

            // A NetworkManager tobb property-t is egyszerre allit at; egy rovid
            // varakozas osszevonja oket egyetlen olvasasba.
            tokio::time::sleep(Duration::from_millis(150)).await;
            publish(read_state(&connection, &manager).await, &mut last);
        }
    }

    async fn call(
        self: Arc<Self>,
        method: &str,
        params: Value,
        _sink: &StateSink,
    ) -> Result<Value> {
        match method {
            "scan" => tokio::task::spawn_blocking(scan_wifi).await?,
            "setWifiEnabled" => {
                let enabled = required_bool(&params, "enabled")?;
                tokio::task::spawn_blocking(move || {
                    run_nmcli(&["radio", "wifi", if enabled { "on" } else { "off" }], None)?;
                    Ok(json!({ "enabled": enabled }))
                })
                .await?
            }
            "connect" => {
                let ssid = required_string(&params, "ssid")?;
                let secure = params.get("secure").and_then(Value::as_bool).unwrap_or(false);
                let password =
                    params.get("password").and_then(Value::as_str).unwrap_or_default().to_string();
                tokio::task::spawn_blocking(move || {
                    let mut args = Vec::new();
                    if secure {
                        args.push("--ask");
                    }
                    args.extend(["device", "wifi", "connect", ssid.as_str()]);
                    let input = secure.then(|| format!("{password}\n"));
                    run_nmcli(&args, input.as_deref())?;
                    Ok(json!({ "connected": true, "ssid": ssid }))
                })
                .await?
            }
            "disconnect" => {
                let device = required_string(&params, "device")?;
                tokio::task::spawn_blocking(move || {
                    run_nmcli(&["device", "disconnect", &device], None)?;
                    Ok(json!({ "disconnected": true, "device": device }))
                })
                .await?
            }
            "connectEnterprise" => {
                let request = EnterpriseRequest::from_params(&params)?;
                connect_enterprise(request).await
            }
            "connections" => tokio::task::spawn_blocking(list_connections).await?,
            "connectionDetails" => {
                let uuid = required_string(&params, "uuid")?;
                tokio::task::spawn_blocking(move || connection_details(&uuid)).await?
            }
            "activate" | "deactivate" | "forget" => {
                let uuid = required_string(&params, "uuid")?;
                let verb = match method {
                    "activate" => "up",
                    "deactivate" => "down",
                    _ => "delete",
                };
                tokio::task::spawn_blocking(move || {
                    run_nmcli(&["connection", verb, "uuid", &uuid], None)?;
                    Ok(json!({ "uuid": uuid }))
                })
                .await?
            }
            "configure" => {
                let uuid = required_string(&params, "uuid")?;
                let changes = profile_changes(&params)?;
                tokio::task::spawn_blocking(move || configure_connection(&uuid, &changes)).await?
            }
            other => Err(ModuleError::UnknownMethod(other.to_string()).into()),
        }
    }
}

/// Egy 802.1X bejelentkezes ellenorzott parameterei.
#[derive(Debug, Clone, PartialEq, Eq)]
struct EnterpriseRequest {
    ssid: String,
    eap: &'static str,
    /// (kulcs, ertek): `phase2-auth` vagy `phase2-autheap`; None = automatikus.
    phase2: Option<(&'static str, String)>,
    identity: String,
    anonymous_identity: String,
    password: String,
    ca: CaCheck,
    domain: String,
    hidden: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum CaCheck {
    None,
    System,
    File(String),
}

impl EnterpriseRequest {
    fn from_params(params: &Value) -> Result<Self> {
        let text = |name: &str| {
            params.get(name).and_then(Value::as_str).map(str::trim).unwrap_or_default().to_string()
        };
        let invalid =
            |message: &str| -> anyhow::Error { ModuleError::invalid_params(message).into() };

        let ssid = params.get("ssid").and_then(Value::as_str).unwrap_or_default().to_string();
        if ssid.trim().is_empty() {
            return Err(invalid("Enter the network name"));
        }
        let eap = match text("eap").to_lowercase().as_str() {
            "peap" => "peap",
            "ttls" => "ttls",
            other => return Err(invalid(&format!("Unsupported EAP method: {other}"))),
        };
        let phase2 = match (eap, text("phase2").to_lowercase().as_str()) {
            (_, "") | (_, "auto") => None,
            ("peap", method @ ("mschapv2" | "gtc" | "md5")) => {
                Some(("phase2-auth", method.to_string()))
            }
            ("ttls", method @ ("pap" | "chap" | "mschap" | "mschapv2")) => {
                Some(("phase2-auth", method.to_string()))
            }
            ("ttls", method @ ("gtc" | "md5")) => Some(("phase2-autheap", method.to_string())),
            (_, other) => {
                return Err(invalid(&format!("Unsupported phase 2 method for {eap}: {other}")));
            }
        };
        let identity = text("identity");
        if identity.is_empty() {
            return Err(invalid("Enter your identity"));
        }
        let password =
            params.get("password").and_then(Value::as_str).unwrap_or_default().to_string();
        if password.is_empty() {
            return Err(invalid("Enter your password"));
        }
        let ca = match text("caMode").as_str() {
            "" | "none" => CaCheck::None,
            "system" => CaCheck::System,
            "file" => {
                let path = text("caCert");
                let path = match path.strip_prefix("~/") {
                    Some(rest) => format!("{}/{rest}", std::env::var("HOME").unwrap_or_default()),
                    None => path,
                };
                if !path.starts_with('/') || !std::path::Path::new(&path).is_file() {
                    return Err(invalid("The CA certificate file was not found"));
                }
                CaCheck::File(path)
            }
            other => return Err(invalid(&format!("Unknown certificate mode: {other}"))),
        };
        Ok(Self {
            ssid,
            eap,
            phase2,
            identity,
            anonymous_identity: text("anonymousIdentity"),
            password,
            ca,
            domain: text("domain"),
            hidden: params.get("hidden").and_then(Value::as_bool).unwrap_or(false),
        })
    }
}

fn new_uuid() -> Result<String> {
    let uuid = std::fs::read_to_string("/proc/sys/kernel/random/uuid")?;
    Ok(uuid.trim().to_string())
}

/// A `Settings.AddConnection` beallitasai (a{sa{sv}}).
fn enterprise_settings<'a>(
    request: &'a EnterpriseRequest,
    uuid: &'a str,
) -> HashMap<&'static str, HashMap<&'static str, zbus::zvariant::Value<'a>>> {
    use zbus::zvariant::Value as V;

    let mut connection = HashMap::new();
    connection.insert("id", V::from(request.ssid.as_str()));
    connection.insert("uuid", V::from(uuid));
    connection.insert("type", V::from("802-11-wireless"));

    let mut wireless = HashMap::new();
    wireless.insert("ssid", V::from(request.ssid.as_bytes().to_vec()));
    wireless.insert("mode", V::from("infrastructure"));
    if request.hidden {
        wireless.insert("hidden", V::from(true));
    }

    let mut security = HashMap::new();
    security.insert("key-mgmt", V::from("wpa-eap"));

    let mut eap = HashMap::new();
    eap.insert("eap", V::from(vec![request.eap]));
    eap.insert("identity", V::from(request.identity.as_str()));
    eap.insert("password", V::from(request.password.as_str()));
    // 0 = a NetworkManager tarolja (root-olvashato kulcsfajlban): a kovetkezo
    // csatlakozas mar nem kerdez.
    eap.insert("password-flags", V::from(0u32));
    if !request.anonymous_identity.is_empty() {
        eap.insert("anonymous-identity", V::from(request.anonymous_identity.as_str()));
    }
    if let Some((key, method)) = &request.phase2 {
        eap.insert(key, V::from(method.as_str()));
    }
    match &request.ca {
        CaCheck::None => {}
        CaCheck::System => {
            eap.insert("system-ca-certs", V::from(true));
        }
        CaCheck::File(path) => {
            let mut blob = format!("file://{path}").into_bytes();
            blob.push(0);
            eap.insert("ca-cert", V::from(blob));
        }
    }
    if !request.domain.is_empty() && request.ca != CaCheck::None {
        eap.insert("domain-suffix-match", V::from(request.domain.as_str()));
    }

    let mut ipv4 = HashMap::new();
    ipv4.insert("method", V::from("auto"));
    let mut ipv6 = HashMap::new();
    ipv6.insert("method", V::from("auto"));

    HashMap::from([
        ("connection", connection),
        ("802-11-wireless", wireless),
        ("802-11-wireless-security", security),
        ("802-1x", eap),
        ("ipv4", ipv4),
        ("ipv6", ipv6),
    ])
}

/// Uj profil, aktivalas, es csak siker utan a regi, azonos nevu profilok
/// torlese: egy elgepelt jelszo ne vigye el a korabban mukodo beallitast.
async fn connect_enterprise(request: EnterpriseRequest) -> Result<Value> {
    let uuid = new_uuid()?;
    let connection = dbus::system().await?;
    let settings = nm::SettingsProxy::new(&connection).await?;
    settings.add_connection(enterprise_settings(&request, &uuid)).await.map_err(|error| {
        ModuleError::failed(format!("NetworkManager refused the profile: {error}"))
    })?;

    let ssid = request.ssid.clone();
    tokio::task::spawn_blocking(move || {
        let activation = run_nmcli_for(
            &["--wait", "45", "connection", "up", "uuid", &uuid],
            Duration::from_secs(55),
        );
        if let Err(error) = activation {
            let _ = run_nmcli(&["connection", "delete", "uuid", &uuid], None);
            return Err(ModuleError::failed(enterprise_error(&error.to_string())).into());
        }

        if let Ok(output) = run_nmcli(
            &[
                "-t",
                "-e",
                "yes",
                "-f",
                "NAME,UUID,TYPE,DEVICE,AUTOCONNECT,ACTIVE",
                "connection",
                "show",
            ],
            None,
        ) {
            for old in parse_connections(&output)
                .into_iter()
                .filter(|old| old.kind == "wifi" && old.name == ssid && old.uuid != uuid)
            {
                let _ = run_nmcli(&["connection", "delete", "uuid", &old.uuid], None);
            }
        }
        Ok(json!({ "connected": true, "ssid": ssid, "uuid": uuid }))
    })
    .await?
}

fn enterprise_error(output: &str) -> String {
    let lower = output.to_lowercase();
    if lower.contains("secrets were required") || lower.contains("not provided") {
        return "Sign-in failed. Check the identity and password; if they are right, try MSCHAPv2 as phase 2.".into();
    }
    if lower.contains("timeout") || lower.contains("timed out") {
        return "The network did not answer in time. Check the network name and try again.".into();
    }
    connection_error(output)
}

/// Egy mentett NetworkManager profil, ahogy a Settings > Network oldal latja.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
struct SavedConnection {
    name: String,
    uuid: String,
    /// "wifi" | "ethernet" | "vpn" | "other"
    kind: String,
    device: String,
    active: bool,
    autoconnect: bool,
}

fn connection_kind(nm_type: &str) -> &'static str {
    match nm_type {
        "802-11-wireless" | "wifi" => "wifi",
        "802-3-ethernet" | "ethernet" => "ethernet",
        "vpn" | "wireguard" => "vpn",
        _ => "other",
    }
}

fn parse_connections(output: &str) -> Vec<SavedConnection> {
    let mut connections: Vec<SavedConnection> = output
        .lines()
        .filter(|line| !line.is_empty())
        .filter_map(|line| {
            let fields = split_escaped(line);
            if fields.len() < 6 || fields[2] == "loopback" {
                return None;
            }
            Some(SavedConnection {
                name: fields[0].clone(),
                uuid: fields[1].clone(),
                kind: connection_kind(&fields[2]).to_string(),
                device: fields[3].clone(),
                autoconnect: fields[4] == "yes",
                active: fields[5] == "yes",
            })
        })
        .collect();
    connections.sort_by(|left, right| {
        right.active.cmp(&left.active).then_with(|| left.name.cmp(&right.name))
    });
    connections
}

fn list_connections() -> Result<Value> {
    let output = run_nmcli(
        &[
            "-t",
            "-e",
            "yes",
            "-f",
            "NAME,UUID,TYPE,DEVICE,AUTOCONNECT,ACTIVE",
            "connection",
            "show",
        ],
        None,
    )?;
    Ok(json!({ "connections": parse_connections(&output) }))
}

/// `kulcs:ertek` sorok (`nmcli -t -e yes ... connection show uuid X`). A
/// tobbertuku mezok (`IP4.ADDRESS[1]`, `IP4.DNS[2]`) egy listaba gyulnek.
fn parse_fields(output: &str) -> Vec<(String, String)> {
    output
        .lines()
        .filter_map(|line| {
            let mut fields = split_escaped(line).into_iter();
            let key = fields.next()?;
            let value = fields.collect::<Vec<_>>().join(":");
            let key = key.split('[').next().unwrap_or_default().to_string();
            (!key.is_empty()).then_some((key, value))
        })
        .collect()
}

fn field<'a>(fields: &'a [(String, String)], name: &str) -> &'a str {
    fields.iter().find(|(key, _)| key == name).map(|(_, value)| value.as_str()).unwrap_or("")
}

fn field_list(fields: &[(String, String)], name: &str) -> Vec<String> {
    fields
        .iter()
        .filter(|(key, _)| key == name)
        .flat_map(|(_, value)| value.split(',').map(str::trim).map(str::to_string))
        .filter(|value| !value.is_empty() && value != "--")
        .collect()
}

fn details_from_fields(fields: &[(String, String)]) -> Value {
    let present = |value: &str| if value == "--" { String::new() } else { value.to_string() };
    json!({
        "name": field(fields, "connection.id"),
        "uuid": field(fields, "connection.uuid"),
        "kind": connection_kind(field(fields, "connection.type")),
        "autoconnect": field(fields, "connection.autoconnect") == "yes",
        "ipv4Method": field(fields, "ipv4.method"),
        "addresses": field_list(fields, "ipv4.addresses"),
        "gateway": present(field(fields, "ipv4.gateway")),
        "dns": field_list(fields, "ipv4.dns"),
        "ignoreAutoDns": field(fields, "ipv4.ignore-auto-dns") == "yes",
        "device": present(field(fields, "GENERAL.DEVICES")),
        "currentAddresses": field_list(fields, "IP4.ADDRESS"),
        "currentGateway": present(field(fields, "IP4.GATEWAY")),
        "currentDns": field_list(fields, "IP4.DNS"),
    })
}

fn connection_details(uuid: &str) -> Result<Value> {
    let output = run_nmcli(
        &[
            "-t",
            "-e",
            "yes",
            "-f",
            "connection.id,connection.uuid,connection.type,connection.autoconnect,\
             ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,\
             GENERAL.DEVICES,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS",
            "connection",
            "show",
            "uuid",
            uuid,
        ],
        None,
    )?;
    let fields = parse_fields(&output);
    let mut details = details_from_fields(&fields);
    // Hardvercim csak aktiv profilnal van: ilyenkor az eszkoztol kerdezzuk.
    let device = details["device"].as_str().unwrap_or_default().to_string();
    if !device.is_empty()
        && let Ok(output) =
            run_nmcli(&["-t", "-e", "yes", "-f", "GENERAL.HWADDR", "device", "show", &device], None)
    {
        details["hardwareAddress"] = json!(field(&parse_fields(&output), "GENERAL.HWADDR"));
    }
    Ok(details)
}

/// A `configure` hivas ellenorzott valtozasai, `nmcli connection modify`
/// argumentumparkent.
fn profile_changes(params: &Value) -> Result<Vec<(&'static str, String)>> {
    let mut changes = Vec::new();
    if let Some(enabled) = params.get("autoconnect").and_then(Value::as_bool) {
        changes.push(("connection.autoconnect", if enabled { "yes" } else { "no" }.to_string()));
    }

    let text = |name: &str| params.get(name).and_then(Value::as_str).map(str::trim);
    let dns = text("dns").map(|value| {
        value.split([',', ' ']).filter(|part| !part.is_empty()).collect::<Vec<_>>().join(",")
    });
    for server in dns.iter().flat_map(|value| value.split(',')).filter(|part| !part.is_empty()) {
        if server.parse::<std::net::IpAddr>().is_err() {
            return Err(ModuleError::invalid_params(format!("Invalid DNS server: {server}")).into());
        }
    }

    match text("ipv4Method") {
        None => {}
        Some("auto") => {
            changes.push(("ipv4.method", "auto".into()));
            changes.push(("ipv4.addresses", String::new()));
            changes.push(("ipv4.gateway", String::new()));
        }
        Some("manual") => {
            let address = text("address").unwrap_or_default();
            if !valid_cidr(address) {
                return Err(ModuleError::invalid_params(
                    "Enter the address with its prefix, for example 192.168.1.20/24",
                )
                .into());
            }
            let gateway = text("gateway").unwrap_or_default();
            if !gateway.is_empty() && gateway.parse::<std::net::Ipv4Addr>().is_err() {
                return Err(ModuleError::invalid_params("Invalid gateway address").into());
            }
            changes.push(("ipv4.method", "manual".into()));
            changes.push(("ipv4.addresses", address.to_string()));
            changes.push(("ipv4.gateway", gateway.to_string()));
        }
        Some(other) => {
            return Err(ModuleError::invalid_params(format!("Unknown IPv4 method: {other}")).into());
        }
    }

    if let Some(dns) = dns {
        // Sajat DNS mellett a DHCP-tol kapott szervereket figyelmen kivul
        // hagyjuk, kulonben a ketto keveredne.
        changes.push(("ipv4.ignore-auto-dns", if dns.is_empty() { "no" } else { "yes" }.into()));
        changes.push(("ipv4.dns", dns));
    }

    if changes.is_empty() {
        return Err(ModuleError::invalid_params("Nothing to change").into());
    }
    Ok(changes)
}

fn valid_cidr(value: &str) -> bool {
    let Some((address, prefix)) = value.split_once('/') else {
        return false;
    };
    address.parse::<std::net::Ipv4Addr>().is_ok()
        && prefix.parse::<u8>().is_ok_and(|prefix| (1..=32).contains(&prefix))
}

fn configure_connection(uuid: &str, changes: &[(&'static str, String)]) -> Result<Value> {
    let mut args = vec!["connection", "modify", "uuid", uuid];
    for (key, value) in changes {
        args.push(key);
        args.push(value.as_str());
    }
    run_nmcli(&args, None)?;

    // Aktiv profilnal a cim es a DNS csak ujraalkalmazva el. A `device
    // reapply` nem bontja a kapcsolatot; ha nem megy, ujraaktivalunk.
    let touches_ip = changes.iter().any(|(key, _)| key.starts_with("ipv4."));
    let mut reapplied = false;
    if touches_ip {
        let device = run_nmcli(
            &["-t", "-e", "yes", "-f", "GENERAL.DEVICES", "connection", "show", "uuid", uuid],
            None,
        )
        .map(|output| field(&parse_fields(&output), "GENERAL.DEVICES").to_string())
        .unwrap_or_default();
        if !device.is_empty() && device != "--" {
            if run_nmcli(&["device", "reapply", &device], None).is_err() {
                run_nmcli(&["connection", "up", "uuid", uuid], None)?;
            }
            reapplied = true;
        }
    }
    Ok(json!({ "uuid": uuid, "reapplied": reapplied }))
}

fn required_string(params: &Value, name: &str) -> Result<String> {
    params
        .get(name)
        .and_then(Value::as_str)
        .filter(|value| !value.is_empty())
        .map(str::to_string)
        .ok_or_else(|| ModuleError::invalid_params(format!("a(z) {name} kotelezo szoveg")).into())
}

fn required_bool(params: &Value, name: &str) -> Result<bool> {
    params.get(name).and_then(Value::as_bool).ok_or_else(|| {
        ModuleError::invalid_params(format!("a(z) {name} kotelezo logikai ertek")).into()
    })
}

fn scan_wifi() -> Result<Value> {
    // Wi-Fi kartya nelkul (pl. asztali gep Etherneten) a panel elrejti a
    // Wi-Fi reszt; a radio ilyenkor is "enabled"-et jelez.
    let available = run_nmcli(&["-t", "-f", "TYPE", "device"], None)
        .map(|output| has_wifi_device(&output))
        .unwrap_or(true);
    let radio = run_nmcli(&["-t", "-f", "WIFI", "general"], None)?;
    let enabled = radio.trim() == "enabled";
    let networks = if enabled && available {
        let output = run_nmcli(
            &[
                "-t",
                "-e",
                "yes",
                "-f",
                "IN-USE,SSID,SIGNAL,SECURITY,DEVICE",
                "device",
                "wifi",
                "list",
                "--rescan",
                "yes",
            ],
            None,
        )?;
        parse_wifi_networks(&output)
    } else {
        Vec::new()
    };
    Ok(json!({ "wifiAvailable": available, "wifiEnabled": enabled, "networks": networks }))
}

fn has_wifi_device(output: &str) -> bool {
    output.lines().any(|line| line.trim() == "wifi")
}

fn run_nmcli(args: &[&str], input: Option<&str>) -> Result<String> {
    let output = match input {
        Some(input) => proc::run_with_input("nmcli", args, input.as_bytes(), proc::LONG)?,
        None => proc::run("nmcli", args, proc::LONG)?,
    };
    nmcli_result(output)
}

/// Mint a `run_nmcli`, sajat idokorlattal (a 802.1X hitelesites lassu).
fn run_nmcli_for(args: &[&str], timeout: Duration) -> Result<String> {
    nmcli_result(proc::run("nmcli", args, timeout)?)
}

fn nmcli_result(output: std::process::Output) -> Result<String> {
    let stdout = String::from_utf8_lossy(&output.stdout).to_string();
    if output.status.success() {
        return Ok(stdout);
    }

    let stderr = String::from_utf8_lossy(&output.stderr);
    let detail = if stderr.trim().is_empty() { stdout.trim() } else { stderr.trim() };
    Err(ModuleError::failed(connection_error(detail)).into())
}

fn connection_error(output: &str) -> String {
    let lower = output.to_lowercase();
    if lower.contains("secrets were required") || lower.contains("not provided") {
        return "A password is required or the password is incorrect".into();
    }
    if lower.contains("no network with ssid") {
        return "This network is no longer available".into();
    }
    if lower.contains("activation failed") {
        return "Could not connect to this network".into();
    }
    output
        .lines()
        .next_back()
        .filter(|line| !line.is_empty())
        .unwrap_or("Network operation failed")
        .into()
}

fn split_escaped(line: &str) -> Vec<String> {
    let mut fields = vec![String::new()];
    let mut escaped = false;
    for character in line.chars() {
        if escaped {
            fields.last_mut().unwrap().push(character);
            escaped = false;
        } else if character == '\\' {
            escaped = true;
        } else if character == ':' {
            fields.push(String::new());
        } else {
            fields.last_mut().unwrap().push(character);
        }
    }
    if escaped {
        fields.last_mut().unwrap().push('\\');
    }
    fields
}

fn parse_wifi_networks(output: &str) -> Vec<WifiNetwork> {
    let mut networks: Vec<WifiNetwork> = Vec::new();
    for line in output.lines().filter(|line| !line.is_empty()) {
        let fields = split_escaped(line);
        if fields.len() < 5 || fields[1].is_empty() {
            continue;
        }
        let security = fields[3].clone();
        let candidate = WifiNetwork {
            active: fields[0] == "*" || fields[0] == "yes",
            ssid: fields[1].clone(),
            signal: fields[2].parse().unwrap_or(0),
            secure: !security.is_empty() && security != "--",
            enterprise: security.contains("802.1X") || security.contains("EAP"),
            security,
            device: fields[4].clone(),
        };

        match networks.iter_mut().find(|network| network.ssid == candidate.ssid) {
            Some(current) if candidate.active || candidate.signal > current.signal => {
                *current = candidate;
            }
            None => networks.push(candidate),
            _ => {}
        }
    }
    networks
        .sort_by(|left, right| right.active.cmp(&left.active).then(right.signal.cmp(&left.signal)));
    networks
}

async fn read_state(
    connection: &zbus::Connection,
    manager: &nm::NetworkManagerProxy<'_>,
) -> NetworkState {
    let mut state = NetworkState { connection_type: "offline".into(), ..Default::default() };
    let links = nm::active_links(connection, manager).await;

    let mut best: Option<&nm::ActiveLink> = None;

    for link in &links {
        // A VPN kulon sav: nem versenyez a fizikai kapcsolattal.
        if link.is_tunnel() {
            if !state.vpn_active {
                state.vpn_active = true;
                state.vpn_name = link.id.clone();
            }
            continue;
        }

        let Some(kind) = link.physical_kind() else {
            continue;
        };
        if link.device.is_none() {
            continue;
        }

        // Vezetekes kapcsolat elonyt elvez a vezetek nelkulivel szemben.
        let better = best.is_none_or(|current| {
            kind == "ethernet" && current.physical_kind() != Some("ethernet")
        });
        if better {
            best = Some(link);
        }
    }

    if let Some(link) = best {
        state.connected = true;
        state.connection_type = link.physical_kind().unwrap_or("offline").to_string();
        state.connection_name = link.id.clone();
        if let Some(device_path) = &link.device {
            let (interface, ip) = nm::device_details(connection, device_path).await;
            state.device = interface;
            state.lan_ip = ip;
        }
    }

    state
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_wifi_hardware_from_device_types() {
        assert!(has_wifi_device("ethernet\nwifi\nloopback\n"));
        assert!(!has_wifi_device("ethernet\nloopback\n"));
        assert!(!has_wifi_device("wifi-p2p\n"));
    }

    #[test]
    fn parses_escaped_fields_and_keeps_the_strongest_access_point() {
        let networks = parse_wifi_networks(
            "no:Cafe\\: guest:38:WPA2:wlan0\n*:Cafe\\: guest:72:WPA2:wlan0\nno:Open:91:--:wlan0\n",
        );

        assert_eq!(networks.len(), 2);
        assert_eq!(networks[0].ssid, "Cafe: guest");
        assert!(networks[0].active);
        assert_eq!(networks[0].signal, 72);
        assert!(networks[0].secure);
        assert_eq!(networks[1].ssid, "Open");
        assert!(!networks[1].secure);
    }

    #[test]
    fn lists_saved_profiles_without_loopback_and_active_first() {
        let connections = parse_connections(
            "Home\\: 5G:aaa:802-11-wireless::yes:no\n\
             lo:bbb:loopback:lo:yes:yes\n\
             Wired connection 1:ccc:802-3-ethernet:eno1:yes:yes\n\
             Office:ddd:wireguard::no:no\n",
        );

        assert_eq!(connections.len(), 3);
        assert_eq!(connections[0].name, "Wired connection 1");
        assert!(connections[0].active);
        assert_eq!(connections[0].kind, "ethernet");
        assert_eq!(connections[1].name, "Home: 5G");
        assert_eq!(connections[1].kind, "wifi");
        assert_eq!(connections[2].kind, "vpn");
        assert!(!connections[2].autoconnect);
    }

    #[test]
    fn reads_profile_and_runtime_ipv4_fields() {
        let fields = parse_fields(
            "connection.id:Wired connection 1\n\
             connection.type:802-3-ethernet\n\
             connection.autoconnect:yes\n\
             ipv4.method:manual\n\
             ipv4.addresses:192.168.1.20/24\n\
             ipv4.gateway:192.168.1.1\n\
             ipv4.dns:1.1.1.1,9.9.9.9\n\
             GENERAL.DEVICES:eno1\n\
             IP4.ADDRESS[1]:192.168.1.20/24\n\
             IP4.DNS[1]:1.1.1.1\n\
             IP4.DNS[2]:9.9.9.9\n",
        );
        let details = details_from_fields(&fields);

        assert_eq!(details["kind"], "ethernet");
        assert_eq!(details["ipv4Method"], "manual");
        assert_eq!(details["addresses"], json!(["192.168.1.20/24"]));
        assert_eq!(details["dns"], json!(["1.1.1.1", "9.9.9.9"]));
        assert_eq!(details["currentDns"], json!(["1.1.1.1", "9.9.9.9"]));
        assert_eq!(details["device"], "eno1");
        assert_eq!(details["currentGateway"], "");
    }

    #[test]
    fn validates_profile_changes_before_touching_networkmanager() {
        let manual = profile_changes(&json!({
            "ipv4Method": "manual",
            "address": "192.168.1.20/24",
            "gateway": "192.168.1.1",
            "dns": "1.1.1.1 9.9.9.9"
        }))
        .unwrap();
        assert!(manual.contains(&("ipv4.addresses", "192.168.1.20/24".into())));
        assert!(manual.contains(&("ipv4.dns", "1.1.1.1,9.9.9.9".into())));
        assert!(manual.contains(&("ipv4.ignore-auto-dns", "yes".into())));

        let automatic = profile_changes(&json!({ "ipv4Method": "auto", "dns": "" })).unwrap();
        assert!(automatic.contains(&("ipv4.addresses", String::new())));
        assert!(automatic.contains(&("ipv4.ignore-auto-dns", "no".into())));

        assert!(
            profile_changes(&json!({ "ipv4Method": "manual", "address": "10.0.0.1" })).is_err()
        );
        assert!(profile_changes(&json!({ "dns": "not-an-ip" })).is_err());
        assert!(profile_changes(&json!({})).is_err());
        assert_eq!(
            profile_changes(&json!({ "autoconnect": false })).unwrap(),
            vec![("connection.autoconnect", "no".to_string())]
        );
    }

    #[test]
    fn validates_enterprise_requests() {
        let request = EnterpriseRequest::from_params(&json!({
            "ssid": "eduroam",
            "eap": "PEAP",
            "phase2": "",
            "identity": "user@example.edu",
            "password": "secret",
            "caMode": "none"
        }))
        .unwrap();
        assert_eq!(request.eap, "peap");
        assert_eq!(request.phase2, None);
        assert_eq!(request.ca, CaCheck::None);

        let ttls = EnterpriseRequest::from_params(&json!({
            "ssid": "eduroam", "eap": "ttls", "phase2": "gtc",
            "identity": "u", "password": "p", "caMode": "system", "domain": "example.edu"
        }))
        .unwrap();
        assert_eq!(ttls.phase2, Some(("phase2-autheap", "gtc".to_string())));

        let missing_password =
            json!({ "ssid": "eduroam", "eap": "peap", "identity": "u", "password": "" });
        assert!(EnterpriseRequest::from_params(&missing_password).is_err());
        let wrong_phase2 = json!({ "ssid": "x", "eap": "peap", "phase2": "pap", "identity": "u", "password": "p" });
        assert!(EnterpriseRequest::from_params(&wrong_phase2).is_err());
        let missing_file = json!({
            "ssid": "x", "eap": "peap", "identity": "u", "password": "p",
            "caMode": "file", "caCert": "/nonexistent/ca.pem"
        });
        assert!(EnterpriseRequest::from_params(&missing_file).is_err());
    }

    #[test]
    fn builds_enterprise_profile_without_unvalidated_domain() {
        let request = EnterpriseRequest::from_params(&json!({
            "ssid": "eduroam", "eap": "peap", "phase2": "mschapv2",
            "identity": "u", "anonymousIdentity": "anonymous@example.edu",
            "password": "p", "caMode": "none", "domain": "example.edu"
        }))
        .unwrap();
        let settings = enterprise_settings(&request, "uuid-1");
        let eap = &settings["802-1x"];
        assert_eq!(eap["phase2-auth"], zbus::zvariant::Value::from("mschapv2"));
        assert_eq!(eap["anonymous-identity"], zbus::zvariant::Value::from("anonymous@example.edu"));
        assert!(!eap.contains_key("domain-suffix-match"));
        assert!(!eap.contains_key("ca-cert"));
        assert_eq!(
            settings["802-11-wireless-security"]["key-mgmt"],
            zbus::zvariant::Value::from("wpa-eap")
        );
    }

    #[test]
    fn maps_common_connection_errors_to_actionable_messages() {
        assert_eq!(
            connection_error("Error: Secrets were required, but not provided"),
            "A password is required or the password is incorrect"
        );
        assert_eq!(connection_error("first line\nlast line"), "last line");
    }
}
