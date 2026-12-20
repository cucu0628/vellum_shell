pragma ComponentBehavior: Bound

import QtQuick

// Kis info jel egy cimke mellett: ra mutatva egy buborekban mutatja a `text`
// magyarazatot, igy a hosszabb leirasok nem allnak a cimkek alatt. A buborek
// az ablak tartalmara kerul, ezert a gorgetheto oldalak `clip`-je nem vagja le,
// es mindig az ablakon belul marad. Ures `text` eseten semmi nem peldanyosul,
// a buborek pedig csak ra mutatasnal kerul az ablakra.
Item {
    id: hint

    property var theme: null
    property string text: ""
    property int maxBubbleWidth: 320

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string surface: theme && theme.surface ? theme.surface : "#191b16"
    property bool hovered: false
    property bool shown: false

    implicitWidth: 16
    implicitHeight: 16
    visible: text !== ""

    onHoveredChanged: {
        if (hovered) {
            showTimer.restart();
        } else {
            showTimer.stop();
            shown = false;
        }
    }
    onVisibleChanged: if (!visible) { hovered = false; shown = false }

    Timer {
        id: showTimer

        interval: 250
        onTriggered: hint.shown = true
    }

    Loader {
        anchors.fill: parent
        active: hint.text !== ""
        sourceComponent: Component {
            Item {
                IconGlyph {
                    anchors.centerIn: parent
                    // md-information_outline
                    text: "󰋽"
                    iconSize: 13
                    color: hint.hovered ? hint.accent : hint.muted
                    Behavior on color { ColorAnimation { duration: 110 } }
                }

                // 28 px-es celterulet a kis jel korul. Kattintast nem fog el, igy a sor
                // sajat kattintasa (pl. kapcsolo) alatta is mukodik.
                MouseArea {
                    id: area

                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                    onContainsMouseChanged: hint.hovered = containsMouse
                }
            }
        }
    }

    Loader {
        id: bubbleLoader

        active: hint.text !== "" && (hint.shown || (item !== null && item.opacity > 0))
        sourceComponent: Component {
            Rectangle {
                id: bubble

                parent: hint.Window.contentItem
                z: 10000
                width: bubbleText.width + 24
                height: bubbleText.implicitHeight + 16
                radius: 8
                // A kartyak is `surface` szinuek: egy arnyalattal vilagosabb, hogy elvaljon.
                color: Qt.tint(hint.surface, Qt.rgba(1, 1, 1, 0.06))
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)
                visible: opacity > 0
                opacity: hint.shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                function place() {
                    var root = bubble.parent;
                    if (!root)
                        return;
                    var anchor = hint.mapToItem(root, 0, 0);
                    bubble.x = Math.max(8, Math.min(anchor.x - 12, root.width - bubble.width - 8));
                    var below = anchor.y + hint.height + 6;
                    bubble.y = below + bubble.height <= root.height - 8
                        ? below : Math.max(8, anchor.y - bubble.height - 6);
                }

                Component.onCompleted: place()
                onWidthChanged: place()
                onHeightChanged: place()

                TextMetrics {
                    id: metrics

                    font: bubbleText.font
                    text: hint.text
                }

                Text {
                    id: bubbleText

                    x: 12
                    y: 8
                    width: Math.min(hint.maxBubbleWidth - 24, Math.ceil(metrics.advanceWidth) + 1)
                    text: hint.text
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: hint.foreground
                    font.family: "Inter"
                    font.pixelSize: 11
                    lineHeight: 1.15
                }
            }
        }
    }
}
