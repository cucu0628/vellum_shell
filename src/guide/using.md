---
title: Using the shell
nav: Using the shell
description: The bar, the launcher, the media dashboard, notifications, clipboard, screenshots and the system popups, and the keys that open them.
group: Using Vellum
order: 3
---

## Default keys

The installer puts these bindings in `~/.config/hypr/bindings.lua`. It loads after Hyprland's example config, so the window management keys stay as they are there. They call the shell over IPC, so you can rebind any of them. See [IPC and keybindings](/guide/ipc.html), and the **Keybindings** page of [Settings](/guide/settings.html#keybindings) for everything bound.

| Keys | Action |
| --- | --- |
| <kbd>Super</kbd> + <kbd>Space</kbd>, <kbd>Alt</kbd> + <kbd>Space</kbd> | Launcher |
| <kbd>Super</kbd> + <kbd>V</kbd> | Clipboard history |
| <kbd>Super</kbd> + <kbd>D</kbd> | Media dashboard |
| <kbd>Super</kbd> + <kbd>A</kbd> | Audio |
| <kbd>Super</kbd> + <kbd>N</kbd> / <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>N</kbd> | Notification centre / Do Not Disturb |
| <kbd>Super</kbd> + <kbd>,</kbd>, <kbd>Super</kbd> + <kbd>X</kbd> | Settings |
| <kbd>Super</kbd> + <kbd>Y</kbd> / <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>Y</kbd> | [Wallpaper / theme picker](/guide/appearance.html) |
| <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>L</kbd> | Lock screen |
| <kbd>Print</kbd> / <kbd>Ctrl</kbd> + <kbd>Print</kbd> / <kbd>Alt</kbd> + <kbd>Print</kbd> | Region / screen / window screenshot |
| <kbd>Super</kbd> + <kbd>M</kbd>, <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Del</kbd> | System monitor (btop in a floating terminal) |
| <kbd>Alt</kbd> + <kbd>Tab</kbd> / <kbd>Alt</kbd> + <kbd>Shift</kbd> + <kbd>Tab</kbd> | Next / previous window on the current workspace, most recently used first |
| Volume keys | Output volume in 3% steps, capped at 100% |
| <kbd>Ctrl</kbd> + volume keys | The active player's own volume |
| Media keys | Play/pause, next and previous on the active player |
| Brightness keys | Built-in display brightness in 5% steps |

The volume keys call `wpctl` directly and the brightness keys call `vellum call brightness step`, so both keep working while the shell restarts. Media, volume and brightness keys also work on the lock screen. `playerctl` and `brightnessctl` are not needed.

<kbd>Super</kbd> + <kbd>V</kbd> replaces the example config's float toggle, and <kbd>Super</kbd> + <kbd>M</kbd> its exit bind; leave the session from the launcher's power actions instead.

## The bar

Every monitor gets its own bar and wallpaper layer. Clicking a bar item opens its surface on that monitor. All shell text is set in OpenMono Kinky, the icons in OpenMono Nerd.

| Module | What it shows and opens |
| --- | --- |
| Workspaces | Hyprland workspaces of that monitor |
| Privacy | Camera and microphone use |
| Clock / media | Date, time and the playing track; opens the [media dashboard](#media-dashboard) |
| System tray | StatusNotifier items |
| Network / VPN | Connection state; opens the network and VPN popups |
| Bluetooth | Adapter state and devices |
| Removable drives | Mount, unmount, open and safely power off |
| Audio | Volume; opens the [audio popup](#audio) |
| Notifications | Unread count and Do Not Disturb; opens the [notification centre](#notifications) |
| AI usage | Codex/Claude subscription usage, if the CLIs are logged in |
| System monitor | CPU, memory and disk |
| Battery | Hidden by default; shown when UPower reports a battery |

Rearrange, move or hide modules on the **Top bar** page of [Settings](/guide/settings.html#top-bar).

Every overlay opens on the focused monitor and closes the others, so two surfaces never stay open on top of each other.

## Launcher

![The launcher searching for "fire": an emoji, Firefox and the firewall settings](/media/shots/launcher.jpg)

One prefix-free field searches applications, shell actions and emoji at once, and calculates anything that looks like a maths expression (with `qalc` installed).

- **Applications** come from desktop entries and are ranked by frecency: how often and how recently you opened them.
- **Shell actions** include settings, appearance, palette, clipboard, audio, notifications, Do Not Disturb, screenshot, terminal, files, browser, refresh shell, about, lock, screensaver, suspend, logout, reboot and shutdown.
- **Package workflows**: install a package, a community package (AUR through `paru`/`yay` on Arch, a selected COPR on Fedora), a web app or a terminal app, and remove them again. They open a guided terminal.
- **Emoji**: type a word such as `fire` and press <kbd>Enter</kbd> to copy it.
- **Projects**: start with `>` to search directories under `~/Projects`. <kbd>Tab</kbd> switches between the two modes.

Desktop entries with `Terminal=true`, such as Neovim or btop, open in your default terminal instead of being started without a TTY. Choose the terminal on the **Default apps** page of Settings. It is stored as the first line of `~/.config/xdg-terminals.list`, the list `xdg-terminal-exec` reads; without one, Kitty is used.

## Media dashboard

![The media dashboard: player, calendar, weather and system statistics](/media/shots/dashboard.jpg)

!!! tip "Hibiki"
    The player in the screenshots is [Hibiki](https://github.com/cucu0628/Hibiki), a Qt 6 music player built to sit next to Vellum. It downloads YouTube videos and playlists as Opus audio, keeps a local library with cover art and playlists, speaks MPRIS so the dashboard, the bar and the media keys control it, and reads the active Vellum palette, so it changes colour with the shell.

Click the clock, or bind `media toggle`. The dashboard shows:

- **An album-art player** for the active MPRIS player, with seeking, shuffle, repeat and the player's own volume. Players you never want to see can be hidden on the **Top bar** settings page.
- **A calendar** with dots for your [Google Calendar](/guide/settings.html#google-calendar) events. The expanded view lists the selected day's events; clicking one opens it in Google Calendar.
- **Weather** from Open-Meteo, with a four-day forecast. The location is set on the **System** settings page.
- **System statistics**: a CPU graph, memory and disk use, and uptime.

`media calendar` and `media weather` open the dashboard with that card already expanded.

## Notifications

![The notification centre grouped by application](/media/shots/notifications.jpg)

Vellum is the notification server, so no other daemon such as mako or dunst is needed.

- **Toasts** appear in the top-right corner with their actions.
- **The centre** groups notifications per application, with collapsible groups, per-group unread counts and per-group clearing.
- **Do Not Disturb** silences toasts but keeps history.
- **History and Do Not Disturb survive a shell restart.** They are kept in `$XDG_RUNTIME_DIR`, so they are gone after logging out. Restored entries have no actions.

User-provided text is always rendered as plain text, never as markup.

## Clipboard

![Clipboard history with text and an image entry](/media/shots/clipboard.jpg)

The backend records the clipboard over Wayland's data-control protocol, even while no panel is open. Open the history with <kbd>Super</kbd> + <kbd>V</kbd>.

- Text and images, with image previews.
- <kbd>Enter</kbd> puts an entry back on the clipboard, <kbd>Ctrl</kbd> + <kbd>P</kbd> pins it, <kbd>Del</kbd> removes it.
- The latest 100 entries are kept, plus up to 25 pinned ones. Anything over 5 MB is skipped.
- Content that a password manager marks as secret (`x-kde-passwordManagerHint`) is never stored.

History lives in `$XDG_STATE_HOME/vellum-shell/clipboard/`: `index.json` describes the entries, `blobs/` holds the content and `thumbs/` the previews.

## Screenshots

| IPC call | Mode |
| --- | --- |
| `screenshot capture` | Smart selection: click a window or drag a region |
| `screenshot window` | The active window |
| `screenshot workspace` | The whole monitor |
| `screenshot region` | A dragged region |

The selection freezes the screen with `wayfreeze` or, failing that, `hyprpicker`, and still works without either. Results are saved to `~/Pictures/Screenshots` (the `xdg-user-dir` pictures directory) and copied to the clipboard. With `snip` installed, clicking the notification opens the shot in the editor.

## Audio

![The audio popup: output volume on a fader filled with the live spectrum, devices and applications](/media/shots/audio.jpg)

<kbd>Super</kbd> + <kbd>A</kbd> or the bar's volume item opens the audio popup.

- **The fader** sets the output volume. With `cava` installed it is filled with the live spectrum of what is playing.
- **The output device** is picked from the list above the fader.
- **Applications** that are playing, each with its own volume and the track or tab it is playing.

**Advanced** opens the full mixer, the [Sound](/guide/settings.html#sound) page of Settings, with the input device, moving applications between outputs and sound card profiles. A volume OSD appears for every change, including the volume keys.

## System popups

- **Network**: the active connection, Wi-Fi networks and saved profiles. When NetworkManager needs a Wi-Fi, WEP, 802.1X or PPPoE password, the shell asks in its own dialog. Passwords saved for this user only go to the keyring under the same attributes `nm-applet` uses, so existing ones keep working.
- **VPN**: your VPN connections with connect and disconnect, and a shortcut to the VPN app.
- **Bluetooth**: paired devices first, then devices discovered nearby, with pairing and connecting in place. `bluetoothctl` acts as the pairing agent; the adapter and paired devices are on the **Bluetooth** page of Settings.
- **Removable drives**: mount, unmount, open in the file manager and power off safely.
- **Polkit**: authentication prompts for system actions appear in the shell.
- **Volume and brightness OSD**: shown for every change, including the media keys.
- **About**: a floating kitty window running Fastfetch with the theme's logo, rather than a QML panel that would re-render the same facts.

## Game mode

Game mode switches on by itself while a fullscreen window is visible on any monitor, or while a known game window is visible even when it is windowed (`steam_app_*`, gamescope, Minecraft, Wine `.exe` windows). It switches on at once and off only after 4 seconds without a game on screen, so a quick trip to another workspace does not flip it. The launcher's *game mode* action and `gameMode toggle` switch it by hand.

While it is on:

- Hyprland animations, blur and shadows are turned off live, and restored afterwards. Your config files are not touched.
- Notifications wait in the notification centre; critical ones still appear. The bar's bell becomes a gamepad.
- cava, the system statistics and the [live wallpaper](/guide/appearance.html#live-wallpapers)'s audio analysis pause, unless the panel that shows them is open.
- The screensaver stays off, because a controller is not keyboard or mouse input.

**Settings → System → Game mode** turns automatic detection, the Hyprland part and the notification hold on or off.
