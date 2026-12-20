import QtQuick
import QtTest
import "../../ui" as SharedUi

// A gorgos gorgetes utan az elso kattintasnak at kell mennie: a Qt sajat
// kereke flick-et indit, ami alatt a lista elnyeli a kattintast.
Item {
    id: root

    width: 200
    height: 300

    property int clicks: 0

    Flickable {
        id: outer

        anchors.fill: parent
        contentHeight: outerColumn.height
        boundsBehavior: Flickable.StopAtBounds

        SharedUi.WheelScroll { id: wheel; flickable: outer }

        Column {
            id: outerColumn

            width: 200

            ListView {
                id: inner

                width: 200
                height: 120
                model: 10
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                delegate: Rectangle { width: 200; height: 40 }

                SharedUi.WheelScroll { flickable: inner }
            }

            Repeater {
                model: 30

                Rectangle {
                    width: 200
                    height: 40

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.clicks++
                    }
                }
            }
        }
    }

    TestCase {
        name: "WheelScroll"
        when: windowShown

        function init() {
            outer.contentY = 0
            inner.contentY = 0
            root.clicks = 0
        }

        function test_clickRightAfterWheel() {
            mouseWheel(outer, 100, 200, 0, -120)
            compare(outer.moving, false)
            mouseClick(outer, 100, 200)
            compare(root.clicks, 1)
            tryCompare(outer, "contentY", 72)
        }

        function test_ticksAccumulate() {
            mouseWheel(outer, 100, 200, 0, -120)
            mouseWheel(outer, 100, 200, 0, -120)
            tryCompare(outer, "contentY", 144)
        }

        function test_reverseFromVisiblePosition() {
            outer.contentY = 150
            wheel.scrollView(outer, -72, false)
            wheel.scrollView(outer, -72, false)
            wheel.scrollView(outer, 72, false)
            tryCompare(outer, "contentY", 78)
        }

        function test_preciseInputTakesOver() {
            wheel.scrollView(outer, -72, false)
            wheel.scrollView(outer, -3, true)
            compare(outer.contentY, 3)
            verify(!wheel.scrollAnimation.running)
        }

        function test_reverseAtEdgeCancelsPendingMotion() {
            wheel.scrollView(outer, -72, false)
            wheel.scrollView(outer, 72, false)
            verify(!wheel.scrollAnimation.running)
            compare(outer.contentY, 0)
        }

        function test_stopsAtBounds() {
            mouseWheel(outer, 100, 200, 0, 120)
            wait(250)
            compare(outer.contentY, 0)
        }

        function test_innerListScrollsFirstThenHandsOver() {
            // A belso lista alja 280-nal (4 kattanas): addig a kulso all.
            var expected = [72, 144, 216, 280]
            for (var i = 0; i < expected.length; i++) {
                mouseWheel(outer, 100, 60, 0, -120)
                tryCompare(inner, "contentY", expected[i])
            }
            compare(outer.contentY, 0)
            wait(250)
            mouseWheel(outer, 100, 60, 0, -120)
            tryCompare(outer, "contentY", 72)
        }
    }
}
