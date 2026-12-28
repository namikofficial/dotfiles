import QtQuick

// AutoDnd — automatically enables Do Not Disturb while a fullscreen window is
// active or the screen is being shared. Remembers whether DND was already on
// by the user and restores that state when the condition clears.
//
// Only the primary monitor's bar owns the mutation so a multi-monitor setup
// cannot toggle DND twice per state change.
Item {
    id: root

    property var hyprland: null
    property var notificationModel: null
    property var screen: null
    property bool primary: true
    visible: false
    width: 0
    height: 0

    property bool autoActive: false
    property bool previousDnd: false

    readonly property bool fullscreen: !!(root.hyprland && root.hyprland.data
        && root.hyprland.data.fullscreen === true)
    readonly property bool sharing: !!(root.notificationModel
        && root.notificationModel.screenCaptureStatusKnown
        && root.notificationModel.screenCaptureActive)
    readonly property bool condition: root.fullscreen || root.sharing

    function evaluate() {
        if (!root.primary || !root.notificationModel) return;
        if (root.condition && !root.autoActive) {
            root.previousDnd = !!root.notificationModel.dnd;
            root.autoActive = true;
            if (!root.previousDnd) root.notificationModel.setDnd(true);
        } else if (!root.condition && root.autoActive) {
            root.autoActive = false;
            if (!root.previousDnd) root.notificationModel.setDnd(false);
        }
    }

    onConditionChanged: root.evaluate()
    onPrimaryChanged: root.evaluate()
    Component.onCompleted: Qt.callLater(root.evaluate)

    Connections {
        target: root.hyprland
        function onDataChanged() { root.evaluate(); }
    }
    Connections {
        target: root.notificationModel
        function onScreenCaptureActiveChanged() { root.evaluate(); }
        function onScreenCaptureStatusKnownChanged() { root.evaluate(); }
    }
}
