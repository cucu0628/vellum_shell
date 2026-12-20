# Vellum Shell

Vellum Shell is an ink-inspired desktop shell for
[Quickshell](https://quickshell.outfoxxed.me/) and Hyprland. It provides a
multi-monitor top bar, application launcher, notification center, media
dashboard, system controls, appearance management, and a separate Wayland
session lock.

The project targets Arch Linux, CachyOS, and Fedora Linux with Hyprland 0.55 or
newer. It uses Hyprland's native Lua configuration API and assumes Kitty for
terminal helpers.

## Preview

![Vellum Shell desktop preview](assets/Overview.png)

## Features

- Per-monitor wallpaper layers and top bars with Hyprland workspaces.
- MPRIS media status, Cava visualization, clock, network, VPN, audio,
  notifications, system tray, system monitor, optional battery status, and
  power controls.
- Application launcher with desktop-entry search and frecency ranking. One
  prefix-free field searches applications, shell actions (lock, shutdown,
  appearance, screenshot) and emoji at once, and evaluates anything that looks
  like a maths expression.
- Launcher project mode (`>`) for directories under `~/Projects`.
- Terminal desktop entries (`Terminal=true`, such as Neovim or btop) open in the
  default terminal instead of being started without a TTY. Settings > Default
  apps picks it from the installed `TerminalEmulator` entries and stores it as
  the first line of `~/.config/xdg-terminals.list` (the xdg-terminal-exec list);
  without one, Kitty is used. GLib launches (`xdg-open`, file managers) only read
  that list through `xdg-terminal-exec`; without it they fall back to their own
  order, which skips Kitty and picks e.g. Konsole. The floating helpers (btop, installers, About)
  stay on Kitty.
- Clipboard history with text and image previews, activation, and deletion.
- Notification server with toasts, history, actions, unread state, and DND.
  History and DND survive a shell restart (kept in `$XDG_RUNTIME_DIR`, so
  they are gone after logging out); restored entries have no actions.
- Notification center grouping per application, with collapsible groups,
  per-group unread counts, and per-group clearing.
- Media dashboard: an album-art player above a compact calendar, weather, and system statistics row.
- Google Calendar events in the calendar card and its expanded view, after a
  one-click sign-in on the Settings Calendar page (read-only access).
- PipeWire audio mixer, NetworkManager controls, volume OSD, and Polkit agent.
- NetworkManager secret agent: Wi-Fi, WEP, 802.1X and PPPoE passwords are asked
  in a shell dialog instead of through `nm-applet`. Passwords saved "for this
  user only" go to the keyring under the same attributes `nm-applet` uses, so
  existing ones keep working.
- Settings Sound page: default output and input, volume and mute, moving an
  application to another device, and sound card profiles (HDMI or analog,
  stereo or surround, Bluetooth codecs).
- Optional `xdg-desktop-portal` backend in place of `xdg-desktop-portal-gtk`:
  file and "Open with" dialogs, permission, account, launcher and wallpaper
  prompts drawn by the shell, plus notifications, idle and suspend inhibitors,
  e-mail, and the appearance settings apps read for dark mode and accent color.
  While the shell is not running, the GTK dialogs open instead.
- Removable-device popup with mount, unmount, open, and safe power-off actions.
- Full-screen wallpaper and theme pickers on a paint-swatch fan, including an
  optional wallpaper-derived palette and live, music-reactive wallpapers. Themes preview live on the running shell
  and are written out once you settle.
- Screenshots with hyprscreenshot: an annotated region or monitor selection, or the focused window or screen in one key press.
- Multi-monitor Wayland lock screen with PAM authentication.
- Settings application in a real resizable window, with Hyprland display
  arrangement, tiling and decoration, input devices, Wi-Fi (including WPA-Enterprise
  sign-in such as eduroam), saved network profiles (autoconnect, static IPv4
  address, DNS), Bluetooth adapter, pairing
  and paired devices, a drag-and-drop top-bar layout editor, default applications, system diagnostics, XDG autostart
  entries, systemd user services, desktop preferences, and searchable
  keybindings. Every bar module can be reordered, moved between the left,
  center and right zones, or hidden.
- Searchable Launcher actions for guided package, AUR/COPR, web app, and terminal
  app installation and removal.
- Plugins: folders in `plugins/` with a `plugin.json` manifest (id, name,
  version, author, description) and QML entry points for background work, a
  top-bar module, and their own settings. Settings > Plugins turns each one on
  or off; new plugins start off. See [`plugins/README.md`](plugins/README.md).

Popups are loaded on demand and coordinated so that overlapping shell surfaces
do not remain open at the same time.

## Requirements

### Core

- A Wayland session running Hyprland.
- Quickshell with Hyprland, PipeWire, MPRIS, notifications, system tray, PAM,
  Polkit, UPower, and Wayland support.
- PipeWire, NetworkManager, and udisks2.
- Rust (`cargo`) to build the backend. The shell starts without it, but with no
  theming and no system state.
- [Inter](https://rsms.me/inter/) for the shell text (`inter-font` on Arch,
  `rsms-inter-fonts` on Fedora).
- The [OpenMono](https://github.com/anomalyco/openmono) fonts: `OpenMono Nerd`
  for the icons and `OpenMono Kinky` for the lock screen and greeter. Neither
  distribution packages them, so `install.sh` puts release v1.001 into
  `~/.local/share/fonts/OpenMono`.
- Standard command-line tools such as `bash`, `hyprctl`, and `jq`. The backend
  reads NetworkManager and udisks2 over D-Bus, so `ip`, `lsblk`, `udisksctl`,
  `curl`, and `matugen` are no longer needed. Two tools are still required:
  the backend uses `nmcli` for Wi-Fi scanning and connection changes, and `jq`
  is used by the screenshot and lock-screen helper scripts.

### Feature dependencies

Some features remain usable when their optional tool is missing, while others
require the corresponding command:

| Feature | Commands |
| --- | --- |
| Launcher calculator | `qalc` |
| Media position control | `gdbus` |
| Settings sound card profiles | `pw-dump`, `wpctl` |
| Moving an application to another output | `pactl` (`libpulse` on Arch, `pulseaudio-utils` on Fedora) |
| VPN plugin password prompts (OpenVPN, OpenConnect) | `nm-applet` (optional, not started by default) |
| Audio visualization | `cava` (optional) |
| Battery status | UPower daemon (optional) |
| AI usage panel | The signed-in CLI of each provider shown: `claude`, `codex`, `agy` (Antigravity), `gh` (GitHub Copilot); custom providers need only their own command |
| Weather | Internet access to Open-Meteo (the backend does the request) |
| Google Calendar | A browser for sign-in and a one-time Desktop OAuth client from Google Cloud Console |
| Screenshot capture | `hyprscreenshot` (freezes the screen, selects, annotates, copies and saves), `hyprctl`, `jq` |
| Screenshot extras | `wl-copy` (copy to the clipboard), `notify-send`; `tesseract` for text recognition in the selection |
| Interactive utility scripts | `fzf`, Kitty |
| Package management | `pacman` plus `paru`/`yay` on Arch; `dnf` plus its COPR plugin on Fedora |
| Power profiles | `powerprofilesctl` or a compatible PPD D-Bus service |
| Settings default applications | `xdg-mime` from `xdg-utils`; `xdg-terminal-exec` so GLib apps (`xdg-open`, file managers) honour the default terminal |
| Settings user services | A reachable systemd user manager |
| Settings > Network | NetworkManager (`nmcli`) and the Vellum daemon |
| Settings > Bluetooth | BlueZ (`bluetoothctl` acts as the pairing agent) |
| Removable devices | `util-linux`, `udisks2`, `xdg-utils` |

The package helpers detect Arch/CachyOS or Fedora at runtime. The community
package action uses the AUR through `paru`/`yay` on Arch and enables a selected
COPR before installing on Fedora. Hyprland integration uses the native Lua API
introduced in Hyprland 0.55 (`hl.config(...)`, `hl.bind(...)`, and `hl.dsp.*`).

## Installation

One command clones the repository to the path the shell expects and starts the
interactive installer:

```bash
curl -fsSL https://raw.githubusercontent.com/cucu0628/vellum_shell/main/install.sh | bash
```

From an existing clone, run it directly:

```bash
cd "$HOME/.config/quickshell/vellum_shell"
./install.sh
```

In a terminal the installer is interactive and uses
[gum](https://github.com/charmbracelet/gum) (it offers to install it first and
falls back to plain prompts without it). A checklist menu asks which parts to
set up (arrows move, space or `x` toggles, Enter continues) —
packages, the backend, the Hyprland modules, external themes, the lock-screen
PAM module, system services, and optionally the Zen Browser theme and the
greetd login screen — then checks every prerequisite, shows the plan, and asks
for confirmation before it touches anything. Quiet steps run behind a spinner
and write their output to `~/.cache/vellum-shell/install-*.log`; a failing step
prints the end of that log. The package step stays live in the terminal, and
AUR packages keep their usual review prompt.

`--demo` is for trying the installer out: it runs the full interactive flow
(component picker, plan, confirmation, steps, summary) but every step is
simulated. It never calls `sudo` or a package manager; it only compares the
package list with what is installed and ends with the real `scripts/doctor`
report. Without gum it offers to download the official release into
`~/.cache/vellum-shell/gum` for that run instead of installing it system-wide.

The installer is safe to re-run: anything already in place is skipped. Useful
flags:

```bash
./install.sh --dry-run                # check and print the plan, change nothing
./install.sh --demo                   # click through the whole installer; every step is simulated
./install.sh --yes                    # no questions, default components
./install.sh --only backend,theming   # just these parts
./install.sh --with-greeter --with-zen
./install.sh --yes --keyboard hu      # keyboard layout without the question
curl -fsSL …/install.sh | bash -s -- --yes   # flags through the one-liner
```

The preflight stops the run before it has touched the system if, say, the Rust
toolchain is too old or no Hyprland Lua config exists. It also reports what it
will *not* do: if you already have your own module under one of Vellum's
names in `~/.config/hypr/` (`bindings.lua`, `autostart.lua`, `defaults.lua`,
`rules.lua`, `alt-tab.lua`), yours is kept and Vellum's version is skipped, so
the shell could come up without its key bindings. The notice is repeated at the end of
the run, together with the `scripts/doctor` report described below.

`./setup.sh` is kept as an alias of `./install.sh` and accepts the same flags,
including the older `--skip-packages` and `--packages-only`.

### Welcome window and setup check

`scripts/doctor` lists what Vellum needs and what is missing: essentials
(Hyprland, Quickshell, the backend and its service, the symbol font,
NetworkManager, PipeWire), optional features (screenshots, the audio spectrum,
the calculator, power profiles, …), and configuration (wallpaper, the Hyprland
modules, the PAM module, the kitty and GTK themes). Each missing item comes
with the command that fixes it. It only reads; `--json` prints the same report
as a single JSON document.

The shell shows the same report in its Welcome window. It opens on first login
and afterwards only when something *required* is missing (a switch in the
window turns that off). It also offers the first steps — choosing a wallpaper
or theme, the key bindings, settings. **Fix** runs the suggested command in your
terminal and re-checks when it finishes; **Run installer** opens the
interactive installer. Open it any time from the launcher (`welcome`) or with:

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call welcome open
```

The setup preserves a valid existing wallpaper selection. If none exists, put
an image in the wallpaper directory; the shell selects the first image:

```bash
cp your-wallpaper.png "$HOME/Pictures/wallpapers/"
```

The setup installs `~/.config/hypr/autostart.lua`. It starts the shell
immediately in a running Hyprland session and automatically on later sessions,
and exports the session environment to systemd and D-Bus
(`dbus-update-activation-environment --systemd --all`) so portals and the
backend see it. When they exist, it also runs `~/.local/bin/session-theme-handoff
hyprland` first and starts the `hyprland-session.target` user unit afterwards.
`nm-applet` is no longer started: the shell is NetworkManager's secret agent and
asks for Wi-Fi, 802.1X and PPPoE passwords in its own dialog. The agent is
registered only while the shell runs, so without it `nmcli --ask` or `nm-applet`
can still answer. VPN plugins with their own password dialog (OpenVPN,
OpenConnect) are left to `nm-applet`; uncomment its line in `autostart.lua` if
you use one.

Restart an already running instance with:

```bash
~/.config/quickshell/vellum_shell/scripts/theme-refresh
```

The installer detects Arch/CachyOS and Fedora automatically. On Fedora they use
DNF and enable the `lionheartp/Hyprland` COPR recommended by Hyprland upstream.
Vellum needs Hyprland 0.55 or newer with its Lua configuration API. Fedora 44
and newer provide Quickshell directly. The installer keeps an existing
PPD-compatible power-profile service; otherwise it installs Fedora's default
`tuned-ppd`. DNF weak dependencies are disabled so the Hyprland package cannot
pull in another panel or launcher such as nwg-panel or Wofi. The package
installer passes only missing RPMs to DNF, avoiding an unrelated desktop or KDE
upgrade during setup. It targets regular DNF-based Fedora installations;
Fedora Atomic variants require their packages to be layered separately before
running `./install.sh --skip-packages`.

### Removing it again

`scripts/uninstall` reverses what the setup installed: the systemd user service
and the `vellum` binary, the generated Hyprland modules, the `require` lines it
appended, the include/import lines it added to `kitty.conf`, `gtk.css`, and
`btop.conf`, the qt6ct palette and portal environment, and the generated Neovim
colorscheme with its LazyVim spec. It is also the ownership manifest — anything not listed there was
yours before the install and is left alone, including the repository, your
wallpapers, and your screenshots.

```bash
scripts/uninstall --dry-run     # show what would be removed
scripts/uninstall               # remove it
scripts/uninstall --with-greeter --purge-state
```

Config files you had modified yourself (your own `bindings.lua`, a `colors.lua`
that is not ours) are reported and kept.

## Usage

Bar items open their related surfaces on the selected monitor. Every major
surface is also exposed through Quickshell IPC, making it straightforward to
bind shell actions in Hyprland.

The general command format is:

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call TARGET METHOD
```

### IPC reference

| Target | Methods |
| --- | --- |
| `settings` | `toggle`, `open`, `close` |
| `welcome` | `toggle`, `open`, `close`, `recheck` (runs `scripts/doctor` again) |
| `menu` | `toggle`, `open`, `close` (alias of `settings`) |
| `launcher` | `toggle`, `open`, `close` |
| `clipboard` | `toggle`, `open`, `close` |
| `style` | `theme`, `wallpaper`, `close` |
| `power` | `toggle`, `open`, `close` (alias of `settings`) |
| `notifications` | `toggle`, `dnd`, `close`, `clear`, `grouping`, `expand`, `collapse` |
| `audio` | `toggle`, `open`, `close`, `volumeUp`, `volumeDown` (5% steps), `mute`, `micMute` |
| `brightness` | `up`, `down` (5% steps on the built-in display; no-op without a backlight) |
| `media` | `toggle`, `open`, `close`, `calendar`, `weather` (open with that card expanded), `playPause`, `next`, `previous`, `volumeUp`, `volumeDown` (the active player's own volume); `overview` and `player` are kept as aliases of `open` |
| `network` | `toggle`, `open`, `close` |
| `bluetooth` | `toggle`, `open`, `close` |
| `vpn` | `toggle`, `open`, `close`, `connect`, `disconnect`, `app` |
| `removable` | `toggle`, `open`, `close` |
| `lock` | `lock`, `suspend` (locks first and waits for compositor confirmation) |
| `about` | `toggle`, `open`, `close` (a floating kitty window running Fastfetch) |
| `screenshot` | `capture`, `window`, `workspace`, `region` |
| `screensaver` | `start`, `stop`, `toggle` |
| `gameMode` | `toggle`, `on`, `off`, `auto` (drop the manual choice), `status` |
| `plugins` | `list` (one `id<TAB>on/off/invalid<TAB>version<TAB>error` line per plugin), `enable ID`, `disable ID`, `toggle ID`, `rescan`, `settings ID` |

Every overlay opens on the focused monitor and closes the others, because they
all go through `app/PopupCoordinator.qml`. `about` is the one exception: it is
not an overlay but a real window -- Hyprland floats a centred kitty running
Fastfetch -- so opening it only closes the overlays that would cover it.

The setup installs these bindings in `~/.config/hypr/bindings.lua` using the
native Hyprland Lua API. It loads after Hyprland's example config, so the
window management keys stay as they are there:

| Keys | Action |
| --- | --- |
| `SUPER + SPACE`, `ALT + SPACE` | Launcher |
| `SUPER + V` | Clipboard (replaces the example's float toggle) |
| `SUPER + D` | Dashboard (media, weather, calendar) |
| `SUPER + A` | Audio |
| `SUPER + N` / `SUPER + SHIFT + N` | Notifications / do not disturb |
| `SUPER + ,`, `SUPER + X` | Settings |
| `SUPER + Y` / `SUPER + SHIFT + Y` | Wallpaper / theme picker |
| `SUPER + ALT + L` | Lock screen |
| `PRINT` / `CTRL + PRINT` / `ALT + PRINT` | Region / screen / window screenshot |
| `SUPER + M`, `CTRL + ALT + DELETE` | System monitor (btop in a floating terminal; replaces the example's exit bind) |
| `ALT + TAB` / `ALT + SHIFT + TAB` | Next / previous window on the current workspace (`alt-tab.lua`) |
| `SUPER + Z` / `SUPER + SHIFT + Z` | Superwhisper dictation / cancel, only when `~/.local/bin/superwhisper` exists |

Each one is a plain IPC call, for example:

```lua
local shell = [[quickshell ipc --path "$HOME/.config/quickshell/vellum_shell/shell.qml" call]]
hl.bind("SUPER + space", hl.dsp.exec_cmd(shell .. " launcher toggle"))
```

The same file takes over the media, volume and brightness keys. The volume keys
call `wpctl` directly in 3% steps (capped at 100%) and the brightness keys call
`vellum call brightness step`, so both keep working while the shell restarts;
the shell shows the OSD from the change itself. The play, pause, next and
previous keys go to the shell's active player, so `playerctl` is not needed;
`CTRL` with the volume keys steps that player's own volume (`CTRL + F3` and
`CTRL + F2` do the same, for keyboards that sometimes drop the Fn key). All of
them work on the lock screen.

Next to the bindings, the setup installs three more modules, loaded before the
generated ones so Vellum Settings still overrides them:

- `defaults.lua`: input (the keyboard layout follows `localectl`, numlock on,
  tap-to-click and natural scrolling on touchpads), 5 px gaps, 12 px rounding,
  blur, faster animations, no Hyprland logo, and `QT_QPA_PLATFORMTHEME=qt6ct`
  when the qt6ct plugin is installed, so Qt apps take the Vellum palette.
- `rules.lua`: window rules for common tools (calculators, Nautilus, Bluetooth
  and network settings, Picture-in-Picture), terminal and VS Code opacity,
  Steam and the Epic Games Launcher, and no layer fade on the bar.
- `alt-tab.lua`: `ALT + TAB` in most-recently-used order, limited to the current
  workspace (or the special workspace when one of its windows has focus).

The interactive installer also asks for the keyboard layout (offering the
current one), or takes it from `--keyboard hu` (several: `--keyboard us,hu`).
The answer is stored like any other Settings value, as `input:kb_layout` in
`~/.config/hypr/vellum-settings.json`, so it lands in `vellum_tuning.lua`, wins
over the system layout from `defaults.lua`, and shows up in Settings → Input.

### Game mode

Game mode switches on by itself while a fullscreen window is visible on any
monitor, or while a known game window is visible even when it is windowed
(`steam_app_*`, gamescope, Minecraft, Wine `.exe` windows). It switches on at
once and off only after 4 seconds without a game on screen, so moving the mouse
to another window or a quick trip to another workspace does not flip it. The
visibility check is one `hyprctl` query on window and workspace events, and it
only runs while a fullscreen or game window exists at all. The launcher's
"game mode" action and `gameMode toggle` switch it by hand; a manual "off"
lasts until that game leaves fullscreen.

While it is on:

- Hyprland animations, blur and shadows are turned off live through
  `hypr.gameMode`. The daemon keeps the previous live values (also in
  `$XDG_RUNTIME_DIR/vellum-game-mode.json`, so a daemon restart cannot lose
  them) and restores them afterwards. Your config files are not touched.
- Notifications wait in the notification centre; critical ones still appear.
  The bar's bell becomes a gamepad.
- cava, the system statistics and the live wallpaper's audio analysis pause,
  unless the panel that shows them is open.
- The screensaver stays off, because a controller is not keyboard or mouse input.

The launcher and the clipboard history open as a detached card when a
fullscreen window covers the bar, instead of hanging under a bar that is not
there. Settings → System → Game mode turns automatic detection, the Hyprland
part and the notification hold on or off (`gameMode` in `settings.json`; a
`windowClasses` regular expression replaces the default game list).

Separately from game mode, `scripts/shell-run` asks rtkit for nice −10 on the
shell's main, render, QML and Wayland threads, so the bar and popups stay
responsive while a game or a build saturates the CPU. `VELLUM_SHELL_NICE=0`
turns this off; without rtkit the shell simply runs at normal priority.

### Desktop portal

The daemon can serve the `xdg-desktop-portal` interfaces that
`xdg-desktop-portal-gtk` would otherwise provide. `xdg-desktop-portal-hyprland`
keeps screenshots, screen sharing (OBS, browsers) and global shortcuts, and the
`xdg-desktop-portal` frontend itself stays.

| Interface | What the shell does |
| --- | --- |
| FileChooser | Open, save, and folder dialogs with places, file-type filters, and previews |
| AppChooser | The "Open with" list, with the last-used app first; follows the app list while it is open |
| Access | Permission prompts, including their checkbox and drop-down choices |
| Account | Shows the user name and picture before an app receives them |
| DynamicLauncher | Install prompt for web apps and launchers, with an editable name and the icon |
| Wallpaper | Optional preview; the image is copied to `~/Pictures/wallpapers` and applied, recomputing the palette when the dynamic theme is active |
| Notification | Forwarded to the shell's notification server; buttons and the default action go back to the app |
| Inhibit | Idle inhibitors pause the screensaver and the automatic lock, suspend inhibitors take a logind sleep lock, session monitors follow logind `LockedHint`. Logout and user-switch flags are only recorded |
| Email | Starts the default mail client through `xdg-email` |
| Settings | `org.freedesktop.appearance` (dark or light, accent color, contrast) from the active theme, and the GNOME interface, font, sound, and accessibility keys from GSettings, with change signals |
| Print | Passed to `xdg-desktop-portal-gtk`, which starts only when an app prints |

The file chooser covers Flatpak apps, Chromium and Electron apps, and Zen or
Firefox with `widget.use-xdg-desktop-portal.file-picker` set to `1`. Native GTK
apps use it only with `GTK_USE_PORTAL=1` (GTK 3) or `GDK_DEBUG=portals` (GTK 4).
Qt apps keep their own dialog while `QT_QPA_PLATFORMTHEME` is `qt6ct`.

```bash
scripts/backend-install  # the daemon needs the portal module
scripts/portal enable    # register it and restart xdg-desktop-portal
scripts/portal status
scripts/portal disable   # back to the GTK portal
```

`enable` needs no root. It writes `vellum.portal` and a D-Bus activation file
that starts `vellum-shelld.service` under `$XDG_DATA_HOME`, and a marked block
in `$XDG_CONFIG_HOME/xdg-desktop-portal/<desktop>-portals.conf` with
`default=hyprland;vellum;gtk` and the Settings and Access interfaces set to
`vellum`. Lines it replaces stay in the file as marked comments, and `disable`
restores them. Because the frontend asks every installed backend for Settings,
`enable` also writes a user copy of `gtk.portal` without the Settings
interface, so the GTK portal no longer starts at login. Finally it restarts
`xdg-desktop-portal` and stops the running GTK portal. A line written by the
former `scripts/filechooser-portal` is replaced on `enable`.

`xdg-desktop-portal` picks a backend once, at start-up, so the daemon keeps the
portal name for as long as it runs. Dialogs go to the shell while it is
subscribed. Otherwise, and also when the shell goes away during a request, the
daemon passes the call unchanged to `xdg-desktop-portal-gtk`; a wallpaper
preview has no GTK equivalent and fails instead. Only the portal frontend may
call the backend. While the daemon serves Settings, a theme change no longer
restarts the GTK portal: apps receive the new color scheme and accent through
`SettingChanged`.

In the file dialog, the arrow keys move, Enter opens a folder or accepts,
Backspace or Alt+Up goes to the parent folder, and typing jumps to a matching
name. Ctrl+L edits the path (`~` and relative paths work), Ctrl+H shows hidden
files, and Ctrl+A selects everything when the app allows several files. Saving
over an existing file asks first.

### Screensaver

Settings → System → **Screensaver after inactivity** starts an ASCII animation
on every monitor after 1–30 minutes without input (off by default). Any key
press, click or mouse movement ends it; that first input does not reach the
application underneath. The mouse pointer is hidden while it runs
(`scripts/screensaver-cursor` toggles Hyprland's `cursor:invisible` and restores
the previous value afterwards; a small watcher started through Hyprland also
restores it if the shell dies while the screensaver runs).

| Christmas | New Year's Eve |
| --- | --- |
| ![Christmas screensaver: a turning ASCII fir tree in falling snow](assets/screensaver/christmas.gif) | ![New Year's Eve screensaver: ASCII fireworks over a city skyline](assets/screensaver/newyear.gif) |
| **Summer** | **Autumn** |
| ![Summer screensaver: an ASCII sunset over the sea](assets/screensaver/summer.gif) | ![Autumn screensaver: a glowing carved pumpkin and falling leaves](assets/screensaver/autumn.gif) |
| **Shapes** | |
| ![Shapes screensaver: a morphing 3D form drawn in ASCII](assets/screensaver/shapes.gif) | |

**Orbit across monitors**, recorded as two side-by-side screens. The planet
sits on the boundary and the comet crosses from one screen to the other:

![Orbit screensaver spanning two monitors](assets/screensaver/orbit.gif)

The previews play the scenes about three times faster than real time.

**Screensaver theme** picks the scene:

| Theme | Scene |
| --- | --- |
| Shapes (default) | A 3D form morphs between droplets, a knot, a lattice and a gem, in the active theme's colours |
| Christmas | A turning fir tree with baubles and a star, snowfall and snowdrifts |
| New Year's Eve | Fireworks over a city skyline with lit windows |
| Winter | A six-armed ice crystal in falling snow |
| Valentine's Day | A beating 3D heart with rising `<3` |
| Easter | A painted egg with zig-zag bands, falling petals and grass |
| Summer | Sunset over the sea: waves, the sun's glitter path, gulls and clouds |
| Autumn | A carved, glowing pumpkin, falling leaves and two bats |
| Orbit across monitors | One picture over all monitors: a ringed planet on the centre of the combined desktop, an orbiting moon, a comet crossing every screen and a drifting starfield |

Every other theme draws each monitor on its own. Orbit lays its scene over the
rectangle that encloses all monitors, so the picture continues across the
boundary; Automatic never picks it.

**Automatic by season** chooses one when the screensaver starts:

| Dates | Theme |
| --- | --- |
| 1 Jan – 6 Jan | New Year's Eve |
| 7 Jan – 6 Feb | Winter |
| 7 Feb – 15 Feb | Valentine's Day |
| 16 Feb – 19 Mar | Winter |
| 20 Mar – 31 May | Easter |
| 1 Jun – 31 Aug | Summer |
| 1 Sep – 30 Nov | Autumn |
| 1 Dec – 26 Dec | Christmas |
| 27 Dec – 31 Dec | New Year's Eve |

The seasonal themes use their own colours. `features/screensaver/ScreensaverThemes.js`
holds their palettes and this calendar.

It needs no terminal or idle daemon: `features/screensaver/` is a Quickshell
overlay rendered by two fragment shaders, so it costs nothing until it starts.
It does not lock the session, and it gives way to the lock screen if that
engages. Idle inhibitors and a focused fullscreen window keep it from starting.

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call screensaver start
```

Each scene is one `shaders/<theme>.frag`, which includes the shared
`shaders/common.glsl`. The compiled `.qsb` files are checked in. After editing a
`.frag` or `common.glsl`, run
`scripts/build-shaders`, which needs the Qt 6 Shader Tools, then restart the shell
with `scripts/theme-refresh`. A live reload keeps using the shaders Qt has already
cached in the running process.

### Lock screen

The lock screen is hosted by the main shell and activated over IPC:

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call lock lock
```

It creates a secure `WlSessionLock` surface on every monitor. Locking blurs the
current desktop wallpaper behind a themed scrim instead of cutting to black, so
the transition stays continuous in both directions; without a wallpaper the
shell palette and the logo watermark stand in. Every monitor sets a large OpenMono Kinky
clock in the lower-left corner over a palette-tinted gradient; the input monitor
adds the user name and password field beneath it, the others echo the typed
characters and name the input monitor. Select the input monitor on the Settings app's System page, or
directly:

```bash
~/.config/quickshell/vellum_shell/scripts/lockscreen-monitor list
~/.config/quickshell/vellum_shell/scripts/lockscreen-monitor set HDMI-A-1
```

Authentication uses the dedicated PAM service named `vellum-shell`. The setup
installs `/etc/pam.d/vellum-shell`; no external lock-screen package is used.
When that file is missing (for example after a manual install without `sudo`),
the lock screen falls back to the system `login` service instead of refusing
every password, so a locked session can always be unlocked.

The screen also locks before the machine sleeps when something else suspends
it: closing the lid, `systemctl suspend`, or an idle daemon. While the shell
runs, the backend holds a logind delay inhibitor, locks on `PrepareForSleep`,
and lets the suspend continue once the compositor has confirmed the lock
surface, or after 4.5 seconds if the shell does not answer. Without the
daemon, only `lock suspend` locks first.

`loginctl lock-session` locks the Vellum lock screen too, so an idle daemon
such as hypridle can use `lock_cmd = loginctl lock-session`. The shell reports
its state to logind (`LockedHint`). Without an idle daemon, Settings → System →
**Lock after inactivity** locks the screen after 1–30 minutes without input
(off by default); fullscreen video and other idle inhibitors keep it awake.

If the shell crashes while the screen is locked, `scripts/shell-run` (which
`shell-start` and `theme-refresh` use) restarts it, and the new instance locks
again straight away. `vellum_tuning.lua` sets Hyprland's
`misc.allow_session_lock_restore` so that the restarted shell can take the lock
back instead of leaving the session stuck on Hyprland's fallback screen. The
supervisor gives up after five crashes within a minute.

### Login screen (greetd)

The login screen is the lock screen's own QML running as a greetd greeter:
`GreeterShell.qml` → `features/lock/GreeterRoot.qml`. It reuses the lock
background, clock, password field and ambient view, and adds the greeter-only
controls: user picker, session picker (Wayland sessions from
`/usr/share/wayland-sessions`), keyboard layout, and sleep / restart / shut down.
No X server is started; there is no SDDM involved.

greetd runs a minimal Hyprland as the greeter user with
`greeter/hyprland.lua`, which starts Quickshell and exits the compositor when
the greeter quits (greetd only starts the session after the greeter is gone).
Because it is the same compositor as your desktop, connector names match and
the greeter gets the real multi-monitor layout:

- every output gets a layer-shell surface; the password field is on the
  `lockscreen-monitor` output and the others show the ambient view, which
  mirrors the typed characters;
- only the input output takes the keyboard, so typing always lands there;
- monitor modes, positions, scale, rotation and the keyboard layout are copied
  from your live session.

```bash
~/.config/quickshell/vellum_shell/scripts/greeter-install --preview   # in your session, no root; Esc quits
~/.config/quickshell/vellum_shell/scripts/greeter-install --enable    # install and make greetd the display manager
```

Run it as your user; it asks for `sudo` itself. It copies the QML to
`/usr/share/vellum-greeter/` (plus the OpenMono Kinky and OpenMono Nerd files it uses,
because the greeter user cannot read `~/.local/share/fonts`), creates `/var/lib/vellum-greeter/`
(state) and `/var/cache/vellum-greeter/` (the greeter's own cache and the
remembered user/session), and with `--enable` writes `/etc/greetd/config.toml`
(the previous file is kept as `config.toml.before-vellum-*`), disables other
display managers and enables `greetd.service`. The switch takes effect at the
next boot or logout. Re-run it after changing the greeter QML.

The greeter cannot read `$HOME`, so everything it needs lives in
`/var/lib/vellum-greeter/`. The directory is root-owned and its files are
chowned to you, so the backend refreshes them without root:

| File | Written by |
| --- | --- |
| `theme.json`, `background.jpg` | the `greeter` theme generator, on every theme or wallpaper change |
| `layout.conf` | the `hypr` module, at daemon start and after every confirmed display change |
| `input-screen` | `scripts/lockscreen-monitor set` |

`layout.conf` is data, not Lua: the root-owned `greeter/hyprland.lua` parses it
line by line and drops anything that does not match the expected pattern, so a
user-writable file cannot run code in the greeter. Outputs that are unplugged
when the layout is captured keep their previous line.

After a successful sign-in the greeter fades to black instead of thawing, and
the console between the two compositors stays black. Hyprland prints a large
ASCII banner to its stdout, which for the greeter compositor is the VT, so
`greeter/hyprland.lua` clears the VT and hides its cursor when the greeter
starts and again just before it exits. The session command is wrapped the same
way, and its output goes to the journal (`journalctl -t vellum-session`)
instead of the TTY; without journald the session starts exactly as before.

On the desktop side `scripts/shell-start` launches `SplashShell.qml`, a small
separate Quickshell instance, as soon as Hyprland's outputs have settled
(surfaces created while the outputs are still being configured get closed). Paper spreads over the black like a drop
of ink (`features/splash/shaders/splash-ink.frag`, the same noisy edge as the
wallpaper transition), the logo is written in its two strokes inside a
brush-stroke ensō, and the name and a greeting fade in below. The main shell
calls `quickshell ipc --path <shell>/SplashShell.qml call splash dismiss` as
soon as the wallpaper is up on every output (or after 6 s); the mark lifts and
the paper tears open from the centre onto the finished desktop. The finished
mark always stays up for at least 0.7 s, and every phase is timestamped in the
instance's log (`quickshell log`, lines starting with `splash +`). It never takes
input and quits on its own after 12 s; `VELLUM_SPLASH=0` disables it. With
`effects.shaders: false` the paper fades in and out without the ink shader.

PAM uses greetd's own `/etc/pam.d/greetd`. Signing in, the power actions and
the multi-monitor layout need a real greetd boot to test; the preview never
authenticates or powers anything off.

## Appearance

The Appearance Studio is a full-screen overlay below the bar with two separate
pickers that share one paint-swatch fan: **Wallpaper** reads images from
`$HOME/Pictures/wallpapers`, **Theme** reads palettes from `themes/`. Each
commits on its own — picking a wallpaper does not touch the theme, and picking
a theme does not touch the wallpaper. The one exception is the dynamic theme:
while it is active, a new wallpaper also re-derives the palette.

`style wallpaper` and `style theme` open the matching picker, and
double-clicking the desktop wallpaper opens the wallpaper picker on the monitor
you clicked. `Tab` switches between the two.

The blades fan out from a pivot at the bottom of the screen: the focused one
stands upright and pulled out of the deck, the following ones lean to the
right, and the ones you have passed fold away to the left. The focused item's
position, name and artist (from file names written as `Artist - Title`) sit on
the left in a display serif, and the wallpaper itself fills the background.

`←`/`→` (or `H`/`L`, or the wheel) move through the fan and wrap at the
ends, `Home`/`End` jump to the first and last blade, and `Ctrl+F` or `/` filters
wallpapers by name. Clicking a blade brings it upright; clicking the upright
blade, the pivot, or pressing `Enter` applies it. `Esc` or a click on empty
space closes.

The wallpaper picker starts with four live wallpapers (experimental) that the
shell draws itself in the current theme's colours instead of showing an image:
**Silk**, still ribbons that ripple once when picked, **Horizon** and **Ensō**,
which react to music through the shared cava spectrum, and **Parallax**,
a mountain landscape whose layers shift as the pointer moves over the desktop.
Picking one only stores `wallpaper.live` in `settings.json`; the backend keeps the last
image, so the dynamic theme and the lock screen still use that. Picking an image
turns the live wallpaper off again. With no wallpaper image at all, Silk is the
built-in default background. The audio analysis runs only while a
music-reactive scene is visible or the picker is open.

Each theme blade is a paint swatch: the theme's background with an "Aa"
specimen in its foreground colour, then bands of its accent and terminal
colours toward the pivot, so neighbouring blades form concentric arcs. Behind
the fan stays your current wallpaper, and the line under the theme's name says
which one.

Browsing wallpapers changes nothing. Browsing themes only recolours the running
shell in process, so the bar above the overlay shows the candidate palette.
`Enter` writes the choice out: a wallpaper goes to the state file and the login
screen copy, a theme to the state files plus every external application palette
(GTK, kitty, btop, Neovim, icons, Zen, login screen). Closing the theme picker
any other way restores the palette you started with.

Neither change cuts over in one frame. The shell palette eases to the new
colours over 700 ms (`ThemeStore.transitionDuration`), and a new wallpaper
opens over the old one like the picker's fan: from the same pivot at the bottom
centre of each monitor, a single upright blade splits into twenty-seven that
swing open to both sides, all the way down past the pivot, and grow outward,
each carrying a rotated slice of the new image that only lines up once it
reaches its place, over 1.1 s
(`WallpaperController.transitionDuration`). When you confirm in the picker, the
fan opens inside the picker itself from the blade you chose (0.8 s), so the whole
animation stays visible, and the wallpaper behind it on that monitor switches
without a second transition. With the dynamic theme both run together, so the
bar recolours while the fan is still opening. The wallpaper effect is `core/shaders/wallpaper-fan.frag`, built by
`scripts/build-shaders` like the screensaver scenes; if it cannot load, the
wallpaper falls back to a plain crossfade, which `effects.shaders: false` in
`settings.json` also selects. External applications (GTK, kitty, Zen) still
switch when their own palette files are rewritten.

### State files

Shell preferences live in a single `settings.json` in the Vellum directory. The
Settings window writes it, and the shell watches it, so a hand edit applies
live. A missing key falls back to its default; deleting the file resets every
preference below.

```json
{
  "version": 1,
  "weather": { "location": "Budapest" },
  "lockScreen": { "monitor": "HDMI-A-1", "idleMinutes": 0 },
  "screensaver": { "idleMinutes": 5, "theme": "shapes" },
  "effects": { "shaders": true },
  "media": { "ignoredPlayers": ["Mozilla zen"] },
  "bar": { "left": [], "center": [], "right": [], "hidden": [] }
}
```

| Key | Purpose |
| --- | --- |
| `weather.location` | Location passed to Open-Meteo geocoding |
| `lockScreen.monitor` | Preferred monitor for password input |
| `lockScreen.idleMinutes` | Minutes of inactivity before the screen locks; `0` or missing means never |
| `screensaver.idleMinutes` | Minutes of inactivity before the ASCII screensaver starts; `0` or missing means never |
| `screensaver.theme` | Screensaver scene: `shapes` (default when missing), `auto`, or a theme name from `ScreensaverThemes.js` |
| `effects.shaders` | Ink shaders for wallpaper changes and the startup splash; `false` replaces both with a plain fade for slower GPUs (Settings > System > Shader effects). The screensaver always uses its shaders |
| `media.ignoredPlayers` | Media players hidden everywhere in the shell, matched by name or bus name |
| `bar` | Top-bar module order per zone |

The theme and the wallpaper stay in their own files, because the daemon commits
them as part of a theme transaction:

| File | Purpose |
| --- | --- |
| `current-theme` | Active theme slug |
| `current-wallpaper` | Absolute path to the active wallpaper |

Older versions kept each preference in its own file (`current-weather-location`,
`lockscreen-monitor`, `lock-idle-minutes`, `screensaver-idle-minutes`,
`screensaver-theme`, `media-ignore`, `bar-layout.json`). The shell moves them
into `settings.json` on start (`scripts/settings-migrate`) and removes them.

Clipboard history lives outside the repository, in
`$XDG_STATE_HOME/vellum-shell/clipboard/` (`~/.local/state/...` by default):
`index.json` describes the entries, `blobs/` holds the copied content and
`thumbs/` the image previews. It keeps the latest 100 entries plus up to 25
pinned ones, skips anything over 5 MB, and never stores content that a password
manager marks as secret (`x-kde-passwordManagerHint`).

Weather configuration uses the following precedence:

1. `WEATHER_LOCATION`
2. `weather.location` in `settings.json`
3. `Budapest`

Set `WEATHER_COORDS=latitude,longitude` to bypass location geocoding.

### Google Calendar

Settings → Calendar connects a Google account. **Sign in with Google** opens the
browser; after you approve read-only access, the events show up as dots in the
calendar card, and the expanded calendar lists the selected day's events.
Clicking an event opens it in Google Calendar. The Calendar page also chooses
which of your calendars are shown.

Google requires every desktop application to have its own OAuth client, so the
first sign-in needs a one-time setup in
[Google Cloud Console](https://console.cloud.google.com/auth/clients):

1. Create a project and enable the **Google Calendar API**.
2. In **Google Auth Platform**, fill in *Branding*, then publish the app under
   *Audience* (**In production**). In *Testing* status Google expires the
   sign-in after seven days. An unverified personal app shows a warning on the
   consent screen; continue through *Advanced*.
3. Under *Clients*, create a **Desktop app** client and paste its ID and
   secret on the Settings Calendar page.

The daemon signs in with the loopback-redirect and PKCE flow and requests only
`calendar.readonly`. The refresh token is kept in the system keyring through
the Secret Service API (GNOME Keyring or KWallet), which stores it encrypted.
Signing in fails with a clear message when no keyring is running. The plain
files hold nothing that grants access. They are created with `0600`
permissions:

| File | Contents |
| --- | --- |
| `$XDG_CONFIG_HOME/vellum-shell/google-oauth.json` | The OAuth client ID and secret, which identify the app but do not grant access to the account |
| `$XDG_STATE_HOME/vellum-shell/calendar/google.json` | The account email and which calendars are shown |

A token stored in that file by an earlier version moves to the keyring the
first time it is used. Access tokens and events are kept only in memory.
Events are synced every ten minutes while the panel or the settings page is
open, and they cover two months back and a year ahead. **Sign out** revokes
the token at Google and removes it from the keyring.

A background sync never opens a password dialog. When the keyring is locked,
the Calendar page shows **Unlock**, which asks for the keyring password once.
To avoid this after every login, give the keyring the same password as your
login. `pam_gnome_keyring` then unlocks it when you sign in.

The client can also come from `VELLUM_GOOGLE_CLIENT_ID` and
`VELLUM_GOOGLE_CLIENT_SECRET`, either in the daemon's environment or at build
time, which bakes it into the binary. The downloaded `client_secret_*.json`
file is accepted as `google-oauth.json` too.

### AI usage panel

The AI icon in the top bar opens the remaining session, weekly or monthly
allowance of your AI subscriptions. Settings → AI usage chooses which ones it
shows. Four providers are built in and need no setup beyond their own CLI
sign-in:

| Provider | Source |
| --- | --- |
| Claude Code | The usage API with the token from `claude auth login` |
| Codex | `codex app-server`, after `codex login` |
| Antigravity | `agy usage`, after `agy login` |
| GitHub Copilot | The Copilot API with the `gh auth login` token |

Claude Code and Codex are shown by default. **Add provider** takes a name and
any shell command that prints one JSON object; `remaining` or `used` can be a
fraction or a percentage, and the panel shows the first two limits:

```json
{"plan": "Pro", "status": "", "limits": [
  {"label": "Monthly", "remaining": 42, "resetsAt": "2027-01-01T00:00:00Z"}]}
```

The daemon runs the checks while the panel or the settings page is open, at
most once a minute and every five minutes after that. The CLIs run in their
own transient systemd scope, so they do not count against the daemon's memory
limit. The choices are stored in
`$XDG_CONFIG_HOME/vellum-shell/ai-providers.json` (`0600`, because a custom
command may carry an API key).

### Themes

Each `themes/<slug>/theme.conf` defines six values:

```ini
NAME="Kanagawa Wave"
BACKGROUND="#1f1f28"
FOREGROUND="#dcd7ba"
ACCENT="#7e9cd8"
SURFACE="#2a2a37"
MUTED="#727169"
```

Included palettes are Catppuccin Mocha, Dynamic Matugen, Gruvbox Material,
Japanese Ink, Kanagawa Wave, Monochrome, Rose Pine, Sakura Blossom, Tokyo Night,
Varnished Horizon, and Vice Sunset.

Dynamic mode derives a Material You palette from the wallpaper inside the
backend, so no external tool is involved. A wallpaper with no usable hue keeps a
neutral palette instead of being given an invented colour.

The backend generates:

- `kitty-theme.conf` for Kitty.
- `gtk-theme.css` for GTK 3 and GTK 4.
- `~/.config/qt6ct/colors/vellum.conf` for Qt 6 applications (and the older,
  Qt-based Hyprland screen-sharing picker, through a service-specific portal
  environment).
- `~/.config/hypr/colors.lua` for Hyprland's native Lua configuration.
- `~/.config/hypr/hyprtoolkit.conf` for hyprtoolkit apps: the current Hyprland
  screen-sharing picker (xdg-desktop-portal-hyprland 1.5+) and `hyprland-dialog`.
- `vellum-theme.css` in the active Zen Browser profile, imported by `userChrome.css`.
- A `btop` theme in the user's btop configuration.
- Folder icons drawn from the accent in `~/.local/share/icons/vellum-a` (or
  `vellum-b`), set as the GTK, KDE and qt6ct icon theme. It is a thin layer over
  the Yaru variant picked for the accent (or the theme's `ICON_THEME`), so every
  other icon still comes from that theme, and application icons are left alone.
  The name alternates between the two directories on every colour change,
  because running GTK and KDE apps only reload icons when the theme name
  changes. `FOLDER_ICONS=off` in a `theme.conf` keeps the plain Yaru variant.
- `~/.local/share/nvim/site/colors/vellum.lua`, a full Neovim colorscheme.
- `~/.t3/userdata/themes/vellum.json` (or under `$T3CODE_HOME`) for T3 Code,
  when it is installed. T3 Code watches that directory, so a theme change
  recolours the running app. The first run also makes `vellum` the T3
  environment theme in its `settings.json`, but only when no environment theme
  is set, so a theme picked later inside T3 Code is never overridden.
- A matching Vellum logo and Fastfetch configuration. A local
  `~/.config/fastfetch/config.template.jsonc` overrides the bundled layout. This
  is what the `about` target shows: `about toggle` floats a kitty window running
  Fastfetch (`scripts/fastfetch-panel`) instead of a QML panel that would have to
  re-render the same facts -- and because it is a real terminal, the kitty
  graphics logo renders too.

### Neovim and LazyVim

The Neovim colorscheme is generated into `~/.local/share/nvim/site/colors/vellum.lua`.
That directory is on Neovim's runtime path, so `:colorscheme vellum` works from
any configuration and nothing generated ends up inside the user's own nvim
config repository. The generator only runs when Neovim is present on the machine.

`nvim/vellum.lua` is the LazyVim side. `install.sh` copies it to
`~/.config/nvim/lua/plugins/vellum.lua` when a LazyVim layout exists, leaving an
existing file of that name alone. The spec sets `colorscheme = "vellum"` and
watches the generated file, so a theme switch in the Appearance Studio recolours
running Neovim instances without a restart.

`nvim/vellum-keys/` is a small local plugin that keeps the base keymaps of the
current mode visible in a corner of the editor: file manager, new tab, delete,
save, buffer and window motions, LSP actions. Unlike which-key it needs no
leading key press — it is always on screen and follows the mode, so normal,
insert, visual and terminal each show their own list. `<leader>uk` and
`:VellumKeys on|off|toggle` hide it, and it steps aside on its own in a narrow
terminal, on the dashboard, and while a picker or the Lazy UI has focus. Its
colours are `default`-linked to the float highlights, so it follows the palette
with everything else, and the key list is data in `lua/vellum_keys/keys.lua`
(or `setup({ groups = ... })` from your own spec).

`nvim/vellum-keys.lua` is the spec that loads it from the repository, so a
`git pull` updates the hint list without copying anything into the nvim config.

The output formats live in `backend/templates/`, so they can be adjusted without
rebuilding. A missing template falls back to the version compiled into the
binary, which means theming cannot break by editing one.

These files are generated, not automatically imported by every application.
Add the relevant include or import to each application's configuration.

## Project structure

```text
vellum_shell/
├── shell.qml              Main shell entry point and composition
├── LockShell.qml          Standalone lock-screen compatibility entry point
├── GreeterShell.qml       greetd login screen entry point (installed as shell.qml)
├── SplashShell.qml        Session start splash (started by scripts/shell-start)
├── app/                   Popup lifecycle, coordination, and public IPC
├── core/                  Platform and shared state controllers
├── features/              Self-contained shell features and surfaces
├── ui/                    Reusable feature-independent QML components
├── plugins/               Optional plugins (plugin.json + QML), off until enabled
├── backend/               Rust backend: theme engine and state daemon
│   ├── src/modules/       One file per capability (theme, network, vpn, ...)
│   ├── templates/         Theme output templates, editable without rebuilding
│   └── tests/             Golden output, IPC contract, and theme transaction tests
├── nvim/                  LazyVim specs: generated colorscheme and the key hints
├── systemd/               User service that starts the backend at login
├── scripts/               Interactive helpers and installers
├── greeter/               Hyprland config for the greetd login screen
├── themes/                Declarative color palettes
└── assets/                Static visual assets
```

The intended dependency direction is:

```text
shell.qml -> app, core, features
features  -> core, ui
core      -> Quickshell, and the backend through core/Backend.qml
ui        -> QtQuick
```

## Backend

System state and theming live in a Rust daemon rather than in shell scripts and
per-tick `Process` calls. It listens on `$XDG_RUNTIME_DIR/vellum-shell.sock` and
speaks newline-delimited JSON.

The shell keeps working when the daemon is down: `core/Backend.qml` falls back to
built-in defaults and reconnects with backoff, so nothing blocks or crashes. The
palette is read from `current-theme` and the matching `theme.conf` until the
daemon answers, so the shell still starts in your theme. A call that the daemon
accepts but never answers fails with a `timeout` error after 60 seconds.

```bash
scripts/backend-install        # build, install, and enable the user service
vellum ping                    # which binary and git revision is running
vellum describe                # every topic and method the daemon offers
vellum theme apply rose-pine   # works with or without the daemon running
vellum watch network vpn       # live state on stdout
vellum call clipboard copy '{"id":12}'   # put a history entry back on the clipboard
```

`describe` is the contract: clients discover what exists instead of hardcoding
it, which is what the Settings app is built on.

While the media panel is open, the shell calls the backend method
`audio.position` with `{"player":"org.mpris.MediaPlayer2.example"}`. It returns
`{"seconds":12.5}` over the existing IPC connection. The daemon shares its
session bus connection across reads. With an older or unavailable daemon the
panel falls back to `gdbus`.

Topics are lazy. A module's loop only runs while something is subscribed, so an
idle daemon costs no CPU and about 7 MB of memory. There are two exceptions.
`clipboard` has to record history even while the shell is not looking.
`portal` must keep its portal bus name, because `xdg-desktop-portal` picks a
backend once at start-up. The daemon keeps both modules running from start-up.

| Topic | Source | Replaces |
| --- | --- | --- |
| `theme` | `themes/*/theme.conf`, native Material You | 9 chained bash scripts, `matugen`, `jq` |
| `clipboard` | Wayland `wlr-data-control`, history in `$XDG_STATE_HOME/vellum-shell/clipboard` | `cliphist`, two `wl-paste --watch` loops, ImageMagick thumbnails |
| `network` | NetworkManager D-Bus for live state; bounded `nmcli` calls for Wi-Fi and saved-profile actions | QML-side `nmcli` and `ip -4 -j` polling |
| `netsecrets` | NetworkManager secret agent on its own system-bus connection, registered only while subscribed; agent-owned secrets in the Secret Service keyring | `nm-applet` |
| `portal` | `xdg-desktop-portal` backend (`org.freedesktop.impl.portal.desktop.vellum`) on its own session-bus connection; dialogs go to the shell while it is subscribed and to `xdg-desktop-portal-gtk` otherwise | `xdg-desktop-portal-gtk` |
| `vpn` | NetworkManager D-Bus, `protonvpn` for details | `protonvpn status` on every tick |
| `removable` | udisks2 D-Bus | `lsblk --json` every 2.5 s, `udisksctl` |
| `privacy` | `/proc` scan for `/dev/video*` handles | resident `camera-usage` bash loop |
| `session` | logind `PrepareForSleep` with a delay inhibitor, the session `Lock` signal, and `LockedHint` | — |
| `brightness` | `/sys/class/backlight` change notifications; set through logind `SetBrightness` | `brightnessctl` |
| `sysstats` | `/proc`, `statvfs` | `df -P /` |
| `weather` | Open-Meteo | three `curl` calls per panel open |
| `calendar` | Google Calendar API, OAuth sign-in through the browser | — |
| `ai` | Claude usage API, `codex app-server`, `agy usage`, GitHub Copilot API through the `gh` token, custom commands; choices in `$XDG_CONFIG_HOME/vellum-shell/ai-providers.json` | `scripts/ai-usage-claude`, `scripts/ai-usage-codex` |
| `hypr` | `hyprctl`, `/sys/class/drm` EDID | hand-edited Hyprland config files |
| `audio` (calls only) | `pw-dump` for sound card profiles, `wpctl set-profile`, `pactl move-sink-input` | `pavucontrol` |

### Hyprland settings

The Settings app never edits your own Hyprland files. What it changes is stored
in `~/.config/hypr/vellum-settings.json`, rendered into two generated modules,
and applied live with `hyprctl eval` through the native Lua API, so the change
is visible without a reload:

```text
~/.config/hypr/vellum_display.lua   hl.monitor() per configured display
~/.config/hypr/vellum_tuning.lua    hl.config() for gaps, decoration, input,
                                    plus your custom keybinds
```

Settings > Keybindings > My shortcuts adds your own keybinds. Each one runs a
command through `hl.dsp.exec_cmd` and can carry window rules for the window it
opens: floating with a size in pixels or percent of the screen, centred,
pinned, tiled, maximized or fullscreen, a target workspace (optionally in the
background) and no initial focus. A custom bind `hl.unbind`s the keys first, so
it replaces whatever Hyprland had there; switching it off or deleting it reloads
Hyprland so the original binding returns. `hypr.setBind` and `hypr.removeBind`
are the IPC calls behind the page, and `hypr.reset` takes `binds` as a scope.

`install.sh` appends both to the `require` list in `hyprland.lua`, after your own
modules, so their values win. Deleting the JSON store (or the System page's
"Reset Hyprland settings") drops every override and falls back to your config.

The top-bar editor stores its independent layout in the `bar` section of
`settings.json`. It is shared by every monitor and applied live; removing the
section restores the built-in module order.

Display changes go through a transaction owned by the daemon, because a bad mode
or position can leave a screen the user can no longer click on:

```text
hypr.previewMonitors   validate, apply live, arm a 12 s auto-revert; returns a token
hypr.confirmMonitors   cancel the timer and persist the layout
hypr.revertMonitors    restore the previous layout right away
```

`hypr.gameMode` is the one live-only call: it turns animations, blur and
shadows off without writing the store, and `enabled: false` puts back the values
that were live before.

Nothing reaches `vellum-settings.json` until it is confirmed, and the timer lives
in the daemon, so closing the Settings window — or losing the shell entirely —
still restores the previous layout. `previewMonitors` rejects a layout before it
touches the compositor: unknown outputs, unsupported resolutions, out-of-range
scale, transform or VRR values, overlapping displays, and turning off the last
active output. `setMonitors` remains for non-interactive callers and now saves
only after the live apply succeeds.

PipeWire, UPower, Bluetooth, MPRIS, notifications, the system tray, and PAM stay
in QML: Quickshell already exposes them as event-driven C++ services.

See [`layout.md`](layout.md) for the detailed architecture and migration notes.

## Development

One command runs Rust formatting, Clippy, the test suites, `qmllint`, and
ShellCheck — skipping whatever is not installed:

```bash
./scripts/check
```

The same gates run in CI (`.github/workflows/checks.yml`). To run a single piece:

```bash
cargo fmt --manifest-path backend/Cargo.toml --check
cargo clippy --manifest-path backend/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path backend/Cargo.toml
qmllint shell.qml LockShell.qml GreeterShell.qml SplashShell.qml app/*.qml core/*.qml ui/*.qml features/*/*.qml plugins/*/*.qml
shellcheck setup.sh install.sh scripts/*
python3 -B -m unittest discover -s tests -p 'test_*.py'
node tests/notifications.js
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  /usr/lib/qt6/bin/qmltestrunner -import tests/qml/stubs -input tests/qml
```

On Fedora the Qt tools live in `/usr/lib64/qt6/bin/` (or on `PATH` as
`qmllint-qt6` and `qmltestrunner-qt6`); `scripts/check` finds either layout.
`scripts/check rust`, `scripts/check qml`, and `scripts/check shell` run a
single group, which is how CI calls it, with `VELLUM_CHECK_STRICT=1` so a
missing tool fails the job instead of being skipped. Quickshell's own QML
modules are compiled into the `quickshell` binary, so `tests/qml/stubs` stands
in for the few types the tested components use.

The security regressions use isolated Unix sockets, mocked monitor metadata,
and offscreen Qt components. They do not register a notification server, run
installers, or change the active desktop. The Python tests cover shell and
Desktop Entry escaping; Node exercises the notification controller functions.
The QML tests verify that untrusted notification and clipboard text stays
literal, following [Qt's guidance for untrusted text](https://doc.qt.io/qt-6/qml-qtquick-text.html#details).

`qmllint` warns on a clean tree because it does not know the Quickshell types.
The gate rejects errors, previously unseen warning categories, and growth above
the recorded warning budget, so new diagnostics cannot disappear into that
background noise.

The shell has not yet been covered by an automated integration test in a
nested Wayland session. Test changes on a non-critical session before using the
lock screen or power actions as daily-driver controls.
