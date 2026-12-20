# Vellum Shell contributor guide

## Project shape

Vellum Shell is a Quickshell/QtQuick desktop shell for Hyprland on Arch Linux,
CachyOS, and Fedora Linux. Keep the existing dependency direction intact:

```text
shell.qml -> app, core, features
features  -> core, ui
core      -> Quickshell and core/Backend.qml
ui        -> QtQuick only
```

- `shell.qml` composes the shell; `LockShell.qml` is the compatibility lock entry point; `GreeterShell.qml` is the greetd login screen (`features/lock/Greeter*.qml`, compositor config in `greeter/`).
- `app/` owns popup coordination and public IPC.
- `core/` contains shared platform controllers and the Rust-backend client.
- `features/<name>/` owns one user-facing feature. Keep feature-specific UI and state here.
- `ui/` is for reusable, feature-independent QML components.
- `plugins/<id>/` holds optional plugins: a `plugin.json` manifest plus QML entry points, loaded by `core/PluginRegistry.qml` and toggled in Settings > Plugins. To write or debug a plugin, follow the `vellum-plugin-dev` skill in `.agents/skills/vellum-plugin-dev/SKILL.md` (also linked as `.claude/skills/vellum-plugin-dev`). Plugins import only `ui/` and reach shell state through their `api` object; extend `core/PluginApi.qml` instead of importing `core/` or `features/` from a plugin, and treat plugin API 1 as a compatibility contract (add members, never remove or change them).
- `backend/` is the Rust daemon, IPC implementation, and theme engine.
- `scripts/` contains small installers and interactive helpers; do not move daemon-owned state polling back into scripts.

Read `README.md` for supported behavior and `layout.md` for the detailed architecture before changing cross-cutting code.

## Working rules

- Preserve graceful degradation: the QML shell must still start when the Rust daemon or an optional command is unavailable.
- Keep popup lifecycle changes behind `app/PopupCoordinator.qml` and public shell calls in `app/ShellIpc.qml`.
- Prefer event-driven Quickshell services or backend topics over recurring `Process` polling.
- Treat the newline-delimited JSON IPC described by `vellum describe` as a compatibility contract. Update both producer and consumer when it changes.
- Keep `ui/` free of feature imports. Shared state belongs in `core/`, not in visual components.
- Follow the local style: four spaces in QML, `set -euo pipefail` in Bash, and `cargo fmt` output in Rust. `backend/rustfmt.toml` pins the two settings the tree was written against (`max_width = 100`, `use_small_heuristics = "Max"`), so the check runs on stable without a nightly toolchain. Existing comments are often Hungarian; match the surrounding file.
- Do not hand-edit generated runtime files such as `current-theme`, `gtk-theme.css`, `kitty-theme.conf`, or `zen-theme.css` unless the task is specifically about generated output. Edit the palette, template, or generator instead.
- Do not run `setup.sh`, `install.sh`, `scripts/backend-install`, `scripts/greeter-install` (except `--preview`), package helpers, power actions, or lock-screen actions as routine validation: they modify the live desktop or system.

## UI style rules

- Use four typography tiers in QML: display/title is 18–26 px; section headings are 13–17 px at Medium or DemiBold; body and control text is 11–13 px; metadata and hints are 9–10 px.
- Do not introduce visible UI text below 9 px. Reserve 9 px for short metadata, counters, timestamps, and keyboard hints; prose and actionable labels must be at least 10 px.
- Keep sentence-style supporting text in mixed case with zero letter spacing. Uppercase labels must be at most two words and use 0.8–1.5 px letter spacing; exceed 1.5 px only for intentional lock-screen, password, passkey, or clock treatments.
- Set every text element's family explicitly: `"Inter"` for all shell text (build hierarchy from size and weight, not from a second family) and `"OpenMono Nerd"` for Nerd Font icon glyphs. Draw icons with `ui/IconGlyph.qml` and its `iconSize` (the size a square icon font would take): OpenMono Nerd fits each icon to a 0.6 em cell, so a plain `Text` makes icons too small and narrow ones (Bluetooth, lock, bell) taller than the rest. Plain `Text` does not inherit a font, so an element without `font.family` falls back to the system font. The lock screen and greeter (`features/lock/`) keep `"OpenMono Kinky"`: the greeter runs under greetd with only the OpenMono files `greeter-install` copies.
- In settings rows and sections, put explanatory text in `description` (shown from an info icon on hover via `ui/InfoHint.qml`), and only state or data in the visible `detail` (rows) or `status` (sections). Leave out descriptions that only restate the label.
- Use `foreground` for primary content, `muted` for supporting information, and `accent` for active, selected, focused, or actionable states. Give a panel one dominant accent treatment; do not color every heading or metadata line with the accent.
- Keep readable secondary text at full opacity or at least `0.7`. Lower opacity is for decoration, inactive indicators, dividers, and disabled content, not for essential labels.
- Follow a 4 px spacing rhythm. Prefer 4, 8, 12, 16, and 24 px gaps and padding; use another value only when alignment or a compact control requires it.
- A panel or card gets one title and at most one supporting metadata line before its content. Do not repeat the same state in a title, trailing label, badge, and empty-state message; one clear empty-state sentence is enough unless an action is available.
- Keep compact interactive targets at least 28 px high and settings rows or primary list rows at least 44 px high. Visual glyphs may be smaller, but their hit area must meet the target size.
- When a visual pattern appears in two or more features, refine the reusable component in `ui/` instead of adding divergent feature-local styling. Keep `ui/` feature-independent.
- Render user-provided, clipboard, and notification content as `Text.PlainText`. Choose wrapping or elision explicitly, and never reduce body text below the typography scale to make metadata fit.
- For new UI and any visual cluster being modified, apply these rules to the whole cluster so adjacent labels do not retain conflicting sizes or tracking. Preserve deliberately atmospheric lock-screen and greeter typography unless the task targets it.

## Validation

`scripts/check` runs every gate below in one go and skips the tools that are not
installed, which is what CI (`.github/workflows/checks.yml`) runs too:

```bash
./scripts/check
```

Or run only the checks relevant to the files changed:

```bash
# Rust backend
cargo fmt --manifest-path backend/Cargo.toml --check
cargo clippy --manifest-path backend/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path backend/Cargo.toml

# QML (from the repository root)
qmllint shell.qml LockShell.qml GreeterShell.qml SplashShell.qml app/*.qml core/*.qml ui/*.qml features/*/*.qml plugins/*/*.qml

# Bash, when ShellCheck is installed
shellcheck setup.sh install.sh scripts/*
```

For executable Python helpers, first use a temporary cache/config directory and exercise their JSON output. Provider-backed scripts may require the matching CLI login and network access. Confirm that stdout remains exactly one JSON document because `StdioCollector` parses it directly.

The QML shell has no nested-Wayland integration suite. For changes involving session lock, authentication, display management, package installation, or power operations, report the manual test still required instead of exercising it on the user's active session.

Theme generator changes must keep `cargo test --manifest-path backend/Cargo.toml` green. Do not regenerate `backend/tests/golden/` casually; it was captured from the removed Bash generators.

`backend/tests/ipc_contract.rs` records the `vellum describe` surface. Changing a
topic, a method name, or a required parameter fails that test on purpose: update
the recorded contract, the QML callers, and the README IPC section together.

`qmllint` reports warnings on a clean tree because it does not know the Quickshell
types (`uncreatable-type`, unqualified access inside delegates). The gate records
the known categories and a warning budget; an error, a new category, or a rising
count fails the check.
