pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi

// Az xdg-desktop-portal fajlvalasztoja (lasd PortalController). Teljes
// kepernyos overlay, mint a Polkit es a Wi-Fi jelszo dialogus: az alkalmazas
// addig var, amig nincs valasz.
//
// Billentyuzet: nyilak, Enter (megnyitas / mappaba lepes), Backspace vagy
// Alt+Fel (szulo mappa), Ctrl+L (utvonal), Ctrl+H (rejtett fajlok), Ctrl+A
// (mindet, ha tobbet is lehet), beturol ugras a listaban, Esc (megse).
PanelWindow {
    id: window

    required property var agent
    property var theme: null
    property var screenProvider: null

    readonly property var request: agent && agent.dialog === "file" ? agent.request : null
    readonly property bool opened: request !== null
    readonly property string kind: request ? request.kind : "open"
    readonly property bool saving: kind === "save"
    readonly property bool savingMany: kind === "saveFiles"
    readonly property bool multiple: request ? request.multiple === true : false
    // Mappat valasztunk: a lista csak mappakat mutat.
    readonly property bool folderMode: savingMany || (request ? request.directory === true : false)
    readonly property var filters: request && request.filters ? request.filters : []
    readonly property var choices: request && request.choices ? request.choices : []
    readonly property var places: request && request.places ? request.places : []
    readonly property var conflicts: agent && agent.conflicts ? agent.conflicts : []
    readonly property bool busy: agent ? agent.busy : false

    readonly property string panelBg: theme ? theme.background : "#11130f"
    readonly property string panelFg: theme ? theme.foreground : "#e8ddc7"
    readonly property string panelAccent: theme ? theme.accent : "#b7372f"
    readonly property string mutedFg: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string inkBg: theme && theme.surface ? theme.surface : "#191b16"
    readonly property string warningFg: theme && theme.warning ? theme.warning : "#c9693f"

    property string folder: ""
    property bool showHidden: false
    property int filterIndex: -1
    // A kijelolt bejegyzesek utvonalai; a `selectedDirs` mondja meg, melyik mappa.
    property var selection: []
    property var selectedDirs: ({})
    property int anchorIndex: -1
    property var choiceValues: ({})
    // A legutobb kuldott utvonalak: felulirasi megerositeskor ezeket kuldjuk ujra.
    property var sentPaths: []
    property string notice: ""
    property string typed: ""

    readonly property var activePatterns: {
        if (filterIndex < 0 || filterIndex >= filters.length) return ["*"]
        var patterns = filters[filterIndex].patterns || []
        return patterns.length === 0 || patterns.indexOf("*") >= 0 ? ["*"] : patterns
    }
    readonly property string appName: {
        if (!request || !request.appId) return ""
        // A values olvasasa fuggoseg: kesobb betoltott desktop adatbazisnal is frissul.
        var entry = DesktopEntries.applications.values ? DesktopEntries.byId(request.appId) : null
        return entry && entry.name ? entry.name : request.appId
    }

    function titleText() {
        if (!request) return ""
        if (request.title) return request.title
        if (saving) return "Save file"
        if (savingMany) return "Save files"
        if (request.directory) return multiple ? "Select folders" : "Select a folder"
        return multiple ? "Open files" : "Open a file"
    }

    function subtitleText() {
        if (!request) return ""
        var parts = []
        if (appName !== "") parts.push(appName)
        if (savingMany && request.files) parts.push(request.files.length === 1 ? "1 file" : request.files.length + " files")
        return parts.join(" · ")
    }

    function acceptText() {
        if (busy) return "Working…"
        if (request && request.acceptLabel) return request.acceptLabel
        if (saving || savingMany) return "Save"
        if (request && request.directory) return "Select"
        return "Open"
    }

    function folderUrl(path) {
        var parts = path.split("/")
        for (var i = 0; i < parts.length; i++) parts[i] = encodeURIComponent(parts[i])
        return "file://" + parts.join("/")
    }

    function parentOf(path) {
        var index = path.lastIndexOf("/")
        return index <= 0 ? "/" : path.substring(0, index)
    }

    function joinPath(dir, name) {
        return dir === "/" ? "/" + name : dir + "/" + name
    }

    function baseName(path) {
        return path === "/" ? "/" : path.substring(path.lastIndexOf("/") + 1)
    }

    // Uj kerdes: minden allapot a keresbol indul. Kesleltetve hivjuk, mert a
    // `requestId` valtozasakor a tobbi szarmaztatott binding (`request`,
    // `saving`, `choices`) meg a regi kerest mutathatja.
    function resetForRequest() {
        var next = agent ? agent.request : null
        if (!next || next.dialog !== "file") return
        filterIndex = next.currentFilter !== undefined ? next.currentFilter : -1
        var values = {}
        var list = next.choices || []
        for (var i = 0; i < list.length; i++) values[list[i].id] = list[i].selected
        choiceValues = values
        sentPaths = []
        typed = ""
        openFolder(next.folder || "/")
        nameField.text = next.name || ""
        focusTimer.restart()
    }

    function openFolder(path) {
        if (!path) return
        folder = path
        clearSelection()
        notice = ""
        if (agent) agent.clearConflicts()
        if (!locationField.inputFocused) locationField.text = path
        fileList.currentIndex = -1
        fileList.positionViewAtBeginning()
    }

    function clearSelection() {
        selection = []
        selectedDirs = {}
        anchorIndex = -1
    }

    function entryPath(index) {
        return String(folderModel.get(index, "filePath"))
    }

    function entryIsDir(index) {
        return folderModel.get(index, "fileIsDir") === true
    }

    // O(1) tagsag-ellenorzes minden sorhoz es Ctrl+kattintashoz: barmely
    // `selection` ertekadasnal automatikusan frissul.
    readonly property var selectedMap: {
        var map = Object.create(null)
        for (var i = 0; i < selection.length; i++) map[selection[i]] = true
        return map
    }

    function isSelected(path) {
        return selectedMap[path] === true
    }

    function setSelection(indices) {
        var paths = []
        var dirs = {}
        for (var i = 0; i < indices.length; i++) {
            var path = entryPath(indices[i])
            paths.push(path)
            if (entryIsDir(indices[i])) dirs[path] = true
        }
        selection = paths
        selectedDirs = dirs
    }

    // modifiers: a kattintas vagy billentyu modositoi.
    function selectIndex(index, modifiers) {
        if (index < 0 || index >= folderModel.count) return
        var extend = multiple && (modifiers & Qt.ShiftModifier) && anchorIndex >= 0
        var toggle = multiple && (modifiers & Qt.ControlModifier)
        if (extend) {
            var range = []
            var step = index >= anchorIndex ? 1 : -1
            for (var i = anchorIndex; i !== index + step; i += step) range.push(i)
            setSelection(range)
        } else if (toggle) {
            var indices = []
            var path = entryPath(index)
            for (var j = 0; j < folderModel.count; j++) {
                var selected = isSelected(entryPath(j))
                if (j === index) selected = !selected
                if (selected) indices.push(j)
            }
            setSelection(indices)
            anchorIndex = index
        } else {
            setSelection([index])
            anchorIndex = index
        }
        fileList.currentIndex = index
        notice = ""
        if (agent) agent.clearConflicts()
        if (saving && !entryIsDir(index)) nameField.text = String(folderModel.get(index, "fileName"))
    }

    function selectAll() {
        if (!multiple) return
        var indices = []
        for (var i = 0; i < folderModel.count; i++) {
            if (folderMode || !entryIsDir(i)) indices.push(i)
        }
        setSelection(indices)
    }

    // Dupla kattintas vagy Enter egy soron.
    function activate(index) {
        if (index < 0 || index >= folderModel.count) return
        if (entryIsDir(index)) {
            openFolder(entryPath(index))
            return
        }
        if (saving) {
            nameField.text = String(folderModel.get(index, "fileName"))
        } else {
            setSelection([index])
        }
        accept()
    }

    function accept() {
        if (!agent || !request || busy) return
        notice = ""
        if (saving) {
            var name = nameField.text.trim()
            if (name === "") {
                notice = "Enter a file name."
                nameField.forceInputFocus()
                return
            }
            if (name.indexOf("/") >= 0 || name.charAt(0) === "~") {
                acceptTypedPath(name)
                return
            }
            send([joinPath(folder, name)], false)
            return
        }
        if (folderMode) {
            var dirs = selection.length > 0 ? selection : [folder]
            if (!multiple) dirs = [dirs[0]]
            send(dirs, false)
            return
        }
        var files = []
        for (var i = 0; i < selection.length; i++) {
            if (!selectedDirs[selection[i]]) files.push(selection[i])
        }
        if (files.length === 0) {
            if (selection.length === 1) openFolder(selection[0])
            else notice = multiple ? "Select one or more files." : "Select a file."
            return
        }
        send(files, false)
    }

    // Mentesnel a nevmezobe irt utvonal: mappa eseten oda lepunk, kulonben
    // az a cel.
    function acceptTypedPath(text) {
        agent.resolve(text, folder, function(result) {
            if (!result) {
                window.notice = "The path could not be checked."
            } else if (result.dir) {
                window.openFolder(result.path)
                nameField.text = ""
            } else {
                window.send([result.path], false)
            }
        })
    }

    function send(paths, replace) {
        sentPaths = paths
        agent.respondFiles(paths, choiceValues, filters.length > 0 ? filterIndex : -1, replace)
    }

    function confirmReplace() {
        if (sentPaths.length > 0) send(sentPaths, true)
    }

    function cancel() {
        if (agent) agent.cancel()
    }

    // Az utvonalmezo Enterje.
    function goToTyped() {
        var text = locationField.text.trim()
        if (text === "" || !agent) return
        agent.resolve(text, folder, function(result) {
            if (!result) {
                window.notice = "The path could not be checked."
                return
            }
            if (!result.exists) {
                window.notice = "“" + window.baseName(result.path) + "” does not exist."
                return
            }
            if (result.dir) {
                window.openFolder(result.path)
                locationField.text = result.path
                window.focusList()
                return
            }
            if (window.folderMode) {
                window.notice = "Select a folder."
                return
            }
            window.openFolder(window.parentOf(result.path))
            locationField.text = window.folder
            if (window.saving) {
                nameField.text = window.baseName(result.path)
                nameField.forceInputFocus()
            } else {
                window.selection = [result.path]
                window.selectedDirs = {}
                window.accept()
            }
        })
    }

    function focusList() {
        fileList.forceActiveFocus()
        if (fileList.currentIndex < 0 && folderModel.count > 0) fileList.currentIndex = 0
    }

    function focusLocation(text) {
        locationField.forceInputFocus()
        if (text !== undefined) locationField.text = text
        else locationField.selectAll()
    }

    function focusInitial() {
        if (saving) {
            nameField.forceInputFocus()
            var name = nameField.text
            var dot = name.lastIndexOf(".")
            if (dot > 0) nameField.select(0, dot)
            else nameField.selectAll()
        } else {
            focusList()
        }
    }

    function typeAhead(text) {
        typed += text.toLowerCase()
        typeAheadTimer.restart()
        for (var i = 0; i < folderModel.count; i++) {
            if (String(folderModel.get(i, "fileName")).toLowerCase().indexOf(typed) === 0) {
                selectIndex(i, 0)
                fileList.positionViewAtIndex(i, ListView.Contain)
                return
            }
        }
    }

    function moveCurrent(delta, modifiers) {
        if (folderModel.count === 0) return
        var index = fileList.currentIndex < 0 ? 0 : Math.max(0, Math.min(folderModel.count - 1, fileList.currentIndex + delta))
        if (multiple && (modifiers & Qt.ControlModifier)) {
            fileList.currentIndex = index
        } else {
            selectIndex(index, modifiers)
        }
        fileList.positionViewAtIndex(index, ListView.Contain)
    }

    function handleListKey(event) {
        var mods = event.modifiers
        var page = Math.max(1, Math.floor(fileList.height / 44) - 1)
        if (event.key === Qt.Key_Escape) {
            cancel()
        } else if (event.key === Qt.Key_Up && (mods & Qt.AltModifier)) {
            openFolder(parentOf(folder))
        } else if (event.key === Qt.Key_Up) {
            moveCurrent(-1, mods)
        } else if (event.key === Qt.Key_Down) {
            moveCurrent(1, mods)
        } else if (event.key === Qt.Key_PageUp) {
            moveCurrent(-page, mods)
        } else if (event.key === Qt.Key_PageDown) {
            moveCurrent(page, mods)
        } else if (event.key === Qt.Key_Home) {
            moveCurrent(-folderModel.count, mods)
        } else if (event.key === Qt.Key_End) {
            moveCurrent(folderModel.count, mods)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (selection.length > 1 || fileList.currentIndex < 0) accept()
            else activate(fileList.currentIndex)
        } else if (event.key === Qt.Key_Backspace) {
            openFolder(parentOf(folder))
        } else if (event.key === Qt.Key_Space && multiple && fileList.currentIndex >= 0) {
            selectIndex(fileList.currentIndex, Qt.ControlModifier)
        } else if ((mods & Qt.ControlModifier) && event.key === Qt.Key_H) {
            showHidden = !showHidden
        } else if ((mods & Qt.ControlModifier) && event.key === Qt.Key_L) {
            focusLocation()
        } else if ((mods & Qt.ControlModifier) && event.key === Qt.Key_A) {
            selectAll()
        } else if (event.text === "/" || event.text === "~") {
            focusLocation(event.text)
        } else if (event.text !== "" && !(mods & (Qt.ControlModifier | Qt.AltModifier)) && event.text.charCodeAt(0) >= 32) {
            typeAhead(event.text)
        } else {
            return
        }
        event.accepted = true
    }

    function glyphFor(isDir, suffix) {
        if (isDir) return "󰉋"
        var ext = String(suffix).toLowerCase()
        if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "tif", "tiff", "avif", "heic", "ico", "jxl"].indexOf(ext) >= 0) return "󰈟"
        if (["mp4", "mkv", "webm", "mov", "avi", "m4v", "wmv", "flv"].indexOf(ext) >= 0) return "󰈫"
        if (["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac", "wma"].indexOf(ext) >= 0) return "󰈥"
        if (["zip", "tar", "gz", "xz", "bz2", "zst", "7z", "rar", "tgz"].indexOf(ext) >= 0) return "󰗄"
        if (ext === "pdf") return "󰈦"
        if (["c", "h", "cpp", "hpp", "rs", "py", "js", "ts", "qml", "json", "sh", "toml", "yaml", "yml", "lua", "go", "java", "html", "css"].indexOf(ext) >= 0) return "󰈮"
        if (["txt", "md", "odt", "doc", "docx", "rtf", "ods", "xls", "xlsx", "csv", "odp", "ppt", "pptx", "epub"].indexOf(ext) >= 0) return "󰈙"
        return "󰈔"
    }

    function placeGlyph(kind) {
        switch (kind) {
        case "home": return "󰋜"
        case "desktop": return "󰍹"
        case "documents": return "󰈙"
        case "downloads": return "󰇚"
        case "music": return "󰝚"
        case "pictures": return "󰋩"
        case "videos": return "󰕧"
        case "bookmark": return "󰃀"
        case "drive": return "󰋊"
        case "root": return "󰒋"
        default: return "󰉋"
        }
    }

    function previewSource(isDir, suffix, size, path) {
        if (isDir || size > 16 * 1024 * 1024) return ""
        var ext = String(suffix).toLowerCase()
        if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg"].indexOf(ext) < 0) return ""
        return folderUrl(path)
    }

    function formatSize(bytes) {
        if (bytes < 1024) return bytes + " B"
        var units = ["KB", "MB", "GB", "TB"]
        var value = bytes / 1024
        var unit = 0
        while (value >= 1024 && unit < units.length - 1) {
            value /= 1024
            unit++
        }
        return (value >= 10 ? Math.round(value) : value.toFixed(1)) + " " + units[unit]
    }

    function detailFor(isDir, size, modified) {
        var date = Qt.formatDateTime(modified, "yyyy-MM-dd HH:mm")
        return isDir ? date : formatSize(size) + " · " + date
    }

    function emptyText() {
        if (folderModel.status !== FolderListModel.Ready) return ""
        if (folderMode) return "No folders here."
        if (activePatterns.length > 0 && activePatterns[0] !== "*") return "No files here match this filter."
        return "This folder is empty."
    }

    function conflictText() {
        if (conflicts.length === 0) return ""
        if (conflicts.length === 1) return "“" + conflicts[0] + "” already exists. Replace it?"
        return conflicts.length + " files already exist. Replace them?"
    }

    visible: opened
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.file-chooser"
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Connections {
        target: window.agent

        function onRequestIdChanged() {
            if (window.agent.requestId !== 0) Qt.callLater(window.resetForRequest)
        }
    }

    Component.onCompleted: {
        if (screenProvider) screen = screenProvider()
        resetForRequest()
    }

    Timer {
        id: focusTimer
        interval: 50
        onTriggered: window.focusInitial()
    }

    Timer {
        id: typeAheadTimer
        interval: 900
        onTriggered: window.typed = ""
    }

    FolderListModel {
        id: folderModel

        folder: window.folder !== "" ? window.folderUrl(window.folder) : ""
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: window.showHidden
        showFiles: !window.folderMode
        nameFilters: window.activePatterns
        caseSensitive: false
        sortCaseSensitive: false
    }

    Rectangle {
        anchors.fill: parent
        color: window.panelBg
        opacity: 0.72
    }

    // A hatter kattintasa nem zar: egy felrecsuszott kattintas ne dobja el a
    // kijelolest.
    MouseArea {
        anchors.fill: parent
        enabled: window.opened
    }

    Item {
        id: content

        anchors.centerIn: parent
        width: Math.min(960, window.width - 32)
        height: Math.min(640, window.height - 32)

        Keys.onEscapePressed: window.cancel()

        SharedUi.PopupFrame {
            anchors.fill: parent
            theme: window.theme
            attached: false
            edgeColor: window.notice !== "" || (window.agent && window.agent.error !== "")
                ? window.warningFg
                : Qt.rgba(1, 1, 1, 0.08)

            MouseArea {
                anchors.fill: parent
                onClicked: (mouse) => mouse.accepted = true
            }

            Item {
                id: body

                anchors.fill: parent
                anchors.margins: 16

                SharedUi.PopupHeader {
                    id: header

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    theme: window.theme
                    title: window.titleText()
                    subtitle: window.subtitleText()
                }

                Item {
                    id: locationRow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: header.bottom
                    anchors.topMargin: 12
                    height: 40

                    Item {
                        id: upButton

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36

                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: upMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                        }

                        SharedUi.IconGlyph {
                            anchors.centerIn: parent
                            text: "󰁝"
                            iconSize: 16
                            color: window.folder === "/" ? window.mutedFg : window.panelFg
                        }

                        MouseArea {
                            id: upMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: window.openFolder(window.parentOf(window.folder))
                        }
                    }

                    SharedUi.SearchField {
                        id: locationField

                        anchors.left: upButton.right
                        anchors.leftMargin: 8
                        anchors.right: hiddenButton.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        indicator: ""
                        inputLeftMargin: 12
                        placeholder: "Type a path"
                        foreground: window.panelFg
                        accent: window.panelAccent
                        muted: window.mutedFg
                        surface: window.inkBg
                        onKeyPressed: (event) => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                window.goToTyped()
                                event.accepted = true
                            } else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Down) {
                                locationField.text = window.folder
                                window.focusList()
                                event.accepted = true
                            }
                        }
                    }

                    Item {
                        id: hiddenButton

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36

                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: window.showHidden
                                ? Qt.rgba(Qt.color(window.panelAccent).r, Qt.color(window.panelAccent).g, Qt.color(window.panelAccent).b, 0.16)
                                : (hiddenMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                        }

                        SharedUi.IconGlyph {
                            anchors.centerIn: parent
                            text: window.showHidden ? "󰈈" : "󰈉"
                            iconSize: 16
                            color: window.showHidden ? window.panelAccent : window.mutedFg
                        }

                        MouseArea {
                            id: hiddenMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: window.showHidden = !window.showHidden
                        }
                    }
                }

                SharedUi.SearchField {
                    id: nameField

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: locationRow.bottom
                    anchors.topMargin: 8
                    visible: window.saving
                    height: window.saving ? 40 : 0
                    indicator: ""
                    inputLeftMargin: 12
                    placeholder: "File name"
                    foreground: window.panelFg
                    accent: window.panelAccent
                    muted: window.mutedFg
                    surface: window.inkBg
                    onTextEdited: {
                        window.notice = ""
                        if (window.agent && window.conflicts.length > 0) window.agent.clearConflicts()
                    }
                    onKeyPressed: (event) => {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            window.accept()
                            event.accepted = true
                        } else if (event.key === Qt.Key_Escape) {
                            window.cancel()
                            event.accepted = true
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                            window.focusList()
                            event.accepted = true
                        }
                    }
                }

                Item {
                    id: browser

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: window.saving ? nameField.bottom : locationRow.bottom
                    anchors.topMargin: 12
                    anchors.bottom: messageRow.visible ? messageRow.top : (choiceFlow.visible ? choiceFlow.top : footer.top)
                    anchors.bottomMargin: 12

                    ListView {
                        id: placeList

                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 196
                        clip: true
                        spacing: 2
                        reuseItems: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: window.places

                        delegate: SharedUi.ListRow {
                            id: placeRow

                            required property var modelData

                            width: placeList.width
                            height: 40
                            theme: window.theme
                            focusable: false
                            glyph: window.placeGlyph(modelData.kind)
                            title: modelData.name
                            active: window.folder === modelData.path
                            onClicked: window.openFolder(placeRow.modelData.path)
                        }

                        SharedUi.WheelScroll {
                            flickable: placeList
                        }
                    }

                    Rectangle {
                        id: divider

                        anchors.left: placeList.right
                        anchors.leftMargin: 8
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Qt.rgba(1, 1, 1, 0.08)
                    }

                    ListView {
                        id: fileList

                        anchors.left: divider.right
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        clip: true
                        spacing: 2
                        reuseItems: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: folderModel
                        currentIndex: -1
                        highlightFollowsCurrentItem: false
                        keyNavigationEnabled: false
                        activeFocusOnTab: true

                        Keys.onPressed: (event) => window.handleListKey(event)

                        delegate: SharedUi.ListRow {
                            id: fileRow

                            required property int index
                            required property string fileName
                            required property string filePath
                            required property string fileSuffix
                            required property var fileSize
                            required property var fileModified
                            required property bool fileIsDir

                            property double lastClick: 0

                            width: fileList.width
                            height: 44
                            theme: window.theme
                            focusable: false
                            glyph: window.glyphFor(fileIsDir, fileSuffix)
                            iconSource: window.previewSource(fileIsDir, fileSuffix, fileSize, filePath)
                            title: fileName
                            subtitle: window.detailFor(fileIsDir, fileSize, fileModified)
                            active: window.selectedMap[filePath] === true
                            selected: fileList.activeFocus && fileList.currentIndex === index && !active
                            onClicked: (event) => {
                                var now = Date.now()
                                var repeat = now - fileRow.lastClick < 400 && fileList.currentIndex === fileRow.index
                                fileRow.lastClick = now
                                fileList.forceActiveFocus()
                                if (repeat) {
                                    window.activate(fileRow.index)
                                    return
                                }
                                window.selectIndex(fileRow.index, event && event.modifiers !== undefined ? event.modifiers : 0)
                            }
                        }

                        SharedUi.WheelScroll {
                            flickable: fileList
                        }

                        // A lista ures teruletere kattintva a kijeloles torlodik,
                        // es a billentyuzet a listahoz kerul.
                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            onClicked: {
                                window.clearSelection()
                                fileList.forceActiveFocus()
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: fileList
                        width: fileList.width - 32
                        visible: folderModel.count === 0 && text !== ""
                        text: window.emptyText()
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: window.mutedFg
                        font.family: "Inter"
                        font.pixelSize: 12
                    }
                }

                Item {
                    id: messageRow

                    readonly property string message: window.conflicts.length > 0
                        ? window.conflictText()
                        : (window.notice !== "" ? window.notice : (window.agent ? window.agent.error : ""))

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: choiceFlow.visible ? choiceFlow.top : footer.top
                    anchors.bottomMargin: 8
                    height: 32
                    visible: message !== ""

                    Text {
                        anchors.left: parent.left
                        anchors.right: replaceButton.visible ? replaceButton.left : parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: messageRow.message
                        textFormat: Text.PlainText
                        color: window.warningFg
                        font.family: "Inter"
                        font.pixelSize: 12
                        elide: Text.ElideMiddle
                    }

                    SharedUi.ActionButton {
                        id: replaceButton

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: window.conflicts.length > 0
                        theme: window.theme
                        destructive: true
                        label: "Replace"
                        onClicked: window.confirmReplace()
                    }
                }

                Flow {
                    id: choiceFlow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: footer.top
                    anchors.bottomMargin: 8
                    spacing: 16
                    visible: window.choices.length > 0

                    Repeater {
                        model: window.choices

                        Row {
                            id: choiceItem

                            required property var modelData

                            readonly property bool boolean: !modelData.options || modelData.options.length === 0
                            readonly property string value: window.choiceValues[modelData.id] !== undefined
                                ? window.choiceValues[modelData.id]
                                : modelData.selected

                            function setValue(next) {
                                var values = {}
                                for (var key in window.choiceValues) values[key] = window.choiceValues[key]
                                values[choiceItem.modelData.id] = next
                                window.choiceValues = values
                            }

                            height: 32
                            spacing: 8

                            SharedUi.SettingToggle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: choiceItem.boolean
                                theme: window.theme
                                checked: choiceItem.value === "true"
                                accessibleName: choiceItem.modelData.label
                                onToggled: (value) => choiceItem.setValue(value ? "true" : "false")
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: choiceItem.modelData.label
                                textFormat: Text.PlainText
                                color: window.panelFg
                                font.family: "Inter"
                                font.pixelSize: 12
                            }

                            SharedUi.SettingSelect {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !choiceItem.boolean
                                width: 180
                                theme: window.theme
                                accessibleName: choiceItem.modelData.label
                                model: {
                                    var out = []
                                    var options = choiceItem.modelData.options || []
                                    for (var i = 0; i < options.length; i++) out.push({ "label": options[i].label, "value": options[i].id })
                                    return out
                                }
                                value: choiceItem.value
                                onActivated: (value) => choiceItem.setValue(value)
                            }
                        }
                    }
                }

                Item {
                    id: footer

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 32

                    SharedUi.SettingSelect {
                        id: filterSelect

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(260, footer.width - buttons.width - 24)
                        visible: window.filters.length > 1
                        theme: window.theme
                        accessibleName: "File type"
                        model: {
                            var out = []
                            for (var i = 0; i < window.filters.length; i++) out.push({ "label": window.filters[i].name, "value": String(i) })
                            return out
                        }
                        value: String(window.filterIndex)
                        onActivated: (value) => window.filterIndex = parseInt(value)
                    }

                    Text {
                        anchors.left: filterSelect.visible ? filterSelect.right : parent.left
                        anchors.leftMargin: filterSelect.visible ? 16 : 0
                        anchors.right: buttons.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: window.multiple ? "Esc cancel   Ctrl+click add   Ctrl+H hidden" : "Esc cancel   Ctrl+L path   Ctrl+H hidden"
                        textFormat: Text.PlainText
                        color: window.mutedFg
                        font.family: "Inter"
                        font.pixelSize: 9
                        elide: Text.ElideRight
                    }

                    Row {
                        id: buttons

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        SharedUi.ActionButton {
                            theme: window.theme
                            label: "Cancel"
                            onClicked: window.cancel()
                        }

                        SharedUi.ActionButton {
                            theme: window.theme
                            primary: true
                            enabled: !window.busy
                            label: window.acceptText()
                            onClicked: window.accept()
                        }
                    }
                }
            }
        }
    }
}
