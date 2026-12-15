import QtQuick
import "." as LockUi
import "lockkeys.js" as LockKeys

// A tobbi monitor nezete: ugyanaz a filmkocka, ugyanott az ora. Gepeleskor
// itt is megjelenik a fenycsik a begepelt vonasokkal (kurzor nelkul), es egy
// sor elmondja, melyik kijelzon van a mezo. A gepeles innen is a jelszohoz
// megy.
Item {
    id: ambientView

    required property var lockRoot
    property string screenName: ""
    // A greeter a kivalasztott felhasznalot adja at.
    property string title: lockRoot.userName !== undefined ? lockRoot.userName : ""
    property string inputHint: "Unlock on " + lockRoot.effectiveInputMonitorName

    readonly property bool clockShown: lockRoot.revealStep >= 2 && !lockRoot.closing
    readonly property bool bodyShown: lockRoot.revealStep >= 3 && lockRoot.live && !lockRoot.thawing
    readonly property bool reportsAuth: lockRoot.failed || lockRoot.unlockInProgress || lockRoot.closing
    readonly property color stateColor: lockRoot.failed ? lockRoot.alertColor
        : reportsAuth ? lockRoot.foreground
        : lockRoot.muted

    focus: true

    LockUi.LockFrame {
        id: frame

        width: ambientView.width
        height: ambientView.height
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            ambientView.lockRoot.engage()
            ambientPasswordInput.forceActiveFocus()
        }
    }

    LockUi.LockReveal {
        x: frame.sideMargin
        y: Math.round(ambientView.height - frame.matte / 2 - height / 2)
        width: clock.implicitWidth
        height: clock.implicitHeight
        lockRoot: ambientView.lockRoot
        shown: ambientView.clockShown
        offset: 8

        LockUi.LockClock {
            id: clock

            lockRoot: ambientView.lockRoot
        }
    }

    LockUi.LockReveal {
        x: frame.sideMargin
        y: frame.lineY - 24 - 52
        width: Math.min(384, ambientView.width - frame.sideMargin * 2)
        height: entry.implicitHeight
        lockRoot: ambientView.lockRoot
        shown: ambientView.bodyShown
        offset: 8
        duration: 120

        Column {
            id: entry

            width: parent.width

            Text {
                width: parent.width
                height: 24
                verticalAlignment: Text.AlignVCenter
                text: ambientView.title
                textFormat: Text.PlainText
                color: ambientView.lockRoot.foreground
                font.family: "OpenMono Kinky"
                font.pixelSize: 16
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Item {
                width: parent.width
                height: 52

                LockUi.ExposureLine {
                    y: 52 - height / 2
                    lockRoot: ambientView.lockRoot
                    lineWidth: frame.lineWidth
                    flareWidth: frame.flareWidth
                    shown: ambientView.lockRoot.live && ambientView.lockRoot.revealStep >= 3
                    showCaret: false
                }
            }

            Item {
                width: 1
                height: 12
            }

            Text {
                width: parent.width
                height: 28
                verticalAlignment: Text.AlignVCenter
                text: ambientView.reportsAuth ? ambientView.lockRoot.statusText : ambientView.inputHint
                textFormat: Text.PlainText
                color: ambientView.stateColor
                font.family: "OpenMono Kinky"
                font.pixelSize: 13
                elide: Text.ElideRight

                Behavior on color { ColorAnimation { duration: 160 } }
            }
        }
    }

    TextInput {
        id: ambientPasswordInput

        width: 1
        height: 1
        opacity: 0
        focus: true
        font.family: "OpenMono Kinky"
        enabled: !ambientView.lockRoot.unlockInProgress && !ambientView.lockRoot.closing
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
        text: ambientView.lockRoot.password
        onTextChanged: ambientView.lockRoot.password = text
        onAccepted: ambientView.lockRoot.tryUnlock()

        Keys.onEscapePressed: ambientView.lockRoot.clearPassword()
        Keys.onPressed: (event) => {
            var caps = LockKeys.capsFromEvent(event, ambientView.lockRoot.capsLock)
            if (caps !== null) ambientView.lockRoot.capsLock = caps
            if (event.key !== Qt.Key_Escape) ambientView.lockRoot.engage()
        }
    }

    Component.onCompleted: Qt.callLater(ambientPasswordInput.forceActiveFocus)
}
