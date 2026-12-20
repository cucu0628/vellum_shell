import QtQuick
import "." as LockUi

// A beviteli monitor nezete ("Afterimage"). Nyugalomban csak az ora all az
// also sav helyen. Az elso billentyu (vagy kattintas) utan a hatter filmme
// valik, es a bal oldali oszlopban megjelenik a felhasznalo, a fenycsik es az
// allapotsor. A jelszomezo vegig fokuszban van, tehat az elso leutes mar
// karakter.
FocusScope {
    id: view

    required property var lockRoot
    property string screenName: ""

    readonly property bool clockShown: lockRoot.revealStep >= 2 && !lockRoot.closing
    readonly property bool bodyShown: lockRoot.revealStep >= 3 && lockRoot.live && !lockRoot.thawing
    readonly property int columnWidth: Math.min(384, view.width - frame.sideMargin * 2)

    focus: true

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            view.lockRoot.clearPassword()
            event.accepted = true
        }
    }

    LockUi.LockFrame {
        id: frame

        width: view.width
        height: view.height
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            view.lockRoot.engage()
            passwordField.forceInputFocus()
        }
    }

    LockUi.LockReveal {
        x: frame.sideMargin
        y: Math.round(view.height - frame.matte / 2 - height / 2)
        width: clock.implicitWidth
        height: clock.implicitHeight
        lockRoot: view.lockRoot
        shown: view.clockShown
        offset: 8

        LockUi.LockClock {
            id: clock

            lockRoot: view.lockRoot
        }
    }

    // Csak akkus gepen: asztali gepen ures, es nem latszik.
    Text {
        anchors.right: parent.right
        anchors.rightMargin: frame.sideMargin
        y: Math.round(view.height - frame.matte / 2 - height / 2)
        visible: text !== ""
        opacity: view.bodyShown ? 1 : 0
        text: view.lockRoot.powerText
        color: view.lockRoot.muted
        font.family: "OpenMono Kinky"
        font.pixelSize: 13

        Behavior on opacity { NumberAnimation { duration: 180 } }
    }

    LockUi.LockReveal {
        x: frame.sideMargin
        y: frame.lineY - 24 - passwordField.lineOffset
        width: view.columnWidth
        height: entry.implicitHeight
        lockRoot: view.lockRoot
        shown: view.bodyShown
        offset: 8
        duration: 120

        Column {
            id: entry

            width: parent.width

            Text {
                width: parent.width
                height: 24
                verticalAlignment: Text.AlignVCenter
                text: view.lockRoot.userName
                textFormat: Text.PlainText
                color: view.lockRoot.foreground
                font.family: "OpenMono Kinky"
                font.pixelSize: 16
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            LockUi.PasswordField {
                id: passwordField

                width: parent.width
                lockRoot: view.lockRoot
                lineWidth: frame.lineWidth
                flareWidth: frame.flareWidth
                lineShown: view.lockRoot.live && view.lockRoot.revealStep >= 3
            }

            Item {
                width: 1
                height: 12
            }

            LockUi.LockStatusLine {
                width: parent.width
                lockRoot: view.lockRoot
            }
        }
    }

    Component.onCompleted: Qt.callLater(passwordField.forceInputFocus)
}
