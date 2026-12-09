---
title: Installation
description: What Vellum needs, how the interactive installer sets it up, the Welcome window and setup check, and how to remove it cleanly.
group: Get started
order: 2
---

## Requirements

### Core

- A Wayland session running **Hyprland 0.55 or newer**. Vellum uses its native Lua configuration API (`hl.config(...)`, `hl.bind(...)`, `hl.dsp.*`).
- **Quickshell** with Hyprland, PipeWire, MPRIS, notifications, system tray, PAM, Polkit, UPower and Wayland support. Fedora 44 and newer ship it directly.
- **PipeWire**, **NetworkManager** and **udisks2**.
- **Rust** (`cargo`) to build the backend. The shell starts without it, but with no theming and no system state.
- The [OpenMono](https://github.com/anomalyco/openmono) fonts: OpenMono Kinky for all shell text, OpenMono Nerd for the icons. The installer fetches them.
- `bash`, `hyprctl` and `jq`. The backend uses `nmcli` for Wi-Fi scanning and connection changes; `jq` is used by the screenshot and lock-screen helper scripts.

The backend reads NetworkManager and udisks2 over D-Bus, so `ip`, `lsblk`, `udisksctl`, `curl` and `matugen` are not needed.

### Optional, per feature

Some features keep working without their tool; others need it.

| Feature | Commands |
| --- | --- |
| Launcher calculator | `qalc` |
| Media position control | `gdbus` |
| Sound card profiles in Settings | `pw-dump`, `wpctl` |
| Moving an application to another output | `pactl` (`libpulse` on Arch, `pulseaudio-utils` on Fedora) |
| VPN plugin password prompts (OpenVPN, OpenConnect) | `nm-applet` (not started by default) |
| Audio visualisation | `cava` |
| Battery status | UPower daemon |
| AI usage panel | `codex` and/or `claude` CLI with an active subscription login |
| Weather | Internet access to Open-Meteo (the backend makes the request) |
| Google Calendar | A browser for sign-in and a one-time Desktop OAuth client |
| Screenshot capture | `grim`, `slurp`, `magick`, `hyprctl`, `jq`; `wayfreeze` or `hyprpicker` freeze the screen during selection if present |
| Screenshot extras | `snip` (editor), `wl-copy`, `notify-send`, `xdg-user-dir` |
| Interactive utility scripts | `fzf`, Kitty |
| Package management | `pacman` plus `paru`/`yay` on Arch; `dnf` and its COPR plugin on Fedora |
| Power profiles | `powerprofilesctl` or a compatible PPD D-Bus service |
| Default applications | `xdg-mime` from `xdg-utils`; `xdg-terminal-exec` so GLib apps honour the default terminal |
| User services page | A reachable systemd user manager |
| Bluetooth settings | BlueZ (`bluetoothctl` acts as the pairing agent) |
| Removable devices | `util-linux`, `udisks2`, `xdg-utils` |

## Install

One command clones the repository to the path the shell expects and starts the interactive installer:

```bash
curl -fsSL https://raw.githubusercontent.com/cucu0628/vellum_shell/main/install.sh | bash
```

From an existing clone, run it directly:

```bash
cd ~/.config/quickshell/vellum_shell
./install.sh
```

<figure>
<video autoplay muted loop playsinline preload="metadata" poster="/media/video/install.jpg">
<source src="/media/video/install.webm" type="video/webm">
<source src="/media/video/install.mp4" type="video/mp4">
</video>
<figcaption><code>./install.sh --demo</code>: the real installer, with every step simulated.</figcaption>
</figure>

### What it asks

In a terminal the installer is interactive and uses [gum](https://github.com/charmbracelet/gum). It offers to install gum first and falls back to plain prompts without it.

1. **Components.** A checklist asks which parts to set up. Arrows move, <kbd>Space</kbd> or <kbd>X</kbd> toggles, <kbd>Enter</kbd> continues.
2. **Keyboard layout.** It offers the current one. The answer is stored like any other Settings value, so it shows up and can be changed in **Settings → Input**.
3. **Preflight.** Every prerequisite is checked before anything is touched. A Rust toolchain that is too old or a missing Hyprland Lua config stops the run here.
4. **Plan.** It lists what it will do, and what it will *not* do, then asks for confirmation.
5. **Steps.** Quiet steps run behind a spinner and write their output to `~/.cache/vellum-shell/install-*.log`; a failing step prints the end of its log. The package step stays live in the terminal, and AUR packages keep their usual review prompt.
6. **Report.** It ends with the [`scripts/doctor`](#after-the-install) report.

| Component | What it does | Default |
| --- | --- | --- |
| Packages | Hyprland, Quickshell and the shell's tools | on |
| Backend | Builds and starts the Rust daemon as a systemd user service | on |
| Hyprland modules | Key bindings, window rules, autostart and colours under `~/.config/hypr/` | on |
| Themes | kitty, GTK, btop and Neovim follow the theme | on |
| Lock screen | The `vellum-shell` PAM module (asks for `sudo`) | on |
| Services | NetworkManager, Bluetooth and PipeWire | on |
| Zen Browser theme | Edits your existing Zen profile's `user.js` | off |
| Login screen | greetd and the Vellum greeter; replaces your login manager. See [Lock and login screen](/guide/lock-screen.html#login-screen-greetd) | off |

It also installs the [OpenMono](https://github.com/anomalyco/openmono) fonts into `~/.local/share/fonts/OpenMono`: OpenMono Kinky for all shell text and OpenMono Nerd for the icons. No distribution packages them yet.

!!! note "Your own Hyprland files are kept"
    If you already have your own module under one of Vellum's names in `~/.config/hypr/` (`bindings.lua`, `autostart.lua`, `defaults.lua`, `rules.lua`, `alt-tab.lua`), yours is kept and Vellum's version is skipped, so the shell could come up without its key bindings. The plan says so, and the notice is repeated at the end of the run.

### Try it first

```bash
./install.sh --plan     # check and print the plan, change nothing
./install.sh --demo     # click through the whole installer; every step is simulated
```

`--demo` runs the full interactive flow, from the component picker to the summary, but never calls `sudo` or a package manager. It only compares the package list with what is installed and ends with the real doctor report. Without gum it offers to download the official release into `~/.cache/vellum-shell/gum` for that run instead of installing it system-wide.

The installer is safe to re-run: anything already in place is skipped.

### Options

| Option | What it does |
| --- | --- |
| `-y`, `--yes` | No questions; the default (or given) components |
| `--only LIST` | Only these components, comma-separated: `packages`, `backend`, `hyprland`, `theming`, `pam`, `services`, `zen`, `greeter` |
| `--with-greeter` | Also install the login screen and make greetd the display manager |
| `--with-zen` | Also theme an existing Zen Browser profile. Opt-in because it changes `user.js` |
| `--keyboard LAYOUT` | Hyprland keyboard layout without the question, e.g. `hu` or `us,hu` |
| `--skip-packages` | Install no packages, for Fedora Atomic once the packages are layered |
| `--packages-only` | Only the packages (short for `--only packages`) |
| `--dry-run`, `--plan` | Only the checks and the plan |
| `--demo` | The whole interactive install, simulated |
| `--verbose` | Stream each step's full output instead of a spinner |
| `--no-gum` | Plain text prompts even when gum is available |

Flags work through the one-liner too:

```bash
curl -fsSL https://raw.githubusercontent.com/cucu0628/vellum_shell/main/install.sh \
  | bash -s -- --yes --keyboard hu
```

`./setup.sh` is kept as an alias of `./install.sh` and accepts the same flags.

### Fedora notes

The installer detects Arch/CachyOS and Fedora automatically. On Fedora it uses DNF and enables the `lionheartp/Hyprland` COPR recommended by Hyprland upstream.

- An existing PPD-compatible power-profile service is kept; otherwise Fedora's default `tuned-ppd` is installed.
- DNF weak dependencies are disabled, so the Hyprland package cannot pull in another panel or launcher such as nwg-panel or Wofi.
- Only missing RPMs are passed to DNF, which avoids an unrelated desktop or KDE upgrade during setup.
- Fedora Atomic variants need their packages layered separately before `./install.sh --skip-packages`.

## After the install

<figure>
<img src="/media/shots/welcome.jpg" alt="The Welcome window: first steps on the left, the setup check on the right">
<figcaption>The Welcome window on first login.</figcaption>
</figure>

### The Welcome window

On first login the shell opens its **Welcome** window. It offers the first steps (choosing a wallpaper or a theme, the key bindings, settings) next to a setup check that lists what Vellum needs and what is missing.

- **Fix** runs the suggested command in your terminal and checks again when it finishes.
- **Run installer** opens the interactive installer.
- After the first login it opens only when something *required* is missing. A switch in the window turns that off.

Open it any time from the launcher (`welcome`) or over IPC:

```bash
quickshell ipc --path ~/.config/quickshell/vellum_shell/shell.qml call welcome open
```

### The setup check

The same report is a script:

```bash
scripts/doctor          # text report
scripts/doctor --json   # the same report as one JSON document
```

It covers essentials (Hyprland, Quickshell, the backend and its service, the symbol font, NetworkManager, PipeWire), optional features (screenshots, the audio spectrum, the calculator, power profiles and more) and configuration (wallpaper, the Hyprland modules, the PAM module, the kitty and GTK themes). Each missing item comes with the command that fixes it. It only reads.

### Wallpapers

The installer keeps a valid existing wallpaper selection. Put your images in the wallpaper directory and choose between them in the [wallpaper picker](/guide/appearance.html):

```bash
mkdir -p ~/Pictures/wallpapers
cp your-wallpaper.png ~/Pictures/wallpapers/
```

Name them `Artist - Title.jpg` and the picker shows the title and the artist. With no image at all, the live [Silk](/guide/appearance.html#live-wallpapers) wallpaper is the default background.

### Starting and restarting

The installer puts `~/.config/hypr/autostart.lua` in place. It starts the shell immediately in a running Hyprland session and automatically on later logins, behind a short [splash](/guide/lock-screen.html#startup-splash).

Restart a running instance with:

```bash
~/.config/quickshell/vellum_shell/scripts/theme-refresh
```

`nm-applet` is no longer started: the shell is NetworkManager's secret agent and asks for Wi-Fi, 802.1X and PPPoE passwords in its own dialog. VPN plugins with their own password dialog (OpenVPN, OpenConnect) are left to `nm-applet`; uncomment its line in `autostart.lua` if you use one.

### The backend on its own

To rebuild and reinstall only the daemon, for example after pulling changes:

```bash
./install.sh --only backend   # or: scripts/backend-install
vellum ping                   # which binary and git revision is running
```

## Removing it again

`scripts/uninstall` reverses what the installer set up: the systemd user service and the `vellum` binary, the generated Hyprland modules, the `require` lines it appended, the include and import lines it added to `kitty.conf`, `gtk.css` and `btop.conf`, the qt6ct palette and portal environment, and the generated Neovim colorscheme with its LazyVim spec.

```bash
scripts/uninstall --dry-run     # show what would be removed
scripts/uninstall               # remove it
scripts/uninstall --with-greeter --purge-state
```

The script is also the ownership manifest: anything not listed there was yours before the install and is left alone, including the repository, your wallpapers and your screenshots. Config files you modified yourself, such as your own `bindings.lua` or a `colors.lua` that is not Vellum's, are reported and kept.
