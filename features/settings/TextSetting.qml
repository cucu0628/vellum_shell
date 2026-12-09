import QtQuick
import "../../ui" as SharedUi

// Szoveges beallitas mezo. Enterre vagy fokuszvesztesre ment, nem minden
// leutesre -- kulonben minden karakter egy fajlirast valtana ki.
Rectangle {
    id: field

    property var theme: null
    property string value: ""
    property string placeholder: ""
    // Jelszomezo: pottyokkel, a jobb szelen egy felfedo gombbal.
    property bool secret: false
    property bool revealed: false

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"

    signal committed(string value)
    // Minden leutesnel; ahol a mezo csak piszkozatot tolt (pl. egy kesobb
    // mentett urlap), ott ez kell, nem a commit.
    signal edited(string text)

    // Mentes utan uritheto (pl. egy "hozzaadas" mezonel).
    function clear() {
        input.text = "";
    }

    function commit() {
        if (input.text !== field.value)
            field.committed(input.text);

    }

    readonly property color accentColor: accent
    readonly property color mutedColor: muted

    implicitWidth: 240
    implicitHeight: 32
    radius: 8
    color: surface
    // Ugyanaz a vekony keret, mint a legordulon: fokuszban akcentes lesz.
    border.width: 1
    border.color: input.activeFocus
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.55)
        : Qt.rgba(mutedColor.r, mutedColor.g, mutedColor.b, 0.22)

    Behavior on border.color { ColorAnimation { duration: 120 } }

    // Amig a mezoben van a fokusz, a kivulrol erkezo ertek nem irja felul azt,
    // amit epp gepel a felhasznalo.
    onValueChanged: {
        if (!input.activeFocus)
            input.text = field.value;

    }

    TextInput {
        id: input
        font.family: "OpenMono Kinky"

        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: field.secret ? 40 : 12
        verticalAlignment: TextInput.AlignVCenter
        echoMode: field.secret && !field.revealed ? TextInput.Password : TextInput.Normal
        // A hosszu ertek (pl. egy OAuth client ID) a mezon belul gorgetodik,
        // nem log ki a keretbol.
        clip: true
        color: field.foreground
        selectionColor: Qt.rgba(field.accentColor.r, field.accentColor.g, field.accentColor.b, 0.35)
        selectedTextColor: field.foreground
        font.pixelSize: 12
        text: field.value
        onEditingFinished: field.commit()
        onTextEdited: field.edited(text)
        onActiveFocusChanged: {
            if (!activeFocus)
                field.commit();

        }

        Text {
            font.family: "OpenMono Kinky"
            anchors.fill: parent
            visible: input.text === ""
            verticalAlignment: Text.AlignVCenter
            text: field.placeholder
            color: field.muted
            font.pixelSize: 12
            elide: Text.ElideRight
        }

    }

    SharedUi.Pressable {
        id: reveal

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 36
        height: parent.height
        visible: field.secret
        theme: field.theme
        focusRadius: 8
        accessibleName: field.revealed ? "Hide password" : "Show password"
        onClicked: field.revealed = !field.revealed

        SharedUi.IconGlyph {
            anchors.centerIn: parent
            text: field.revealed ? "󰈉" : "󰈈"
            iconSize: 14
            color: reveal.containsMouse ? field.foreground : field.muted
        }
    }

}
