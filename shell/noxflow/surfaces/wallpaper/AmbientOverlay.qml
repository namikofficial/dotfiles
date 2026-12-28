// AmbientOverlay — empty-workspace clock + media overlay.
//
// Lives on the background layer so it is only visible when the focused
// workspace has no windows (an empty workspace shows the wallpaper and this
// calm clock/media card). It never takes keyboard focus or input.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../theme" as Theme
import "../../components" as Components

PanelWindow {
    id: root

    property var hyprland: null
    property var media: null
    property var weatherModel: null
    property var audio: null

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionZone: 0
    aboveWindows: false
    color: "transparent"
    visible: root.workspaceEmpty
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "noxflow-ambient"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property var activeMedia: root.media
    readonly property bool workspaceEmpty: {
        var ws = Hyprland.focusedWorkspace;
        if (!ws) return false;
        if (String(ws.name || "").indexOf("special") === 0) return false;
        var tops = ws.toplevels && ws.toplevels.values ? ws.toplevels.values : [];
        return tops.length === 0;
    }

    property date now: new Date()
    property Timer clockTimer: Timer {
        interval: 1000
        repeat: true
        running: root.visible
        onTriggered: root.now = new Date()
    }

    property bool playerctlPlaying: false
    property string playerctlTitle: ""
    property string playerctlArtist: ""
    property Components.Command mediaProbe: Components.Command {
        label: "Ambient media probe"
        onExited: function(code) {
            if (code !== 0) {
                root.playerctlPlaying = false;
                root.playerctlTitle = "";
                root.playerctlArtist = "";
                return;
            }
            var line = String(root.mediaProbe.output || "").trim().split("\n")[0] || "";
            var parts = line.split("\t");
            root.playerctlPlaying = String(parts[0] || "") === "Playing";
            root.playerctlTitle = String(parts[1] || "");
            root.playerctlArtist = String(parts[2] || "");
        }
    }
    property Timer mediaTimer: Timer {
        interval: 4000
        repeat: true
        running: root.visible && !root.activeMedia
        onTriggered: root.pollMedia()
    }
    function pollMedia() {
        if (root.activeMedia || mediaProbe.running) return;
        mediaProbe.run(["playerctl", "metadata", "--format", "{{status}}\t{{title}}\t{{artist}}"]);
    }
    onVisibleChanged: if (visible) pollMedia()

    readonly property bool mediaPlaying: root.activeMedia
        ? String(root.activeMedia.playbackStatus || "") === "playing" : root.playerctlPlaying
    readonly property string mediaLine: {
        if (root.activeMedia && root.mediaPlaying) {
            var artists = Array.isArray(root.activeMedia.artists) ? root.activeMedia.artists.join(", ") : "";
            return String(root.activeMedia.title || "") + (artists !== "" ? " — " + artists : "");
        }
        if (root.playerctlPlaying) {
            return root.playerctlTitle + (root.playerctlArtist !== "" ? " — " + root.playerctlArtist : "");
        }
        return "";
    }
    readonly property string dateLine: {
        var d = root.now;
        var days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        var months = ["January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December"];
        return days[d.getDay()] + " · " + d.getDate() + " " + months[d.getMonth()];
    }

    Item {
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.86, Theme.Tokens.scaled(760))
        height: ambientColumn.implicitHeight

        ColumnLayout {
            id: ambientColumn
            width: parent.width
            spacing: Theme.Tokens.spacingSm

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatTime(root.now, "HH:mm")
                color: Theme.Tokens.withAlpha(Theme.Tokens.textPrimary, 0.92)
                font.family: Theme.Tokens.typographyDisplayFamily
                font.pixelSize: Theme.Tokens.scaled(128)
                font.weight: Font.Light
                style: Text.Outline
                styleColor: Theme.Tokens.withAlpha(Theme.Tokens.shadowAmbient, 0.35)
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.dateLine
                color: Theme.Tokens.withAlpha(Theme.Tokens.textSecondary, 0.9)
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyTitleMedium
                font.letterSpacing: 0.6
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Theme.Tokens.spacingMd
                visible: root.mediaLine !== ""
                spacing: Theme.Tokens.spacingSm
                Rectangle {
                    width: Theme.Tokens.scaled(34)
                    height: width
                    radius: width / 2
                    color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.66)
                    border.color: Theme.Tokens.glass(Theme.Tokens.outlineSubtle, 0.7)
                    border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "\uF04B"
                        color: Theme.Tokens.tonalPrimary
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                    }
                }
                Text {
                    Layout.maximumWidth: Theme.Tokens.scaled(520)
                    text: root.mediaLine
                    color: Theme.Tokens.withAlpha(Theme.Tokens.textPrimary, 0.9)
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                    elide: Text.ElideRight
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                visible: root.weatherModel && root.weatherModel.available
                spacing: Theme.Tokens.spacingXs
                Text {
                    text: "\uF185"
                    color: Theme.Tokens.tonalSecondary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyBodySmall
                }
                Text {
                    text: root.weatherModel
                        ? Math.round(Number(root.weatherModel.temperature) || 0) + "° · " + String(root.weatherModel.condition || "")
                        : ""
                    color: Theme.Tokens.withAlpha(Theme.Tokens.textSecondary, 0.85)
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                }
            }
        }
    }
}
