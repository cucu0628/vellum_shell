import QtQuick
import Quickshell.Io

// A Hyprland billentyukombinaciok listaja. A `scripts/keybindings-list` a
// `hyprctl binds -j` JSON-jat adja, utana `#source` sor mogott a config
// forrasabol olvasott leirasokat; Hyprland nelkul csak az utobbiakat.
Item {
    id: controller

    required property string shellDir
    // A sajat kotesek a backend `hypr` moduljaban elnek (vellum-settings.json
    // -> vellum_tuning.lua). Backend nelkul a lista csak olvashato.
    property var backend: null

    property var bindings: []
    property bool loading: false
    property var customBinds: []
    property bool customLoading: false
    property bool customAvailable: false

    width: 0
    height: 0
    visible: false

    function reload() {
        reloadCustom();
        reloadRuntime();
    }

    function reloadRuntime() {
        if (fetcher.running)
            return ;

        loading = true;
        bindings = [];
        timeout.restart();
        fetcher.command = [shellDir + "/scripts/keybindings-list"];
        fetcher.running = true;
    }

    // Hyprland modmask bitjei, a megjelenitesi sorrendben.
    readonly property var modifierBits: [{
        "bit": 64,
        "name": "SUPER"
    }, {
        "bit": 4,
        "name": "CTRL"
    }, {
        "bit": 8,
        "name": "ALT"
    }, {
        "bit": 1,
        "name": "SHIFT"
    }, {
        "bit": 2,
        "name": "CAPS"
    }, {
        "bit": 16,
        "name": "MOD2"
    }, {
        "bit": 32,
        "name": "MOD3"
    }, {
        "bit": 128,
        "name": "MOD5"
    }]
    readonly property var modifierAliases: ({
        "WIN": "SUPER",
        "LOGO": "SUPER",
        "META": "SUPER",
        "MOD4": "SUPER",
        "CONTROL": "CTRL",
        "MOD1": "ALT"
    })
    readonly property var modifierLabels: ({
        "SUPER": "Super",
        "CTRL": "Ctrl",
        "ALT": "Alt",
        "SHIFT": "Shift",
        "CAPS": "Caps"
    })
    // xkb keysym -> amit a billentyun latni. Ami nincs itt, az alahuzas nelkul
    // es egykarakteresnel nagybetuvel jelenik meg.
    readonly property var keyLabels: ({
        "return": "Enter",
        "space": "Space",
        "tab": "Tab",
        "escape": "Esc",
        "backspace": "Backspace",
        "delete": "Delete",
        "print": "Print",
        "page_up": "Page Up",
        "page_down": "Page Down",
        "left": "←",
        "right": "→",
        "up": "↑",
        "down": "↓",
        "bracketleft": "[",
        "bracketright": "]",
        "minus": "-",
        "equal": "=",
        "plus": "+",
        "comma": ",",
        "period": ".",
        "slash": "/",
        "backslash": "\\",
        "semicolon": ";",
        "apostrophe": "'",
        "grave": "`",
        "less": "<",
        "asterisk": "*",
        "numbersign": "#",
        "odiaeresis": "Ö",
        "udiaeresis": "Ü",
        "oacute": "Ó",
        "odoubleacute": "Ő",
        "uacute": "Ú",
        "eacute": "É",
        "aacute": "Á",
        "udoubleacute": "Ű",
        "iacute": "Í",
        "mouse:272": "Left click",
        "mouse:273": "Right click",
        "mouse:274": "Middle click",
        "mouse_up": "Wheel up",
        "mouse_down": "Wheel down",
        "mouse_left": "Wheel left",
        "mouse_right": "Wheel right",
        "xf86audioraisevolume": "Volume up",
        "xf86audiolowervolume": "Volume down",
        "xf86audiomute": "Mute",
        "xf86audiomicmute": "Mic mute",
        "xf86audioplay": "Play",
        "xf86audiopause": "Pause",
        "xf86audioprev": "Previous",
        "xf86audionext": "Next",
        "xf86audiostop": "Stop",
        "xf86monbrightnessup": "Brightness up",
        "xf86monbrightnessdown": "Brightness down"
    })

    function modifiersFromMask(mask) {
        var result = [];
        for (var i = 0; i < modifierBits.length; i++) {
            if (mask & modifierBits[i].bit)
                result.push(modifierBits[i].name);

        }
        return result;
    }

    // "SUPER + shift + left" -> { modifiers: ["SUPER", "SHIFT"], key: "left" }
    function splitShortcut(text) {
        var parts = text.split("+");
        var modifiers = [];
        var key = "";
        for (var i = 0; i < parts.length; i++) {
            var part = parts[i].trim();
            if (i === parts.length - 1) {
                key = part;
                break;
            }
            var name = part.toUpperCase();
            modifiers.push(modifierAliases[name] || name);
        }
        return {
            "modifiers": modifiers,
            "key": key
        };
    }

    // A forras es a futo Hyprland ugyanarra a kotesre ugyanezt adja, barmilyen
    // sorrendben vagy kis-nagybetuvel irtak a modositokat.
    function shortcutId(modifiers, key) {
        var ordered = [];
        for (var i = 0; i < modifierBits.length; i++) {
            if (modifiers.indexOf(modifierBits[i].name) >= 0)
                ordered.push(modifierBits[i].name);

        }
        return ordered.concat([key.toUpperCase()]).join("+");
    }

    function keyLabel(key) {
        var known = keyLabels[key.toLowerCase()];
        if (known !== undefined)
            return known;

        if (key.length === 1)
            return key.toUpperCase();

        if (key.indexOf("XF86") === 0)
            key = key.slice(4);

        return key.replace(/_/g, " ");
    }

    function formatShortcut(modifiers, key) {
        var parts = [];
        for (var i = 0; i < modifierBits.length; i++) {
            var name = modifierBits[i].name;
            if (modifiers.indexOf(name) >= 0)
                parts.push(modifierLabels[name] || name);

        }
        parts.push(key !== "" ? keyLabel(key) : "Unknown key");
        return parts.join(" + ");
    }

    function load(output) {
        var lines = (output || "").split("\n");
        var marker = lines.indexOf("#source");
        var runtime = (marker < 0 ? lines : lines.slice(0, marker)).join("\n").trim();
        var source = marker < 0 ? [] : parseLines(lines.slice(marker + 1).join("\n"));
        loading = false;
        if (runtime.charAt(0) === "[")
            bindings = parseJson(runtime, source);
        else if (marker < 0)
            bindings = parseLines(runtime);
        else
            bindings = source;
    }

    // A Lua config kotesei a JSON-ban: regebben `__lua`, ujabban
    // `HL.Dispatcher(move)` vagy `function: 0x...`, az `arg` pedig csak egy
    // belso sorszam. Lua kotesnel a dispatcher nevet adja ("" ha nincs),
    // klasszikus dispatchernel null-t.
    function luaDispatcherName(dispatcher) {
        if (dispatcher === "__lua" || dispatcher.indexOf("function:") === 0)
            return "";

        var match = /^HL\.Dispatcher\((.*)\)$/.exec(dispatcher);
        return match ? match[1] : null;
    }

    // Vegso tartalek, ha a forrasban sincs leiras: "toggle_special" -> "Toggle special".
    function humanizeDispatcher(name) {
        if (name === "")
            return "Lua action";

        var text = name.replace(/[_.]/g, " ");
        return text.charAt(0).toUpperCase() + text.slice(1);
    }

    // A futo Hyprland a mertekado: ami a JSON-ban van, az el. A Lua config
    // kotesei viszont nem mondjak meg a muveletet, ezert annak leirasa -- es
    // a `code:NN` kotesek billentyuje -- a forrasbol jon.
    function parseJson(text, source) {
        var parsed = [];
        try {
            parsed = JSON.parse(text);
        } catch (error) {
            return source;
        }
        var byId = {};
        var byDescription = {};
        for (var s = 0; s < source.length; s++) {
            byId[source[s].id] = source[s];
            if (byDescription[source[s].action] === undefined)
                byDescription[source[s].action] = source[s];

        }
        var result = [];
        for (var i = 0; i < parsed.length; i++) {
            var binding = parsed[i];
            var description = binding.description || "";
            var modifiers = modifiersFromMask(binding.modmask || 0);
            var key = binding.key || "";
            if (key === "" && binding.keycode)
                key = "code:" + binding.keycode;

            var known = key !== "" ? byId[shortcutId(modifiers, key)] : (description !== "" ? byDescription[description] : undefined);
            if (key === "" && known) {
                modifiers = known.modifiers;
                key = known.key;
            }
            var action = description;
            var luaName = luaDispatcherName(binding.dispatcher || "");
            if (action === "" && luaName !== null)
                action = known ? known.action : humanizeDispatcher(luaName);
            else if (action === "")
                action = humanizeDispatcher(binding.dispatcher || "") + (binding.arg ? " " + binding.arg : "");
            if (key === "" && action === "")
                continue;

            result.push({
                "shortcut": formatShortcut(modifiers, key),
                "action": action
            });
        }
        return result;
    }

    // Forras-sorok: `kombinacio<TAB>muvelet` vagy `kombinacio → muvelet`.
    function parseLines(text) {
        var lines = text.split("\n");
        var result = [];
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line === "")
                continue;

            var index = line.indexOf("\t");
            if (index < 0)
                index = line.indexOf("→");

            var parts = splitShortcut(index >= 0 ? line.slice(0, index) : line);
            result.push({
                "id": shortcutId(parts.modifiers, parts.key),
                "modifiers": parts.modifiers,
                "key": parts.key,
                "shortcut": formatShortcut(parts.modifiers, parts.key),
                "action": index >= 0 ? line.slice(index + 1).trim() : ""
            });
        }
        return result;
    }

    function reloadCustom() {
        if (!backend) {
            customAvailable = false;
            return ;
        }
        customLoading = true;
        backend.call("hypr", "stored", {}, (result, error) => {
            controller.customLoading = false;
            controller.customAvailable = !error;
            if (error) {
                console.warn("Keybindings: a sajat kotesek nem olvashatoak:", error.message);
                return ;
            }
            controller.customBinds = result && result.binds ? result.binds : [];
        });
    }

    // done(errorMessage): ures szoveg, ha sikerult. A futo kotesek listaja egy
    // kis kesessel frissul, mert egy `hyprctl reload` utan kell egy pillanat.
    function saveBind(bind, done) {
        if (!backend) {
            done("The Vellum backend is not running.");
            return ;
        }
        backend.call("hypr", "setBind", {
            "bind": bind
        }, (result, error) => {
            if (error) {
                done(error.message || "Could not save the shortcut.");
                return ;
            }
            controller.customBinds = result.binds || [];
            runtimeRefresh.restart();
            done("");
        });
    }

    function removeBind(id, done) {
        if (!backend)
            return ;

        backend.call("hypr", "removeBind", {
            "id": id
        }, (result, error) => {
            if (!error) {
                controller.customBinds = result.binds || [];
                runtimeRefresh.restart();
            }
            if (done)
                done(error ? (error.message || "Could not delete the shortcut.") : "");

        });
    }

    function setBindEnabled(bind, enabled) {
        var copy = JSON.parse(JSON.stringify(bind));
        copy.disabled = !enabled;
        saveBind(copy, (message) => {
            if (message !== "")
                console.warn("Keybindings:", message);

        });
    }

    // Egy tarolt kotes "SUPER + SHIFT + T" alakja a lista billentyusapkaihoz.
    function bindLabel(keys) {
        var parts = splitShortcut(keys || "");
        return formatShortcut(parts.modifiers, parts.key);
    }

    // A futo Hyprland mit csinal most ezen a kombinacion. A sajat kotesunk
    // a leirasaval szerepel a listaban, azt `ownAction` kiszuri.
    function runtimeActionFor(modifiers, key, ownAction) {
        if (key === "")
            return "";

        var label = formatShortcut(modifiers, key).toLowerCase();
        for (var i = 0; i < bindings.length; i++) {
            if (bindings[i].shortcut.toLowerCase() === label && bindings[i].action !== ownAction)
                return bindings[i].action;

        }
        return "";
    }

    function customBindFor(modifiers, key, ownId) {
        var id = shortcutId(modifiers, key);
        for (var i = 0; i < customBinds.length; i++) {
            var bind = customBinds[i];
            if (bind.id === ownId || bind.disabled)
                continue;

            var parts = splitShortcut(bind.keys);
            if (shortcutId(parts.modifiers, parts.key) === id)
                return bind;

        }
        return null;
    }

    // Leutott billentyu -> xkb keysym nev, ahogy a Hyprland varja. A Hyprland
    // a modosito nelkuli szintet illeszti, ezert Shifttel lenyomott szamnal
    // vagy irasjelnel (ahol a Qt mar az eltolt jelet adja) es minden
    // ismeretlen billentyunel a fizikai `code:NN` a biztos valasztas.
    function keyNameForEvent(event) {
        var key = event.key;
        var shifted = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (key >= Qt.Key_A && key <= Qt.Key_Z)
            return String.fromCharCode(key);

        if (key >= Qt.Key_0 && key <= Qt.Key_9 && !shifted)
            return String.fromCharCode(key);

        if (key >= Qt.Key_F1 && key <= Qt.Key_F35)
            return "F" + (key - Qt.Key_F1 + 1);

        switch (key) {
        case Qt.Key_Return:
        case Qt.Key_Enter:
            return "Return";
        case Qt.Key_Space:
            return "space";
        case Qt.Key_Tab:
        case Qt.Key_Backtab:
            return "Tab";
        case Qt.Key_Backspace:
            return "BackSpace";
        case Qt.Key_Delete:
            return "Delete";
        case Qt.Key_Insert:
            return "Insert";
        case Qt.Key_Home:
            return "Home";
        case Qt.Key_End:
            return "End";
        case Qt.Key_PageUp:
            return "Page_Up";
        case Qt.Key_PageDown:
            return "Page_Down";
        case Qt.Key_Left:
            return "left";
        case Qt.Key_Right:
            return "right";
        case Qt.Key_Up:
            return "up";
        case Qt.Key_Down:
            return "down";
        case Qt.Key_Print:
            return "Print";
        case Qt.Key_Pause:
            return "Pause";
        case Qt.Key_VolumeUp:
            return "XF86AudioRaiseVolume";
        case Qt.Key_VolumeDown:
            return "XF86AudioLowerVolume";
        case Qt.Key_VolumeMute:
            return "XF86AudioMute";
        case Qt.Key_MicMute:
            return "XF86AudioMicMute";
        case Qt.Key_MediaPlay:
        case Qt.Key_MediaTogglePlayPause:
            return "XF86AudioPlay";
        case Qt.Key_MediaPause:
            return "XF86AudioPause";
        case Qt.Key_MediaNext:
            return "XF86AudioNext";
        case Qt.Key_MediaPrevious:
            return "XF86AudioPrev";
        case Qt.Key_MediaStop:
            return "XF86AudioStop";
        case Qt.Key_Calculator:
            return "XF86Calculator";
        case Qt.Key_HomePage:
            return "XF86HomePage";
        case Qt.Key_LaunchMail:
            return "XF86Mail";
        }
        var text = event.text || "";
        if (!shifted && text.length === 1) {
            var symbol = textKeysyms[text.toLowerCase()];
            if (symbol !== undefined)
                return symbol;

        }
        return event.nativeScanCode > 0 ? "code:" + event.nativeScanCode : "";
    }

    function isModifierKey(key) {
        return key === Qt.Key_Shift || key === Qt.Key_Control || key === Qt.Key_Meta || key === Qt.Key_Alt || key === Qt.Key_AltGr || key === Qt.Key_Super_L || key === Qt.Key_Super_R || key === Qt.Key_Hyper_L || key === Qt.Key_Hyper_R || key === Qt.Key_CapsLock || key === Qt.Key_NumLock;
    }

    function modifiersForEvent(event) {
        var result = [];
        if (event.modifiers & Qt.MetaModifier)
            result.push("SUPER");

        if (event.modifiers & Qt.ControlModifier)
            result.push("CTRL");

        if (event.modifiers & Qt.AltModifier)
            result.push("ALT");

        if (event.modifiers & Qt.ShiftModifier)
            result.push("SHIFT");

        return result;
    }

    // Egykarakteres, modosito nelkuli irasjelek es a magyar ekezetes betuk
    // keysym-neve.
    readonly property var textKeysyms: ({
        ",": "comma",
        ".": "period",
        "-": "minus",
        "=": "equal",
        "+": "plus",
        "*": "asterisk",
        "/": "slash",
        "\\": "backslash",
        ";": "semicolon",
        "'": "apostrophe",
        "`": "grave",
        "[": "bracketleft",
        "]": "bracketright",
        "<": "less",
        "#": "numbersign",
        "ö": "odiaeresis",
        "ü": "udiaeresis",
        "ó": "oacute",
        "ő": "odoubleacute",
        "ú": "uacute",
        "é": "eacute",
        "á": "aacute",
        "ű": "udoubleacute",
        "í": "iacute"
    })

    Timer {
        id: runtimeRefresh

        interval: 450
        onTriggered: controller.reloadRuntime()
    }

    Timer {
        id: timeout

        interval: 3500
        onTriggered: {
            if (fetcher.running)
                fetcher.signal(9);

            controller.loading = false;
        }
    }

    Process {
        id: fetcher

        onExited: (exitCode) => {
            timeout.stop();
            controller.loading = false;
            if (exitCode !== 0)
                controller.bindings = [];

        }

        stdout: StdioCollector {
            onStreamFinished: controller.load(this.text || "")
        }

    }

}
