//! GTK3/GTK4 (libadwaita) szinvaltozok.

use crate::theme::palette::Palette;
use crate::theme::render::{Vars, load_template, render, write_if_changed};
use crate::theme::{color, paths};
use anyhow::Result;
use std::path::PathBuf;

const BUILTIN: &str = include_str!("../../../templates/gtk-theme.css.tmpl");

pub fn generate(palette: &Palette) -> Result<Option<(PathBuf, bool)>> {
    let output = paths::shell_dir().join("gtk-theme.css");
    let template = load_template("gtk-theme.css.tmpl", BUILTIN);
    let changed = write_if_changed(&output, &render(&template, &vars(palette)))?;

    // A portal-ujrainditas draga, es a valaszto elo elonezete percenkent
    // tobbszor is alkalmazhat temat. Valtozatlan CSS-nel nincs mit frissiteni.
    if changed && crate::theme::side_effects_enabled() {
        crate::proc::run_quiet(
            "gsettings",
            &["set", "org.gnome.desktop.interface", "color-scheme", "prefer-dark"],
            crate::proc::SHORT,
        );

        // A GTK portal gyorsitotarazza a temat; ujrainditas nelkul a GTK appok
        // a regi szineket mutatnak a kovetkezo bejelentkezesig. Ha a Settings
        // feluletet mar a Vellum portal szolgalja ki, az maga jelzi a valtozast
        // (`SettingChanged`), es az ujrainditas csak a futo portal-keresek
        // (pl. egy nyitott fajlvalaszto) megszakitasa lenne.
        if !vellum_serves_settings(&paths::config_dir()) {
            crate::proc::run_quiet(
                "systemctl",
                &[
                    "--user",
                    "restart",
                    "xdg-desktop-portal-gtk.service",
                    "xdg-desktop-portal.service",
                ],
                crate::proc::LONG,
            );
        }
    }

    Ok(Some((output, changed)))
}

/// A felhasznaloi `*-portals.conf` a Vellum backendre iranyitja-e a Settings
/// feluletet (`scripts/portal enable`).
fn vellum_serves_settings(config_dir: &std::path::Path) -> bool {
    let Ok(entries) = std::fs::read_dir(config_dir.join("xdg-desktop-portal")) else {
        return false;
    };
    entries.flatten().any(|entry| {
        let name = entry.file_name();
        let name = name.to_string_lossy();
        (name == "portals.conf" || name.ends_with("-portals.conf"))
            && std::fs::read_to_string(entry.path()).is_ok_and(|text| {
                text.lines().any(|line| {
                    line.trim()
                        .strip_prefix("org.freedesktop.impl.portal.Settings=")
                        .is_some_and(|value| value.trim().starts_with("vellum"))
                })
            })
    })
}

fn vars(palette: &Palette) -> Vars {
    let background = palette.color(&["BACKGROUND"], "#1e1e2e");
    let foreground = palette.color(&["FOREGROUND"], "#cdd6f4");
    let accent = palette.color(&["ACCENT", "BORDER_FOREGROUND"], "#89b4fa");
    let surface = palette.color(&["SURFACE"], "#181825");
    let muted = palette.color(&["MUTED"], "#9399b2");

    let selection = palette.color_opt(&["SELECTION"]).unwrap_or_else(|| accent.clone());
    let dark_background =
        palette.color_opt(&["DARK_BACKGROUND"]).unwrap_or_else(|| background.clone());
    let lighter_background =
        palette.color_opt(&["LIGHTER_BACKGROUND"]).unwrap_or_else(|| surface.clone());
    let red = palette.color(&["RED"], "#ff5449");

    // A destruktiv/hiba szinek megtartjak a voros arnyalatot, de kovetik a temat.
    let error_background = color::mix(&red, &foreground, 55);
    let error_foreground = color::mix("#690005", &background, 70);

    // Vilagos akcentuson sotet, sotet akcentuson vilagos felirat.
    let accent_foreground =
        if color::luminance(&accent) >= 145 { background.clone() } else { foreground.clone() };

    let mut vars = Vars::new();
    vars.insert("BACKGROUND".into(), background);
    vars.insert("FOREGROUND".into(), foreground);
    vars.insert("ACCENT".into(), accent);
    vars.insert("SURFACE".into(), surface);
    vars.insert("MUTED".into(), muted);
    vars.insert("SELECTION".into(), selection);
    vars.insert("DARK_BACKGROUND".into(), dark_background);
    vars.insert("LIGHTER_BACKGROUND".into(), lighter_background);
    vars.insert("ERROR_BACKGROUND".into(), error_background);
    vars.insert("ERROR_FOREGROUND".into(), error_foreground);
    vars.insert("ACCENT_FOREGROUND".into(), accent_foreground);
    vars
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_vellum_settings_backend_is_detected_from_portals_conf() {
        let root = std::env::temp_dir().join(format!("vellum-gtk-portal-{}", std::process::id()));
        let dir = root.join("xdg-desktop-portal");
        let _ = std::fs::remove_dir_all(&root);
        assert!(!vellum_serves_settings(&root));

        std::fs::create_dir_all(&dir).unwrap();
        let conf = dir.join("hyprland-portals.conf");
        std::fs::write(&conf, "[preferred]\ndefault=hyprland;gtk\n").unwrap();
        assert!(!vellum_serves_settings(&root));

        std::fs::write(&conf, "[preferred]\norg.freedesktop.impl.portal.Settings=vellum\n")
            .unwrap();
        assert!(vellum_serves_settings(&root));
        let _ = std::fs::remove_dir_all(&root);
    }
}
