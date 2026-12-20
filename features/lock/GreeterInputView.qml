import QtQuick
import "." as LockUi

// A greeter beviteli monitora, ugyanaz a filmkocka, mint a zarolasnal. A
// greeter mindig "felvetel kozben" van (`live`): a felhasznalot es a
// munkamenetet latni kell, mielott barki gepelne. A bal oszlopban a
// felhasznalo (valaszto), a fenycsik es az allapotsor; az also savban balra az
// ora, jobbra a munkamenet, a kiosztas es a rendszermuveletek.
FocusScope {
    id: view

    required property var lockRoot
    property string screenName: ""

    // Egyszerre csak egy lista lehet nyitva: "" | "user" | "session"
    property string openChoice: ""

    readonly property bool clockShown: lockRoot.revealStep >= 2 && !lockRoot.closing
    readonly property bool bodyShown: lockRoot.revealStep >= 3 && lockRoot.live && !lockRoot.thawing
    readonly property int columnWidth: Math.min(384, view.width - frame.sideMargin * 2)
    readonly property int matteCenter: Math.round(view.height - frame.matte / 2)

    function toggleChoice(name) {
        view.openChoice = view.openChoice === name ? "" : name
        if (view.openChoice === "") passwordField.forceInputFocus()
    }

    function closeChoice() {
        view.openChoice = ""
        passwordField.forceInputFocus()
    }

    focus: true

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            if (view.openChoice !== "") view.closeChoice()
            else view.lockRoot.clearPassword()
            event.accepted = true
        }
    }

    LockUi.LockFrame {
        id: frame

        width: view.width
        height: view.height
    }

    // Kattintas a lap barmely ures pontjara bezarja a nyitott listat, vagy
    // visszaadja a fokuszt a mezonek.
    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (view.openChoice !== "") view.closeChoice()
            else passwordField.forceInputFocus()
        }
    }

    LockUi.LockReveal {
        x: frame.sideMargin
        y: view.matteCenter - Math.round(height / 2)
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

    LockUi.LockReveal {
        x: frame.sideMargin
        y: frame.lineY - 28 - passwordField.lineOffset
        width: view.columnWidth
        height: entry.implicitHeight
        lockRoot: view.lockRoot
        shown: view.bodyShown
        offset: 8

        Column {
            id: entry

            width: parent.width

            LockUi.GreeterChoice {
                width: parent.width
                lockRoot: view.lockRoot
                title: true
                label: view.lockRoot.userLabel !== "" ? view.lockRoot.userLabel : "No user account"
                detail: view.lockRoot.hostName
                accessibleName: "User"
                entries: view.lockRoot.users
                currentIndex: view.lockRoot.userIndex
                open: view.openChoice === "user"
                onToggled: view.toggleChoice("user")
                onDismissed: view.closeChoice()
                onPicked: (index) => {
                    view.lockRoot.selectUser(index)
                    view.closeChoice()
                }
            }

            LockUi.PasswordField {
                id: passwordField

                width: parent.width
                lockRoot: view.lockRoot
                placeholder: view.lockRoot.prompt !== "" ? view.lockRoot.prompt : "Type your password"
                lineWidth: frame.lineWidth
                flareWidth: frame.flareWidth
                lineShown: view.lockRoot.revealStep >= 3
            }

            Item {
                width: 1
                height: 12
            }

            LockUi.LockStatusLine {
                width: parent.width
                lockRoot: view.lockRoot
                actionText: "Enter to sign in"
            }
        }
    }

    // Az also sav jobb fele: elobb ami a belepeshez tartozik (munkamenet,
    // kiosztas), kulon csoportban a rendszermuveletek.
    LockUi.LockReveal {
        anchors.right: parent.right
        anchors.rightMargin: frame.sideMargin
        y: view.matteCenter - Math.round(height / 2)
        width: controls.implicitWidth
        height: controls.implicitHeight
        lockRoot: view.lockRoot
        shown: view.clockShown
        offset: 8

        Row {
            id: controls

            spacing: 4

            LockUi.GreeterChoice {
                anchors.verticalCenter: parent.verticalCenter
                lockRoot: view.lockRoot
                glyph: "󰍹"
                label: view.lockRoot.sessionLabel !== "" ? view.lockRoot.sessionLabel : "No session"
                accessibleName: "Session"
                entries: view.lockRoot.sessions
                currentIndex: view.lockRoot.sessionIndex
                open: view.openChoice === "session"
                popupRightAligned: true
                onToggled: view.toggleChoice("session")
                onDismissed: view.closeChoice()
                onPicked: (index) => {
                    view.lockRoot.selectSession(index)
                    view.closeChoice()
                }
            }

            LockUi.GreeterActionButton {
                anchors.verticalCenter: parent.verticalCenter
                lockRoot: view.lockRoot
                visible: view.lockRoot.keyboardLayouts.length > 1
                height: 28
                glyph: "󰌌"
                label: view.lockRoot.keyboardLabel
                accessibleName: "Keyboard layout"
                onActivated: {
                    view.lockRoot.nextKeyboardLayout()
                    passwordField.forceInputFocus()
                }
            }

            Item {
                width: 20
                height: 1
            }

            LockUi.GreeterActionButton {
                anchors.verticalCenter: parent.verticalCenter
                lockRoot: view.lockRoot
                glyph: "󰤄"
                accessibleName: "Sleep"
                enabled: view.lockRoot.powerActionsEnabled
                onActivated: view.lockRoot.power("suspend")
            }

            LockUi.GreeterActionButton {
                anchors.verticalCenter: parent.verticalCenter
                lockRoot: view.lockRoot
                glyph: "󰜉"
                accessibleName: "Restart"
                enabled: view.lockRoot.powerActionsEnabled
                onActivated: view.lockRoot.power("reboot")
            }

            LockUi.GreeterActionButton {
                anchors.verticalCenter: parent.verticalCenter
                lockRoot: view.lockRoot
                glyph: "󰐥"
                accessibleName: "Shut down"
                danger: true
                enabled: view.lockRoot.powerActionsEnabled
                onActivated: view.lockRoot.power("poweroff")
            }
        }
    }

    Component.onCompleted: Qt.callLater(passwordField.forceInputFocus)
}
