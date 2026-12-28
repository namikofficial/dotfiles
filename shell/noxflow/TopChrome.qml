import QtQuick
import Quickshell
import Quickshell.Wayland
import "bar" as Bar
import "island" as Island
import "theme" as Theme

// The only top chrome layer. Bar and NoxIsland are ordinary child items so
// transparent pixels cannot create competing layer-surface hitboxes.
PanelWindow {
    id: root
    // Must not shadow PanelWindow.screen: binding it to itself leaves the
    // surface on the primary monitor instead of the requested one.
    required property var targetScreen
    required property var noxd
    required property var hyprland
    required property var audio
    required property var battery
    required property var network
    required property var bluetooth
    required property var media
    required property var notificationModel
    required property var systemModel
    required property var syncthing
    required property var brightness
    required property var updates
    required property var aiBridge
    required property var calModel
    required property var launcherComponent
    required property var activityController

    screen: root.targetScreen
    anchors.top: true; anchors.left: true; anchors.right: true
    exclusiveZone: Theme.Tokens.scaled(Theme.Tokens.heightToolbar)
    // Bar pills are vertically centred in the toolbar; offset the island by the
    // same amount so the idle pill shares their baseline instead of hugging
    // the screen edge.
    readonly property real islandTopMargin: Theme.Tokens.scaled((Theme.Tokens.heightToolbar - Theme.Tokens.islandIdleHeight) / 2)
    implicitHeight: Math.max(Theme.Tokens.scaled(Theme.Tokens.heightToolbar), island.implicitHeight + islandTopMargin)
    color: "transparent"
    aboveWindows: true
    // Keep transparent pixels click-through. The bar remains interactive
    // across its reserved strip; below it, only the visible island card owns
    // input as it morphs between compact, dashboard, calendar, and launcher.
    mask: Region {
        Region { item: bar }
        Region { item: island.inputRegionItem }
        Region { item: island.calendarInputRegionItem }
    }
    // The launcher must own keyboard input immediately, before any pointer
    // interaction. OnDemand/focusable only permits focus and does not reliably
    // transfer it on Hyprland, so request it explicitly while expanded.
    WlrLayershell.keyboardFocus: island.launcherVisible
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    Bar.Bar {
        id: bar
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: Theme.Tokens.scaled(Theme.Tokens.heightToolbar)
        screen: root.targetScreen
        noxd: root.noxd; hyprland: root.hyprland; audio: root.audio
        battery: root.battery; network: root.network; bluetooth: root.bluetooth
        media: root.media; notificationModel: root.notificationModel
        systemModel: root.systemModel; syncthing: root.syncthing
        updates: root.updates
        aiBridge: root.aiBridge
        islandHost: island
    }

    Island.IslandHost {
        id: island
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        anchors.topMargin: root.islandTopMargin
        screen: root.targetScreen
        noxd: root.noxd; audio: root.audio; brightness: root.brightness
        hyprland: root.hyprland
        battery: root.battery; network: root.network; bluetooth: root.bluetooth
        media: root.media; notificationModel: root.notificationModel; systemModel: root.systemModel
        updates: root.updates
        calModel: root.calModel
        launcherComponent: root.launcherComponent
        activityController: root.activityController
        z: 10
    }

    // Observe taps anywhere in the current top-chrome input region without
    // stealing the child control's action. A tap outside the visible island
    // card dismisses a pin; taps inside the card remain interactive.
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: function(eventPoint) {
            // TapHandler coordinates are already local to this top-chrome
            // surface, and island shares that surface's origin. PanelWindow
            // is not a QQuickItem, so it cannot be passed to mapFromItem().
            island.clickAwayCheck(eventPoint.position);
        }
    }

    Component.onCompleted: {
        shellRoot.registerIslandHost(root.targetScreen, island);
        root.activityController.registerHost(root.targetScreen, island);
    }
    Component.onDestruction: {
        shellRoot.unregisterIslandHost(root.targetScreen);
        root.activityController.unregisterHost(root.targetScreen);
    }
}
