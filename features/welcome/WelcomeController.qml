import QtQuick
import Quickshell
import Quickshell.Io

// A Welcome ablak allapota. A `scripts/doctor --json` egyszeri futtatasabol
// tudja, mi hianyzik -- ugyanabbol a listabol, amit az install.sh a vegen
// kiir. Nem pollozunk: a shell indulasakor egyszer fut, utana csak kerésre
// ("Check again") es egy javitas utan, amikor a terminalban futo javitas a
// `welcome recheck` IPC-hivassal jelez vissza.
//
// Elso indulaskor magatol megnyilik; kesobb csak akkor, ha egy kotelezo elem
// hianyzik, es a felhasznalo ezt nem kapcsolta ki (`welcome.showWhenMissing`).
Item {
    id: controller

    required property string shellDir
    // A kozos `settings.json` (core/SettingsStore.qml).
    property var settings: null
    // core/TerminalController: a javitasok a valasztott terminalban futnak.
    property var terminal: null

    readonly property string doctorPath: shellDir + "/scripts/doctor"
    readonly property string installerPath: shellDir + "/install.sh"

    // A Hyprland-szabaly, ami tiling modban is lebegteti az ablakot. A backend
    // `hypr.prepare`-je ugyanezt regisztralja (backend/src/modules/hypr.rs,
    // WELCOME_WINDOW_RULE) -- a shell megis maga is beallitja nyitas elott,
    // hogy regi vagy hianyzo daemon mellett se csempezodjon. A `name` miatt az
    // ismetelt `eval` nem halmoz fel masolatokat.
    readonly property string windowRule: [
        "hl.window_rule({",
        "    name = \"vellum-welcome\",",
        "    match = {",
        "        class = \"^org\\\\.quickshell$\",",
        "        title = \"^Welcome to Vellum$\",",
        "    },",
        "    size = { 920, 640 },",
        "    float = true,",
        "    center = true,",
        "})"
    ].join("\n")

    property var checks: []
    property string platformName: ""
    property bool loading: false
    property bool loaded: false
    property bool failed: false
    property bool startupPending: false

    readonly property var problems: sortedProblems(checks)
    readonly property var notes: checks.filter((check) => check.status === "info")
    readonly property var passed: checks.filter((check) => check.status === "ok")
    readonly property int errorCount: checks.filter((check) => check.status === "error").length
    readonly property int warningCount: checks.filter((check) => check.status === "warning").length

    readonly property bool seen: settings ? settings.value("welcome", "seen", false) === true : true
    readonly property bool showWhenMissing: settings ? settings.value("welcome", "showWhenMissing", true) !== false : true

    signal openRequested()

    width: 0
    height: 0
    visible: false

    function sortedProblems(list) {
        var rank = { "error": 0, "warning": 1 };
        return list.filter((check) => check.status === "error" || check.status === "warning")
            .sort((a, b) => rank[a.status] - rank[b.status]);
    }

    function refresh() {
        if (doctor.running)
            return;

        loading = true;
        doctor.command = [doctorPath, "--json"];
        doctor.running = true;
    }

    // A shell indulasakor, amikor az asztal mar kesz: egy felmeres, es ha
    // kell, az ablak. Ha a felhasznalo mar latta es kikapcsolta az automatikus
    // ellenorzest, nem inditjuk el feleslegesen a doctor scriptet.
    function checkAtStartup() {
        if (seen && !showWhenMissing)
            return;
        startupPending = true;
        refresh();
    }

    function decideStartup() {
        if (!startupPending)
            return;

        startupPending = false;
        if (!seen || (showWhenMissing && errorCount > 0))
            openRequested();
    }

    // Az ablak csak a szabaly utan jelenhet meg: a Hyprland a mapeleskor
    // dont a lebegesrol. Ha a hyprctl nem fut le, a tartalek idozito nyit.
    signal windowRuleReady()

    function prepareWindow() {
        if (windowRuleProcess.running)
            return;

        windowRuleProcess.command = ["hyprctl", "eval", windowRule];
        windowRuleProcess.running = true;
        windowRuleTimeout.restart();
    }

    function finishPrepare() {
        if (!windowRuleTimeout.running)
            return;

        windowRuleTimeout.stop();
        windowRuleReady();
    }

    Process {
        id: windowRuleProcess

        onExited: controller.finishPrepare()
    }

    Timer {
        id: windowRuleTimeout

        interval: 800
        onTriggered: controller.windowRuleReady()
    }

    function markSeen() {
        if (settings && !seen)
            settings.setValue("welcome", "seen", true);
    }

    function setShowWhenMissing(value) {
        if (settings)
            settings.setValue("welcome", "showWhenMissing", value === true);
    }

    function load(text) {
        try {
            var report = JSON.parse((text || "").trim());
            checks = Array.isArray(report.checks) ? report.checks : [];
            platformName = report.platformName || "";
            failed = false;
        } catch (error) {
            console.warn("Vellum: a doctor kimenete nem ertelmezheto:", error);
            checks = [];
            failed = true;
        }
        loaded = true;
        loading = false;
        decideStartup();
    }

    // Egy javitas a terminalban, lathatoan: kiirjuk, mit futtatunk, a vegen
    // pedig a shell ujra felmer. A terminalt levalasztva inditjuk, mert egy
    // telepito-lepes a shellt is ujraindithatja -- a sajat gyerekfolyamatait a
    // Quickshell magaval vinne.
    function runInTerminal(title, command) {
        if (!terminal || command === "")
            return;

        var script = [
            "printf '\\n  Vellum · %s\\n\\n  $ %s\\n\\n' \"$1\" \"$2\"",
            "bash -c \"$2\"",
            "status=$?",
            "quickshell ipc --path \"$3\" call welcome recheck >/dev/null 2>&1 || true",
            "if [ \"$status\" -eq 0 ]; then printf '\\n  Done.'; else printf '\\n  Failed (exit %s).' \"$status\"; fi",
            "printf ' Press Enter to close.'",
            "read -r _"
        ].join("; ");
        var argv = ["bash", "-c", script, "vellum-fix", title, command, shellDir + "/shell.qml"];
        // kittyvel a launcher telepitoinek lebego ablaka: a Hyprland inditja,
        // tehat egy shell-ujrainditas sem viszi magaval.
        if (terminal.effectiveId.toLowerCase().indexOf("kitty") >= 0)
            Quickshell.execDetached([shellDir + "/scripts/floating-terminal", "--"].concat(argv));
        else
            Quickshell.execDetached(terminal.argv(argv));
    }

    function fix(check) {
        if (check && check.fix)
            runInTerminal(check.label, check.fix);
    }

    function runInstaller() {
        runInTerminal("Installer", installerPath);
    }

    Process {
        id: doctor

        onExited: (exitCode) => {
            if (controller.loading && exitCode !== 0) {
                controller.failed = true;
                controller.loading = false;
                controller.loaded = true;
                controller.decideStartup();
            }
        }

        stdout: StdioCollector {
            onStreamFinished: controller.load(this.text)
        }
    }
}
