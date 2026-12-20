import QtQuick
import "../../ui" as SharedUi

// Egysoros allapot a fenycsik alatt. Balra egyetlen uzenet: gepeles kozben a
// kovetkezo lepes ("Enter to unlock", egerrel is kattinthato), Caps Locknal
// figyelmeztetes, ellenorzes, hiba vagy feloldas alatt a hitelesites allapota.
// Jobbra a torles billentyutippje, amig van mit torolni.
Item {
    id: line

    required property var lockRoot
    property string actionText: "Enter to unlock"

    readonly property bool hasInput: lockRoot.password !== ""
    readonly property string mode: lockRoot.closing ? "closing"
        : lockRoot.unlockInProgress ? "busy"
        : lockRoot.failed ? "failed"
        : lockRoot.capsLock && lockRoot.live ? "caps"
        : hasInput ? "action"
        : ""
    readonly property string message: mode === "caps" ? "Caps Lock is on"
        : mode === "action" ? actionText
        : mode === "" ? ""
        : lockRoot.statusText
    readonly property color messageColor: mode === "failed" ? lockRoot.alertColor
        : mode === "caps" ? lockRoot.warningColor
        : mode === "busy" || mode === "closing" ? lockRoot.foreground
        : pressable.containsMouse ? lockRoot.foreground
        : lockRoot.muted

    implicitHeight: 28

    Text {
        id: messageText

        anchors.left: parent.left
        anchors.right: hint.left
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        text: line.message
        textFormat: Text.PlainText
        color: line.messageColor
        font.family: "OpenMono Kinky"
        font.pixelSize: 13
        elide: Text.ElideRight

        Behavior on color { ColorAnimation { duration: 140 } }
    }

    SharedUi.Pressable {
        id: pressable

        x: -8
        width: Math.min(messageText.contentWidth, messageText.width) + 16
        height: parent.height
        theme: line.lockRoot.theme
        enabled: line.mode === "action"
        visible: enabled
        activeFocusOnTab: false
        accessibleName: line.actionText
        onClicked: line.lockRoot.tryUnlock()
    }

    Text {
        id: hint

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: "Esc clears"
        color: line.lockRoot.muted
        opacity: line.hasInput && !line.lockRoot.unlockInProgress && !line.lockRoot.closing ? 1 : 0
        font.family: "OpenMono Kinky"
        font.pixelSize: 10

        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
}
