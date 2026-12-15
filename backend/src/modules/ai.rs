//! AI-elofizetesek hasznalati limitjei az AI panelhez.
//!
//! Ez valtja ki a `scripts/ai-usage-*` Python scripteket, amiket a QML minden
//! panelnyitaskor ujra elinditott. A beepitett szolgaltatok (Claude Code, Codex,
//! Antigravity, GitHub Copilot) itt kerdezodnek le; a felhasznalo ezen felul
//! sajat parancsot is felvehet, ami ugyanazt a JSON-t irja a stdout-ra:
//!
//! ```json
//! {"plan": "Pro", "status": "", "limits": [
//!     {"label": "Weekly", "remaining": 0.42, "resetsAt": "2026-12-20T10:00:00Z"}]}
//! ```
//!
//! A `remaining` vagy `used` 0-1 tort vagy szazalek lehet. Hogy melyik
//! szolgaltato latszik, azt a daemon a sajat fajljaban tartja
//! (`$XDG_CONFIG_HOME/vellum-shell/ai-providers.json`); a QML csak megjelenit.
//!
//! A kulso CLI-k (`agy`, `codex app-server`, sajat parancs) a daemon
//! szolgaltatasa alatt kulon systemd scope-ba kerulnek: az `agy usage` egymaga
//! tobb szaz MB-ot foglal, ami a daemon 128 MB-os keretebe nem ferne bele.

use crate::module::{MethodDescription, Module, ModuleDescription, ModuleError, StateSink};
use crate::modules::calendar::{format_rfc3339_utc, parse_rfc3339_ms, write_private};
use crate::proc;
use crate::theme::paths;
use anyhow::Result;
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::HashMap;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::Mutex;

/// Ennyi ideig friss egy eredmeny: a panel ujranyitasa nem kerdez ujra.
const FRESH_FOR: Duration = Duration::from_secs(60);
/// Amig a panel vagy a beallitasoldal nyitva van, ilyen surun frissul.
const AUTO_REFRESH: Duration = Duration::from_secs(5 * 60);
const HTTP_TIMEOUT: Duration = Duration::from_secs(10);
/// Az `agy usage` hidegindulasa is par masodperc; a sajat parancsoknak is
/// adunk eleg idot egy halozati lekeresre.
const COMMAND_TIMEOUT: Duration = Duration::from_secs(25);
const CODEX_TIMEOUT: Duration = Duration::from_secs(10);

const CLAUDE_USAGE: &str = "https://api.anthropic.com/api/oauth/usage";
const COPILOT_USER: &str = "https://api.github.com/copilot_internal/user";

struct Builtin {
    id: &'static str,
    name: &'static str,
    requirement: &'static str,
}

/// A beepitett szolgaltatok, a panel sorrendjeben.
const BUILTINS: &[Builtin] = &[
    Builtin {
        id: "claude",
        name: "Claude Code",
        requirement: "Reads the Claude Code sign-in. Run `claude auth login` once.",
    },
    Builtin {
        id: "codex",
        name: "Codex",
        requirement: "Asks the Codex app server. Needs the `codex` CLI and `codex login`.",
    },
    Builtin {
        id: "antigravity",
        name: "Antigravity",
        requirement: "Reads `agy usage`. Needs the Antigravity CLI and `agy login`.",
    },
    Builtin {
        id: "copilot",
        name: "GitHub Copilot",
        requirement: "Uses the GitHub CLI sign-in. Run `gh auth login` once.",
    },
];

/// Beallitas nelkul ugyanaz latszik, mint a testreszabas elott.
const DEFAULT_ENABLED: &[&str] = &["claude", "codex"];

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
struct Config {
    /// A bekapcsolt beepitett szolgaltatok. `None`: meg sosem allitottak at.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    providers: Option<Vec<String>>,
    #[serde(default)]
    custom: Vec<CustomProvider>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
struct CustomProvider {
    id: String,
    name: String,
    command: String,
    #[serde(default = "enabled_by_default")]
    enabled: bool,
}

fn enabled_by_default() -> bool {
    true
}

impl Config {
    fn builtin_enabled(&self, id: &str) -> bool {
        match &self.providers {
            Some(list) => list.iter().any(|entry| entry == id),
            None => DEFAULT_ENABLED.contains(&id),
        }
    }

    fn set_builtin(&mut self, id: &str, enabled: bool) {
        let mut list: Vec<String> = BUILTINS
            .iter()
            .filter(|builtin| builtin.id != id && self.builtin_enabled(builtin.id))
            .map(|builtin| builtin.id.to_string())
            .collect();
        if enabled {
            list.push(id.to_string());
        }
        self.providers = Some(list);
    }

    /// A panelen latszo szolgaltatok: a beepitettek a katalogus sorrendjeben,
    /// utana a sajatok a felveteluk sorrendjeben.
    fn enabled_sources(&self) -> Vec<(String, Source)> {
        let builtins = BUILTINS
            .iter()
            .filter(|builtin| self.builtin_enabled(builtin.id))
            .filter_map(|builtin| Source::builtin(builtin.id).map(|s| (builtin.id.to_string(), s)));
        let custom = self
            .custom
            .iter()
            .filter(|entry| entry.enabled)
            .map(|entry| (entry.id.clone(), Source::Custom(entry.command.clone())));
        builtins.chain(custom).collect()
    }

    fn name_of(&self, id: &str) -> String {
        BUILTINS
            .iter()
            .find(|builtin| builtin.id == id)
            .map(|builtin| builtin.name.to_string())
            .or_else(|| self.custom.iter().find(|entry| entry.id == id).map(|e| e.name.clone()))
            .unwrap_or_else(|| id.to_string())
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Source {
    Claude,
    Codex,
    Antigravity,
    Copilot,
    Custom(String),
}

impl Source {
    fn builtin(id: &str) -> Option<Self> {
        match id {
            "claude" => Some(Self::Claude),
            "codex" => Some(Self::Codex),
            "antigravity" => Some(Self::Antigravity),
            "copilot" => Some(Self::Copilot),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Usage {
    pub plan: String,
    pub status: String,
    pub limits: Vec<Limit>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Limit {
    pub label: String,
    pub used: f64,
    pub remaining: f64,
    /// ISO 8601; ures, ha a szolgaltato nem mondja meg.
    pub resets_at: String,
}

impl Limit {
    fn from_remaining(label: impl Into<String>, remaining: f64, resets_at: String) -> Self {
        let remaining = remaining.clamp(0.0, 1.0);
        Self { label: label.into(), used: 1.0 - remaining, remaining, resets_at }
    }
}

#[derive(Default)]
struct Entry {
    usage: Option<Usage>,
    fetched: Option<Instant>,
    loading: bool,
}

#[derive(Default)]
struct Inner {
    config: Config,
    entries: HashMap<String, Entry>,
}

pub struct Ai {
    client: reqwest::Client,
    inner: Mutex<Inner>,
}

impl Default for Ai {
    fn default() -> Self {
        Self::new()
    }
}

impl Ai {
    pub fn new() -> Self {
        Self {
            client: reqwest::Client::builder()
                .timeout(HTTP_TIMEOUT)
                .user_agent("vellum-shell")
                .build()
                .unwrap_or_default(),
            inner: Mutex::new(Inner { config: load_config(), entries: HashMap::new() }),
        }
    }
}

#[async_trait]
impl Module for Ai {
    fn name(&self) -> &'static str {
        "ai"
    }

    fn describe(&self) -> ModuleDescription {
        ModuleDescription {
            topic: "ai",
            summary: "AI-elofizetesek hasznalati limitjei (beepitett es sajat szolgaltatok).",
            streams: true,
            methods: vec![
                MethodDescription::new(
                    "refresh",
                    "Minden latszo szolgaltato azonnali lekerdezese.",
                ),
                MethodDescription::new("setEnabled", "Egy szolgaltato megjelenitese a panelen.")
                    .param("id", "string", true, "Beepitett vagy sajat szolgaltato azonositoja.")
                    .param("enabled", "bool", true, "Latszodjon-e."),
                MethodDescription::new(
                    "addCustom",
                    "Sajat szolgaltato felvetele; a valasz `id` mezoje az uj azonosito.",
                )
                .param("name", "string", true, "A panelen latszo nev.")
                .param(
                    "command",
                    "string",
                    true,
                    "Shell-parancs, ami a hasznalati JSON-t irja.",
                ),
                MethodDescription::new(
                    "updateCustom",
                    "Sajat szolgaltato nevenek vagy parancsanak cserelese.",
                )
                .param("id", "string", true, "A sajat szolgaltato azonositoja.")
                .param("name", "string", true, "Az uj nev.")
                .param("command", "string", true, "Az uj parancs."),
                MethodDescription::new("removeCustom", "Sajat szolgaltato torlese.").param(
                    "id",
                    "string",
                    true,
                    "A sajat szolgaltato azonositoja.",
                ),
            ],
        }
    }

    async fn run(self: Arc<Self>, sink: StateSink) -> Result<()> {
        // Egy kezi fajlszerkesztes a kovetkezo panelnyitaskor latszik.
        self.inner.lock().await.config = load_config();
        self.publish(&sink).await;
        loop {
            Arc::clone(&self).refresh(&sink, false).await;
            tokio::time::sleep(AUTO_REFRESH).await;
        }
    }

    async fn call(self: Arc<Self>, method: &str, params: Value, sink: &StateSink) -> Result<Value> {
        match method {
            "refresh" => {
                Arc::clone(&self).refresh(sink, true).await;
                Ok(Value::Null)
            }
            "setEnabled" => {
                let id = string_param(&params, "id")?;
                let enabled = params
                    .get("enabled")
                    .and_then(Value::as_bool)
                    .ok_or_else(|| ModuleError::invalid_params("'enabled' must be a bool"))?;
                {
                    let mut inner = self.inner.lock().await;
                    let mut config = inner.config.clone();
                    if Source::builtin(&id).is_some() {
                        config.set_builtin(&id, enabled);
                    } else if let Some(entry) = config.custom.iter_mut().find(|e| e.id == id) {
                        entry.enabled = enabled;
                    } else {
                        return Err(ModuleError::not_found(format!("no AI provider '{id}'")).into());
                    }
                    save_config(&config)?;
                    inner.config = config;
                }
                self.publish(sink).await;
                Arc::clone(&self).refresh(sink, false).await;
                Ok(Value::Null)
            }
            "addCustom" => {
                let name = string_param(&params, "name")?;
                let command = string_param(&params, "command")?;
                let id = {
                    let mut inner = self.inner.lock().await;
                    let mut config = inner.config.clone();
                    let id = new_custom_id(&config);
                    config.custom.push(CustomProvider {
                        id: id.clone(),
                        name,
                        command,
                        enabled: true,
                    });
                    save_config(&config)?;
                    inner.config = config;
                    id
                };
                self.publish(sink).await;
                Arc::clone(&self).refresh(sink, false).await;
                Ok(json!({ "id": id }))
            }
            "updateCustom" => {
                let id = string_param(&params, "id")?;
                let name = string_param(&params, "name")?;
                let command = string_param(&params, "command")?;
                {
                    let mut inner = self.inner.lock().await;
                    let mut config = inner.config.clone();
                    let entry =
                        config.custom.iter_mut().find(|entry| entry.id == id).ok_or_else(|| {
                            ModuleError::not_found(format!("no custom provider '{id}'"))
                        })?;
                    let changed = entry.command != command;
                    entry.name = name;
                    entry.command = command;
                    save_config(&config)?;
                    inner.config = config;
                    // Uj parancs: a regi kimenete mar nem ervenyes.
                    if changed {
                        inner.entries.remove(&id);
                    }
                }
                self.publish(sink).await;
                Arc::clone(&self).refresh(sink, false).await;
                Ok(Value::Null)
            }
            "removeCustom" => {
                let id = string_param(&params, "id")?;
                {
                    let mut inner = self.inner.lock().await;
                    let mut config = inner.config.clone();
                    let before = config.custom.len();
                    config.custom.retain(|entry| entry.id != id);
                    if config.custom.len() == before {
                        return Err(
                            ModuleError::not_found(format!("no custom provider '{id}'")).into()
                        );
                    }
                    save_config(&config)?;
                    inner.config = config;
                    inner.entries.remove(&id);
                }
                self.publish(sink).await;
                Ok(Value::Null)
            }
            other => Err(ModuleError::UnknownMethod(other.to_string()).into()),
        }
    }
}

impl Ai {
    async fn publish(&self, sink: &StateSink) {
        let inner = self.inner.lock().await;
        sink.push(build_state(&inner));
    }

    /// Lekerdezi a latszo szolgaltatokat, mindegyiket kulon taskban, hogy egy
    /// lassu CLI ne tartsa vissza a tobbit. `force` nelkul a friss eredmenyt
    /// nem kerdezi ujra.
    async fn refresh(self: Arc<Self>, sink: &StateSink, force: bool) {
        let targets: Vec<(String, Source)> = {
            let mut inner = self.inner.lock().await;
            let sources = inner.config.enabled_sources();
            sources
                .into_iter()
                .filter(|(id, _)| {
                    let entry = inner.entries.entry(id.clone()).or_default();
                    if entry.loading {
                        return false;
                    }
                    let stale = entry.fetched.is_none_or(|at| at.elapsed() >= FRESH_FOR);
                    if force || stale {
                        entry.loading = true;
                        true
                    } else {
                        false
                    }
                })
                .collect()
        };
        if targets.is_empty() {
            return;
        }
        self.publish(sink).await;

        for (id, source) in targets {
            let module = Arc::clone(&self);
            let sink = sink.clone();
            tokio::spawn(async move {
                let result = module.fetch(&source).await;
                {
                    let mut inner = module.inner.lock().await;
                    let entry = inner.entries.entry(id).or_default();
                    entry.loading = false;
                    entry.fetched = Some(Instant::now());
                    entry.usage = Some(match result {
                        Ok(usage) => usage,
                        // Hibanal a korabbi limitek maradnak: jobb egy kicsit
                        // regi szam, mint egy ures panel.
                        Err(status) => {
                            let mut usage = entry.usage.take().unwrap_or_default();
                            usage.status = status;
                            usage
                        }
                    });
                }
                module.publish(&sink).await;
            });
        }
    }

    /// Egy szolgaltato lekerdezese. A hiba itt mar a felhasznalonak szolo
    /// rovid allapotszoveg.
    async fn fetch(&self, source: &Source) -> Result<Usage, String> {
        match source {
            Source::Claude => self.claude().await,
            Source::Copilot => self.copilot().await,
            Source::Codex => blocking(codex).await,
            Source::Antigravity => blocking(antigravity).await,
            Source::Custom(command) => {
                let command = command.clone();
                blocking(move || custom(&command)).await
            }
        }
    }

    async fn claude(&self) -> Result<Usage, String> {
        let login = claude_login()?;
        if login.expires_at > 0 && login.expires_at <= now_ms() {
            return Err("Claude sign-in expired".into());
        }
        let response = self
            .client
            .get(CLAUDE_USAGE)
            .bearer_auth(&login.token)
            .header("anthropic-beta", "oauth-2025-04-20")
            .header("Accept", "application/json")
            .send()
            .await
            .map_err(|_| "Claude limits unavailable".to_string())?;
        if !response.status().is_success() {
            return Err(format!("Usage endpoint returned HTTP {}", response.status().as_u16()));
        }
        let payload: Value =
            response.json().await.map_err(|_| "Claude limits unavailable".to_string())?;
        Ok(claude_usage(&payload, login.plan))
    }

    async fn copilot(&self) -> Result<Usage, String> {
        let token = blocking(github_token).await?;
        let response = self
            .client
            .get(COPILOT_USER)
            .header("Authorization", format!("token {token}"))
            .header("Accept", "application/json")
            .send()
            .await
            .map_err(|_| "Copilot quota unavailable".to_string())?;
        match response.status().as_u16() {
            200..=299 => {}
            401 => return Err("Run `gh auth login`".into()),
            404 => return Err("No Copilot plan on this GitHub account".into()),
            code => return Err(format!("GitHub returned HTTP {code}")),
        }
        let payload: Value =
            response.json().await.map_err(|_| "Copilot quota unavailable".to_string())?;
        Ok(copilot_usage(&payload))
    }
}

fn build_state(inner: &Inner) -> Value {
    let now = now_ms() / 1000;
    let config = &inner.config;
    let status_of = |id: &str| {
        inner
            .entries
            .get(id)
            .and_then(|e| e.usage.as_ref())
            .map(|u| u.status.clone())
            .unwrap_or_default()
    };
    let builtins: Vec<Value> = BUILTINS
        .iter()
        .map(|builtin| {
            json!({
                "id": builtin.id,
                "name": builtin.name,
                "requirement": builtin.requirement,
                "enabled": config.builtin_enabled(builtin.id),
                "status": status_of(builtin.id),
            })
        })
        .collect();
    let custom: Vec<Value> = config
        .custom
        .iter()
        .map(|entry| {
            json!({
                "id": entry.id,
                "name": entry.name,
                "command": entry.command,
                "enabled": entry.enabled,
                "status": status_of(&entry.id),
            })
        })
        .collect();
    let mut refreshing = false;
    let shown: Vec<Value> = config
        .enabled_sources()
        .iter()
        .map(|(id, _)| {
            let entry = inner.entries.get(id);
            let loading = entry.is_some_and(|e| e.loading);
            refreshing |= loading;
            let usage = entry.and_then(|e| e.usage.clone()).unwrap_or_default();
            let status = if usage.limits.is_empty() && usage.status.is_empty() {
                if loading || entry.is_none_or(|e| e.fetched.is_none()) {
                    "Checking usage…".to_string()
                } else {
                    "No limit data returned".to_string()
                }
            } else {
                usage.status
            };
            json!({
                "id": id,
                "name": config.name_of(id),
                "plan": usage.plan,
                "status": status,
                "limits": usage.limits.iter().take(SHOWN_LIMITS).map(|limit| limit_view(limit, now)).collect::<Vec<_>>(),
                "loading": loading,
            })
        })
        .collect();
    json!({ "refreshing": refreshing, "builtins": builtins, "custom": custom, "shown": shown })
}

/// Egy limit a panelnek, megjelenitesre keszen: egesz szazalek (a felirat es a
/// csik ugyanabbol dolgozik), alacsony-e, es a visszaallas helyi ideje.
fn limit_view(limit: &Limit, now: i64) -> Value {
    let percent = (limit.remaining.clamp(0.0, 1.0) * 100.0).round() as i64;
    json!({
        "label": limit.label,
        "remainingPercent": percent,
        "low": percent <= LOW_PERCENT,
        "resets": reset_label(&limit.resets_at, now),
        "resetsAt": limit.resets_at,
    })
}

/// A panel szolgaltatonkent ennyi limitet mutat (a legfontosabbak elol).
const SHOWN_LIMITS: usize = 2;

/// Ennyi szazalek alatt a limit figyelmezteto szint kap.
const LOW_PERCENT: i64 = 15;

const WEEKDAYS: [&str; 7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS: [&str; 12] =
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

#[derive(Debug, Clone, Copy, PartialEq)]
struct LocalTime {
    year: i32,
    yday: i32,
    wday: usize,
    month: usize,
    mday: i32,
    hour: i32,
    minute: i32,
}

fn local_time(epoch: i64) -> Option<LocalTime> {
    let time = epoch as libc::time_t;
    // SAFETY: a `tm` sima C struct, a nullazott ertek ervenyes; a
    // `localtime_r` csak a kapott bufferbe ir, megosztott allapothoz nem nyul.
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    if unsafe { libc::localtime_r(&time, &mut tm) }.is_null() {
        return None;
    }
    Some(LocalTime {
        year: tm.tm_year,
        yday: tm.tm_yday,
        wday: tm.tm_wday.clamp(0, 6) as usize,
        month: tm.tm_mon.clamp(0, 11) as usize,
        mday: tm.tm_mday,
        hour: tm.tm_hour,
        minute: tm.tm_min,
    })
}

/// "22:50" ma, "Fri 11:13" a kovetkezo hat napban, kulonben "Jan 1".
fn reset_label(resets_at: &str, now: i64) -> String {
    let Some(at) = parse_rfc3339_ms(resets_at.trim()).map(|ms| ms / 1000) else {
        return String::new();
    };
    match (local_time(at), local_time(now)) {
        (Some(at_local), Some(now_local)) => format_reset(at_local, now_local, at - now),
        _ => String::new(),
    }
}

fn format_reset(at: LocalTime, now: LocalTime, seconds_left: i64) -> String {
    let clock = format!("{:02}:{:02}", at.hour, at.minute);
    if at.year == now.year && at.yday == now.yday {
        clock
    } else if (0..6 * 86_400).contains(&seconds_left) {
        format!("{} {clock}", WEEKDAYS[at.wday])
    } else {
        format!("{} {}", MONTHS[at.month], at.mday)
    }
}

// -- Claude Code -------------------------------------------------------------

struct ClaudeLogin {
    token: String,
    expires_at: i64,
    plan: String,
}

fn claude_login() -> Result<ClaudeLogin, String> {
    let dir = match std::env::var_os("CLAUDE_CONFIG_DIR") {
        Some(dir) if !dir.is_empty() => expand_home(&dir.to_string_lossy()),
        _ => paths::home().join(".claude"),
    };
    let text = std::fs::read_to_string(dir.join(".credentials.json"))
        .map_err(|_| "Run `claude auth login`".to_string())?;
    let root: Value = serde_json::from_str(&text).map_err(|_| "Run `claude auth login`")?;
    let login = root.get("claudeAiOauth").cloned().unwrap_or(Value::Null);
    let token = login.get("accessToken").and_then(Value::as_str).unwrap_or("").to_string();
    if token.is_empty() {
        return Err("Run `claude auth login`".into());
    }
    let tier = login.get("rateLimitTier").and_then(Value::as_str).unwrap_or("");
    let subscription = login.get("subscriptionType").and_then(Value::as_str).unwrap_or("");
    Ok(ClaudeLogin {
        token,
        expires_at: login.get("expiresAt").and_then(number).map(|n| n as i64).unwrap_or(0),
        plan: claude_plan(tier, subscription),
    })
}

/// `default_claude_max_20x` -> "Max 20x"; kulonben az elofizetes neve.
fn claude_plan(tier: &str, subscription: &str) -> String {
    let lower = tier.to_ascii_lowercase();
    if let Some(at) = lower.find("max_") {
        let rest = &lower[at + 4..];
        let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
        if !digits.is_empty() && rest[digits.len()..].starts_with('x') {
            return format!("Max {digits}x");
        }
    }
    capitalize(subscription)
}

fn claude_usage(payload: &Value, plan: String) -> Usage {
    let weekly_key = if payload.get("seven_day_oauth_apps").is_some_and(Value::is_object) {
        "seven_day_oauth_apps"
    } else {
        "seven_day"
    };
    let buckets = [("five_hour", "5-hour"), (weekly_key, "Weekly")];
    // A vegpont hol 0-1 torteket, hol szazalekot ad; ha barmelyik legalabb 1,
    // akkor mind szazalek.
    let percent_scale = buckets
        .iter()
        .filter_map(|(key, _)| payload.get(key)?.get("utilization").and_then(number))
        .any(|value| value >= 1.0);
    let limits: Vec<Limit> = buckets
        .iter()
        .filter_map(|(key, label)| {
            let bucket = payload.get(key)?;
            let mut used = bucket.get("utilization").and_then(number)?;
            if used < 0.0 {
                return None;
            }
            if percent_scale || used > 1.0 {
                used /= 100.0;
            }
            Some(Limit::from_remaining(
                *label,
                1.0 - used.min(1.0),
                reset_time(bucket.get("resets_at")),
            ))
        })
        .collect();
    let status = if limits.is_empty() { "No Claude limits returned".into() } else { String::new() };
    Usage { plan, status, limits }
}

// -- Codex -------------------------------------------------------------------

/// A Codex app server JSON-RPC-n beszel a stdio-jan: inicializalas utan a fiok
/// es a limitek lekerdezese, aztan leallitjuk.
fn codex() -> Result<Usage, String> {
    let program = find_program("codex").ok_or("codex not found in PATH")?;
    let mut command = scoped(&program, &["app-server"]);
    command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null()).process_group(0);
    let mut child = command.spawn().map_err(|_| "codex could not be started".to_string())?;
    let pid = child.id();
    let stdin = child.stdin.take().ok_or("codex could not be started")?;
    let stdout = child.stdout.take().ok_or("codex could not be started")?;

    let (tx, rx) = std::sync::mpsc::channel::<String>();
    std::thread::spawn(move || {
        for line in BufReader::new(stdout).lines() {
            let Ok(line) = line else { break };
            if tx.send(line).is_err() {
                break;
            }
        }
    });

    let mut rpc = CodexRpc { stdin, lines: rx, deadline: Instant::now() + CODEX_TIMEOUT };
    let result = (|| {
        rpc.request(
            1,
            "initialize",
            json!({ "clientInfo": { "name": "vellum_shell_ai_usage", "title": "Vellum Shell AI Usage", "version": "1" } }),
        )?;
        rpc.send(&json!({ "method": "initialized", "params": {} }))?;
        let account = rpc
            .request(2, "account/read", json!({ "refreshToken": false }))?
            .get("account")
            .cloned()
            .unwrap_or(Value::Null);
        if account.as_object().is_none_or(|o| o.is_empty()) {
            return Err("Run `codex login`".to_string());
        }
        let limits = rpc.request(3, "account/rateLimits/read", json!({}))?;
        Ok(codex_usage(&account, &limits))
    })();
    drop(rpc);

    // SAFETY: csak egy signal a sajat, meg le nem aratott gyerekunk
    // folyamatcsoportjanak (lasd proc.rs).
    unsafe {
        libc::kill(-(pid as libc::pid_t), libc::SIGKILL);
    }
    let _ = child.wait();
    result
}

struct CodexRpc {
    stdin: std::process::ChildStdin,
    lines: std::sync::mpsc::Receiver<String>,
    deadline: Instant,
}

impl CodexRpc {
    fn send(&mut self, message: &Value) -> Result<(), String> {
        writeln!(self.stdin, "{message}")
            .and_then(|_| self.stdin.flush())
            .map_err(|_| "Codex app server stopped unexpectedly".to_string())
    }

    /// Egy keres, es a hozza tartozo valasz; a koztes ertesiteseket atugorja.
    fn request(&mut self, id: u64, method: &str, params: Value) -> Result<Value, String> {
        self.send(&json!({ "id": id, "method": method, "params": params }))?;
        loop {
            let left = self.deadline.saturating_duration_since(Instant::now());
            let line = self.lines.recv_timeout(left).map_err(|err| match err {
                std::sync::mpsc::RecvTimeoutError::Timeout => {
                    "Codex app server timed out".to_string()
                }
                _ => "Codex app server stopped unexpectedly".to_string(),
            })?;
            let Ok(message) = serde_json::from_str::<Value>(&line) else { continue };
            if message.get("id").and_then(Value::as_u64) != Some(id) {
                continue;
            }
            if let Some(error) = message.get("error") {
                let detail =
                    error.get("message").and_then(Value::as_str).unwrap_or("unknown error");
                return Err(format!("Codex app server error: {}", truncate(detail, 160)));
            }
            return Ok(message.get("result").cloned().unwrap_or(Value::Null));
        }
    }
}

fn codex_usage(account: &Value, response: &Value) -> Usage {
    let mut limits = response.get("rateLimits").cloned().unwrap_or(Value::Null);
    if limits.as_object().is_none_or(|o| o.is_empty())
        && let Some(by_id) = response.get("rateLimitsByLimitId").and_then(Value::as_object)
    {
        limits =
            by_id.get("codex").or_else(|| by_id.values().next()).cloned().unwrap_or(Value::Null);
    }
    let plan = ["planType"]
        .iter()
        .find_map(|key| limits.get(key).and_then(Value::as_str))
        .or_else(|| account.get("planType").and_then(Value::as_str))
        .or_else(|| account.get("type").and_then(Value::as_str))
        .unwrap_or("");
    let windows: Vec<Limit> =
        ["primary", "secondary"].iter().filter_map(|key| codex_window(limits.get(key)?)).collect();
    let status = if windows.is_empty() { "No Codex limits returned".into() } else { String::new() };
    Usage { plan: capitalize(plan), status, limits: windows }
}

fn codex_window(window: &Value) -> Option<Limit> {
    let used = window.get("usedPercent").and_then(number)?;
    let minutes = window.get("windowDurationMins").and_then(number).unwrap_or(0.0) as i64;
    let label = match minutes {
        300 => "5-hour".to_string(),
        10080 => "Weekly".to_string(),
        0 => "Limit".to_string(),
        m if m % 60 == 0 => format!("{}-hour", m / 60),
        m => format!("{m}-minute"),
    };
    let reset = window.get("resetsAt").and_then(number).unwrap_or(0.0) as i64;
    let resets_at = if reset > 0 { format_rfc3339_utc(reset) } else { String::new() };
    Some(Limit::from_remaining(label, 1.0 - (used / 100.0).clamp(0.0, 1.0), resets_at))
}

// -- Antigravity -------------------------------------------------------------

fn antigravity() -> Result<Usage, String> {
    let program = find_program("agy").ok_or("agy not found in PATH")?;
    let mut command = scoped(&program, &["usage", "--json"]);
    command.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let output = proc::run_command(command, "agy", COMMAND_TIMEOUT)
        .map_err(|_| "agy usage timed out".to_string())?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    let payload: Value = stdout
        .lines()
        .rev()
        .find(|line| !line.trim().is_empty())
        .and_then(|line| serde_json::from_str(line).ok())
        .unwrap_or(Value::Null);
    let ok = payload.is_object()
        && payload.get("status").and_then(Value::as_str).is_none_or(|s| s == "SUCCESS");
    if !output.status.success() || !ok {
        let detail = format!(
            "{} {}",
            String::from_utf8_lossy(&output.stderr),
            payload.get("response").and_then(Value::as_str).unwrap_or("")
        )
        .to_lowercase();
        if ["login", "sign in", "unauthenticated"].iter().any(|word| detail.contains(word)) {
            return Err("Run `agy login`".into());
        }
        return Err("Antigravity quota unavailable".into());
    }
    Ok(antigravity_usage(&payload))
}

fn antigravity_usage(payload: &Value) -> Usage {
    let groups = payload
        .pointer("/command/data/groups")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let mut limits = Vec::new();
    for group in &groups {
        for bucket in group.get("buckets").and_then(Value::as_array).into_iter().flatten() {
            let Some(remaining) = bucket.get("remaining_fraction").and_then(number) else {
                continue;
            };
            let window = bucket.get("window").and_then(Value::as_str).unwrap_or("");
            let mut label = match window {
                "five_hour" => "5-hour".to_string(),
                "weekly" => "Weekly".to_string(),
                "" => bucket.get("name").and_then(Value::as_str).unwrap_or("Limit").to_string(),
                other => capitalize(&other.replace('_', " ")),
            };
            // Tobb modellcsoportnal a csoport neve kulonbozteti meg a limiteket.
            if groups.len() > 1
                && let Some(name) = group.get("name").and_then(Value::as_str)
            {
                label = format!("{name} · {label}");
            }
            limits.push(Limit::from_remaining(
                label,
                remaining,
                reset_time(bucket.get("reset_time")),
            ));
        }
    }
    let status =
        if limits.is_empty() { "No Antigravity quota returned".into() } else { String::new() };
    Usage { plan: String::new(), status, limits }
}

// -- GitHub Copilot ----------------------------------------------------------

/// A `gh` CLI tokenje: igy a GitHub-fiokot nem kell kulon bekotni.
fn github_token() -> Result<String, String> {
    let program = find_program("gh").ok_or("gh not found in PATH")?;
    let mut command = Command::new(program);
    command
        .args(["auth", "token"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    let output = proc::run_command(command, "gh", proc::SHORT)
        .map_err(|_| "GitHub CLI did not answer".to_string())?;
    let token = String::from_utf8_lossy(&output.stdout).trim().to_string();
    if !output.status.success() || token.is_empty() {
        return Err("Run `gh auth login`".into());
    }
    Ok(token)
}

fn copilot_usage(payload: &Value) -> Usage {
    let sku = payload.get("access_type_sku").and_then(Value::as_str).unwrap_or("").to_lowercase();
    let plan = payload.get("copilot_plan").and_then(Value::as_str).unwrap_or("").to_lowercase();
    let plan = if sku.contains("free") {
        "Free".to_string()
    } else if sku.contains("plus") {
        "Pro+".to_string()
    } else if plan == "individual" {
        "Pro".to_string()
    } else {
        capitalize(&plan)
    };
    let reset = payload
        .get("quota_reset_date_utc")
        .or_else(|| payload.get("quota_reset_date"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string();
    let mut unlimited = false;
    let mut limits = Vec::new();
    // Fontossagi sorrend: a panel az elso kettot mutatja.
    for (key, label) in
        [("premium_interactions", "Premium"), ("chat", "Chat"), ("completions", "Completions")]
    {
        let Some(quota) = payload.pointer(&format!("/quota_snapshots/{key}")) else { continue };
        if quota.get("unlimited").and_then(Value::as_bool) == Some(true) {
            unlimited = true;
            continue;
        }
        // A 0 keretu kvota (pl. premium a Free csomagban) nem limit, csak zaj.
        let entitlement = quota.get("entitlement").and_then(number).unwrap_or(0.0);
        let Some(percent) = quota.get("percent_remaining").and_then(number) else { continue };
        if entitlement <= 0.0 {
            continue;
        }
        limits.push(Limit::from_remaining(label, percent / 100.0, reset.clone()));
    }
    let status = match (limits.is_empty(), unlimited) {
        (false, _) => String::new(),
        (true, true) => "Unlimited on this plan".into(),
        (true, false) => "No Copilot quota returned".into(),
    };
    Usage { plan, status, limits }
}

// -- sajat parancs -----------------------------------------------------------

fn custom(command: &str) -> Result<Usage, String> {
    let mut process = scoped(Path::new("/bin/sh"), &["-c", command]);
    process
        .env("PATH", search_path())
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    let output = proc::run_command(process, "custom AI usage command", COMMAND_TIMEOUT)
        .map_err(|_| "The command timed out".to_string())?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    if stdout.trim().is_empty() {
        return Err(match output.status.code() {
            Some(0) | None => "The command printed nothing".to_string(),
            Some(code) => format!("The command exited with status {code}"),
        });
    }
    custom_usage(&stdout)
}

fn custom_usage(text: &str) -> Result<Usage, String> {
    let payload: Value = serde_json::from_str(text.trim())
        .map_err(|_| "The command did not print usage JSON".to_string())?;
    if !payload.is_object() {
        return Err("The command did not print usage JSON".into());
    }
    let limits: Vec<Limit> = payload
        .get("limits")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|limit| {
            let remaining = limit.get("remaining").and_then(fraction);
            let used = limit.get("used").and_then(fraction);
            let remaining = remaining.or(used.map(|used| 1.0 - used))?;
            let label = limit.get("label").and_then(Value::as_str).unwrap_or("Limit");
            Some(Limit::from_remaining(label, remaining, reset_time(limit.get("resetsAt"))))
        })
        .collect();
    let text = |key: &str| payload.get(key).and_then(Value::as_str).unwrap_or("").to_string();
    let mut status = text("status");
    if status.is_empty() && limits.is_empty() {
        status = "No limit data returned".into();
    }
    Ok(Usage { plan: text("plan"), status, limits })
}

// -- segedek -----------------------------------------------------------------

async fn blocking<T, F>(work: F) -> Result<T, String>
where
    F: FnOnce() -> Result<T, String> + Send + 'static,
    T: Send + 'static,
{
    tokio::task::spawn_blocking(work).await.unwrap_or_else(|_| Err("Usage check failed".into()))
}

/// A daemon systemd-szolgaltataskent szuk memoriakeretben fut; a kulso CLI-k
/// ezert sajat, atmeneti scope-ot kapnak. Kezzel inditott daemonnal nincs
/// ilyen keret, ott kozvetlenul futnak.
fn scoped(program: &Path, args: &[&str]) -> Command {
    let under_systemd = std::env::var_os("INVOCATION_ID").is_some();
    match find_program("systemd-run") {
        Some(systemd_run) if under_systemd => {
            let mut command = Command::new(systemd_run);
            command
                .args(["--user", "--scope", "--quiet", "--collect", "--"])
                .arg(program)
                .args(args);
            command
        }
        _ => {
            let mut command = Command::new(program);
            command.args(args);
            command
        }
    }
}

/// A szolgaltatas PATH-ja szuk (`/usr/local/bin:/usr/bin`), a CLI-k pedig
/// tobbnyire a felhasznalo sajat mappaiba telepulnek.
fn search_path() -> String {
    let home = paths::home();
    let mut dirs: Vec<PathBuf> = std::env::var_os("PATH")
        .map(|path| std::env::split_paths(&path).collect())
        .unwrap_or_default();
    for extra in
        [".local/bin", ".npm-global/bin", ".local/share/mise/shims", ".cargo/bin", ".bun/bin"]
    {
        dirs.push(home.join(extra));
    }
    for system in ["/usr/local/bin", "/usr/bin", "/bin"] {
        dirs.push(PathBuf::from(system));
    }
    let mut unique: Vec<PathBuf> = Vec::new();
    for dir in dirs {
        if !unique.contains(&dir) {
            unique.push(dir);
        }
    }
    std::env::join_paths(unique).map(|p| p.to_string_lossy().to_string()).unwrap_or_default()
}

fn find_program(name: &str) -> Option<PathBuf> {
    std::env::split_paths(&search_path()).map(|dir| dir.join(name)).find(|candidate| {
        std::fs::metadata(candidate)
            .is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & 0o111 != 0)
    })
}

fn config_path() -> PathBuf {
    paths::config_dir().join("vellum-shell/ai-providers.json")
}

fn load_config() -> Config {
    std::fs::read_to_string(config_path())
        .ok()
        .and_then(|text| serde_json::from_str::<Config>(&text).ok())
        .map(sanitize)
        .unwrap_or_default()
}

/// Egy kezzel elrontott sor (ures parancs, ismetlodo azonosito) ne torje el a
/// panelt: az ilyen bejegyzest kihagyjuk.
fn sanitize(mut config: Config) -> Config {
    let mut seen: Vec<String> = Vec::new();
    config.custom.retain(|entry| {
        let keep = !entry.id.is_empty()
            && !entry.command.trim().is_empty()
            && Source::builtin(&entry.id).is_none()
            && !seen.contains(&entry.id);
        seen.push(entry.id.clone());
        keep
    });
    config
}

/// A fajl 0600-as: egy sajat parancs API-kulcsot is tartalmazhat.
fn save_config(config: &Config) -> Result<()> {
    let mut data = serde_json::to_vec_pretty(config)?;
    data.push(b'\n');
    write_private(&config_path(), &data)
}

fn new_custom_id(config: &Config) -> String {
    let mut index = config.custom.len() + 1;
    loop {
        let id = format!("custom-{index}");
        if !config.custom.iter().any(|entry| entry.id == id) {
            return id;
        }
        index += 1;
    }
}

fn string_param(params: &Value, name: &str) -> Result<String> {
    params
        .get(name)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_string)
        .ok_or_else(|| {
            ModuleError::invalid_params(format!("'{name}' must be a non-empty string")).into()
        })
}

/// Szam vagy szamot tartalmazo szoveg ("42", "42%").
fn number(value: &Value) -> Option<f64> {
    match value {
        Value::Number(number) => number.as_f64(),
        Value::String(text) => text.trim().trim_end_matches('%').trim().parse().ok(),
        _ => None,
    }
}

/// 0-1 tort vagy szazalek (1 folott), 0-1 koze szoritva.
fn fraction(value: &Value) -> Option<f64> {
    let amount = number(value)?;
    if amount < 0.0 || !amount.is_finite() {
        return None;
    }
    Some(if amount > 1.0 { amount / 100.0 } else { amount }.min(1.0))
}

/// ISO szoveg valtozatlanul; epoch masodperc vagy ms ISO-va alakitva.
fn reset_time(value: Option<&Value>) -> String {
    match value {
        Some(Value::Number(number)) => number.as_f64().map(epoch_to_iso).unwrap_or_default(),
        Some(Value::String(text)) => {
            let text = text.trim();
            match text.parse::<f64>() {
                Ok(epoch) => epoch_to_iso(epoch),
                Err(_) => text.to_string(),
            }
        }
        _ => String::new(),
    }
}

fn epoch_to_iso(epoch: f64) -> String {
    if epoch <= 0.0 {
        return String::new();
    }
    let seconds = if epoch > 10_000_000_000.0 { epoch / 1000.0 } else { epoch };
    format_rfc3339_utc(seconds as i64)
}

fn capitalize(text: &str) -> String {
    let mut chars = text.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().chain(chars).collect(),
        None => String::new(),
    }
}

fn truncate(text: &str, max: usize) -> String {
    text.chars().take(max).collect()
}

fn expand_home(path: &str) -> PathBuf {
    match path.strip_prefix("~/") {
        Some(rest) => paths::home().join(rest),
        None => PathBuf::from(path),
    }
}

fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reset_times_get_shorter_the_closer_they_are() {
        let now =
            LocalTime { year: 126, yday: 348, wday: 2, month: 11, mday: 15, hour: 18, minute: 0 };
        let today = LocalTime { hour: 22, minute: 50, ..now };
        assert_eq!(format_reset(today, now, 17_400), "22:50");
        let friday = LocalTime { yday: 352, wday: 5, mday: 19, hour: 11, minute: 13, ..now };
        assert_eq!(format_reset(friday, now, 4 * 86_400), "Fri 11:13");
        let new_year = LocalTime { year: 127, yday: 0, wday: 5, month: 0, mday: 1, ..now };
        assert_eq!(format_reset(new_year, now, 17 * 86_400), "Jan 1");
        assert_eq!(reset_label("", 0), "");
        assert_eq!(reset_label("soon", 0), "");
    }

    #[test]
    fn limit_view_rounds_once_for_label_and_bar() {
        let nearly_full = Limit::from_remaining("Chat", 0.999, String::new());
        let view = limit_view(&nearly_full, 0);
        assert_eq!(view["remainingPercent"], 100);
        assert_eq!(view["low"], false);
        let low = limit_view(&Limit::from_remaining("Weekly", 0.12, String::new()), 0);
        assert_eq!(low["remainingPercent"], 12);
        assert_eq!(low["low"], true);
    }

    #[test]
    fn defaults_show_claude_and_codex() {
        let config = Config::default();
        let ids: Vec<String> = config.enabled_sources().into_iter().map(|(id, _)| id).collect();
        assert_eq!(ids, ["claude", "codex"]);
    }

    #[test]
    fn toggling_keeps_catalog_order_and_customs_follow() {
        let mut config = Config::default();
        config.set_builtin("copilot", true);
        config.set_builtin("antigravity", true);
        config.set_builtin("claude", false);
        config.custom.push(CustomProvider {
            id: "custom-1".into(),
            name: "Cursor".into(),
            command: "cursor-usage".into(),
            enabled: true,
        });
        let sources = config.enabled_sources();
        let ids: Vec<&str> = sources.iter().map(|(id, _)| id.as_str()).collect();
        assert_eq!(ids, ["codex", "antigravity", "copilot", "custom-1"]);
        assert_eq!(sources[3].1, Source::Custom("cursor-usage".into()));
    }

    #[test]
    fn broken_custom_entries_are_dropped() {
        let config: Config = serde_json::from_str(
            r#"{"custom": [
                {"id": "custom-1", "name": "A", "command": "a"},
                {"id": "custom-1", "name": "B", "command": "b"},
                {"id": "custom-2", "name": "C", "command": "  "},
                {"id": "claude", "name": "D", "command": "d"}
            ]}"#,
        )
        .unwrap();
        let config = sanitize(config);
        assert_eq!(config.custom.len(), 1);
        assert!(config.custom[0].enabled);
        assert_eq!(new_custom_id(&config), "custom-2");
    }

    #[test]
    fn claude_plan_reads_the_rate_limit_tier() {
        assert_eq!(claude_plan("default_claude_max_20x", "max"), "Max 20x");
        assert_eq!(claude_plan("", "pro"), "Pro");
        assert_eq!(claude_plan("default_claude_max_", "max"), "Max");
    }

    #[test]
    fn claude_percent_and_fraction_scales() {
        let percent = json!({
            "five_hour": { "utilization": 25, "resets_at": "2026-12-15T20:00:00Z" },
            "seven_day": { "utilization": "40%", "resets_at": 1797000000 }
        });
        let usage = claude_usage(&percent, "Pro".into());
        assert_eq!(usage.limits.len(), 2);
        assert!((usage.limits[0].remaining - 0.75).abs() < 1e-9);
        assert!((usage.limits[1].used - 0.4).abs() < 1e-9);
        assert_eq!(usage.limits[1].resets_at, format_rfc3339_utc(1_797_000_000));

        let fractions = json!({
            "five_hour": { "utilization": 0.5 },
            "seven_day_oauth_apps": { "utilization": 0.1 },
            "seven_day": { "utilization": 0.9 }
        });
        let usage = claude_usage(&fractions, String::new());
        assert!((usage.limits[1].used - 0.1).abs() < 1e-9);
    }

    #[test]
    fn codex_windows_are_labelled_by_duration() {
        let response = json!({ "rateLimits": {
            "planType": "plus",
            "primary": { "usedPercent": 30, "windowDurationMins": 300, "resetsAt": 1797000000 },
            "secondary": { "usedPercent": 5, "windowDurationMins": 10080 }
        }});
        let usage = codex_usage(&json!({ "type": "chatgpt" }), &response);
        assert_eq!(usage.plan, "Plus");
        assert_eq!(usage.limits[0].label, "5-hour");
        assert!((usage.limits[0].remaining - 0.7).abs() < 1e-9);
        assert_eq!(usage.limits[1].label, "Weekly");
        assert_eq!(usage.limits[1].resets_at, "");
    }

    #[test]
    fn antigravity_groups_become_limits() {
        let payload = json!({ "status": "SUCCESS", "command": { "data": { "groups": [
            { "name": "Gemini Models", "buckets": [
                { "window": "weekly", "remaining_fraction": 0.74, "reset_time": "2026-12-18T15:51:06Z" }
            ]}
        ]}}});
        let usage = antigravity_usage(&payload);
        assert_eq!(usage.limits.len(), 1);
        assert_eq!(usage.limits[0].label, "Weekly");
        assert_eq!(usage.limits[0].resets_at, "2026-12-18T15:51:06Z");
    }

    #[test]
    fn copilot_skips_empty_and_unlimited_quotas() {
        let free = json!({
            "access_type_sku": "free_limited_copilot",
            "copilot_plan": "individual",
            "quota_reset_date_utc": "2027-01-01T00:00:00.000Z",
            "quota_snapshots": {
                "premium_interactions": { "entitlement": 0, "percent_remaining": 0.0 },
                "chat": { "entitlement": 200, "percent_remaining": 99.5 },
                "completions": { "entitlement": 2000, "percent_remaining": 80 }
            }
        });
        let usage = copilot_usage(&free);
        assert_eq!(usage.plan, "Free");
        let labels: Vec<&str> = usage.limits.iter().map(|l| l.label.as_str()).collect();
        assert_eq!(labels, ["Chat", "Completions"]);

        let pro = json!({
            "access_type_sku": "copilot_pro",
            "copilot_plan": "individual",
            "quota_snapshots": {
                "chat": { "unlimited": true },
                "completions": { "unlimited": true }
            }
        });
        let usage = copilot_usage(&pro);
        assert_eq!(usage.plan, "Pro");
        assert_eq!(usage.status, "Unlimited on this plan");
    }

    #[test]
    fn custom_output_accepts_fractions_and_percentages() {
        let usage = custom_usage(
            r#"{"plan": "Team", "limits": [
                {"label": "Monthly", "remaining": 42, "resetsAt": "2027-01-01"},
                {"label": "Daily", "used": 0.25},
                {"label": "Broken"}
            ]}"#,
        )
        .unwrap();
        assert_eq!(usage.plan, "Team");
        assert_eq!(usage.limits.len(), 2);
        assert!((usage.limits[0].remaining - 0.42).abs() < 1e-9);
        assert!((usage.limits[1].remaining - 0.75).abs() < 1e-9);
        assert!(custom_usage("not json").is_err());
        assert_eq!(custom_usage("{}").unwrap().status, "No limit data returned");
    }
}
