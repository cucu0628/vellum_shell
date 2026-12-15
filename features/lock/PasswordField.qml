import QtQuick
import "." as LockUi
import "lockkeys.js" as LockKeys

// Jelszomezo a fenycsikon: nincs doboz, csak a csik (ExposureLine), folotte a
// helyorzo, amig ures. A valodi TextInput lathatatlan, de vegig fokuszban
// marad, akkor is, ha a nezet meg nyugalomban van -- az elso billentyu igy
// mar a jelszo elso karaktere.
Item {
    id: field

    required property var lockRoot
    property string placeholder: "Type your password"
    property real lineWidth: 1040
    property real flareWidth: lineWidth
    property bool lineShown: lockRoot.live
    // A csik fuggoleges helye a mezon belul (a mezo also szele).
    readonly property int lineOffset: 52

    function forceInputFocus() {
        input.forceActiveFocus()
    }

    implicitHeight: lineOffset

    Text {
        x: 0
        y: field.lineOffset - 12 - height
        width: field.width
        visible: field.lockRoot.password === ""
            && !field.lockRoot.unlockInProgress
            && !field.lockRoot.closing
            && !field.lockRoot.failed
        text: field.placeholder
        textFormat: Text.PlainText
        color: field.lockRoot.muted
        font.family: "OpenMono Kinky"
        font.pixelSize: 13
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        elide: Text.ElideRight
    }

    LockUi.ExposureLine {
        x: 0
        y: field.lineOffset - height / 2
        lockRoot: field.lockRoot
        lineWidth: field.lineWidth
        flareWidth: field.flareWidth
        shown: field.lineShown
        showCaret: input.activeFocus
    }

    TextInput {
        id: input

        width: field.width
        height: field.lineOffset + 6
        opacity: 0
        focus: true
        font.family: "OpenMono Kinky"
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
        enabled: !field.lockRoot.unlockInProgress && !field.lockRoot.closing
        text: field.lockRoot.password
        onTextChanged: field.lockRoot.password = text
        onAccepted: field.lockRoot.tryUnlock()

        // Nem nyeli el az esemenyt: a TextInput utana maga is feldolgozza.
        Keys.onPressed: (event) => {
            var caps = LockKeys.capsFromEvent(event, field.lockRoot.capsLock)
            if (caps !== null) field.lockRoot.capsLock = caps
            if (event.key !== Qt.Key_Escape) field.lockRoot.engage()
        }
    }
}
