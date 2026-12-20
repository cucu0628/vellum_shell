pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi
import "."

// Teljes kepernyos valaszto ket kulon nezettel: hatterkep es tema. Mindketto
// ugyanaz a festekminta-legyezo (FanDeck), de sajat controllerrel es sajat
// elkotelezessel -- a hatterkep valtasa nem nyul a temahoz, a temavaltas nem a
// hatterkephez.
//
// Mogotte teljes kepernyon a hatterkep all: hatterkep-nezetben a kijelolt,
// temanezetben az aktualis. Balra a kijelolt elem sorszama es neve, lent a csap,
// jobbra lent a billentyuk. A bar alatt kezdodik, igy a temavalaszto elo
// elonezete (az ujraszinezett bar) a valasztas kozben is latszik.
PanelWindow {
    id: studio

    property var backend: null
    property var theme: null
    property var wallpaperController: null
    property bool opened: false
    // Melyik nezettel nyilt (`style wallpaper` / `style theme`). A nezetvaltast
    // csak kerjuk (`modeRequested`), a LazyPopup a forrasa.
    property string mode: "wallpaper"
    property int barHeight: 26
    property bool searchVisible: false

    readonly property bool themeMode: mode === "theme"
    readonly property var picker: themeMode ? themePicker : wallpaperPicker
    readonly property bool hasItems: picker.visibleItems.length > 0

    readonly property color bg: theme ? theme.background : "#11130f"
    readonly property color fg: theme ? theme.foreground : "#e8ddc7"
    readonly property color accent: theme ? theme.accent : "#b7372f"
    readonly property color surfaceColor: theme && theme.surface ? theme.surface : "#191b16"
    readonly property color mutedFg: theme && theme.muted ? theme.muted : "#958b7a"

    // A display-cimek betuje. A repoban van, igy nem kell telepiteni; ha megsem
    // toltheto, egy mindenhol meglevo serif all be.
    readonly property string serifFamily: serifFont.status === FontLoader.Ready ? serifFont.name : "Noto Serif"

    // A legyezo a kepernyo aljan forog; a sugarat a magassag adja, de keskeny
    // kepernyon a szelesseg korlatozza.
    readonly property real fanRadius: Math.round(Math.max(260, Math.min(height * 0.64, width * 0.4)))
    readonly property real fanPivotY: height - 56
    readonly property int titleSize: Math.round(Math.max(40, Math.min(64, height * 0.066)))

    // Ami a hatterben latszik: hatterkep-nezetben a kijelolt, temanezetben a
    // jelenlegi hatterkep (vagy elo jelenet).
    readonly property string activeWallpaper: {
        if (!wallpaperController) return ""
        if (wallpaperController.liveScene !== "") return "live:" + wallpaperController.liveScene
        return wallpaperController.currentWallpaper
    }
    // A hatterkep-nezetben kijelolt, de Enterrel meg nem alkalmazott kep,
    // amikor a temanezetre valtottunk. Temavalasztaskor vele egyutt all be;
    // barmilyen mas bezaras eldobja.
    property var pendingWallpaper: null

    readonly property string backdropTarget: !themeMode && wallpaperPicker.currentEntry
        ? wallpaperPicker.currentEntry.path
        : (pendingWallpaper ? pendingWallpaper.path : activeWallpaper)

    // A LazyPopup ezt nezi: amig igaz, nem bontja le a feluletet, tehat az
    // alkalmazas callbackje meg letezo controllert talal.
    readonly property bool busy: wallpaperPicker.applying || themePicker.applying

    signal modeRequested(string mode)

    function releaseResources() {
        wallpaperPicker.release()
        themePicker.release()
    }

    function close() {
        opened = false
    }

    function switchMode() {
        if (picker.confirmingIndex >= 0) return
        searchVisible = false
        // A hatterkep-nezetben kijelolt, de meg nem alkalmazott kep a
        // temanezetben fuggoben marad: ott latszik, es a temaval egyutt all be.
        if (!themeMode) {
            var entry = wallpaperPicker.currentEntry
            pendingWallpaper = entry && !wallpaperPicker.isCurrent(entry) ? entry : null
        }
        modeRequested(themeMode ? "wallpaper" : "theme")
    }

    function openSearch() {
        if (themeMode) return
        searchVisible = true
        searchField.forceInputFocus()
    }

    function closeSearch() {
        searchField.text = ""
        wallpaperPicker.setQuery("")
        searchVisible = false
        keyScope.forceActiveFocus()
    }

    function handleKey(event) {
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        if (event.key === Qt.Key_Escape) {
            if (searchVisible) closeSearch()
            else close()
        } else if (event.key === Qt.Key_Left || (event.key === Qt.Key_H && !searchVisible)) {
            picker.step(-1)
        } else if (event.key === Qt.Key_Right || (event.key === Qt.Key_L && !searchVisible)) {
            picker.step(1)
        } else if (event.key === Qt.Key_Home && !searchVisible) {
            picker.select(0)
        } else if (event.key === Qt.Key_End && !searchVisible) {
            picker.select(picker.visibleItems.length - 1)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            picker.pick()
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            switchMode()
        } else if ((event.key === Qt.Key_F && ctrl) || (event.key === Qt.Key_Slash && !searchVisible)) {
            openSearch()
        } else {
            return
        }
        event.accepted = true
    }

    visible: opened || stage.opacity > 0 || revealEffect.opacity > 0
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    margins.top: barHeight
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.appearance-studio"
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Elhalvanyulas kozben mar atengedi a kattintast az asztalnak.
    mask: Region { item: studio.opened ? stage : null }

    onOpenedChanged: {
        if (opened) {
            revealAnimation.stop()
            revealProgress = 0
            pendingWallpaper = null
            searchVisible = false
            searchField.text = ""
            focusTimer.restart()
            unfoldAnimation.restart()
        }
    }

    onModeChanged: {
        if (!opened) return
        focusTimer.restart()
        unfoldAnimation.restart()
    }

    // A fajlnev `Alkoto - Cim` alakjabol cim es alkoto. A backend neve mar
    // kotojel nelkuli, ezert az utvonalbol dolgozunk.
    function wallpaperLabel(entry) {
        if (!entry) return { title: "", subtitle: "" }
        if (entry.kind === "live") return { title: entry.name, subtitle: qsTr("Live · reacts to music") }
        var file = String(entry.path || "").split("/").pop().replace(/\.[^.]+$/, "")
        var parts = file.split(" - ")
        if (parts.length >= 2) {
            var title = parts.slice(1).join(" - ").trim()
            var artist = parts[0].trim()
            if (title !== "" && artist !== "") return { title: title, subtitle: artist }
        }
        return { title: entry.name, subtitle: "" }
    }

    function activeWallpaperEntry() {
        var path = activeWallpaper
        if (path === "") return null
        if (path.indexOf("live:") === 0 && wallpaperController) {
            var id = path.slice(5)
            var scenes = wallpaperController.liveScenes || []
            for (var i = 0; i < scenes.length; i++) {
                if (scenes[i].id === id) return { kind: "live", id: id, name: scenes[i].name, path: path }
            }
            return null
        }
        var items = wallpaperPicker.items
        for (var j = 0; j < items.length; j++) {
            if (items[j].path === path) return items[j]
        }
        return { kind: "image", path: path, name: humanize(path) }
    }

    // A backend `humanize` fuggvenyenek tukre, arra az esetre, ha a lista meg
    // nem toltott be.
    function humanize(path) {
        var stem = String(path).split("/").pop().replace(/\.[^.]+$/, "").replace(/^vellum-/, "")
        return stem.replace(/[-_]/g, " ").split(/\s+/).filter(word => word !== "")
            .map(word => word.charAt(0).toUpperCase() + word.slice(1)).join(" ")
    }

    readonly property var focusLabel: {
        var entry = picker.currentEntry
        if (!entry) return { title: "", subtitle: "" }
        if (!themeMode) return wallpaperLabel(entry)

        var wallEntry = pendingWallpaper || activeWallpaperEntry()
        var wall = wallpaperLabel(wallEntry)
        var live = !!wallEntry && wallEntry.kind === "live"
        var on = !live && wall.subtitle !== "" ? wall.title + "  ·  " + wall.subtitle : wall.title
        if (entry.kind === "dynamic" && !live && wall.title !== "")
            return { title: entry.name, subtitle: qsTr("Derived from %1").arg(wall.title) }
        if (entry.kind === "dynamic")
            return { title: entry.name, subtitle: qsTr("Derived from the wallpaper") }
        if (pendingWallpaper && on !== "")
            return { title: entry.name, subtitle: qsTr("With %1").arg(on) }
        return { title: entry.name, subtitle: on }
    }

    readonly property string counterText: {
        var count = picker.visibleItems.length
        if (count === 0) return ""
        var digits = Math.max(2, String(count).length)
        function pad(n) {
            var text = String(n)
            while (text.length < digits) text = "0" + text
            return text
        }
        return pad(picker.currentIndex + 1) + " / " + pad(count)
    }

    WallpaperPickerController {
        id: wallpaperPicker
        backend: studio.backend
        theme: studio.theme
        wallpaperController: studio.wallpaperController
        active: studio.opened && !studio.themeMode
        // Visszavaltaskor a fuggo kep marad kijelolve, nem az aktualis.
        preferredPath: studio.pendingWallpaper ? studio.pendingWallpaper.path : ""
        instantScreen: studio.revealUsable ? studio.screen : null
        // Kicsit a legyezo utan: a bezaras mar a kesz kepkockat talalja.
        confirmDelay: studio.revealUsable ? studio.revealDuration + 60 : 320
        onConfirmingIndexChanged: if (confirmingIndex >= 0) studio.startReveal()
        onCloseRequested: studio.close()
    }

    ThemePickerController {
        id: themePicker
        backend: studio.backend
        theme: studio.theme
        wallpaperController: studio.wallpaperController
        active: studio.opened && studio.themeMode
        pendingWallpaper: studio.pendingWallpaper
        instantScreen: studio.revealUsable ? studio.screen : null
        // Kicsit a legyezo utan: a bezaras mar a kesz kepkockat talalja.
        confirmDelay: studio.revealUsable ? studio.revealDuration + 60 : 320
        onConfirmingIndexChanged: if (confirmingIndex >= 0) studio.startReveal()
        onCloseRequested: studio.close()
    }

    Timer { id: focusTimer; interval: 60; onTriggered: keyScope.forceActiveFocus() }

    FontLoader {
        id: serifFont
        source: Qt.resolvedUrl("../../assets/fonts/CormorantGaramond-Italic.ttf")
    }

    // Megerositeskor a kijelolt, fuggolegesen allo lapbol nyilik ki az uj
    // hatterkep, ugyanazzal a legyezo-shaderrel, amit a hatterkep-ablak hasznal.
    // A vegen a studio pixelre ugyanazt mutatja, mint alatta a hatterkep-ablak
    // (ami ezen a kijelzon atmenet nelkul cserel), igy a bezaras nem ugrik.
    readonly property int revealDuration: 800
    property real revealProgress: 0
    readonly property bool revealing: revealProgress > 0
    readonly property bool revealUsable: !!wallpaperController && wallpaperController.shadersEnabled
        && revealEffect.status !== ShaderEffect.Error

    function startReveal() {
        if (!revealUsable) return
        revealAnimation.restart()
    }

    NumberAnimation {
        id: revealAnimation
        target: studio
        property: "revealProgress"
        from: 0.001
        to: 1
        duration: studio.revealDuration
        easing.type: Easing.InOutSine
    }

    NumberAnimation {
        id: unfoldAnimation
        target: fan
        property: "unfold"
        from: 0.2
        to: 1
        duration: 440
        easing.type: Easing.OutCubic
    }

    Item {
        id: stage

        anchors.fill: parent
        opacity: studio.opened ? 1 : 0
        // A legyezo utan nem halvanyul: a felette allo kesz kep takarja, es ha
        // egyutt halvanyulnanak, a valaszto egy pillanatra atlatszana rajta.
        Behavior on opacity {
            enabled: !studio.revealing
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        // A bar moge is kinyulik, hogy a vagas pontosan a hatterkep-ablake
        // legyen (az a teljes kijelzot fedi); a felso savot az ablak levagja.
        StudioBackdrop {
            id: backdrop

            x: 0
            y: -studio.barHeight
            width: studio.width
            height: studio.height + studio.barHeight
            target: studio.backdropTarget
            fallback: studio.bg
            textureSize: studio.width > 0 && studio.height > 0
                ? Qt.size(studio.width, studio.height + studio.barHeight) : Qt.size(0, 0)
            liveComponent: studio.wallpaperController ? studio.wallpaperController.liveComponent : null
            imageSource: function (path) {
                return studio.wallpaperController ? studio.wallpaperController.source(path) : path
            }
        }

        // A kep tompitasa a tema hatterszinevel: a cim balra, a billentyuk
        // lent olvashatok maradnak, a legyezo pedig kiemelkedik.
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0.34)
            Behavior on color { ColorAnimation { duration: 190; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0.55) }
                GradientStop { position: 0.45; color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0) }
            }
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.55; color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0) }
                GradientStop { position: 1; color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0.6) }
            }
        }

        // Ures teruletre kattintva bezar, ahogy egy popup a kulso kattintasra.
        MouseArea {
            anchors.fill: parent
            enabled: studio.opened && studio.picker.confirmingIndex < 0
            onClicked: studio.close()
        }

        FocusScope {
            id: keyScope

            anchors.fill: parent
            focus: true
            Keys.onPressed: (event) => studio.handleKey(event)

            FanDeck {
                id: fan

                anchors.fill: parent
                visible: studio.hasItems
                theme: studio.theme
                serifFamily: studio.serifFamily
                radius: studio.fanRadius
                pivotY: studio.fanPivotY
                // Amig a compositor meg nem adta meg az ablak meretet, a lapok
                // meretenek sincs ertelme: addig nincs mit betolteni.
                model: studio.width > 0 && studio.height > 0 ? studio.picker.visibleItems : []
                currentIndex: studio.picker.currentIndex
                confirmingIndex: studio.picker.confirmingIndex
                blade: studio.themeMode ? themeBlade : wallpaperBlade

                onCurrentRequested: (index) => studio.picker.select(index)
                onActivated: studio.picker.pick()
                onStepRequested: (delta) => studio.picker.step(delta)
            }

            Component {
                id: wallpaperBlade
                WallpaperBlade {
                    liveComponent: studio.wallpaperController ? studio.wallpaperController.liveComponent : null
                    imageSource: function (path) {
                        return studio.wallpaperController ? studio.wallpaperController.source(path) : path
                    }
                }
            }

            Component {
                id: themeBlade
                ThemeBlade {
                    dynamicSummary: themePicker.dynamicSummary
                }
            }

            // Balra fent: sorszam, a kijelolt elem neve display-betuvel, alatta
            // egy metaadat-sor (alkoto, illetve a tema alatti hatterkep).
            Column {
                id: caption

                property real slide: 0

                x: 72 + slide
                y: Math.round(studio.height * 0.16)
                width: Math.max(240, Math.min(560, studio.width / 2 - 72 - studio.fanRadius * 0.3))
                spacing: 12
                visible: studio.hasItems

                Connections {
                    target: studio
                    function onFocusLabelChanged() { captionReveal.restart() }
                }

                ParallelAnimation {
                    id: captionReveal
                    NumberAnimation { target: caption; property: "opacity"; from: 0.35; to: 1; duration: 240; easing.type: Easing.OutCubic }
                    NumberAnimation { target: caption; property: "slide"; from: 10; to: 0; duration: 280; easing.type: Easing.OutCubic }
                }

                Row {
                    spacing: 10

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12
                        height: 8

                        Rectangle {
                            anchors.fill: parent
                            color: studio.accent
                            antialiasing: true
                            transform: Matrix4x4 {
                                matrix: Qt.matrix4x4(1, -0.35, 0, 1.4, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: studio.counterText
                        color: studio.fg
                        opacity: 0.85
                        font.family: "Inter"
                        font.pixelSize: 12
                        font.letterSpacing: 1.5
                    }
                }

                Text {
                    width: parent.width
                    text: studio.focusLabel.title
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 0.92
                    color: studio.fg
                    font.family: studio.serifFamily
                    font.italic: true
                    font.weight: Font.Medium
                    font.pixelSize: studio.titleSize
                    Behavior on color { ColorAnimation { duration: 190; easing.type: Easing.OutCubic } }
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    text: studio.focusLabel.subtitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: studio.fg
                    opacity: 0.88
                    font.family: "Inter"
                    font.pixelSize: 13
                }
            }

            // Nezetvalto fent kozepen; a kijelolt alatt ecsetvonas, ami
            // valtaskor balrol jobbra "felhuzodik".
            Row {
                id: tabs

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 36
                spacing: 40

                Repeater {
                    model: [
                        { mode: "wallpaper", label: qsTr("Wallpaper") },
                        { mode: "theme", label: qsTr("Theme") }
                    ]

                    delegate: Item {
                        id: tab

                        required property var modelData
                        readonly property bool selected: studio.mode === modelData.mode
                        readonly property real strokeWidth: tabLabel.implicitWidth + 24

                        width: tabLabel.implicitWidth + 16
                        height: 42

                        Text {
                            id: tabLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 6
                            text: tab.modelData.label
                            color: studio.fg
                            opacity: tab.selected ? 1 : 0.7
                            font.family: "Inter"
                            font.pixelSize: 14
                            font.weight: tab.selected ? Font.DemiBold : Font.Medium
                            font.letterSpacing: 1
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }

                        Item {
                            x: (tab.width - tab.strokeWidth) / 2
                            y: tabLabel.y + tabLabel.height + 2
                            width: tab.selected ? tab.strokeWidth : 0
                            height: 12
                            clip: true
                            Behavior on width { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }

                            BrushStroke {
                                width: tab.strokeWidth
                                height: 12
                                color: studio.accent
                            }
                        }

                        SharedUi.Pressable {
                            anchors.fill: parent
                            theme: studio.theme
                            accessibleName: tab.modelData.label
                            onClicked: if (!tab.selected) studio.switchMode()
                        }
                    }
                }
            }

            SharedUi.SearchField {
                id: searchField

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: tabs.bottom
                anchors.topMargin: 16
                width: 360
                visible: studio.searchVisible
                opened: studio.searchVisible
                foreground: studio.fg
                accent: studio.accent
                muted: studio.mutedFg
                surface: studio.surfaceColor
                placeholder: qsTr("Search wallpapers…")
                onTextEdited: (text) => wallpaperPicker.setQuery(text)
                onKeyPressed: (event) => studio.handleKey(event)
            }

            Text {
                font.family: "Inter"
                anchors.centerIn: parent
                width: Math.min(520, parent.width - 48)
                visible: studio.picker.loaded && !studio.hasItems
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: studio.themeMode
                    ? qsTr("No themes found in the themes folder.")
                    : (wallpaperPicker.query !== ""
                        ? qsTr("No wallpaper matches “%1”.").arg(wallpaperPicker.query)
                        : qsTr("Add images to ~/Pictures/wallpapers to choose a wallpaper."))
                textFormat: Text.PlainText
                color: studio.fg
                font.pixelSize: 13
            }

            // Billentyuk jobbra lent, billentyusapkakent.
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 64
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: studio.fanPivotY
                spacing: 20

                Repeater {
                    model: {
                        var unchanged = studio.picker.isCurrent(studio.picker.currentEntry)
                            && !(studio.themeMode && studio.pendingWallpaper)
                        var enter = unchanged ? qsTr("In use") : qsTr("Apply")
                        var groups = [{ keys: ["Enter"], label: enter }]
                        if (!studio.themeMode) groups.push({ keys: ["/"], label: qsTr("Search") })
                        groups.push({ keys: ["←", "→"], label: "" })
                        groups.push({ keys: ["Tab"], label: "" })
                        groups.push({ keys: ["Esc"], label: "" })
                        return groups
                    }

                    delegate: Row {
                        id: hint

                        required property var modelData

                        spacing: 8

                        Repeater {
                            model: hint.modelData.keys

                            delegate: Rectangle {
                                id: cap

                                required property string modelData

                                width: Math.max(34, capLabel.implicitWidth + 14)
                                height: 22
                                radius: 3
                                color: Qt.rgba(studio.bg.r, studio.bg.g, studio.bg.b, 0.4)
                                border.width: 1
                                border.color: Qt.rgba(studio.fg.r, studio.fg.g, studio.fg.b, 0.45)

                                Text {
                                    id: capLabel
                                    anchors.centerIn: parent
                                    text: cap.modelData
                                    color: studio.fg
                                    font.family: "Inter"
                                    font.pixelSize: 11
                                }
                            }
                        }

                        Text {
                            // A sor ujraepulesekor a szulo meg null: anchor helyett
                            // a sapka magassagaval igazit.
                            height: 22
                            verticalAlignment: Text.AlignVCenter
                            visible: text !== ""
                            text: hint.modelData.label
                            color: studio.fg
                            opacity: 0.85
                            font.family: "Inter"
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }

    // A ket teljes kepernyos FBO csak a tenyleges kinyitas/halvanyulas idejere
    // kotodik forrasra: bongeszes kozben nem foglal extra teljes kepernyos VRAM-ot.
    ShaderEffectSource {
        id: stageSnapshot
        sourceItem: studio.revealing ? stage : null
        sourceRect: Qt.rect(0, -studio.barHeight, studio.width, studio.height + studio.barHeight)
        live: studio.revealing
        hideSource: false
        visible: false
    }

    ShaderEffectSource {
        id: wallpaperSnapshot
        sourceItem: studio.revealing ? backdrop : null
        live: studio.revealing
        hideSource: false
        visible: false
    }

    ShaderEffect {
        id: revealEffect

        property var fromTexture: stageSnapshot
        property var toTexture: wallpaperSnapshot
        readonly property real progress: studio.revealProgress
        readonly property real aspect: width / Math.max(1, height)
        readonly property point origin: Qt.point(0.5, (studio.barHeight + studio.fanPivotY) / Math.max(1, height))
        readonly property real fromAspect: aspect
        readonly property real toAspect: aspect
        readonly property real texel: 1 / Math.max(1, height)
        // A kijelolt lap hossza a legyezoben (FanDeck: sugar + kihuzas).
        readonly property real startLength: studio.fanRadius * 1.15 / Math.max(1, height)
        // A hatterkep-ablak a kepre 10% feketet tesz (az elo jelenetre nem).
        readonly property real toShade: studio.backdropTarget.indexOf("live:") === 0 ? 0 : 0.1

        x: 0
        y: -studio.barHeight
        width: studio.width
        height: studio.height + studio.barHeight
        // Egyedul halvanyul el: a vegso kepkocka pixelre a hatterkep-ablake,
        // igy alatta csak az asztal ablakai usznak be.
        opacity: studio.opened ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        // Elhalvanyulva vege: a kovetkezo nyitas ismet a szokasos atusztatassal jon.
        onOpacityChanged: if (opacity === 0 && !studio.opened) studio.revealProgress = 0
        visible: studio.revealing
        fragmentShader: studio.wallpaperController && studio.wallpaperController.shadersEnabled
            ? Qt.resolvedUrl("../../core/shaders/wallpaper-fan.frag.qsb") : ""
    }
}