---
title: IPC and keybindings
nav: IPC and keybindings
description: Every shell surface you can open or control from a keybinding or a script, and the backend's command-line client.
group: Reference
order: 8
---

## Calling the shell

Every major surface is exposed through Quickshell IPC, which makes it easy to bind shell actions in Hyprland or call them from scripts:

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call TARGET METHOD
```

For example, `… call launcher toggle` or `… call notifications dnd`.

## Targets

| Target | Methods |
| --- | --- |
| `launcher` | `toggle`, `open`, `close` |
| `clipboard` | `toggle`, `open`, `close` |
| `settings` | `toggle`, `open`, `close` |
| `welcome` | `toggle`, `open`, `close`, `recheck` (runs `scripts/doctor` again). See [the Welcome window](/guide/installation.html#the-welcome-window) |
| `menu`, `power` | `toggle`, `open`, `close`; aliases of `settings`, kept for compatibility |
| `style` | `theme`, `wallpaper`, `close`: the [wallpaper and theme picker](/guide/appearance.html) |
| `notifications` | `toggle`, `dnd`, `close`, `clear`, `grouping`, `expand`, `collapse` |
| `audio` | `toggle`, `open`, `close`, `volumeUp`, `volumeDown` (5% steps), `mute`, `micMute` |
| `brightness` | `up`, `down`: 5% steps on the built-in display; nothing without a backlight |
| `media` | `toggle`, `open`, `close`, `calendar`, `weather` (open with that card expanded), `playPause`, `next`, `previous`, `volumeUp`, `volumeDown` (the active player's own volume); `overview` and `player` are aliases of `open` |
| `network` | `toggle`, `open`, `close` |
| `bluetooth` | `toggle`, `open`, `close` |
| `vpn` | `toggle`, `open`, `close`, `connect`, `disconnect`, `app` |
| `removable` | `toggle`, `open`, `close` |
| `lock` | `lock`, `suspend` (locks first and waits for the compositor's confirmation) |
| `screenshot` | `capture`, `window`, `workspace`, `region` |
| `screensaver` | `start`, `stop`, `toggle` |
| `about` | `toggle`, `open`, `close`: a floating kitty window running Fastfetch |
| `gameMode` | `toggle`, `on`, `off`, `auto` (drop the manual choice), `status`. See [Game mode](/guide/using.html#game-mode) |

Every overlay opens on the focused monitor and closes the others, because they all go through one popup coordinator. `about` is the one exception: it is a real window, so opening it closes only the overlays that would cover it.

## Keybindings

The installer puts `~/.config/hypr/bindings.lua` in place, written with the native Hyprland Lua API. It loads after Hyprland's example config, so the window management keys stay as they are there; every shell key is a plain IPC call. The full list is under [Default keys](/guide/using.html#default-keys).

```lua
local shell = [[quickshell ipc --path "$HOME/.config/quickshell/vellum_shell/shell.qml" call]]

hl.bind("SUPER + space", hl.dsp.exec_cmd(shell .. " launcher toggle"), { description = "Vellum launcher" })
hl.bind("SUPER + D", hl.dsp.exec_cmd(shell .. " media toggle"), { description = "Vellum dashboard" })
hl.bind("SUPER + comma", hl.dsp.exec_cmd(shell .. " settings toggle"), { description = "Vellum settings" })
hl.bind("SUPER + Y", hl.dsp.exec_cmd(shell .. " style wallpaper"), { description = "Vellum wallpaper" })
hl.bind("SUPER + ALT + L", hl.dsp.exec_cmd(shell .. " lock lock"), { description = "Vellum lock screen" })
hl.bind("Print", hl.dsp.exec_cmd(shell .. " screenshot region"), { description = "Region screenshot" })
```

The same file binds the media, volume and brightness keys with `locked = true`, so they work on the lock screen too. Volume goes straight to `wpctl` (capped at 100%) and brightness through `vellum call brightness step`, so both keep working while the shell restarts. The shell shows the OSD from the change itself.

Next to it the installer adds three more modules, loaded before the ones Settings generates, so Settings still overrides them:

- `defaults.lua`: input (the keyboard layout follows `localectl`, numlock on, tap-to-click and natural scrolling on touchpads), 5 px gaps, 12 px rounding, blur, faster animations, no Hyprland logo, and `QT_QPA_PLATFORMTHEME=qt6ct` when the qt6ct plugin is installed.
- `rules.lua`: window rules for common tools (calculators, Nautilus, Bluetooth and network settings, Picture-in-Picture), terminal and VS Code opacity, Steam and the Epic Games Launcher.
- `alt-tab.lua`: <kbd>Alt</kbd> + <kbd>Tab</kbd> in most-recently-used order, limited to the current workspace.

### Adding your own

Add bindings in the same style, for example the welcome window and the weather card:

```lua
hl.bind("SUPER + F1", hl.dsp.exec_cmd(shell .. " welcome toggle"), { description = "Vellum welcome" })
hl.bind("SUPER + W", hl.dsp.exec_cmd(shell .. " media weather"), { description = "Vellum weather" })
```

The `description` shows up on the **Keybindings** page of Settings.

## The `vellum` command

The backend binary is also its own client. It talks to the running daemon over `$XDG_RUNTIME_DIR/vellum-shell.sock`:

```bash
vellum ping                    # which binary and git revision is running
vellum describe                # every topic and method the daemon offers
vellum theme apply rose-pine   # works with or without the daemon running
vellum watch network vpn       # live state on stdout
vellum call clipboard copy '{"id":12}'          # put a history entry back on the clipboard
vellum call brightness step '{"delta":5}'       # what the brightness keys run
```

`describe` is the contract: clients discover what exists instead of hard-coding it, which is what the Settings app is built on. The protocol is described in [How it works](/guide/architecture.html#the-backend).
