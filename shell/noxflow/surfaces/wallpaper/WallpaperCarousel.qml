// WallpaperCarousel — horizontal frosted thumbnail strip (Super+W).
//
// Live hover preview, palette swatches, locked-palette guard, Dark/Light/OLED
// + Matugen variant picker, static hyprpaper vs mpvpaper live-wallpaper mode,
// per-monitor targeting, and the empty-workspace AmbientOverlay toggle.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../theme" as Theme
import "../../config" as Config
import "../../components" as Components

PanelWindow {
    id: root

    property var noxd: null
    property var coordinator: null
    property var wallModel: null
    property var hyprland: null
    property var audio: null
    property var weatherModel: null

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
    WlrLayershell.namespace: "noxflow-wallpaper"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    property int selectedIndex: 0
    property int hoveredIndex: -1
    property string targetMonitor: "all"
    property var extraMonitors: []
    property bool liveWallpaper: false
    property bool mpvpaperAvailable: false
    property bool probeAvailable: false
    property string noticeText: ""
    property string errorText: ""
    property bool busy: false
    property int previewWidth: 0
    property int previewHeight: 0
    property string pendingApplyKind: ""
    property string pendingApplyPath: ""
    property string liveBackendNotice: ""

    readonly property var walls: root.wallModel ? root.wallModel.walls : []
    readonly property int wallCount: root.walls.length
    readonly property int displayIndex: root.hoveredIndex >= 0
        && root.hoveredIndex < root.walls.length ? root.hoveredIndex : root.selectedIndex
    readonly property var displayWall: root.displayIndex >= 0 && root.displayIndex < root.walls.length
        ? root.walls[root.displayIndex] : null
    readonly property string displayPath: root.displayWall ? String(root.displayWall.path || "") : ""
    readonly property string currentPath: root.wallModel ? String(root.wallModel.current || "") : ""
    readonly property var monitorOptions: {
        var out = ["all"];
        if (root.hyprland && Array.isArray(root.hyprland.monitors)) {
            for (var i = 0; i < root.hyprland.monitors.length; i++) {
                var m = root.hyprland.monitors[i];
                if (m && m.name && out.indexOf(String(m.name)) < 0) out.push(String(m.name));
            }
        }
        for (var j = 0; j < root.extraMonitors.length; j++) {
            if (root.extraMonitors[j] && out.indexOf(String(root.extraMonitors[j])) < 0)
                out.push(String(root.extraMonitors[j]));
        }
        return out;
    }
    readonly property var paletteSwatches: [
        { name: "Primary", color: Theme.Tokens.tonalPrimary },
        { name: "Secondary", color: Theme.Tokens.tonalSecondary },
        { name: "Tertiary", color: Theme.Tokens.tonalTertiary },
        { name: "Container", color: Theme.Tokens.tonalPrimaryContainer },
        { name: "Surface", color: Theme.Tokens.surfaceBase },
        { name: "Card", color: Theme.Tokens.surfaceCard },
        { name: "Success", color: Theme.Tokens.stateSuccess },
        { name: "Warning", color: Theme.Tokens.stateWarning },
        { name: "Danger", color: Theme.Tokens.stateDanger }
    ]

    function hexOf(color) {
        var r = Math.max(0, Math.min(255, Math.round(Number(color.r || 0) * 255)));
        var g = Math.max(0, Math.min(255, Math.round(Number(color.g || 0) * 255)));
        var b = Math.max(0, Math.min(255, Math.round(Number(color.b || 0) * 255)));
        return "#" + [r, g, b].map(function(c) { return c.toString(16).padStart(2, "0"); }).join("");
    }
    function isVideo(path) {
        return /\.(mp4|webm|mkv|mov|m4v)$/i.test(String(path || ""));
    }
    function fileName(path) {
        var parts = String(path || "").split("/");
        return parts.length > 0 ? parts[parts.length - 1] : "";
    }
    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    // ── Probes ──
    property Components.Command toolProbe: Components.Command {
        label: "Wallpaper tools"
        onExited: function(code) {
            var lines = String(root.toolProbe.output || "").split("\n");
            for (var i = 0; i < lines.length; i++) {
                if (lines[i].trim() === "mpvpaper=1") root.mpvpaperAvailable = true;
                if (lines[i].trim() === "hyprctl=1") root.probeAvailable = true;
            }
        }
    }
    property Components.Command monitorProbe: Components.Command {
        label: "Monitors"
        onExited: function(code) {
            if (code !== 0) return;
            try {
                var data = JSON.parse(root.monitorProbe.output || "[]");
                var names = [];
                if (Array.isArray(data)) {
                    for (var i = 0; i < data.length; i++)
                        if (data[i] && data[i].name) names.push(String(data[i].name));
                }
                root.extraMonitors = names;
            } catch (e) { /* keep hyprland-provided monitors */ }
        }
    }
    property Components.Command themeSyncCommand: Components.Command {
        label: "Theme sync"
        onStarted: { root.busy = true; root.errorText = ""; }
        onExited: function(code) {
            root.busy = false;
            if (code !== 0) {
                root.errorText = root.themeSyncCommand.failureText();
                root.noticeText = "";
            } else {
                root.noticeText = (root.liveWallpaper && root.liveBackendNotice !== ""
                    ? root.liveBackendNotice + " · palette updated"
                    : "Palette updated" + (root.liveWallpaper ? " · live wallpaper" : ""));
                root.errorText = "";
            }
        }
    }
    // Starts the requested backend and verifies it before stopping the old
    // one. Exit status and stderr are reported verbatim instead of fake success.
    property Components.Command backendSwitch: Components.Command {
        label: "Wallpaper backend switch"
        onStarted: {
            root.busy = true;
            root.errorText = "";
            root.noticeText = "Switching wallpaper backend…";
        }
        onExited: function(code) {
            root.busy = false;
            var kind = root.pendingApplyKind;
            var path = root.pendingApplyPath;
            root.pendingApplyKind = "";
            root.pendingApplyPath = "";
            if (code !== 0) {
                if (kind === "disable-live") root.liveWallpaper = true;
                root.errorText = root.backendSwitch.failureText();
                root.noticeText = "";
                return;
            }
            var lines = String(root.output || "").trim().split("\n").filter(function(line) {
                return line.trim() !== "";
            });
            var detail = lines.length > 0 ? lines[lines.length - 1].trim() : "";
            if (kind === "live-apply") {
                root.liveWallpaper = true;
                root.liveBackendNotice = "Live wallpaper running"
                    + (detail !== "" ? " (" + detail + ")" : "");
                root.noticeText = root.liveBackendNotice + " · updating palette…";
                root.errorText = "";
                if (themeSyncCommand.running || !themeSyncCommand.run([
                        Quickshell.env("HOME") + "/.config/hypr/scripts/theme-sync.sh", path])) {
                    root.noticeText = root.liveBackendNotice;
                    root.errorText = "Live wallpaper started, but theme sync could not start";
                }
                return;
            }
            if (kind === "static-apply" || kind === "disable-live") {
                root.liveWallpaper = false;
                root.liveBackendNotice = "";
                root.noticeText = detail !== "" ? detail : "Static hyprpaper active";
                root.errorText = "";
                if (root.wallModel) root.wallModel.readCurrent();
            }
        }
    }

    function probeTools() {
        if (toolProbe.running) return;
        toolProbe.run(["sh", "-c",
            'for b in mpvpaper hyprctl; do command -v "$b" >/dev/null 2>&1 && printf "%s=1\\n" "$b"; done; true']);
    }
    function probeMonitors() {
        if (monitorProbe.running || !probeAvailable) return;
        monitorProbe.run(["hyprctl", "monitors", "-j"]);
    }

    function refresh() {
        probeTools();
        probeMonitors();
        if (root.wallModel) {
            if (root.wallModel.walls.length === 0) root.wallModel.scan();
            root.wallModel.readCurrent();
        }
        syncSelectionToCurrent();
        Qt.callLater(function() { focusRoot.forceActiveFocus(); });
    }
    function syncSelectionToCurrent() {
        var current = root.currentPath;
        if (current === "") return;
        for (var i = 0; i < root.walls.length; i++)
            if (String(root.walls[i].path) === current) {
                root.selectedIndex = i;
                return;
            }
    }
    function open() {
        lifecycle.open();
        refresh();
    }
    function close() { lifecycle.requestClose("close"); }
    function toggle() { if (lifecycle.active) close(); else open(); }
    function lifecycleActive() { return lifecycle.active === true; }

    function moveSelection(delta) {
        if (root.wallCount === 0) return;
        root.selectedIndex = ((root.selectedIndex + delta) % root.wallCount + root.wallCount) % root.wallCount;
        root.hoveredIndex = -1;
        stripList.currentIndex = root.selectedIndex;
        stripList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function applySelected() {
        if (root.wallCount === 0 || root.busy) return;
        var path = root.walls[root.selectedIndex] ? String(root.walls[root.selectedIndex].path || "") : "";
        if (path === "") return;
        root.errorText = "";
        root.noticeText = "";
        if (root.liveWallpaper) {
            if (!root.mpvpaperAvailable) {
                root.errorText = "mpvpaper is not installed";
                return;
            }
            if (!isVideo(path)) {
                root.errorText = "Live mode needs a video wallpaper (mp4/webm/mkv)";
                return;
            }
            var output = root.targetMonitor === "all" ? "*" : root.targetMonitor;
            root.switchToLive(path, output);
            return;
        }
        root.switchToStatic(path, root.targetMonitor, "static-apply");
    }

    function switchToLive(path, output) {
        root.pendingApplyKind = "live-apply";
        root.pendingApplyPath = path;
        var script = [
            'old="$(pgrep -x mpvpaper 2>/dev/null || true)"',
            'nohup mpvpaper -o "no-audio --loop-file=inf --panscan=1.0" "$1" "$2" >/dev/null 2>&1 &',
            'new_pid=$!',
            'i=0',
            'while [ "$i" -lt 10 ]; do',
            '  sleep 0.1',
            '  kill -0 "$new_pid" 2>/dev/null || { echo "mpvpaper exited during startup" >&2; exit 1; }',
            '  i=$((i + 1))',
            'done',
            'for pid in $old; do [ "$pid" = "$new_pid" ] || kill "$pid" 2>/dev/null || true; done',
            'pkill -x hyprpaper >/dev/null 2>&1 || true',
            'printf "mpvpaper pid=%s on %s\\n" "$new_pid" "$2"'
        ].join("\n");
        if (!root.backendSwitch.run(["sh", "-c", script, "wallpaper", path, output])) {
            root.pendingApplyKind = "";
            root.pendingApplyPath = "";
            root.errorText = "Wallpaper backend switch is already running";
        }
    }

    function switchToStatic(path, monitor, kind) {
        root.pendingApplyKind = kind;
        root.pendingApplyPath = path;
        var ensure = [
            'ensure_hyprpaper() {',
            '  command -v hyprpaper >/dev/null 2>&1 || { echo "hyprpaper is not installed" >&2; return 1; }',
            '  pgrep -x hyprpaper >/dev/null 2>&1 && return 0',
            '  hyprpaper >/dev/null 2>&1 &',
            '  i=0',
            '  while [ "$i" -lt 15 ]; do',
            '    sleep 0.2',
            '    pgrep -x hyprpaper >/dev/null 2>&1 && return 0',
            '    i=$((i + 1))',
            '  done',
            '  echo "hyprpaper did not start" >&2',
            '  return 1',
            '}',
            'ensure_hyprpaper || exit 1'
        ];
        var script;
        if (monitor === "all") {
            script = ensure.concat([
                '"$HOME/.config/hypr/scripts/set-wallpaper.sh" "$1" || exit 1',
                'pkill -x mpvpaper >/dev/null 2>&1 || true',
                'printf "static hyprpaper applied all monitors\\n"'
            ]).join("\n");
        } else {
            script = ensure.concat([
                'hyprctl hyprpaper preload "$1" || exit 1',
                'hyprctl hyprpaper wallpaper "$2,$1" || exit 1',
                '"$HOME/.config/hypr/scripts/sync-lock-wallpaper.sh" "$1" || exit 1',
                '"$HOME/.config/hypr/scripts/theme-sync.sh" "$1" || exit 1',
                'pkill -x mpvpaper >/dev/null 2>&1 || true',
                'printf "static hyprpaper applied on %s\\n" "$2"'
            ]).join("\n");
        }
        var args = ["sh", "-c", script, "wallpaper", path];
        if (monitor !== "all") args.push(monitor);
        if (!root.backendSwitch.run(args)) {
            root.pendingApplyKind = "";
            root.pendingApplyPath = "";
            root.errorText = "Wallpaper backend switch is already running";
        }
    }

    function setLiveWallpaper(enabled) {
        if (root.busy) return;
        root.errorText = "";
        if (!!enabled) {
            root.liveWallpaper = true;
            root.noticeText = root.mpvpaperAvailable
                ? "Live mode · pick a video wallpaper and press Enter"
                : "mpvpaper is not installed";
            return;
        }
        if (!root.liveWallpaper) {
            root.noticeText = "Static hyprpaper mode";
            return;
        }
        var path = root.currentPath;
        if (path === "" && root.wallCount > 0 && root.walls[root.selectedIndex])
            path = String(root.walls[root.selectedIndex].path || "");
        if (path === "") {
            root.errorText = "Pick a wallpaper before leaving live mode";
            return;
        }
        root.switchToStatic(path, "all", "disable-live");
    }

    function togglePaletteLock() {
        var next = !Theme.Tokens.lockedPalette;
        Config.Appearance.savePreference("appearance.locked_palette", next);
        root.noticeText = next ? "Palette locked to the wallpaper" : "Palette unlocked";
    }
    function setThemeMode(mode) {
        if (Theme.Tokens.lockedPalette) {
            root.errorText = "Palette is locked — unlock it before changing mode or variant";
            return;
        }
        Config.Appearance.savePreference("appearance.theme_mode", mode);
        root.runThemeSync(["--mode", mode]);
    }
    function setThemeVariant(variant) {
        if (Theme.Tokens.lockedPalette) {
            root.errorText = "Palette is locked — unlock it before changing mode or variant";
            return;
        }
        Config.Appearance.savePreference("appearance.theme_variant", variant);
        root.runThemeSync(["--variant", variant]);
    }
    function runThemeSync(args) {
        if (themeSyncCommand.running) {
            root.errorText = "Theme sync is already running";
            return;
        }
        var wall = root.currentPath;
        var argv = [Quickshell.env("HOME") + "/.config/hypr/scripts/theme-sync.sh"];
        if (wall !== "") argv.push(wall);
        argv = argv.concat(args);
        root.busy = true;
        root.errorText = "";
        root.noticeText = "Regenerating the palette…";
        if (!themeSyncCommand.run(argv)) {
            root.busy = false;
            root.errorText = "Theme sync could not start";
        }
    }
    function copySwatch(hex) {
        Quickshell.execDetached(["sh", "-c", "printf %s " + shellQuote(hex) + " | wl-copy"]);
        root.noticeText = "Copied " + hex;
    }
    function toggleAmbientOverlay() {
        var current = !!Config.Appearance.prefs["shell.ambient_overlay"];
        Config.Appearance.savePreference("shell.ambient_overlay", !current);
        root.noticeText = !current ? "Empty-workspace ambient overlay enabled" : "Ambient overlay disabled";
    }

    Connections {
        target: lifecycle
        function onOpened() { root.refresh(); }
        function onClosed() { root.busy = false; }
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
        Keys.onReturnPressed: root.applySelected()
        Keys.onEnterPressed: root.applySelected()
        Keys.onLeftPressed: root.moveSelection(-1)
        Keys.onRightPressed: root.moveSelection(1)
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_L) {
                root.setLiveWallpaper(!root.liveWallpaper);
                event.accepted = true;
            } else if (event.key === Qt.Key_T) {
                if (root.wallModel) root.wallModel.runThemePass();
                root.noticeText = "Theme pass started";
                event.accepted = true;
            }
        }
    }

    // Scrim
    Rectangle {
        anchors.fill: parent
        color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.58)
        opacity: root.openProgress
        TapHandler { onTapped: root.close() }
    }

    // Main glass card
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.Tokens.scaled(64), Theme.Tokens.scaled(1060))
        height: Math.min(parent.height - Theme.Tokens.scaled(64), Theme.Tokens.scaled(720))
        color: "transparent"
        opacity: root.openProgress
        scale: 0.95 + 0.05 * root.openProgress

        Components.NoxLiquidGlass {
            anchors.fill: parent
            mode: Theme.Tokens.glassMode
            tint: Theme.Tokens.surfaceCard
            cornerRadius: Theme.Tokens.radiusXl
            elevationLevel: Theme.Tokens.elevationOverlay
            glassAlpha: 0.94
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingMd

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    text: "\uF03E"
                    color: Theme.Tokens.tonalPrimary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconSm
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: "Wallpaper & Theme"
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleLarge
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.currentPath !== "" ? "Current · " + root.fileName(root.currentPath) : "No wallpaper recorded yet"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideMiddle
                    }
                }
                Rectangle {
                    height: Theme.Tokens.scaled(30)
                    radius: Theme.Tokens.radiusPill
                    color: Theme.Tokens.lockedPalette
                        ? Theme.Tokens.tonalPrimaryContainer : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.7)
                    border.color: Theme.Tokens.lockedPalette ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                    border.width: 1
                    implicitWidth: lockLabel.implicitWidth + Theme.Tokens.spacingLg
                    Text {
                        id: lockLabel
                        anchors.centerIn: parent
                        text: Theme.Tokens.lockedPalette ? "\uF023  Palette locked" : "\uF3C1  Lock palette"
                        color: Theme.Tokens.lockedPalette ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    TapHandler { onTapped: root.togglePaletteLock() }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                Components.IconButton {
                    iconText: "\uF021"
                    accessibleName: "Rescan wallpapers"
                    onClicked: { if (root.wallModel) root.wallModel.scan(); }
                }
                Components.IconButton {
                    iconText: "\uF00D"
                    accessibleName: "Close wallpaper carousel"
                    onClicked: root.close()
                }
            }

            // Preview + controls
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.Tokens.spacingLg

                // Large hover/selected preview
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 620
                    radius: Theme.Tokens.radiusLg
                    color: Theme.Tokens.surfaceSurfaceContainerHigh
                    border.color: Theme.Tokens.outlineSubtle
                    border.width: 1
                    clip: true

                    Image {
                        id: bigPreview
                        anchors.fill: parent
                        source: root.displayPath !== "" ? "file://" + root.displayPath : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                        sourceSize: Qt.size(Theme.Tokens.scaled(1200), Theme.Tokens.scaled(760))
                        onStatusChanged: {
                            if (status === Image.Ready) {
                                root.previewWidth = sourceSize.width;
                                root.previewHeight = sourceSize.height;
                            }
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Theme.Tokens.scaled(56)
                        gradient: Gradient {
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 1; color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.85) }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.Tokens.spacingMd
                            anchors.rightMargin: Theme.Tokens.spacingMd
                            Text {
                                Layout.fillWidth: true
                                text: root.displayWall ? String(root.displayWall.name || "") : "No wallpaper selected"
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyDisplayFamily
                                font.pixelSize: Theme.Tokens.typographyTitleMedium
                                font.bold: true
                                elide: Text.ElideMiddle
                            }
                            Rectangle {
                                visible: root.isVideo(root.displayPath)
                                height: Theme.Tokens.scaled(24)
                                radius: Theme.Tokens.radiusPill
                                color: Theme.Tokens.withAlpha(Theme.Tokens.tonalTertiary, 0.85)
                                implicitWidth: videoBadge.implicitWidth + Theme.Tokens.spacingSm * 2
                                Text {
                                    id: videoBadge
                                    anchors.centerIn: parent
                                    text: "\uF008  video · mpvpaper"
                                    color: Theme.Tokens.tonalOnTertiary
                                    font.family: Theme.Tokens.iconFont
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                            }
                            Text {
                                visible: root.previewWidth > 0 && root.previewHeight > 0
                                text: root.previewWidth + " × " + root.previewHeight
                                color: Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.displayPath === ""
                        text: root.wallModel && root.wallModel.scanning
                            ? "Scanning wallpapers…" : "No wallpapers found"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                    }
                }

                // Side controls
                Flickable {
                    Layout.preferredWidth: Theme.Tokens.scaled(320)
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: sideColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: Components.NoxScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: sideColumn
                        width: parent.width - Theme.Tokens.spacingSm
                        spacing: Theme.Tokens.spacingMd

                        Text {
                            text: "PALETTE"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm
                            Repeater {
                                model: root.paletteSwatches
                                delegate: Rectangle {
                                    id: swatch
                                    required property var modelData
                                    width: Theme.Tokens.scaled(28)
                                    height: width
                                    radius: width / 2
                                    color: modelData.color
                                    border.color: Theme.Tokens.outlineStrong
                                    border.width: 1
                                    Accessible.name: modelData.name + " " + root.hexOf(modelData.color)
                                    HoverHandler { id: swatchHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: root.copySwatch(root.hexOf(swatch.modelData.color)) }
                                    Rectangle {
                                        anchors.centerIn: parent
                                        visible: swatchHover.hovered
                                        width: parent.width + 6
                                        height: width
                                        radius: width / 2
                                        color: "transparent"
                                        border.color: Theme.Tokens.textPrimary
                                        border.width: 1
                                    }
                                }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Swatches follow the active palette · click to copy hex"
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            wrapMode: Text.Wrap
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.Tokens.outlineSubtle }

                        Text {
                            text: "MODE"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                        Components.NoxSegmented {
                            Layout.fillWidth: true
                            options: ["dark", "light", "oled"]
                            current: Theme.Tokens.appearanceMode
                            accessibleName: "Theme mode"
                            onSelected: function(value) { root.setThemeMode(value); }
                        }

                        Text {
                            text: "MATUGEN VARIANT"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                        Components.NoxSegmented {
                            Layout.fillWidth: true
                            options: [
                                { value: "tonal-spot", label: "Spot" },
                                { value: "vibrant", label: "Vibrant" },
                                { value: "fidelity", label: "Fidelity" },
                                { value: "monochrome", label: "Mono" }
                            ]
                            current: Theme.Tokens.appearanceVariant
                            accessibleName: "Matugen variant"
                            onSelected: function(value) { root.setThemeVariant(value); }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.Tokens.outlineSubtle }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "Live wallpaper (mpvpaper)"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                                }
                                Text {
                                    text: root.mpvpaperAvailable
                                        ? "Off = static hyprpaper · On = mpvpaper video"
                                        : "mpvpaper is not installed on this machine"
                                    color: Theme.Tokens.textMuted
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                            }
                            Components.Toggle {
                                accessibleName: "Live wallpaper"
                                checked: root.liveWallpaper
                                onToggled: function(value) { root.setLiveWallpaper(value); }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "Ambient overlay"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                                }
                                Text {
                                    text: "Auto-hiding clock + media on empty workspaces"
                                    color: Theme.Tokens.textMuted
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                            }
                            Components.Toggle {
                                accessibleName: "Empty-workspace ambient overlay"
                                checked: !!Config.Appearance.prefs["shell.ambient_overlay"]
                                onToggled: root.toggleAmbientOverlay()
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.Tokens.outlineSubtle }

                        Text {
                            text: "MONITORS"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.0
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingXs
                            Repeater {
                                model: root.monitorOptions
                                delegate: Rectangle {
                                    id: monChip
                                    required property var modelData
                                    readonly property bool selected: String(modelData) === root.targetMonitor
                                    implicitWidth: monLabel.implicitWidth + Theme.Tokens.spacingMd
                                    height: Theme.Tokens.scaled(28)
                                    radius: Theme.Tokens.radiusPill
                                    color: selected ? Theme.Tokens.tonalPrimaryContainer : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.6)
                                    border.color: selected ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                                    border.width: 1
                                    Text {
                                        id: monLabel
                                        anchors.centerIn: parent
                                        text: monChip.modelData === "all" ? "All monitors" : String(monChip.modelData)
                                        color: monChip.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                    TapHandler { onTapped: root.targetMonitor = String(monChip.modelData) }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm
                            Components.TextButton {
                                text: "Apply theme pass"
                                enabled: !root.busy
                                onClicked: {
                                    if (root.wallModel) root.wallModel.runThemePass();
                                    root.noticeText = "Theme pass started";
                                }
                            }
                            Components.TextButton {
                                text: "Apply wallpaper"
                                enabled: !root.busy && root.wallCount > 0
                                onClicked: root.applySelected()
                            }
                        }
                    }
                }
            }

            // Status line
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    Layout.fillWidth: true
                    text: root.errorText !== "" ? root.errorText : (root.wallModel && root.wallModel.error ? root.wallModel.error : root.noticeText)
                    color: root.errorText !== "" || (root.wallModel && root.wallModel.error)
                        ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
                Text {
                    visible: root.busy
                    text: "Working…"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }

            // Horizontal frosted thumbnail strip
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.Tokens.scaled(132)
                radius: Theme.Tokens.radiusLg
                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.62)
                border.color: Theme.Tokens.glass(Theme.Tokens.outlineSubtle, 0.7)
                border.width: 1

                ListView {
                    id: stripList
                    anchors.fill: parent
                    anchors.margins: Theme.Tokens.spacingSm
                    orientation: ListView.Horizontal
                    spacing: Theme.Tokens.spacingSm
                    clip: true
                    model: root.walls
                    currentIndex: root.selectedIndex
                    boundsBehavior: Flickable.StopAtBounds
                    focus: false
                    keyNavigationEnabled: false
                    ScrollBar.horizontal: Components.NoxScrollBar {
                        orientation: Qt.Horizontal
                        policy: ScrollBar.AsNeeded
                    }

                    delegate: Rectangle {
                        id: thumbCard
                        required property var modelData
                        required property int index
                        readonly property bool current: String(modelData.path) === root.currentPath
                        readonly property bool selected: index === root.selectedIndex
                        readonly property bool hovered: index === root.hoveredIndex
                        width: Theme.Tokens.scaled(184)
                        height: stripList.height - Theme.Tokens.spacingSm
                        radius: Theme.Tokens.radiusMd
                        clip: true
                        color: Theme.Tokens.surfaceSurfaceContainerHigh
                        border.color: current
                            ? Theme.Tokens.tonalSecondary
                            : selected ? Theme.Tokens.tonalPrimary
                            : hovered ? Theme.Tokens.outlineFocus : Theme.Tokens.outlineSubtle
                        border.width: current || selected ? 2 : 1
                        scale: selected || hovered ? 1.0 : 0.98

                        Image {
                            id: stripThumb
                            anchors.fill: parent
                            anchors.bottomMargin: Theme.Tokens.scaled(22)
                            source: "file://" + modelData.path
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            smooth: true
                            sourceSize: Qt.size(Theme.Tokens.scaled(368), Theme.Tokens.scaled(240))
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.bottomMargin: Theme.Tokens.scaled(22)
                            visible: stripThumb.status !== Image.Ready
                            color: Theme.Tokens.surfaceSurfaceContainer
                            Text {
                                anchors.centerIn: parent
                                text: root.isVideo(thumbCard.modelData.path) ? "\uF008" : "\uF03E"
                                color: Theme.Tokens.textMuted
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.iconMd
                            }
                        }
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Theme.Tokens.scaled(24)
                            color: current
                                ? Theme.Tokens.tonalSecondaryContainer
                                : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.88)
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.Tokens.spacingXs
                                anchors.rightMargin: Theme.Tokens.spacingXs
                                verticalAlignment: Text.AlignVCenter
                                text: String(thumbCard.modelData.name || "")
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                            }
                        }
                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: {
                                if (hovered) root.hoveredIndex = thumbCard.index;
                                else if (root.hoveredIndex === thumbCard.index) root.hoveredIndex = -1;
                            }
                        }
                        TapHandler {
                            onTapped: {
                                root.hoveredIndex = -1;
                                root.selectedIndex = thumbCard.index;
                                stripList.currentIndex = thumbCard.index;
                                focusRoot.forceActiveFocus();
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.wallCount === 0
                        text: root.wallModel && root.wallModel.scanning
                            ? "Scanning…" : "No wallpapers in " + (root.wallModel ? root.wallModel.wallDirs : "")
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelMedium
                        elide: Text.ElideRight
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: "\uF060 \uF061  browse   Enter apply   L live mode   Esc close   ·   Hover a thumbnail for the full preview"
                color: Theme.Tokens.textMuted
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.typographyLabelSmall
            }
        }
    }
}
