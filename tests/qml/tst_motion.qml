import QtQuick
import QtTest
import "../../ui" as SharedUi

TestCase {
    name: "Motion"
    when: windowShown
    visible: true
    width: 400
    height: 300

    SharedUi.PopupFrame {
        id: frame
        anchors.fill: parent
        shown: false
        property bool overshot: false
        onRevealChanged: if (reveal < 0 || reveal > 1) overshot = true
    }

    SharedUi.ActionButton {
        id: button
        label: "Test"
    }

    function test_reverse_without_jump() {
        frame.shown = true
        tryVerify(() => frame.reveal > 0 && frame.reveal < 1)
        var at = frame.reveal
        frame.shown = false
        compare(frame.reveal, at)
        tryCompare(frame, "reveal", 0)
        frame.shown = true
        tryCompare(frame, "reveal", 1)
        verify(!frame.overshot)
        frame.shown = false
        frame.animated = false
        compare(frame.reveal, 0)
        frame.animated = true
    }

    // Zart allapotbol a nyitas az ablak kovetkezo kepkockajara var, es csak
    // azutan indul -- igy az elso, lassu kepkocka nem nyeli el az ut elejet.
    function test_open_waits_for_frame() {
        frame.shown = true
        compare(frame.reveal, 0)
        verify(frame.awaitingFrame)
        frame.shown = false
        verify(!frame.awaitingFrame)
        frame.shown = true
        frame.animated = false
        verify(!frame.awaitingFrame)
        compare(frame.reveal, 1)
        frame.animated = true
        frame.shown = false
        tryCompare(frame, "reveal", 0)
        frame.shown = true
        tryVerify(() => frame.reveal > 0 && frame.reveal < 1)
        verify(!frame.awaitingFrame)
        tryCompare(frame, "reveal", 1)
        frame.animated = false
        frame.shown = false
        frame.animated = true
    }

    function test_release_settles() {
        mousePress(button, 30, 15)
        tryCompare(button, "scale", 0.96)
        mouseRelease(button, 30, 15)
        tryCompare(button, "scale", 1)
    }
}
