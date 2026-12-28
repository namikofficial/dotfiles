import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import "../../theme" as Theme
import "../../components" as Components
import "../../ModelUtils.js" as Utils

// Media Card 2.0 — blurred album-art glow, live cava spectrum, 1-click output
// switcher and per-app PipeWire volume sliders (from noxd's audio snapshot).
Item {
    id: root
    property var screen
    required property var noxd
    required property var media
    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress { NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType } }

    implicitWidth: Theme.Tokens.scaled(452)
    implicitHeight: Theme.Tokens.scaled(324)
    anchors.fill: parent
    visible: lifecycle.active

    property real seekTarget: -1
    property real seekBase: -1
    property real elapsedSinceSnapshot: 0
    property var perAppVolumes: ({})

    readonly property var audioSnap: root.noxd && root.noxd.snapshotCache
        ? root.noxd.snapshotCache.audio : null
    readonly property var audioData: root.audioSnap && root.audioSnap.data ? root.audioSnap.data : ({})
    readonly property var outputs: Utils.asArray(root.audioData.outputs)
    readonly property var streams: {
        var list = Utils.asArray(root.audioData.streams);
        var out = [];
        for (var i = 0; i < list.length; i++) {
            var s = list[i];
            if (!s || String(s.direction || "output") !== "output") continue;
            out.push(s);
        }
        return out;
    }
    readonly property int maxVolume: Number(root.audioData.max_volume) > 0
        ? Number(root.audioData.max_volume) : 100
    readonly property string currentOutputName: {
        var def = root.audioData.default_output;
        if (def && typeof def === "object") return String(def.description || def.name || "");
        return "";
    }

    // Real daemon state always wins: every fresh audio snapshot drops the
    // optimistic per-app volume cache so sliders reflect PipeWire's truth.
    onAudioSnapChanged: root.perAppVolumes = ({})

    readonly property bool hasPlayer: !!(media.players && media.players.length > 0 && media.activePlayer !== "")
    readonly property bool isPlaying: String(media.playbackStatus || "").toLowerCase() === "playing"
    readonly property real durationSeconds: media.duration > 0 ? media.duration / 1000000 : 0
    readonly property real positionSeconds: media.position > 0 ? media.position / 1000000 : 0
    readonly property real livePositionSeconds: durationSeconds > 0
        ? Math.max(0, Math.min(durationSeconds, positionSeconds + (isPlaying ? elapsedSinceSnapshot : 0)))
        : positionSeconds
    readonly property real displayedPosition: seekTarget >= 0 ? seekTarget : livePositionSeconds
    readonly property real seekFraction: durationSeconds > 0
        ? Math.max(0, Math.min(1, displayedPosition / durationSeconds)) : 0
    readonly property bool canSeek: hasPlayer && durationSeconds > 0 && media.canSeek

    function formatTime(seconds) {
        var total = Math.max(0, Math.floor(Number(seconds) || 0))
        var minutes = Math.floor(total / 60)
        var remainder = total % 60
        return minutes + ":" + (remainder < 10 ? "0" : "") + remainder
    }

    function resetSeek() {
        seekTarget = -1
        seekBase = -1
        seekTimer.stop()
        optimisticSeekTimer.stop()
    }

    function seekTo(fraction) {
        if (!canSeek) return
        if (seekTarget < 0) seekBase = livePositionSeconds
        seekTarget = Math.max(0, Math.min(durationSeconds, fraction * durationSeconds))
        seekTimer.restart()
        optimisticSeekTimer.restart()
    }

    function streamKey(stream) {
        return String(stream && stream.id !== undefined ? stream.id
            : (stream && stream.application ? stream.application : stream && stream.name ? stream.name : "stream"));
    }
    function streamLabel(stream) {
        var app = stream && (stream.application || stream.name) ? String(stream.application || stream.name) : "Stream";
        app = app.replace(/^\.?([A-Za-z0-9_-]+)\.[A-Za-z0-9_-]+$/, "$1");
        return app.charAt(0).toUpperCase() + app.slice(1);
    }
    function streamVolume(stream) {
        var key = root.streamKey(stream);
        if (root.perAppVolumes[key] !== undefined) return Number(root.perAppVolumes[key]);
        if (stream && stream.volume !== undefined && stream.volume !== null)
            return Math.max(0, Math.min(1, Number(stream.volume) / root.maxVolume));
        return 0.5;
    }
    function setStreamVolume(stream, fraction) {
        var key = root.streamKey(stream);
        var next = {};
        for (var k in root.perAppVolumes) next[k] = root.perAppVolumes[k];
        next[key] = Math.max(0, Math.min(1, Number(fraction)));
        root.perAppVolumes = next;
        if (stream && stream.id !== undefined
                && root.noxd && root.noxd.connected) {
            root.noxd.runAction({
                audio_set_stream_volume: {
                    id: Number(stream.id),
                    volume: Math.round(next[key] * root.maxVolume)
                }
            }, null, function() {
                // Failed write: drop the optimistic value so the next snapshot
                // (or the existing real state) is what the slider shows.
                var latest = {};
                for (var k2 in root.perAppVolumes) if (k2 !== key) latest[k2] = root.perAppVolumes[k2];
                root.perAppVolumes = latest;
            });
        }
    }
    function selectOutput(output) {
        if (!output || !root.noxd || !root.noxd.connected) return;
        var selector = String(output.name || output.description || "");
        if (selector === "") return;
        root.noxd.runAction({ audio_set_default: { target: "output", selector: selector } });
    }

    FocusScope {
        id: focusRoot; anchors.fill: parent; focus: lifecycle.interactive
        Keys.onEscapePressed: lifecycle.requestClose("escape")
        Rectangle {
            anchors.fill: parent; radius: Theme.Tokens.radiusXl
            color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, Theme.Tokens.glassPanelAlpha)
            border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha)
            border.width: 1
            opacity: root.openProgress; scale: 0.92 + 0.08 * root.openProgress
            transformOrigin: Item.TopRight
            clip: true

            Flickable {
                id: bodyScroll
                anchors.fill: parent
                anchors.margins: Theme.Tokens.spacingLg
                contentWidth: width
                contentHeight: body.implicitHeight
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: body
                    width: bodyScroll.width
                    spacing: Theme.Tokens.spacingSm

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingXs

                        Text {
                            text: "NOW PLAYING"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.bold: true
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.letterSpacing: 1.2
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            visible: media.players && media.players.length > 1
                            spacing: Theme.Tokens.spacingXs
                            Repeater {
                                model: media.players
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool activeChip: modelData && modelData.name === media.activePlayer
                                    Layout.preferredHeight: Theme.Tokens.scaled(22)
                                    Layout.preferredWidth: Math.min(Theme.Tokens.scaled(100), playerChipText.implicitWidth + Theme.Tokens.scaled(14))
                                    radius: Theme.Tokens.radiusPill
                                    color: activeChip ? Theme.Tokens.tonalPrimaryContainer : Theme.Tokens.surfaceSurfaceContainer
                                    border.color: activeChip ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                                    border.width: 1
                                    Text {
                                        id: playerChipText
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(10))
                                        text: (modelData && (modelData.identity || modelData.name)) || ""
                                        color: activeChip ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: activeChip
                                        elide: Text.ElideRight
                                    }
                                    TapHandler {
                                        onTapped: {
                                            if (modelData && modelData.name && root.noxd) {
                                                root.noxd.runAction({ media_select_player: { player: String(modelData.name) } })
                                            }
                                        }
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }

                        Components.IconButton {
                            iconText: "\uF00D"
                            accessibleName: "Close media"
                            onClicked: lifecycle.requestClose("closeButton")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(88)
                        spacing: Theme.Tokens.spacingMd

                        Item {
                            Layout.preferredWidth: Theme.Tokens.scaled(88)
                            Layout.preferredHeight: Theme.Tokens.scaled(88)

                            // Blurred album-art glow behind the artwork tile.
                            MultiEffect {
                                anchors.centerIn: parent
                                width: parent.width * 1.75
                                height: parent.height * 1.75
                                source: artworkImage
                                visible: artworkImage.status === Image.Ready
                                blurEnabled: true
                                blur: 0.9
                                blurMax: 64
                                opacity: 0.42
                                autoPaddingEnabled: true
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.Tokens.radiusMd
                                color: Theme.Tokens.surfaceSurface2
                                border.color: Theme.Tokens.outlineSubtle
                                border.width: 1
                                clip: true

                                Image {
                                    id: artworkImage
                                    anchors.fill: parent
                                    source: media.artwork || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize: Qt.size(Theme.Tokens.scaled(176), Theme.Tokens.scaled(176))
                                    visible: status === Image.Ready
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "\uF001"
                                    color: Theme.Tokens.tonalPrimary
                                    font.family: Theme.Tokens.iconFont
                                    font.pixelSize: Theme.Tokens.iconLg
                                    visible: artworkImage.status !== Image.Ready
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingXs

                            Text {
                                text: media.title || (root.hasPlayer ? "Active player" : "Nothing is playing")
                                color: Theme.Tokens.textPrimary
                                font.pixelSize: Theme.Tokens.typographyTitleMedium
                                font.family: Theme.Tokens.typographyDisplayFamily
                                font.bold: true
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }
                            Text {
                                text: media.artists && media.artists.length
                                    ? media.artists.join(" · ")
                                    : (root.hasPlayer ? "Unknown artist" : "Start playback in any app")
                                color: Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: media.album || (root.hasPlayer ? (media.identity || media.activePlayer) : "No active player")
                                color: Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Live cava spectrum (paused while silent/hidden).
                    CavaSpectrum {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(26)
                        active: lifecycle.active && root.openProgress > 0.4
                        isPlaying: root.isPlaying
                    }

                    Components.Slider {
                        Layout.fillWidth: true
                        visible: root.durationSeconds > 0
                        value: root.seekFraction
                        from: 0
                        to: 1
                        readOnly: !root.canSeek
                        enabled: root.durationSeconds > 0
                        accessibleName: "Playback position"
                        fillColor: Theme.Tokens.tonalSecondary
                        onMoved: function(value) { root.seekTo(value) }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.durationSeconds > 0
                        Text {
                            text: root.formatTime(root.displayedPosition)
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.durationSeconds > 0 ? root.formatTime(root.durationSeconds) : "—:—"
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Theme.Tokens.spacingLg

                        Components.IconButton {
                            enabled: root.hasPlayer
                            iconText: "\uF048"
                            accessibleName: "Previous track"
                            onClicked: root.noxd.runAction({ media_previous: {} })
                        }
                        Components.IconButton {
                            enabled: root.hasPlayer
                            checked: root.isPlaying
                            iconText: root.isPlaying ? "\uF04C" : "\uF04B"
                            accessibleName: root.isPlaying ? "Pause" : "Play"
                            onClicked: root.noxd.runAction({ media_play_pause: {} })
                        }
                        Components.IconButton {
                            enabled: root.hasPlayer
                            iconText: "\uF051"
                            accessibleName: "Next track"
                            onClicked: root.noxd.runAction({ media_next: {} })
                        }
                    }

                    // ── Output switcher ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingXs
                        visible: root.outputs.length > 0

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "OUTPUT"
                                color: Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                font.bold: true
                                font.letterSpacing: 1.0
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.currentOutputName
                                color: Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                                Layout.maximumWidth: Theme.Tokens.scaled(190)
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingXs
                            Repeater {
                                model: root.outputs
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool current: root.audioData.default_output
                                        && (modelData.id === root.audioData.default_output.id
                                            || modelData.name === root.audioData.default_output.name)
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Theme.Tokens.scaled(26)
                                    radius: Theme.Tokens.radiusPill
                                    color: current ? Theme.Tokens.tonalPrimaryContainer : Theme.Tokens.surfaceSurfaceContainer
                                    border.color: current ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(10))
                                        text: modelData.description || modelData.name || "Output"
                                        color: current ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: current
                                        elide: Text.ElideRight
                                    }
                                    TapHandler { onTapped: root.selectOutput(modelData) }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }
                    }

                    // ── Per-app volume sliders (PipeWire streams from noxd) ──
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingXs
                        visible: root.streams.length > 0

                        Text {
                            text: "PER-APP VOLUME"
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                        Repeater {
                            model: root.streams
                            delegate: RowLayout {
                                id: streamRow
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.Tokens.spacingSm
                                Text {
                                    text: root.streamLabel(streamRow.modelData)
                                    color: Theme.Tokens.textSecondary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    elide: Text.ElideRight
                                    Layout.preferredWidth: Theme.Tokens.scaled(86)
                                }
                                Components.Slider {
                                    Layout.fillWidth: true
                                    accessibleName: root.streamLabel(streamRow.modelData) + " volume"
                                    value: root.streamVolume(streamRow.modelData)
                                    from: 0
                                    to: 1
                                    onMoved: function(value) { root.setStreamVolume(streamRow.modelData, value) }
                                }
                                Text {
                                    text: Math.round(root.streamVolume(streamRow.modelData) * 100) + "%"
                                    color: Theme.Tokens.textMuted
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    Layout.preferredWidth: Theme.Tokens.scaled(34)
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: playbackTickTimer
        interval: 1000
        repeat: true
        running: lifecycle.active && root.isPlaying && root.durationSeconds > 0
        onTriggered: {
            if (media.positionReceivedAtMs > 0) {
                root.elapsedSinceSnapshot = Math.max(0, (Date.now() - media.positionReceivedAtMs) / 1000)
            }
        }
    }

    Timer {
        id: seekTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (root.seekTarget < 0 || !root.canSeek) return
            var base = root.seekBase >= 0 ? root.seekBase : root.livePositionSeconds
            var offset = Math.round((root.seekTarget - base) * 1000000)
            var target = root.seekTarget
            if (offset !== 0) {
                root.noxd.runAction({ media_seek: { offset_us: offset } }, function() {
                    // Advance the baseline only once the daemon accepted the
                    // seek; a failed seek must not drift subsequent offsets.
                    if (root.seekTarget === target) root.seekBase = target
                }, function() {
                    if (root.seekTarget === target) root.resetSeek()
                })
            }
        }
    }

    Timer {
        id: optimisticSeekTimer
        interval: 1500
        repeat: false
        onTriggered: { root.seekTarget = -1; root.seekBase = -1 }
    }

    Connections {
        target: media
        function onPositionChanged() {
            root.elapsedSinceSnapshot = 0
            if (root.seekTarget >= 0 && Math.abs(root.positionSeconds - root.seekTarget) < 1.5) {
                root.resetSeek()
            }
        }
        function onPositionReceivedAtMsChanged() {
            root.elapsedSinceSnapshot = 0
        }
        function onPlaybackStatusChanged() {
            root.elapsedSinceSnapshot = 0
        }
        function onTitleChanged() {
            root.elapsedSinceSnapshot = 0
            root.resetSeek()
        }
        function onActivePlayerChanged() {
            root.elapsedSinceSnapshot = 0
            root.resetSeek()
        }
        function onDurationChanged() {
            root.elapsedSinceSnapshot = 0
            root.resetSeek()
        }
    }

    Connections {
        target: lifecycle
        function onClosing() { root.resetSeek() }
    }

    function toggle() { lifecycle.toggle(); }
    function open() { lifecycle.open(); }
    function close() { lifecycle.requestClose("close"); }
}
