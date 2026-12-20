//! Tema modul: a paletta mint topic, plusz a temavaltas mint parancs.
//!
//! Ez valtja ki az `AppearanceController.applyScene()` ~9 bash scriptes lancat
//! es a `ThemeStore` kezi szovegparse-olasat.

use crate::module::{MethodDescription, Module, ModuleDescription, ModuleError, StateSink};
use crate::theme;
use anyhow::Result;
use async_trait::async_trait;
use serde_json::{Value, json};
use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

const PREVIEW_CACHE_CAP: usize = 24;

#[derive(Clone, PartialEq, Eq)]
struct PreviewKey {
    path: String,
    len: u64,
    modified: Option<SystemTime>,
}

impl PreviewKey {
    fn for_path(path: &str) -> Option<Self> {
        let meta = std::fs::metadata(path).ok()?;
        Some(Self { path: path.to_string(), len: meta.len(), modified: meta.modified().ok() })
    }
}

pub struct Theme {
    /// A legutobb kitolt allapot: egy valtozas a sajat hivasunkbol es a
    /// `theme::changes()` jelzesbol is erkezik, de csak egyszer toljuk ki.
    last: Mutex<Option<Value>>,
    /// Kis LRU-szeru gyorsitotar a hatterkep-elonezeti palettakhoz, hogy a
    /// valasztoban vissza- es elorelepkedes ne dekodolja ujra ugyanazt a kepet.
    preview_cache: Mutex<VecDeque<(PreviewKey, Value)>>,
}

impl Default for Theme {
    fn default() -> Self {
        Self::new()
    }
}

impl Theme {
    pub fn new() -> Self {
        Self { last: Mutex::new(None), preview_cache: Mutex::new(VecDeque::new()) }
    }

    fn push(&self, sink: &StateSink) {
        let snapshot = Self::snapshot();
        let mut last = self.last.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        if last.as_ref() != Some(&snapshot) {
            *last = Some(snapshot.clone());
            sink.push(snapshot);
        }
    }

    /// A topic tartalma: az aktiv paletta minden kulcsa, plusz a slug es a
    /// hatterkep. A QML igy nem 6 szinre van korlatozva, mint korabban.
    fn snapshot() -> Value {
        let slug = theme::current_slug();
        let palette = match slug.as_deref() {
            Some(slug) => theme::load(slug).ok(),
            None => None,
        };

        json!({
            "slug": slug,
            "wallpaper": theme::paths::read_line_file(&theme::paths::current_wallpaper_file()),
            "colors": palette.map(|palette| palette.to_json()).unwrap_or_default(),
        })
    }
}

#[async_trait]
impl Module for Theme {
    fn name(&self) -> &'static str {
        "theme"
    }

    fn describe(&self) -> ModuleDescription {
        ModuleDescription {
            topic: "theme",
            summary: "Az aktiv paletta, a tema slugja es a hatterkep.",
            streams: true,
            methods: vec![
                MethodDescription::new("list", "Az osszes valaszthato tema osszefoglaloja."),
                MethodDescription::new("read", "Az aktiv paletta osszes kulcsa."),
                MethodDescription::new("apply", "Tema (es opcionalisan hatterkep) alkalmazasa.")
                    .param("slug", "string", true, "A tema mappajanak neve.")
                    .param("wallpaper", "string", false, "A hatterkep teljes utvonala.")
                    .param("zen", "bool", false, "Patchelje-e a Zen Browser profilt is."),
                MethodDescription::new("setWallpaper", "Csak a hatterkep valtoztatasa.").param(
                    "path",
                    "string",
                    true,
                    "A hatterkep teljes utvonala.",
                ),
                MethodDescription::new("wallpapers", "A valaszthato hatterkepek listaja."),
                MethodDescription::new(
                    "preview",
                    "A hatterkepbol szarmaztatott paletta, alkalmazas nelkul.",
                )
                .param("wallpaper", "string", true, "A hatterkep teljes utvonala."),
            ],
        }
    }

    async fn run(self: Arc<Self>, sink: StateSink) -> Result<()> {
        // Ujrainditaskor (uj feliratkozo) a teljes allapot ujra kimegy.
        *self.last.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
        let mut changes = theme::changes();
        self.push(&sink);
        // Nincs mit pollozni: a temat csak a daemon valtoztatja -- a sajat
        // `apply` hivasunk vagy a portal Wallpaper-felulete --, es mindketto
        // jelez.
        while changes.changed().await.is_ok() {
            self.push(&sink);
        }
        std::future::pending::<()>().await;
        Ok(())
    }

    async fn call(self: Arc<Self>, method: &str, params: Value, sink: &StateSink) -> Result<Value> {
        match method {
            "list" => Ok(tokio::task::spawn_blocking(|| json!(theme::list())).await?),

            "read" => Ok(tokio::task::spawn_blocking(Self::snapshot).await?),

            "apply" => {
                let slug = params
                    .get("slug")
                    .and_then(Value::as_str)
                    .ok_or_else(|| ModuleError::invalid_params("hianyzik a 'slug'"))?;
                let wallpaper = params.get("wallpaper").and_then(Value::as_str);
                let zen = params.get("zen").and_then(Value::as_bool).unwrap_or(true);

                // A generatorok fajlrendszert es kulso parancsokat hasznalnak,
                // ezert blokkolo szalra tesszuk -- kulonben megallitanak a
                // daemon egyszalu futtatojat.
                let slug = slug.to_string();
                let wallpaper = wallpaper.map(str::to_string);
                let _mutation = theme::mutation().lock().await;
                let report = tokio::task::spawn_blocking(move || {
                    theme::apply(&slug, wallpaper.as_deref(), zen)
                })
                .await??;

                self.push(sink);
                Ok(json!(report))
            }

            "setWallpaper" => {
                let path = params
                    .get("path")
                    .and_then(Value::as_str)
                    .ok_or_else(|| ModuleError::invalid_params("hianyzik a 'path'"))?
                    .to_string();
                let _mutation = theme::mutation().lock().await;
                let path_for_io = path.clone();
                // A `set_wallpaper` a greeter hatterkepet is ujrakodolhatja,
                // ezert blokkolo szalon futtatjuk, ne allitsa meg a daemont.
                tokio::task::spawn_blocking(move || theme::set_wallpaper(&path_for_io)).await??;
                self.push(sink);
                Ok(json!({ "wallpaper": path }))
            }

            "wallpapers" => Ok(tokio::task::spawn_blocking(|| json!(theme::wallpapers())).await?),

            // Csak olvas: a valaszto ezzel mutatja meg a dinamikus palettat,
            // mielott barmit is kiirnank a lemezre.
            "preview" => {
                let wallpaper = params
                    .get("wallpaper")
                    .and_then(Value::as_str)
                    .ok_or_else(|| ModuleError::invalid_params("hianyzik a 'wallpaper'"))?
                    .to_string();

                let module = Arc::clone(&self);
                // A kvantalas nagy kepeket dekodol: blokkolo szal, elotte
                // (utvonal, meret, mtime) alapu gyorsitotarral.
                let colors = tokio::task::spawn_blocking(move || -> Result<Value> {
                    let key = PreviewKey::for_path(&wallpaper);
                    if let Some(ref k) = key {
                        let mut cache = module
                            .preview_cache
                            .lock()
                            .unwrap_or_else(|poisoned| poisoned.into_inner());
                        if let Some(pos) = cache.iter().position(|(cached, _)| cached == k) {
                            let entry = cache.remove(pos).unwrap();
                            let value = entry.1.clone();
                            cache.push_back(entry);
                            return Ok(value);
                        }
                    }

                    let colors = json!(theme::preview_dynamic(&wallpaper)?.to_json());
                    if let Some(k) = key {
                        let mut cache = module
                            .preview_cache
                            .lock()
                            .unwrap_or_else(|poisoned| poisoned.into_inner());
                        if cache.len() >= PREVIEW_CACHE_CAP {
                            cache.pop_front();
                        }
                        cache.push_back((k, colors.clone()));
                    }
                    Ok(colors)
                })
                .await??;

                Ok(json!({ "colors": colors }))
            }

            other => Err(ModuleError::UnknownMethod(other.to_string()).into()),
        }
    }
}
