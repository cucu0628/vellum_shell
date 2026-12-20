//! Wallpaper: egy alkalmazas hatterkepet allit.
//!
//! A kep a `~/Pictures/wallpapers` mappaba masolodik (igy a valasztoban is
//! megjelenik), es a tema motorja allitja be: dinamikus temanal a paletta is
//! ujraszamolodik. A `show-preview` keres elobb a shellnek mutatja a kepet;
//! shell nelkul ilyenkor nem allitunk semmit, mert a GTK portalnak nincs
//! Wallpaper-felulete.

use super::{
    Check, Portal, RESPONSE_OTHER, RESPONSE_SUCCESS, Vardict, authorize, file_uri, option, uri_path,
};
use anyhow::{Context, Result};
use serde_json::{Value, json};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use zbus::message::Header;
use zbus::zvariant::OwnedObjectPath;

/// Amit a hatterkep-valaszto listaz.
const EXTENSIONS: &[&str] = &["png", "jpg", "jpeg", "webp", "gif"];

pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Wallpaper")]
impl Iface {
    #[allow(clippy::too_many_arguments)]
    #[zbus(name = "SetWallpaperURI", out_args("response"))]
    async fn set_wallpaper_uri(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        _parent_window: String,
        uri: String,
        options: Vardict,
    ) -> zbus::fdo::Result<u32> {
        authorize(bus, &header).await?;
        let Some(source) = uri_path(&uri).filter(|path| path.is_file()) else {
            tracing::warn!(uri, "a hatterkep nem helyi fajl");
            return Ok(RESPONSE_OTHER);
        };
        if option::<bool>(&options, "show-preview").unwrap_or(false) {
            let view = json!({
                "appId": app_id,
                "image": file_uri(&source),
                "setOn": option::<String>(&options, "set-on").unwrap_or_else(|| "both".into()),
            });
            let check: Check = Arc::new(|_view: &Value, _params: &Value| Ok(json!({})));
            let done = |_value: Value| (RESPONSE_SUCCESS, Vardict::new());
            // A GTK portal nem allit hatterkepet: shell nelkul nincs elonezet.
            let fallback = || async { (RESPONSE_OTHER, Vardict::new()) };
            let (response, _) =
                self.portal.prompt(bus, &handle, "wallpaper", view, check, done, fallback).await;
            if response != RESPONSE_SUCCESS {
                return Ok(response);
            }
        }
        match apply(source).await {
            Ok(path) => {
                tracing::info!(app_id, path = %path.display(), "hatterkep a portalon at");
                Ok(RESPONSE_SUCCESS)
            }
            Err(err) => {
                tracing::warn!(%err, "a hatterkep nem allithato be");
                Ok(RESPONSE_OTHER)
            }
        }
    }
}

async fn apply(source: PathBuf) -> Result<PathBuf> {
    let _mutation = crate::theme::mutation().lock().await;
    tokio::task::spawn_blocking(move || {
        let dir = crate::theme::paths::home().join("Pictures/wallpapers");
        let target = import(&source, &dir)?;
        let path = target.to_string_lossy().into_owned();
        let slug = crate::theme::current_slug();
        if slug.as_deref() == Some(crate::theme::DYNAMIC_SLUG) {
            crate::theme::apply(crate::theme::DYNAMIC_SLUG, Some(&path), true)?;
        } else {
            crate::theme::set_wallpaper(&path)?;
        }
        Ok(target)
    })
    .await?
}

/// A kep masolata a hatterkep-mappaban. Egy mar ott levo azonos kepet nem
/// masolunk ujra; nevutkozesnel sorszamot kap.
fn import(source: &Path, dir: &Path) -> Result<PathBuf> {
    if source.parent() == Some(dir) {
        return Ok(source.to_path_buf());
    }
    std::fs::create_dir_all(dir).with_context(|| format!("{} nem hozhato letre", dir.display()))?;
    let stem = source
        .file_stem()
        .map(|stem| stem.to_string_lossy().into_owned())
        .filter(|stem| !stem.is_empty())
        .unwrap_or_else(|| "wallpaper".into());
    let extension = source
        .extension()
        .map(|extension| extension.to_string_lossy().to_lowercase())
        .filter(|extension| EXTENSIONS.contains(&extension.as_str()))
        .or_else(|| sniff(source).map(str::to_string))
        .context("a fajl nem ismert kepformatum")?;

    for index in 0..1000 {
        let name = if index == 0 {
            format!("{stem}.{extension}")
        } else {
            format!("{stem}-{index}.{extension}")
        };
        let target = dir.join(name);
        if !target.exists() {
            std::fs::copy(source, &target)
                .with_context(|| format!("{} nem masolhato", source.display()))?;
            return Ok(target);
        }
        if same_content(source, &target) {
            return Ok(target);
        }
    }
    anyhow::bail!("tul sok azonos nevu hatterkep")
}

fn sniff(path: &Path) -> Option<&'static str> {
    let mut head = [0u8; 16];
    let read = std::fs::File::open(path).ok()?.read(&mut head).ok()?;
    let head = &head[..read];
    if head.starts_with(b"\x89PNG") {
        Some("png")
    } else if head.starts_with(&[0xff, 0xd8]) {
        Some("jpg")
    } else if head.starts_with(b"GIF8") {
        Some("gif")
    } else if head.len() >= 12 && &head[0..4] == b"RIFF" && &head[8..12] == b"WEBP" {
        Some("webp")
    } else {
        None
    }
}

fn same_content(first: &Path, second: &Path) -> bool {
    let (Ok(a), Ok(b)) = (std::fs::metadata(first), std::fs::metadata(second)) else {
        return false;
    };
    if a.len() != b.len() {
        return false;
    }
    matches!((std::fs::read(first), std::fs::read(second)), (Ok(a), Ok(b)) if a == b)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("vellum-wallpaper-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn imports_reuse_copies_and_avoid_clashes() {
        let root = scratch("import");
        let walls = root.join("walls");
        let source = root.join("Sunset.PNG");
        std::fs::write(&source, b"\x89PNG one").unwrap();

        let first = import(&source, &walls).unwrap();
        assert_eq!(first, walls.join("Sunset.png"));
        assert_eq!(import(&source, &walls).unwrap(), first);

        std::fs::write(&source, b"\x89PNG two").unwrap();
        assert_eq!(import(&source, &walls).unwrap(), walls.join("Sunset-1.png"));
        assert_eq!(import(&first, &walls).unwrap(), first);

        let unnamed = root.join("download");
        std::fs::write(&unnamed, [0xff, 0xd8, 0xff, 0xe0]).unwrap();
        assert_eq!(import(&unnamed, &walls).unwrap(), walls.join("download.jpg"));

        let text = root.join("notes.txt");
        std::fs::write(&text, b"hello").unwrap();
        assert!(import(&text, &walls).is_err());
        let _ = std::fs::remove_dir_all(root);
    }
}
