---
name: vellum-plugin-dev
description: >
  Create, modify, or debug plugins for Vellum Shell, the Quickshell/QtQuick
  desktop shell for Hyprland (repo usually at ~/.config/quickshell/vellum_shell).
  Covers the required plugin.json manifest (id, name, version, author, ...), the
  main / barWidget / settings QML entry points, the `api` object, per-plugin
  settings, theming and UI rules, enabling through Settings > Plugins or IPC,
  hot reload, and validation. Use when the user wants a new Vellum plugin or
  top-bar widget as a plugin, asks how Vellum plugins work, or a plugin shows
  "invalid" or an error in Settings > Plugins.
---

# Vellum Shell plugin development

A Vellum plugin is a folder `plugins/<id>/` inside the shell directory with a
`plugin.json` manifest and one or more QML entry points. The shell discovers it
without a restart, lists it in **Settings > Plugins**, and runs it only after the
user turns it on. A broken plugin only disables itself; the shell keeps running.

Reference implementation: `plugins/uptime/` (uses every entry point). Read it
before writing a new plugin.

## Where things live

| Path | Role |
| --- | --- |
| `<shell>/plugins/<id>/` | One plugin. `<shell>` is `$VELLUM_SHELL_DIR` or `~/.config/quickshell/vellum_shell`. |
| `core/PluginRegistry.qml` | Discovery, enable state, instantiation, hot reload. |
| `core/PluginManifest.js` | Manifest validation (unit-tested in `tests/qml/tst_plugin_manifest.qml`). |
| `core/PluginApi.qml` | The `api` object every entry point receives. |
| `core/PluginSlot.qml` | Hosts a `barWidget` / `settings` instance on a surface. |
| `features/settings/PluginsPage.qml` | Settings > Plugins page. |
| `<shell>/settings.json` → `plugins` | `{"enabled": ["id"], "config": {"id": {...}}}`. Never write it by hand from a plugin; use `api.setSetting`. |

Change the shell side (registry, API) only when the task is about the plugin
system itself; a plugin must work with the API as it is.

## Folder layout

```text
plugins/my-plugin/
├── plugin.json        required
├── Main.qml           entryPoints.main       (optional)
├── BarWidget.qml      entryPoints.barWidget  (optional)
├── Settings.qml       entryPoints.settings   (optional)
└── ...                any other QML, JS, images the plugin uses
```

At least one entry point is required. Extra QML files in the folder can be used
as types by the entry points (same-directory implicit import).

## plugin.json

```json
{
  "id": "my-plugin",
  "name": "My Plugin",
  "version": "1.0.0",
  "author": "Your Name",
  "description": "One sentence: what the plugin shows or does.",
  "license": "GPL-3.0-or-later",
  "homepage": "https://example.com/my-plugin",
  "icon": "󰐱",
  "vellumApi": 1,
  "entryPoints": {
    "main": "Main.qml",
    "barWidget": "BarWidget.qml",
    "settings": "Settings.qml"
  },
  "bar": { "defaultZone": "right" }
}
```

| Field | Required | Rules |
| --- | --- | --- |
| `id` | yes | Must equal the folder name. `a-z`, `0-9`, `-`, max 48 chars, starts with a letter or digit. Never change it after release: the enable state and settings are keyed by it. |
| `name` | yes | Shown in Settings and as the bar module label. |
| `version` | yes | Free-form string; use semver. |
| `author` | yes | String, or `{"name": "...", "email": "...", "url": "..."}` (only `name` is shown). |
| `description` | yes | Shown from the info icon in Settings > Plugins. |
| `vellumApi` | yes | Integer plugin API version the plugin targets. Currently `1`. A higher number than the shell provides marks the plugin invalid. |
| `entryPoints` | yes | Object with any of `main`, `barWidget`, `settings`: relative `.qml` paths inside the folder (no `/` prefix, no `..`). |
| `license`, `homepage` | no | Shown as metadata when the row is expanded. |
| `icon` | no | One Nerd Font glyph; used in the Top bar layout editor. Default 󰐱. |
| `bar.defaultZone` | no | `left`, `center`, `right` (default) or `hidden`: where the bar widget first appears. The user can move it in Settings > Top bar. |

Validate the JSON before anything else: `python3 -m json.tool plugins/<id>/plugin.json`.

## Entry points

Every entry point is created with an initial `api` property. **Declare
`property var api: null` in every entry point's root object**, and
`property var barScreen: null` in a bar widget. An undeclared initial property
logs `Setting initial properties failed` (the object is still created).

### `main`: shared state and background work

- Created once when the plugin is turned on, destroyed when it is turned off,
  when its manifest changes, or when the shell reloads.
- Root type: `QtObject`, `Item` or Quickshell `Scope`. It may own Quickshell
  windows (`PanelWindow`, `FloatingWindow`), `Process`, `FileView`, `Timer`,
  `IpcHandler`, etc.
- The other entry points reach it as `api.main`. Put state that every monitor's
  bar widget shares here, not in the widget. `api.main` can be `null` (the main
  file failed, or it is created a tick after the widget): always guard it.
- Inside a `QtObject` root, child objects must be assigned to properties
  (`property Timer tick: Timer { ... }`), because `QtObject` has no default
  property. An `Item` or `Scope` root takes plain children.

### `barWidget`: a top-bar module

- One instance per monitor, registered in the bar catalog as `plugin:<id>`.
  Receives `api` and `barScreen` (the bar's `ShellScreen`).
- Size: set `implicitWidth` (the slot sizes to it) and
  `height: parent ? parent.height : 0`. The bar is `api.barHeight` px tall (26).
- Look like the built-in items (`features/bar/*StatusItem.qml`): a
  `SharedUi.BarPill` at `z: -1` for hover, a `SharedUi.IconGlyph` with
  `iconSize: 14`, text at `font.pixelSize: 10` + `Font.DemiBold`, and a
  `SharedUi.Pressable` filling the item with an `accessibleName`.
- Keep it compact: icon plus a short value. Open details elsewhere
  (`api.openSettings()`, a window owned by `main`, or a command via `api.run`).

### `settings`: the plugin's own settings

- Shown under the plugin's row in Settings > Plugins when the row is expanded
  and the plugin is on. Width is set by the page; height comes from
  `implicitHeight`, so use a `Column` root with `width: parent ? parent.width : 0`.
- Build it from `SharedUi.SettingRow` + `SharedUi.SettingToggle` /
  `SettingSelect` / `SettingSlider`, like the shell's own settings pages. Read
  values with `api.setting(key, fallback)` and save with `api.setSetting(key, value)`.

## The `api` object (plugin API 1)

| Member | Type | Meaning |
| --- | --- | --- |
| `api.pluginId` | string | The plugin id. |
| `api.manifest` | object | The normalized manifest (`name`, `version`, `author`, `entryPoints`, `dir`, `enabled`, ...). |
| `api.dir` | string | Absolute path of the plugin folder. |
| `api.path(rel)` / `api.url(rel)` | function | Absolute path / `file://` URL of a file in the folder (images, extra QML for `Loader.source`). |
| `api.theme` | object | Live palette: `background`, `foreground`, `accent`, `surface`, `muted`, `outline`, `warning` (colors). Bind to it, never hard-code colors. |
| `api.backend` | object | `core/Backend.qml`: `connected`, `call(domain, method, params, callback)`, `topics.<name>`, `subscribe(topic)` / `unsubscribe(topic)`. Can be offline: check `connected` and degrade. |
| `api.shellDir` | string | The shell directory. |
| `api.barHeight` | int | Top bar height in px. |
| `api.gameModeActive` | bool | True while game mode is on (a fullscreen app or a game is visible). Release the GPU and heavy work, and do not open windows. Read it as `api.gameModeActive === true` so the plugin still loads on shells without it. |
| `api.main` | object or null | The `main` entry point instance. |
| `api.config` | object | This plugin's saved settings (reactive). |
| `api.setting(key, fallback)` | function | One saved value, or `fallback`. Reactive in bindings. |
| `api.setSetting(key, value)` | function | Save a JSON value; `undefined` deletes the key. Writes `settings.json`. Do not call it on every frame or keystroke: save on commit. |
| `api.focusedScreen()` | function | The focused monitor's `ShellScreen` (for windows `main` opens). |
| `api.run(argv)` | function | Run a detached command, e.g. `api.run(["notify-send", "Hi"])`. Always an argv array, never a shell string built from user data. For output, use your own `Quickshell.Io` `Process` with a `StdioCollector`. |
| `api.openSettings()` | function | Open Settings > Plugins with this plugin expanded. |
| `api.log(msg)` / `api.warn(msg)` | function | Log with a `[plugin:<id>]` prefix (`console.info` / `console.warn`; plain `console.log` is hidden in Quickshell's default log level). |

API compatibility: members are only ever added under API 1. If a plugin needs
something that is missing, extend `core/PluginApi.qml` (and this table) rather
than reaching into shell internals.

## Imports

```qml
import QtQuick
import Quickshell            // Quickshell.execDetached, Quickshell.env, windows
import Quickshell.Io         // Process, StdioCollector, FileView, IpcHandler
import "../../ui" as SharedUi
```

`../../ui` resolves because plugins sit two levels under the shell root. Use only
`ui/` (feature-independent components: `IconGlyph`, `BarPill`, `Pressable`,
`ActionButton`, `SettingRow`, `SettingToggle`, `SettingSelect`, `SettingSlider`,
`SearchField`, `ListRow`, `StatusRow`, ...). Do not import `features/` or `core/`
types: they are shell internals and may change; get shared state through `api`.

On Hyprland 0.57 with a Lua config, Quickshell's `Quickshell.Hyprland` monitor and
workspace models can be empty; read `hyprctl -j` output through a `Process` instead.

## Style and behaviour rules

These come from `AGENTS.md` (UI style rules); apply them to plugin UI too.

- Set `font.family` on every `Text`: `"OpenMono Kinky"`. Draw icons with
  `SharedUi.IconGlyph` and `iconSize`, not a plain `Text`.
- Type scale: titles 18–26 px, section headings 13–17 px Medium/DemiBold, body and
  controls 11–13 px, metadata 9–10 px. Nothing below 9 px; prose and actionable
  labels at least 10 px.
- Colors from `api.theme`: `foreground` primary, `muted` supporting, `accent` for
  active/selected/actionable only. Secondary text at opacity ≥ 0.7.
- 4 px spacing rhythm (4, 8, 12, 16, 24). Interactive targets ≥ 28 px high;
  settings rows ≥ 44 px (`SettingRow` already is).
- Render external text (command output, network data, notifications, file
  contents) with `textFormat: Text.PlainText`, and choose `elide` or `wrapMode`.
- In settings rows, put explanations in `description` (info icon) and only state
  or data in `detail`.
- The plugin runs inside the shell process: no busy loops, no synchronous heavy
  work, no `Timer` faster than the data changes. Prefer events (`FileView`
  `watchChanges`, backend topics, D-Bus via Quickshell services) over polling.
- Degrade gracefully: if a command or the daemon is missing, show one clear
  empty state; never throw from a binding.
- Keep everything inside the plugin folder. Do not edit shell files, generated
  theme files, or `settings.json` directly.

## Workflow

1. **Read the reference plugin** `plugins/uptime/` and pick an id.
2. **Create** `plugins/<id>/plugin.json` and the entry points (templates below).
3. **Lint**:
   ```bash
   python3 -m json.tool plugins/<id>/plugin.json >/dev/null
   /usr/lib64/qt6/bin/qmllint plugins/<id>/*.qml   # or the Qt 6 qmllint on PATH
   ```
   `unqualified` and `missing-property` warnings about Quickshell types are
   normal (qmllint does not know them); `Error:` lines are not.
4. **Enable and check** (the running shell picks the folder up on its own):
   ```bash
   SHELL_QML=~/.config/quickshell/vellum_shell/shell.qml
   quickshell ipc --path "$SHELL_QML" call plugins rescan
   quickshell ipc --path "$SHELL_QML" call plugins list      # id, on/off/invalid, version, error
   quickshell ipc --path "$SHELL_QML" call plugins enable <id>
   quickshell log --path "$SHELL_QML" -t 40                   # look for [plugin:<id>] and warnings
   ```
   Or let the user flip the switch in Settings > Plugins
   (`... call plugins settings <id>` opens it there).
   Enabling runs the plugin's code in the user's live shell: only enable it
   when the user asked for that, and tell them it is now on.
5. **Iterate**: while a plugin is on, saving any of its entry-point files
   reloads the whole shell (the QML engine caches compiled components, so a
   reload is the only way to pick up new code). Manifest edits are picked up
   live. Check the log after each change.
6. **Restarting the shell** is rarely needed. If it is, do not run `quickshell`,
   `scripts/theme-refresh` or `scripts/shell-run` from an agent's shell: the
   process would die with the agent session. Launch it through the compositor,
   e.g. `hyprctl dispatch 'hl.dsp.exec_cmd(os.getenv("HOME") .. "/.config/quickshell/vellum_shell/scripts/theme-refresh")'`
   (Lua config) or `hyprctl dispatch exec <shell>/scripts/theme-refresh`.
7. **Report**: tell the user the plugin's folder, whether it is enabled, and
   anything that still needs a visual check.

When a plugin is listed as `invalid`, the fourth column of `plugins list` (and
the row detail in Settings) names every manifest problem. A runtime error
(QML that does not compile, a component that cannot be created) appears in the
same column with the file, line and message.

## Templates

`plugin.json`: see above.

`Main.qml`:

```qml
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property var api: null

    property string value: ""

    property Process probe: Process {
        command: ["date", "+%H:%M"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.value = text.trim()
        }
    }

    property Timer refresh: Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.probe.running = true
    }
}
```

`BarWidget.qml`:

```qml
import QtQuick
import "../../ui" as SharedUi

Item {
    id: root

    property var api: null
    property var barScreen: null

    readonly property var theme: api ? api.theme : null
    readonly property string value: api && api.main ? api.main.value : "…"

    implicitWidth: content.implicitWidth + 12
    height: parent ? parent.height : 0

    SharedUi.BarPill {
        theme: root.theme
        hovered: press.containsMouse
        z: -1
    }

    Row {
        id: content

        anchors.centerIn: parent
        spacing: 4

        SharedUi.IconGlyph {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            text: "󰐱"
            color: root.theme ? root.theme.foreground : "#e8ddc7"
            iconSize: 14
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.value
            textFormat: Text.PlainText
            color: root.theme ? root.theme.foreground : "#e8ddc7"
            font.family: "OpenMono Kinky"
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }

    SharedUi.Pressable {
        id: press

        anchors.fill: parent
        theme: root.theme
        accessibleName: "My Plugin " + root.value
        onClicked: if (root.api) root.api.openSettings()
    }
}
```

`Settings.qml`:

```qml
import QtQuick
import "../../ui" as SharedUi

Column {
    id: root

    property var api: null

    width: parent ? parent.width : 0

    SharedUi.SettingRow {
        theme: root.api ? root.api.theme : null
        label: "Show seconds"
        description: "Adds seconds to the time in the bar."
        controlWidth: 48

        SharedUi.SettingToggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.api ? root.api.theme : null
            checked: root.api ? root.api.setting("seconds", false) : false
            onToggled: (value) => root.api.setSetting("seconds", value)
        }
    }
}
```

## Checklist before handing back

- [ ] `plugin.json` parses; `id` equals the folder name; `version`, `author`,
      `description`, `vellumApi: 1`, `entryPoints` present.
- [ ] Every entry point declares `property var api: null`; bar widgets also
      `property var barScreen: null`; `api.main` is null-guarded.
- [ ] Fonts, sizes, colors and spacing follow the rules above; external text is
      `Text.PlainText`.
- [ ] No fast polling; missing commands or an offline daemon degrade quietly.
- [ ] qmllint shows no `Error:`; `plugins list` shows the plugin without an error;
      the log has no warnings from it.
- [ ] Nothing outside `plugins/<id>/` was changed, unless the task was the plugin
      system itself (then also run `./scripts/check`).
