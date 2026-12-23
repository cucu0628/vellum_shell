# Vellum Shell website

This orphan branch holds the website served at <https://vellum.asked.hu>. It
shares no history with `main`; the shell itself never sees these files.

```text
build.py                 Builds docs/ from src/ and the shell on origin/main
src/
├── index.html           Front page, built around a working model of the shell
├── home.css, home.js    Front page and 404 only
├── guide.template.html  Layout of every guide page (nav, contents, pager)
├── guide/*.md           The guide, one Markdown file per page, with front matter
├── media/               Screenshots and videos recorded from a real shell
├── fonts/               OpenMono Kinky and Cormorant Garamond italic, subset WOFF2 (OFL)
├── partials/            <head>, top bar and footer shared by every page
├── style.css            Layout and components; colours are CSS variables
├── theme.js             Palette as variables, remembered choice, no flash on load
├── site.js              Theme menu, gallery, videos, slider, guide navigation
├── splash.js            Loader: the shell's splash screen, once per session
├── 404.html
└── favicon.svg
docs/                    Built site that GitHub Pages serves (do not edit by hand)
```

## What comes from `main`

The build reads two paths from `origin/main` with `git archive`:

| Source on `main` | Becomes |
| --- | --- |
| `themes/*/theme.conf` | `docs/themes.js`, the palettes behind the theme switcher |
| `assets/` | `docs/assets/`, the screensaver previews and the logo |

A new theme on `main` shows up in the switcher after the next build. Its
screenshot for the gallery has to be recorded and added to `src/media/themes/`.

## Front page

The front page is built around a working model of the shell: a bar whose clock,
sound and bell open their panels, a launcher that searches and does sums, a
clipboard, notifications to clear and a lock screen. It is plain HTML in
`index.html` (each `.pop` is a panel, `data-open` names the panel a button opens)
with its behaviour in `home.js`; the track, weather, messages and readings are
made up. Inside `.screen` every colour is the theme's own palette, so a new theme
recolours it by itself. Outside it a theme sets two colours in
`style.css`, which the top bar uses on every page: `--wall-of`, the pale page, and `--pigment-of`, the desktop, the
buttons and the command, dark enough for white text at 4.5:1. A theme without
them gets both mixed from its accent.

Below it: two terminals to compare, Settings, three recordings of the real shell,
the screensavers (the one in season is marked) and the installer. The guide's
chapters at the end are written by `build.py` from their front matter. The 404 is
the same screen with the launcher open. Both pages use `home.css` and `home.js`
on top of `style.css`; the guide loads neither. The type is the shell's own: OpenMono Kinky for all text (it is `--sans` and
`--mono` in `style.css`) and Cormorant Garamond italic, the face the wallpaper
picker names its paintings in, for headings (`--serif`). Both are self-hosted
in `src/fonts/` as WOFF2 subsets (Latin with Latin-1 and Extended-A, arrows, box drawing and
typographic punctuation the pages use, and the triangles of the guide's diagram), made with `fontTools.subset` from the
OpenMono v1.001 release and the Cormorant Garamond variable italic. Add a glyph
to the subset before using a new symbol in the text.

## Guide pages

Each `src/guide/<slug>.md` becomes `/guide/<slug>.html` (`index.md` is
`/guide/`). The front matter orders and groups the sidebar:

```markdown
---
title: Installation
nav: Installation          # optional shorter sidebar label
description: One sentence under the title and in search results.
group: Get started         # sidebar group, in order of first appearance
order: 2                   # position in the sidebar and the pager
---
```

Markdown supports tables, fenced code, `!!! note "Title"` admonitions and raw
HTML (for `<figure>` and `<video>`).

The page is laid out like a book: numbered chapters (from `order`), the text at
a reading measure, and a right margin for annotations. On wide screens a note
becomes a gloss in that margin, so place it right after the paragraph it
belongs to, not at the end of a section. An image alone in its paragraph becomes
a figure whose alt text is the caption; figures take the margin's width too.

## Media

Everything in `src/media/` shows the real shell. It was recorded in a sandbox,
never on the live desktop:

- a headless KWin (`kwin_wayland --virtual`, 1600x900) running a nested
  Hyprland with its own runtime directory, session bus and no system bus;
- a `git archive` copy of the repository, and a backend started with
  `VELLUM_SHELL_DIR`, `VELLUM_GREETER_DIR` and `VELLUM_NO_SIDE_EFFECTS`;
- `USER=vellum`, so the lock screen shows no real account name;
- a private PipeWire with null sinks only (WirePlumber's ALSA and Bluetooth
  monitors off), so the audio popup and the music-reactive wallpapers have a
  stream without a sound card;
- input from a small Wayland client on the virtual-keyboard and
  virtual-pointer protocols;
- stand-ins where the sandbox lacks a tool: a `qalc` for the calculator, and a
  `scripts/doctor` that reports a finished install (only the optional screen
  freeze missing) for the Welcome window and the installer video, which is
  `./install.sh --demo` in kitty.

Frames were taken with `grim` at 30 fps and encoded to VP9 WebM and H.264 MP4.
Fedora ships no libx264, so the MP4s use `libopenh264` at a fixed bitrate. The
wallpapers are public-domain paintings, renamed `Artist - Title.jpg` so the
picker names them; `media/wallpapers/` holds them bare, 2000 px wide (Vice
Sunset's 1920 px), one per theme, for the loader. The player is a stand-in that
announces itself over MPRIS exactly like [Hibiki](https://github.com/cucu0628/Hibiki),
with a track and cover from its library; the notifications are made up.

| Media | Shows |
| --- | --- |
| `themes/<slug>.jpg`, `-sm.jpg` | Each theme on a full desktop, for the gallery |
| `shots/` | Launcher, dashboard, notifications, clipboard, audio, Welcome, the Settings pages, terminals |
| `video/hero-themes` | Every theme in turn (not used at the moment) |
| `video/launcher`, `lock`, `live-wallpapers` | The feature sections |
| `video/studio-themes`, `studio-wallpapers` | The wallpaper and theme picker |
| `video/install` | `./install.sh --demo` |

## Loader

`splash.js` and `partials/splash.html` replay the shell's splash screen
(`features/splash/` on `main`) on the first page of a browser session: the paper
spreads like ink from black, the logo is written in two strokes inside an
ensō, and once the fonts and the hero poster have loaded the paper tears open
from the centre. The paper is a WebGL port of `splash-ink.frag`; without WebGL
it fades instead. `theme.js` decides before the first paint (never with reduced
motion); any click, key or scroll skips it. `?splash` forces it, and
`?splash=<ms>` freezes it at that point of the timeline for inspection.

## Building

```bash
python3 -m pip install --user markdown   # the only dependency
python3 build.py                         # fetch origin/main, rewrite docs/
python3 -m http.server -d docs           # preview on http://localhost:8000
```

`--no-fetch` uses the local `origin/main`; `--ref <branch>` builds from another
branch. While the content describes commits that are not pushed yet, build
from the local branch with `--ref main --no-fetch`, and push `main` before the
site, or the footer's revision link points at a commit GitHub does not have.

After a change, rebuild and commit:

```bash
python3 build.py && git add -A && git commit -m "Rebuild the site" && git push
```

## Pages settings

Settings → Pages: **Deploy from a branch**, branch `gh-pages`, folder `/docs`,
custom domain `vellum.asked.hu`, **Enforce HTTPS**. DNS: `vellum` CNAME
`cucu0628.github.io.`

## Themes on the site

The page uses the shell's palettes directly: `theme.js` turns the theme.conf
values into CSS variables. Text variants (`--muted-text`, `--accent-text`) are
pulled towards the foreground until they reach a 4.5:1 contrast, because a
desktop palette may use `MUTED` as a decoration colour. The choice is stored in
`localStorage`, followed by other open tabs, and `?theme=<slug>` previews a
theme without remembering it.
