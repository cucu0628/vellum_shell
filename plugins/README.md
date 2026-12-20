# Vellum Shell plugins

Every folder here is one plugin. The shell finds new folders on its own, lists
them in **Settings > Plugins**, and runs a plugin only after you turn it on
there. Plugins run inside the shell with its permissions, so only turn on
plugins you trust.

```text
plugins/<id>/
├── plugin.json      manifest: id, name, version, author, description, ...
├── Main.qml         optional: shared state / background work
├── BarWidget.qml    optional: a top-bar module (placed in Settings > Top bar)
└── Settings.qml     optional: shown under the plugin in Settings > Plugins
```

Minimal `plugin.json`:

```json
{
  "id": "my-plugin",
  "name": "My Plugin",
  "version": "1.0.0",
  "author": "Your Name",
  "description": "What the plugin shows or does.",
  "vellumApi": 1,
  "entryPoints": { "barWidget": "BarWidget.qml" }
}
```

`id` must equal the folder name (`a-z`, `0-9`, `-`). Optional fields: `license`,
`homepage`, `icon` (a Nerd Font glyph), and `bar.defaultZone` (`left`, `center`,
`right`, `hidden`).

`uptime/` is a small reference plugin that uses every entry point.

The full guide (the `api` object, templates, style rules, debugging) is the
agent skill in [`.agents/skills/vellum-plugin-dev/SKILL.md`](../.agents/skills/vellum-plugin-dev/SKILL.md);
it reads just as well for people.

Useful commands:

```bash
SHELL_QML=~/.config/quickshell/vellum_shell/shell.qml
quickshell ipc --path "$SHELL_QML" call plugins list          # id, on/off/invalid, version, error
quickshell ipc --path "$SHELL_QML" call plugins enable <id>
quickshell ipc --path "$SHELL_QML" call plugins disable <id>
quickshell log --path "$SHELL_QML" -t 40                       # [plugin:<id>] messages and errors
```

While a plugin is on, saving one of its QML files reloads the shell so the new
code takes effect; manifest edits apply without a reload.
