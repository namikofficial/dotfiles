import QtQuick
import QtQuick.Layouts
import "../../theme" as Theme
import "../../components" as Components
import "../../bar/state" as State

// HyprTuner — live interactive Hyprland + Bar layout + Flow State controls.
//
// Sliders apply through hyprctl immediately (coalesced in ShellMode) so the
// desktop responds while dragging. Persistence is layered: ShellMode writes
// the full tuner snapshot to $XDG_STATE_HOME/noxflow/shell-w2.json and, when
// the daemon accepts it, mirrors the snapshot over noxd IPC under
// `hypr.tuner`; bar.mode and animation.speed use the daemon's validated keys.
ColumnLayout {
    id: root

    property var noxd: null
    property var writeSettingCb: null
    property bool noxdTunerSupported: true

    Layout.fillWidth: true
    spacing: Theme.Tokens.spacingSm

    function queuePersist() {
        persistTimer.restart();
    }
    function sendTuner() {
        if (!root.noxd || !root.noxd.connected || !root.noxdTunerSupported) return;
        root.noxd.setSetting("hypr.tuner",
                             JSON.stringify(State.ShellMode.tunerSnapshot()),
                             function() {},
                             function() { root.noxdTunerSupported = false; });
    }
    property Timer persistTimer: Timer {
        id: persistTimer
        interval: 450
        repeat: false
        onTriggered: root.sendTuner()
    }
    property Timer speedSettingTimer: Timer {
        id: speedSettingTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (root.writeSettingCb)
                root.writeSettingCb("animation.speed",
                    Math.round(State.ShellMode.hyprAnimationSpeed * 100) / 100,
                    "Animation speed");
        }
    }

    Text {
        text: "BAR LAYOUT & FLOW STATE"
        color: Theme.Tokens.textMuted
        font.family: Theme.Tokens.typographyFontFamily
        font.pixelSize: Theme.Tokens.typographyLabelSmall
        font.bold: true
        font.letterSpacing: 1.1
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: barCard.implicitHeight + Theme.Tokens.spacingLg * 2
        radius: Theme.Tokens.radiusLg
        color: Theme.Tokens.surfaceSurfaceContainer
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1

        ColumnLayout {
            id: barCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingMd

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Bar layout"
                description: "Top floating pills, edge-to-edge sleek, or Caelestia vertical left rail"
                Components.NoxSegmented {
                    options: [
                        { value: "pills", label: "Pills" },
                        { value: "edge", label: "Edge" },
                        { value: "rail", label: "Rail" }
                    ]
                    current: State.ShellMode.barLayout
                    accessibleName: "Bar layout"
                    onSelected: function(value) {
                        State.ShellMode.setBarLayout(value);
                        var mode = value === "pills" ? "normal" : value === "edge" ? "compact" : "auto-hide";
                        if (root.writeSettingCb) root.writeSettingCb("bar.mode", mode, "Bar layout");
                    }
                }
            }

            Components.Divider { Layout.fillWidth: true }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Flow State"
                description: "Focus profile + DND + minimal dimmed bar + Pomodoro timer"
                valueText: State.ShellMode.flowActive ? "On" : "Off"
                valueWidth: Theme.Tokens.scaled(36)
                Components.Toggle {
                    accessibleName: "Flow State"
                    checked: State.ShellMode.flowActive
                    onToggled: function(value) { State.ShellMode.setFlowActive(value); }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Grayscale Focus shader"
                description: "Apply the grayscale-focus GLSL shader while Flow State is active"
                valueText: State.ShellMode.flowShaderEnabled ? "On" : "Off"
                valueWidth: Theme.Tokens.scaled(36)
                Components.Toggle {
                    accessibleName: "Grayscale Focus shader in Flow State"
                    checked: State.ShellMode.flowShaderEnabled
                    onToggled: function(value) { State.ShellMode.setFlowShaderEnabled(value); }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Pomodoro"
                description: "Island timer started with Flow State"
                Components.NoxSegmented {
                    options: [
                        { value: "0", label: "Off" },
                        { value: "25", label: "25m" },
                        { value: "50", label: "50m" }
                    ]
                    current: String(State.ShellMode.pomodoroMinutes)
                    accessibleName: "Pomodoro duration"
                    onSelected: function(value) { State.ShellMode.setPomodoroMinutes(Number(value)); }
                }
            }
        }
    }

    Text {
        text: "HYPRLAND TUNER"
        color: Theme.Tokens.textMuted
        font.family: Theme.Tokens.typographyFontFamily
        font.pixelSize: Theme.Tokens.typographyLabelSmall
        font.bold: true
        font.letterSpacing: 1.1
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: tunerCard.implicitHeight + Theme.Tokens.spacingLg * 2
        radius: Theme.Tokens.radiusLg
        color: Theme.Tokens.surfaceSurfaceContainer
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1

        ColumnLayout {
            id: tunerCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingMd

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Inner gaps"
                description: "general:gaps_in · live"
                valueText: Math.round(State.ShellMode.hyprGapsIn) + "px"
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland inner gaps"
                    from: 0
                    to: 32
                    value: State.ShellMode.hyprGapsIn
                    onMoved: function(value) {
                        State.ShellMode.setGapsIn(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Outer gaps"
                description: "general:gaps_out · live"
                valueText: Math.round(State.ShellMode.hyprGapsOut) + "px"
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland outer gaps"
                    from: 0
                    to: 48
                    value: State.ShellMode.hyprGapsOut
                    onMoved: function(value) {
                        State.ShellMode.setGapsOut(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Window rounding"
                description: "decoration:rounding · live"
                valueText: Math.round(State.ShellMode.hyprRounding) + "px"
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland window rounding"
                    from: 0
                    to: 36
                    value: State.ShellMode.hyprRounding
                    onMoved: function(value) {
                        State.ShellMode.setRounding(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Border size"
                description: "decoration:border_size · live"
                valueText: Math.round(State.ShellMode.hyprBorderSize) + "px"
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland border size"
                    from: 0
                    to: 6
                    value: State.ShellMode.hyprBorderSize
                    onMoved: function(value) {
                        State.ShellMode.setBorderSize(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.Divider { Layout.fillWidth: true }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Blur size"
                description: "decoration:blur:size · live"
                valueText: Math.round(State.ShellMode.hyprBlurSize) + ""
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland blur size"
                    from: 0
                    to: 12
                    value: State.ShellMode.hyprBlurSize
                    onMoved: function(value) {
                        State.ShellMode.setBlurSize(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Blur passes"
                description: "decoration:blur:passes · live"
                valueText: Math.round(State.ShellMode.hyprBlurPasses) + ""
                valueWidth: Theme.Tokens.scaled(44)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland blur passes"
                    from: 1
                    to: 4
                    value: State.ShellMode.hyprBlurPasses
                    onMoved: function(value) {
                        State.ShellMode.setBlurPasses(Math.round(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Blur variant"
                description: "0.57 Blur Variants · decoration:blur:variant"
                Components.NoxSegmented {
                    options: [
                        { value: "0", label: "0" },
                        { value: "1", label: "Frost" },
                        { value: "2", label: "2" },
                        { value: "3", label: "3" }
                    ]
                    current: String(State.ShellMode.hyprBlurVariant)
                    accessibleName: "Hyprland blur variant"
                    onSelected: function(value) {
                        State.ShellMode.setBlurVariant(Number(value));
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Gradient window glow"
                description: "0.56 Matugen-synced decoration:glow"
                valueText: State.ShellMode.hyprGlowEnabled ? "On" : "Off"
                valueWidth: Theme.Tokens.scaled(36)
                Components.Toggle {
                    accessibleName: "Hyprland gradient window glow"
                    checked: State.ShellMode.hyprGlowEnabled
                    onToggled: function(value) {
                        State.ShellMode.setGlowEnabled(value);
                        root.queuePersist();
                    }
                }
            }

            Components.SettingRow {
                Layout.fillWidth: true
                label: "Animation speed"
                description: "Hyprland spring/bezier speed · persisted via noxd"
                valueText: State.ShellMode.hyprAnimationSpeed.toFixed(2) + "×"
                valueWidth: Theme.Tokens.scaled(52)
                Components.Slider {
                    Layout.preferredWidth: Theme.Tokens.scaled(200)
                    accessibleName: "Hyprland animation speed"
                    from: 0.2
                    to: 2.0
                    value: State.ShellMode.hyprAnimationSpeed
                    onMoved: function(value) {
                        State.ShellMode.setAnimationSpeed(value);
                        root.queuePersist();
                        speedSettingTimer.restart();
                    }
                }
            }
        }
    }
}
