// PowerOverlay — keyboard-first session menu (Super+X).
//
// Lock / Suspend / Reboot / Power Off route through the noxd Action enum
// (lock, suspend, reboot, power_off). Logout has no daemon variant today, so
// it ends the current logind session directly (loginctl), with hyprctl exit as
// the fallback when logind is unavailable.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../theme" as Theme
import "../../components" as Components

PanelWindow {
    id: root

    property var noxd: null
    property var coordinator: null
    property var hyprland: null
    property var battery: null
    property var power: null

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress {
        NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType }
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusiveZone: 0
    aboveWindows: true
    color: "transparent"
    visible: lifecycle.active
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "noxflow-power"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    property int selectedIndex: 0
    property string errorText: ""
    property bool actionInFlight: false

    readonly property var options: [
        { id: "lock", label: "Lock", hint: "Lock the screen", icon: "\uF023", action: "lock" },
        { id: "suspend", label: "Suspend", hint: "Suspend to RAM", icon: "\uF186", action: "suspend" },
        { id: "reboot", label: "Reboot", hint: "Restart the system", icon: "\uF021", action: "reboot" },
        { id: "power_off", label: "Power Off", hint: "Shut down", icon: "\uF011", action: "power_off" },
        { id: "logout", label: "Logout", hint: "End the session", icon: "\uF08B", action: "logout" }
    ]

    Components.NoxMotion { id: motion; visible: false }

    property Components.Command logoutCommand: Components.Command {
        label: "Log out"
        onExited: function(code) {
            root.actionInFlight = false;
            if (code !== 0) {
                root.errorText = root.logoutCommand.failureText();
                return;
            }
            lifecycle.requestClose("logout");
        }
    }

    function open() {
        root.errorText = "";
        root.actionInFlight = false;
        root.selectedIndex = 0;
        lifecycle.open();
        Qt.callLater(function() { focusRoot.forceActiveFocus(); });
    }
    function close() { lifecycle.requestClose("close"); }
    function toggle() {
        if (lifecycle.active) root.close();
        else root.open();
    }

    function moveSelection(delta) {
        var count = root.options.length;
        root.selectedIndex = ((root.selectedIndex + delta) % count + count) % count;
        root.errorText = "";
    }

    function activate(index) {
        if (index < 0 || index >= root.options.length) return;
        if (root.actionInFlight) return;
        root.selectedIndex = index;
        var choice = root.options[index];
        root.errorText = "";
        if (choice.action === "logout") {
            root.actionInFlight = true;
            logoutCommand.run(["sh", "-c",
                'sid="${XDG_SESSION_ID:-}"; '
                + 'if [ -n "$sid" ] && command -v loginctl >/dev/null 2>&1; then '
                + 'exec loginctl terminate-session "$sid"; fi; '
                + 'exec hyprctl dispatch exit']);
            return;
        }
        if (!root.noxd || !root.noxd.connected) {
            root.errorText = "noxd is not connected · " + choice.label + " unavailable";
            return;
        }
        root.actionInFlight = true;
        root.errorText = "";
        var payload = {};
        payload[choice.action] = {};
        var sent = root.noxd.runAction(payload, function() {
            root.actionInFlight = false;
            lifecycle.requestClose(choice.action);
        }, function(code, message) {
            root.actionInFlight = false;
            root.errorText = choice.label + " failed: "
                + (message || code || "daemon rejected the action");
        });
        if (!sent) {
            root.actionInFlight = false;
            root.errorText = "Could not send " + choice.label + " to noxd";
        }
    }

    Connections {
        target: lifecycle
        function onOpened() {
            Qt.callLater(function() { focusRoot.forceActiveFocus(); });
        }
        function onClosed() {
            root.actionInFlight = false;
            root.errorText = "";
        }
    }

    Component.onCompleted: {
        if (root.coordinator) root.coordinator.registerModal(root);
    }
    Component.onDestruction: {
        if (root.coordinator) root.coordinator.unregisterModal(root);
    }

    FocusScope {
        id: focusRoot
        anchors.fill: parent
        focus: lifecycle.interactive
        Keys.onEscapePressed: root.close()
        Keys.onReturnPressed: root.activate(root.selectedIndex)
        Keys.onEnterPressed: root.activate(root.selectedIndex)
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_H || event.key === Qt.Key_Left) {
                root.moveSelection(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_L || event.key === Qt.Key_Right) {
                root.moveSelection(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                root.moveSelection(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                root.moveSelection(-1);
                event.accepted = true;
            } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
                root.activate(event.key - Qt.Key_1);
                event.accepted = true;
            }
        }
    }

    // Scrim
    Rectangle {
        anchors.fill: parent
        color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.55)
        opacity: root.openProgress
        TapHandler { onTapped: root.close() }
    }

    // Glass panel
    Components.NoxGlassCard {
        id: panel
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.Tokens.scaled(48), Theme.Tokens.scaled(820))
        height: Theme.Tokens.scaled(236)
        cornerRadius: Theme.Tokens.radiusXl
        elevationLevel: Theme.Tokens.elevationOverlay
        tonalColor: Theme.Tokens.surfaceCard
        glassAlpha: Math.min(0.96, Theme.Tokens.glassCardAlpha + 0.12)
        opacity: root.openProgress
        scale: 0.94 + 0.06 * root.openProgress

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingSm

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    text: "\uF011"
                    color: Theme.Tokens.tonalPrimary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    text: "NOX / SESSION"
                    color: Theme.Tokens.tonalSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: true
                    font.letterSpacing: Theme.Tokens.scaled(1.2)
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "h j k l / 1-5 navigate     Enter select     Esc close"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.Tokens.spacingSm

                Repeater {
                    model: root.options
                    delegate: Components.NoxGlassCard {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === root.selectedIndex
                        property bool ho: false
                        property real entrance: Theme.Tokens.reducedMotion ? 1 : 0

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: Theme.Tokens.scaled(140)
                        interactive: true
                        hovered: ho
                        cornerRadius: Theme.Tokens.radiusLg
                        tonalColor: selected
                            ? Theme.Tokens.tonalPrimaryContainer
                            : Theme.Tokens.surfaceSurface2
                        borderColor: selected
                            ? Theme.Tokens.tonalPrimary
                            : Theme.Tokens.glass(Theme.Tokens.outlineSubtle, Theme.Tokens.glassBorderAlpha)
                        borderWidth: selected ? 2 : 1
                        glassAlpha: selected ? 0.95 : 0.78
                        opacity: entrance
                        transform: Translate { y: (1 - tile.entrance) * Theme.Tokens.scaled(10) }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.Tokens.spacingSm
                            spacing: Theme.Tokens.spacingXs

                            Item { Layout.fillHeight: true }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: tile.modelData.icon
                                color: tile.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.tonalPrimary
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.iconLg
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: tile.modelData.label
                                color: tile.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelLarge
                                font.bold: tile.selected
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: tile.modelData.hint
                                color: tile.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                                Layout.maximumWidth: tile.width - Theme.Tokens.spacingMd
                            }
                            Item { Layout.fillHeight: true }
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                width: Theme.Tokens.scaled(22)
                                height: width
                                radius: width / 2
                                color: tile.selected
                                    ? Theme.Tokens.tonalPrimary
                                    : Theme.Tokens.withAlpha(Theme.Tokens.surfaceSurfaceContainerHighest, 0.8)
                                Text {
                                    anchors.centerIn: parent
                                    text: String(tile.index + 1)
                                    color: tile.selected ? Theme.Tokens.tonalOnPrimary : Theme.Tokens.textMuted
                                    font.family: Theme.Tokens.iconFont
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    font.bold: true
                                }
                            }
                        }

                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: {
                                tile.ho = hovered;
                                if (hovered) root.selectedIndex = tile.index;
                            }
                        }
                        TapHandler {
                            onTapped: root.activate(tile.index);
                        }

                        Timer {
                            interval: motion.delayFor(tile.index)
                            running: true
                            repeat: false
                            onTriggered: enterAnim.start()
                        }
                        NumberAnimation {
                            id: enterAnim
                            target: tile
                            property: "entrance"
                            from: 0
                            to: 1
                            duration: motion.enterDuration
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    Layout.fillWidth: true
                    visible: root.errorText !== ""
                    text: root.errorText
                    color: Theme.Tokens.stateDanger
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
                Text {
                    visible: !root.actionInFlight && root.errorText === ""
                    text: root.noxd && root.noxd.connected ? "noxd connected" : "noxd offline"
                    color: root.noxd && root.noxd.connected
                        ? Theme.Tokens.stateSuccess : Theme.Tokens.stateWarning
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
        }
    }
}
