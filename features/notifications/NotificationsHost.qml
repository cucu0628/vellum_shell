pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as NotificationUi

// Csak a NotificationsController el folyamatosan: a PanelWindow (a toast es az
// ertesitesi kozpont 4 Canvas-aval es Wayland-feluletevel) csak tenyleges
// megjeleneskor peldanyosul, a zaro animacio utan pedig lebomlik.
Item {
    id: host

    property var theme: null
    property int barHeight: 26
    property var screen: null
    property alias dnd: controller.dnd
    property alias quiet: controller.quiet
    property alias currentNotification: controller.currentNotification
    property alias toastVisible: controller.toastVisible
    property alias menuOpened: controller.menuOpened
    property alias history: controller.history
    property alias groups: controller.groups
    property alias grouping: controller.groupingEnabled
    property alias unreadCount: controller.unreadCount
    readonly property alias hasToast: controller.hasToast

    property bool _keepAlive: false
    property bool _suppressToastAnim: false
    readonly property bool windowNeeded: controller.menuOpened || controller.toastVisible || _keepAlive

    width: 0
    height: 0
    visible: false

    function setMenuOpen(open, targetScreen) {
        if (targetScreen) screen = targetScreen
        if (open && controller.toastVisible) {
            _suppressToastAnim = true
            controller.hideToastForMenu()
            toastAnimationReset.restart()
        }
        controller.setMenuOpen(open)
    }

    function clearHistory() {
        controller.clearHistory()
    }

    function setAllGroupsExpanded(expanded) {
        controller.setAllGroupsExpanded(expanded)
    }

    function updateKeepAlive() {
        if (controller.menuOpened || controller.toastVisible) {
            unloadTimer.stop()
            _keepAlive = true
        } else if (_keepAlive) {
            unloadTimer.restart()
        }
    }

    NotificationUi.NotificationsController {
        id: controller

        onMenuOpenedChanged: host.updateKeepAlive()
        onToastVisibleChanged: host.updateKeepAlive()
    }

    Timer {
        id: unloadTimer
        interval: 450
        onTriggered: {
            if (!controller.menuOpened && !controller.toastVisible) {
                host._keepAlive = false
                gcTimer.restart()
            }
        }
    }

    Timer {
        id: gcTimer
        interval: 400
        onTriggered: if (!host.windowNeeded) gc()
    }

    Timer { id: toastAnimationReset; interval: 0; onTriggered: host._suppressToastAnim = false }

    Loader {
        active: host.windowNeeded
        sourceComponent: Component {
            PanelWindow {
                id: notifyWindow

                readonly property bool menuExpanded: center.transitionActive

                screen: host.screen
                visible: menuExpanded || controller.toastVisible || toast.reveal > 0
                implicitWidth: toast.width
                implicitHeight: toast.height
                color: "transparent"
                anchors { top: true; right: true; bottom: menuExpanded; left: menuExpanded }
                // A felugro ertesites a sav aljahoz es a kepernyo jobb szelehez tapad, es a
                // sav mogul csuszik le -- az ablak teteje vagja le a sav feletti reszt.
                margins { top: menuExpanded ? 0 : host.barHeight; right: 0 }
                WlrLayershell.layer: WlrLayershell.Overlay
                WlrLayershell.namespace: "quickshell.notifications"
                WlrLayershell.exclusiveZone: -1

                NotificationUi.NotificationToast {
                    id: toast
                    anchors.right: parent.right
                    y: notifyWindow.menuExpanded ? host.barHeight : 0
                    theme: host.theme
                    notification: controller.currentNotification
                    actions: controller.currentActions
                    animateTransitions: !host._suppressToastAnim
                    shown: controller.toastVisible && !controller.menuOpened
                    onActivated: controller.activateNotification()
                    onActionRequested: action => controller.activateCurrentAction(action)
                    onDismissed: controller.closeToast(true)
                    onHoverChanged: (hovered) => {
                        if (hovered) controller.pauseToastTimer()
                        else controller.resumeToastTimer()
                    }
                }

                NotificationUi.NotificationCenter {
                    id: center
                    anchors.fill: parent
                    theme: host.theme
                    barHeight: host.barHeight
                    opened: controller.menuOpened
                    dnd: controller.dnd
                    history: controller.history
                    groups: controller.groups
                    onCloseRequested: controller.setMenuOpen(false)
                    onDndToggleRequested: controller.dnd = !controller.dnd
                    onClearRequested: controller.clearHistory()
                    onItemDeleteRequested: entryId => controller.removeHistory(entryId, true)
                    onItemActivated: entryId => controller.activateHistoryEntry(entryId, null)
                    onItemActionRequested: (entryId, action) => controller.invokeHistoryAction(entryId, action)
                    onGroupToggleRequested: groupKey => controller.toggleGroup(groupKey)
                    onGroupClearRequested: groupKey => controller.removeGroup(groupKey)
                    onGroupsExpandRequested: expanded => controller.setAllGroupsExpanded(expanded)
                }
            }
        }
    }
}
