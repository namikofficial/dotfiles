// Dashboard — full-screen personal command centre.
// Super+D to open. Shows: weather, agenda, system health, and quick actions.

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../theme" as Theme
import "../../components" as Components
import "DashboardClock.js" as DashboardClock

PanelWindow {
    id: root

    required property var noxd
    required property var hyprland
    required property var audio
    required property var battery
    required property var network
    required property var calModel
    required property var weatherModel
    required property var systemModel
    readonly property bool systemTelemetryReadable: !!systemModel
        && (systemModel.status === "live" || systemModel.status === "stale")
    readonly property bool batteryReady: !!battery && battery.present
        && battery.percentage !== null && battery.percentage !== undefined
        && Number.isFinite(Number(battery.percentage))
    readonly property int batteryPercent: root.batteryReady
        ? Math.round(Number(battery.percentage)) : 0
    readonly property bool batteryCharging: root.batteryReady
        && battery.chargingState === "charging"
    readonly property string batteryGlyph: root.batteryPercent >= 85 ? "\uF240"
        : root.batteryPercent >= 60 ? "\uF241"
        : root.batteryPercent >= 35 ? "\uF242"
        : root.batteryPercent >= 15 ? "\uF243" : "\uF244"
    property date now: new Date()
    readonly property var todayEvents: calModel.eventsForDay(
        root.now.getFullYear(), root.now.getMonth(), root.now.getDate())

    signal requestCaptureAfterClose()

    // ── Lifecycle ──
    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress

    Behavior on openProgress {
        NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType }
    }

    property Components.Command dashProcess: Components.Command { label: "Restart shell" }

    // ── W2.6 AI Mission Control + Live Dev Resource Drawer ──
    readonly property string dotfilesRoot: {
        var configured = Quickshell.env("NOXFLOW_DOTFILES_ROOT") || "";
        return configured !== "" ? configured
            : (Quickshell.env("HOME") || "") + "/Documents/code/dotfiles";
    }
    readonly property string portsDocPath: root.dotfilesRoot + "/ai/system/PORTS.md"
    property FileView portsFile: FileView {
        path: root.portsDocPath
        watchChanges: false
        printErrors: false
        onLoaded: root.portsMarkdown = portsFile.text() || ""
        onLoadFailed: function(error) { root.portsMarkdown = "" }
    }

    property bool routerOnline: false
    property string routerUnit: "unknown"
    property string routerHealth: ""
    property var routerLanes: []
    property string routerError: ""
    property bool routerSwitching: false
    property string routerSwitchTarget: ""
    property string routerSwitchMessage: ""
    property bool routerSwitchFailed: false
    property string routerActiveModel: ""
    property string paneActionMessage: ""
    property bool paneActionFailed: false
    property string paneTarget: ""
    property var agentPanes: []

    property var cpuHistory: []
    property var ramHistory: []
    property var vramHistory: []
    property var wifiHistory: []
    readonly property int historyLimit: 36
    property var topProcesses: []
    property var listeningPorts: []
    property var listeningPids: ({})
    property string portsMarkdown: ""
    property var dockerContainers: []
    property string devStatus: ""
    property string devActionLabel: ""

    readonly property var devPorts: {
        var out = [];
        var lines = String(root.portsMarkdown || "").split("\n");
        var listening = {};
        for (var i = 0; i < root.listeningPorts.length; i++)
            listening[String(root.listeningPorts[i])] = true;
        var pids = root.listeningPids || {};
        var seen = {};
        for (var j = 0; j < lines.length; j++) {
            var line = lines[j];
            if (line.indexOf("127.0.0.1:") < 0) continue;
            var cells = line.split("|");
            if (cells.length < 3) continue;
            var service = String(cells[1] || "").replace(/`/g, "").replace(/\*\*/g, "").trim();
            if (service === "" || service.toLowerCase() === "service") continue;
            var bindCell = String(cells[2] || "");
            var re = /:(\d{2,5})\b/g;
            var match;
            while ((match = re.exec(bindCell)) !== null) {
                var port = parseInt(match[1], 10);
                if (isNaN(port)) continue;
                var key = String(port);
                if (seen[key]) continue;
                seen[key] = true;
                if (listening[key] !== true) continue;
                out.push({
                    service: service,
                    port: port,
                    pid: pids[key] !== undefined ? pids[key] : -1
                });
            }
        }
        return out;
    }

    function appendSample(series, value) {
        if (typeof value !== "number" || !isFinite(value)) return series;
        var next = series.slice();
        next.push(Math.max(0, Math.min(100, value)));
        if (next.length > root.historyLimit) next.shift();
        return next;
    }

    function sampleHistory() {
        if (!root.systemTelemetryReadable) return;
        root.cpuHistory = root.appendSample(root.cpuHistory, Number(root.systemModel.cpuUsage));
        root.ramHistory = root.appendSample(root.ramHistory, Number(root.systemModel.memPercent));
        if (root.systemModel.gpuAvailable && root.systemModel.gpuMemTotal > 0)
            root.vramHistory = root.appendSample(root.vramHistory,
                (Number(root.systemModel.gpuMemUsed) / Number(root.systemModel.gpuMemTotal)) * 100);
        if (root.network && root.network.signalStrength !== null
                && root.network.signalStrength !== undefined)
            root.wifiHistory = root.appendSample(root.wifiHistory, Number(root.network.signalStrength));
    }

    function activateDashboard() {
        if (root.systemModel) root.systemModel.gpuPollingEnabled = true;
        root.refreshAll();
    }

    function deactivateDashboard() {
        if (root.systemModel) root.systemModel.gpuPollingEnabled = false;
    }

    function refreshAll() {
        root.probeRouter();
        root.probePanes();
        root.probeDev();
        root.sampleHistory();
    }

    function probeRouter() {
        if (!lifecycle.active || root.routerProbe.busy) return;
        root.routerProbe.runShell(
            "unit=$(systemctl --user is-active llama-router.service 2>/dev/null || true); "
            + "health=$(curl -fsS --max-time 2 http://127.0.0.1:8080/health 2>/dev/null || true); "
            + "models=$(curl -fsS --max-time 2 http://127.0.0.1:8080/models 2>/dev/null || true); "
            + "printf 'UNIT=%s\\nHEALTH=%s\\nMODELS=%s\\n' \"$unit\" "
            + "\"$(printf '%s' \"$health\" | tr '\\n' ' ')\" "
            + "\"$(printf '%s' \"$models\" | tr '\\n' ' ')\"");
    }

    function applyRouterProbe(code) {
        var text = code === 0 ? String(root.routerProbe.output || "") : "";
        var unit = "";
        var health = "";
        var models = "";
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i];
            if (line.indexOf("UNIT=") === 0) unit = line.substring(5);
            else if (line.indexOf("HEALTH=") === 0) health = line.substring(7);
            else if (line.indexOf("MODELS=") === 0) models = line.substring(7);
        }
        root.routerUnit = unit !== "" ? unit : "inactive";
        root.routerHealth = health;
        root.routerOnline = root.routerUnit === "active" && health !== ""
            && health.indexOf("\"error\"") < 0;
        root.routerError = root.routerOnline ? ""
            : (root.routerUnit === "active"
                ? "llama-router service is active but its health endpoint is not ready"
                : "llama-router.service is " + root.routerUnit);
        var lanes = [];
        if (models !== "") {
            try {
                var payload = JSON.parse(models);
                var data = Array.isArray(payload) ? payload
                    : (payload && Array.isArray(payload.data) ? payload.data : []);
                for (var j = 0; j < data.length; j++) {
                    var entry = data[j];
                    if (!entry || typeof entry !== "object") continue;
                    var id = String(entry.id || entry.model || entry.name || "");
                    if (id === "") continue;
                    var rawStatus = entry.status;
                    var status = "";
                    if (rawStatus && typeof rawStatus === "object")
                        status = String(rawStatus.value || rawStatus.status || "");
                    else if (rawStatus !== undefined && rawStatus !== null)
                        status = String(rawStatus);
                    if (status === "") status = entry.loaded === true ? "loaded" : "available";
                    var lower = status.toLowerCase();
                    var loaded = entry.loaded === true
                        || lower === "loaded" || lower === "ready" || lower === "active"
                        || lower.indexOf("loading") === 0;
                    if (lower.indexOf("unloaded") >= 0) loaded = false;
                    var meta = entry.meta && typeof entry.meta === "object" ? entry.meta : {};
                    var ctx = Number(entry.context || entry.ctx || meta.n_ctx_train || meta.n_ctx || 0);
                    lanes.push({
                        id: id,
                        status: status,
                        active: loaded,
                        ctx: isFinite(ctx) ? ctx : 0
                    });
                }
                root.routerLanes = lanes;
                var activeModel = "";
                for (var n = 0; n < lanes.length; n++) {
                    if (lanes[n].active === true) { activeModel = lanes[n].id; break; }
                }
                root.routerActiveModel = activeModel;
            } catch (error) {
                root.routerLanes = [];
                root.routerActiveModel = "";
                root.routerError = "llama-router /models response could not be parsed";
            }
        } else {
            root.routerLanes = [];
            root.routerActiveModel = "";
        }
    }

    function switchLane(lane) {
        if (!lane || root.routerSwitching || root.routerSwitchCmd.busy) return;
        var id = String(lane.id || "");
        if (!/^[A-Za-z0-9_.:-]+$/.test(id)) {
            root.routerSwitchMessage = "Invalid lane id";
            return;
        }
        if (!root.routerOnline) {
            root.routerSwitchMessage = "llama-router is offline";
            return;
        }
        root.routerSwitchTarget = id;
        root.routerSwitching = true;
        root.routerSwitchFailed = false;
        root.routerSwitchMessage = "Loading model " + id + "…";
        var body = JSON.stringify({
            model: id,
            messages: [{ role: "user", content: "ping" }],
            max_tokens: 1,
            stream: false
        });
        root.routerSwitchCmd.run([
            "sh", "-c",
            "curl -fsS --max-time 30 -H 'Content-Type: application/json' "
                + "--data \"$1\" http://127.0.0.1:8080/v1/chat/completions >/dev/null",
            "sh", body
        ]);
    }

    function probePanes() {
        if (!lifecycle.active || root.paneProbe.busy) return;
        root.paneProbe.runShell(
            "tmux list-panes -a -F '#{pane_id}|#{session_name}|#{window_name}|"
            + "#{pane_current_command}|#{pane_title}' 2>/dev/null "
            + "| awk -F'|' 'tolower($4) ~ /^(omp|opencode|cargo|pnpm|claude|codex|aider)$/ {print}'");
    }

    function applyPaneProbe(code) {
        var text = code === 0 ? String(root.paneProbe.output || "") : "";
        var rows = [];
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line === "") continue;
            var parts = line.split("|");
            if (parts.length < 4) continue;
            rows.push({
                paneId: parts[0],
                session: parts[1] || "",
                window: parts[2] || "",
                command: parts[3] || "",
                title: parts.length > 4 ? parts.slice(4).join("|") : ""
            });
        }
        root.agentPanes = rows;
    }

    function focusPane(pane) {
        var target = String(pane && pane.paneId ? pane.paneId : "");
        if (!/^%[0-9]+$/.test(target)) {
            root.paneActionFailed = true;
            root.paneActionMessage = "Invalid tmux pane id";
            return;
        }
        if (root.focusPaneCmd.busy) return;
        root.paneTarget = target;
        root.paneActionFailed = false;
        root.paneActionMessage = "Jumping to " + target + "…";
        var script = "tmux select-pane -t \"$1\" || exit $?; "
            + "focused=0; "
            + "for cls in kitty foot Alacritty wezterm; do "
            + "  if hyprctl dispatch focuswindow \"class:$cls\" >/dev/null 2>&1; "
            + "  then focused=1; break; fi; "
            + "done; "
            + "if [ \"$focused\" -ne 1 ]; then "
            + "  echo 'tmux pane selected, but no terminal window could be focused' >&2; "
            + "fi";
        root.focusPaneCmd.run(["sh", "-c", script, "sh", target]);
    }

    function probeDev() {
        root.probePorts();
        root.probeProcesses();
        root.probeDocker();
    }

    function probePorts() {
        if (!lifecycle.active || root.portsProbe.busy) return;
        root.portsProbe.runShell("lsof -iTCP -sTCP:LISTEN -nP 2>/dev/null || true");
    }

    function applyPortsProbe(code) {
        var text = code === 0 ? String(root.portsProbe.output || "") : "";
        var ports = [];
        var pids = {};
        var seen = {};
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i];
            if (line.trim() === "" || line.indexOf("COMMAND") === 0) continue;
            var portMatch = line.match(/:(\d+)\s+\(LISTEN\)/);
            if (!portMatch) continue;
            var port = parseInt(portMatch[1], 10);
            if (isNaN(port)) continue;
            var key = String(port);
            if (!seen[key]) {
                seen[key] = true;
                ports.push(port);
            }
            var pidMatch = line.match(/^\S+\s+(\d+)\s+/);
            if (pidMatch) {
                var pid = parseInt(pidMatch[1], 10);
                if (!isNaN(pid) && pid > 0) pids[key] = pid;
            }
        }
        root.listeningPorts = ports;
        root.listeningPids = pids;
    }

    function probeProcesses() {
        if (!lifecycle.active || root.processProbe.busy) return;
        root.processProbe.runShell(
            "ps -eo pid=,rss=,comm=,args= --sort=-rss 2>/dev/null | head -n 5");
    }

    function applyProcessProbe(code) {
        var text = code === 0 ? String(root.processProbe.output || "") : "";
        var rows = [];
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var match = lines[i].match(/^\s*(\d+)\s+(\d+)\s+(\S+)\s*(.*)$/);
            if (!match) continue;
            var pid = parseInt(match[1], 10);
            var rssKb = parseInt(match[2], 10);
            if (isNaN(pid) || isNaN(rssKb)) continue;
            rows.push({
                pid: pid,
                rssMb: Math.round(rssKb / 1024),
                name: match[3],
                args: (match[4] || "").trim()
            });
        }
        root.topProcesses = rows;
    }

    function probeDocker() {
        if (!lifecycle.active || root.dockerProbe.busy) return;
        root.dockerProbe.runShell(
            "command -v docker >/dev/null 2>&1 && "
            + "docker ps --format '{{.Names}}|{{.Image}}|{{.Ports}}|{{.Status}}' "
            + "2>/dev/null || true");
    }

    function applyDockerProbe(code) {
        var text = code === 0 ? String(root.dockerProbe.output || "") : "";
        var rows = [];
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line === "") continue;
            var parts = line.split("|");
            if (parts.length < 4) continue;
            var portsText = parts[2] || "";
            var portMatch = portsText.match(/:(\d+)->/);
            rows.push({
                name: parts[0] || "",
                image: parts[1] || "",
                ports: portsText,
                status: parts[3] || "",
                port: portMatch ? parseInt(portMatch[1], 10) : -1
            });
        }
        root.dockerContainers = rows;
    }

    function openPort(port) {
        var n = parseInt(port, 10);
        if (!isFinite(n) || n <= 0 || n > 65535) return;
        Quickshell.execDetached(["xdg-open", "http://127.0.0.1:" + n]);
    }

    function killPid(pid) {
        var n = parseInt(pid, 10);
        if (!isFinite(n) || n <= 1 || root.killProcCmd.busy) return;
        root.devActionLabel = "Process " + n;
        root.killProcCmd.run(["kill", String(n)]);
    }

    function stopContainer(name) {
        var clean = String(name || "");
        if (!/^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(clean) || root.dockerStopCmd.busy) return;
        root.devActionLabel = "Container " + clean;
        root.dockerStopCmd.run(["docker", "stop", clean]);
    }

    function updateAiClientModel(modelId) {
        var id = String(modelId || "");
        if (id === "") return false;
        var client = null;
        if (typeof shellRoot !== "undefined" && shellRoot) {
            if (shellRoot.ai) client = shellRoot.ai;
            else if (shellRoot.aiClient) client = shellRoot.aiClient;
        }
        if (client && String(client.model || "") !== id) client.model = id;
        if (root.noxd && root.noxd.connected && typeof root.noxd.setSetting === "function")
            root.noxd.setSetting("ai.model", id, function() {}, function() {});
        return client !== null;
    }

    property Components.Command routerProbe: Components.Command {
        label: "llama-router probe"
        onExited: function(code) { root.applyRouterProbe(code); }
    }
    property Components.Command routerSwitchCmd: Components.Command {
        label: "Load llama-router model"
        onExited: function(code) {
            root.routerSwitching = false;
            var target = root.routerSwitchTarget;
            root.routerSwitchTarget = "";
            if (code === 0) {
                root.routerSwitchFailed = false;
                root.routerSwitchMessage = "Active model: " + target;
                root.routerActiveModel = target;
                root.updateAiClientModel(target);
            } else {
                root.routerSwitchFailed = true;
                root.routerSwitchMessage = root.routerSwitchCmd.failureText().substring(0, 200);
            }
            root.probeRouter();
        }
    }
    property Components.Command focusPaneCmd: Components.Command {
        label: "Focus tmux pane"
        onExited: function(code) {
            if (code === 0) {
                var warning = root.focusPaneCmd.errorOutput.trim();
                root.paneActionFailed = warning !== "";
                root.paneActionMessage = warning !== ""
                    ? warning.substring(0, 200)
                    : "Focused tmux pane " + root.paneTarget;
            } else {
                root.paneActionFailed = true;
                root.paneActionMessage = root.focusPaneCmd.failureText().substring(0, 200);
            }
            root.probePanes();
        }
    }
    property Components.Command paneProbe: Components.Command {
        label: "Tmux agent panes"
        onExited: function(code) { root.applyPaneProbe(code); }
    }
    property Components.Command portsProbe: Components.Command {
        label: "Listening dev ports"
        onExited: function(code) { root.applyPortsProbe(code); }
    }
    property Components.Command processProbe: Components.Command {
        label: "Top memory processes"
        onExited: function(code) { root.applyProcessProbe(code); }
    }
    property Components.Command dockerProbe: Components.Command {
        label: "Docker containers"
        onExited: function(code) { root.applyDockerProbe(code); }
    }
    property Components.Command killProcCmd: Components.Command {
        label: "Stop process"
        onExited: function(code) {
            root.devStatus = code === 0
                ? (root.devActionLabel || "Process") + " stopped"
                : root.killProcCmd.failureText().substring(0, 180);
            root.probeDev();
        }
    }
    property Components.Command dockerStopCmd: Components.Command {
        label: "Stop Docker container"
        onExited: function(code) {
            root.devStatus = code === 0
                ? (root.devActionLabel || "Container") + " stopped"
                : root.dockerStopCmd.failureText().substring(0, 180);
            root.probeDocker();
        }
    }

    Timer {
        id: routerTimer
        interval: 4000
        repeat: true
        running: lifecycle.active
        onTriggered: root.probeRouter()
    }
    Timer {
        id: paneTimer
        interval: 4000
        repeat: true
        running: lifecycle.active
        onTriggered: root.probePanes()
    }
    Timer {
        id: devTimer
        interval: 5000
        repeat: true
        running: lifecycle.active
        onTriggered: root.probeDev()
    }
    Timer {
        id: sparkTimer
        interval: 1000
        repeat: true
        running: lifecycle.active
        onTriggered: root.sampleHistory()
    }

    anchors.top: true; anchors.bottom: true; anchors.left: true; anchors.right: true
    exclusiveZone: 0; aboveWindows: true; color: "transparent"
    visible: lifecycle.active
    // Request the keyboard seat on open rather than on click; see the long
    // explanation in core/MorphSurface.qml.
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    Timer {
        id: clockRefreshTimer
        interval: 30000
        repeat: true
        running: lifecycle.active
        onTriggered: {
            var prevDay = root.now.getDate();
            root.now = new Date();
            if (root.now.getDate() !== prevDay) calModel.today();
        }
    }

    Connections {
        target: lifecycle
        function onOpened() {
            root.now = new Date();
            calModel.today();
            if (calModel.events.length === 0) calModel.syncGCal();
            root.activateDashboard();
        }
        function onClosed() {
            root.deactivateDashboard();
            if (lifecycle.closeReason === "screenshot") root.requestCaptureAfterClose();
        }
    }

    Component.onCompleted: if (lifecycle.active) root.activateDashboard()
    Component.onDestruction: root.deactivateDashboard()

    // ── Focus + Escape ──
    FocusScope {
        id: focusRoot
        anchors.fill: parent
        focus: lifecycle.interactive
        Keys.onEscapePressed: lifecycle.requestClose("escape")
    }

    // ── Scrim (light) ──
    Rectangle {
        anchors.fill: parent
        color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, Theme.Tokens.glassScrimAlpha)
        opacity: root.openProgress
        TapHandler { onTapped: lifecycle.requestClose("clickOutside") }
    }

    // ── Dashboard panel ──
    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.78, Theme.Tokens.scaled(820))
        height: Math.min(parent.height * 0.9, Theme.Tokens.scaled(720))
        radius: Theme.Tokens.radiusXl
        color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh)
        border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha); border.width: 1
        scale: 0.85 + 0.15 * root.openProgress
        opacity: root.openProgress
        clip: true

        Flickable {
            id: dashboardScroll
            anchors.fill: parent
            anchors.margins: Theme.Tokens.spacingMd
            contentWidth: width
            contentHeight: dashContent.implicitHeight + Theme.Tokens.spacingLg
            interactive: contentHeight > height
            clip: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: dashContent
                anchors.left: parent.left; anchors.right: parent.right
                spacing: Theme.Tokens.spacingLg

            // ── Header row ──
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    Text {
                        text: DashboardClock.greetingForDate(root.now)
                        color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyDisplayMedium
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.bold: true
                    }
                    Text {
                        text: Qt.formatDate(root.now, "dddd, MMMM d")
                        color: Theme.Tokens.textSecondary
                        font.pixelSize: Theme.Tokens.typographyBodyLarge
                        font.family: Theme.Tokens.typographyFontFamily
                    }
                }

                RowLayout {
                    spacing: Theme.Tokens.spacingSm
                    visible: weatherModel && weatherModel.condition !== ""
                    Text { text: weatherModel.icon; font.pixelSize: Theme.Tokens.iconXl }
                    ColumnLayout {
                        spacing: 0
                        Text {
                            text: Math.round(weatherModel.temperature) + "°C"
                            color: Theme.Tokens.textPrimary
                            font.pixelSize: Theme.Tokens.typographyTitleLarge
                            font.family: Theme.Tokens.typographyDisplayFamily
                            font.bold: true
                        }
                        Text {
                            text: weatherModel.condition
                            color: Theme.Tokens.textSecondary
                            font.pixelSize: Theme.Tokens.typographyLabelMedium
                        }
                        Text {
                            visible: weatherModel.lastSuccessLabel !== ""
                            text: (weatherModel.status === "error" || weatherModel.stale
                                ? "Stale · " : "") + weatherModel.lastSuccessLabel
                            color: weatherModel.status === "error" || weatherModel.stale
                                ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }
                }

                RowLayout {
                    spacing: Theme.Tokens.spacingSm
                    visible: weatherModel && weatherModel.forecast && weatherModel.forecast.length > 0
                    Repeater {
                        model: weatherModel.forecast.length
                        delegate: Rectangle {
                            required property int index
                            readonly property var day: weatherModel.forecast[index]
                            implicitWidth: Theme.Tokens.scaled(80)
                            Layout.preferredHeight: Theme.Tokens.scaled(72)
                            radius: Theme.Tokens.radiusMd
                            color: Theme.Tokens.surfaceSurfaceContainer
                            visible: day !== undefined
                            ColumnLayout {
                                anchors.centerIn: parent; spacing: 2
                                Text {
                                    text: day.day || ""
                                    color: Theme.Tokens.textSecondary
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: day.icon || "☀"
                                    font.pixelSize: Theme.Tokens.iconSm
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                }
                                RowLayout {
                                    spacing: 4; Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignHCenter
                                    Text {
                                        text: Math.round(day.tempHigh) + "°"
                                        color: Theme.Tokens.textPrimary
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: true
                                    }
                                    Text {
                                        text: Math.round(day.tempLow) + "°"
                                        color: Theme.Tokens.textMuted
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                }
                                Text {
                                    text: day.precip + "%"
                                    color: Theme.Tokens.stateInfo
                                    font.pixelSize: Theme.Tokens.iconXs
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                    visible: day.precip > 0
                                }
                            }
                        }
                    }
                }

                Components.IconButton {
                    iconText: "✕"; accessibleName: "Close dashboard"
                    onClicked: lifecycle.requestClose("closeButton")
                }
            }

            // ── W2.6 AI Mission Control ──
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: missionControl.implicitHeight + Theme.Tokens.spacingLg * 2
                radius: Theme.Tokens.radiusLg
                color: Theme.Tokens.surfaceSurfaceContainer
                border.color: Theme.Tokens.outlineSubtle
                border.width: 1

                ColumnLayout {
                    id: missionControl
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.Tokens.spacingLg
                    spacing: Theme.Tokens.spacingSm

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingSm

                        Text {
                            text: "󰚩"
                            color: Theme.Tokens.tonalPrimary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.iconMd
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "AI Mission Control"
                            color: Theme.Tokens.textPrimary
                            font.pixelSize: Theme.Tokens.typographyTitleMedium
                            font.bold: true
                        }
                        Text {
                            text: "llama-router · " + root.routerUnit
                            color: root.routerOnline ? Theme.Tokens.stateSuccess : Theme.Tokens.stateWarning
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingSm

                        Text {
                            text: "VRAM"
                            color: Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                        Components.Slider {
                            Layout.fillWidth: true
                            readOnly: true
                            accessibleName: "GPU VRAM usage"
                            value: root.systemTelemetryReadable && systemModel.gpuAvailable
                                && systemModel.gpuMemTotal > 0
                                ? Math.min(1, systemModel.gpuMemUsed / systemModel.gpuMemTotal) : 0
                            fillColor: root.systemTelemetryReadable && systemModel.gpuAvailable
                                && systemModel.gpuMemTotal > 0
                                && (systemModel.gpuMemUsed / systemModel.gpuMemTotal) > 0.9
                                ? Theme.Tokens.stateDanger : Theme.Tokens.tonalPrimary
                        }
                        Text {
                            text: root.systemTelemetryReadable && systemModel.gpuAvailable
                                && systemModel.gpuMemTotal > 0
                                ? (systemModel.gpuMemUsed / 1024).toFixed(1) + " / "
                                    + (systemModel.gpuMemTotal / 1024).toFixed(1) + " GB"
                                : "VRAM unavailable"
                            color: Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.routerError !== "" ? root.routerError
                            : root.routerSwitchMessage !== "" ? root.routerSwitchMessage
                            : (root.routerActiveModel !== ""
                                ? "Active model: " + root.routerActiveModel + " · " : "")
                                + "llama-router health: "
                                + (root.routerHealth !== "" ? root.routerHealth : "unavailable")
                        color: root.routerSwitchFailed ? Theme.Tokens.stateDanger
                            : root.routerError !== "" ? Theme.Tokens.stateWarning
                            : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideRight
                    }

                    Text {
                        text: "Model lanes"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }

                    Text {
                        visible: root.routerLanes.length === 0
                        text: root.routerOnline ? "No model lanes reported by llama-router."
                            : "Start llama-router to expose local lanes."
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        Layout.fillWidth: true
                    }

                    Repeater {
                        model: root.routerLanes
                        delegate: RowLayout {
                            id: laneRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                width: Theme.Tokens.scaled(8)
                                height: Theme.Tokens.scaled(8)
                                radius: width / 2
                                color: laneRow.modelData.active === true
                                    ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                text: laneRow.modelData.id
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                            Text {
                                text: laneRow.modelData.status
                                color: laneRow.modelData.active === true
                                    ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                            Components.TextButton {
                                text: laneRow.modelData.active === true ? "Active"
                                    : root.routerSwitching && root.routerSwitchTarget === laneRow.modelData.id
                                        ? "Loading…" : "Load model"
                                accessibleName: "Load llama-router model " + laneRow.modelData.id
                                enabled: root.routerOnline && !root.routerSwitching
                                    && !root.routerSwitchCmd.busy
                                    && laneRow.modelData.active !== true
                                onClicked: root.switchLane(laneRow.modelData)
                            }
                        }
                    }

                    Text {
                        text: "Active agent Tmux panes"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }

                    Text {
                        visible: root.agentPanes.length === 0
                        text: "No omp / opencode / cargo / pnpm panes running."
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        Layout.fillWidth: true
                    }

                    Repeater {
                        model: root.agentPanes
                        delegate: RowLayout {
                            id: paneRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Text {
                                text: "\uF0AD"
                                color: Theme.Tokens.tonalPrimary
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.iconXs
                            }
                            Text {
                                Layout.fillWidth: true
                                text: paneRow.modelData.session + ":" + paneRow.modelData.window
                                    + " · " + paneRow.modelData.command
                                    + (paneRow.modelData.title !== ""
                                        ? " — " + paneRow.modelData.title : "")
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                            Components.TextButton {
                                text: "Jump"
                                accessibleName: "Jump to Tmux pane " + paneRow.modelData.paneId
                                onClicked: root.focusPane(paneRow.modelData)
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.paneActionMessage !== ""
                        text: root.paneActionMessage
                        color: root.paneActionFailed ? Theme.Tokens.stateDanger
                            : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        wrapMode: Text.Wrap
                    }
                }
            }

            // ── Content grid ──
            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                spacing: Theme.Tokens.spacingLg

                // ── Left column: Calendar + Agenda ──
                // Fixed width: with both columns on fillWidth the system
                // tiles' implicit width won and squeezed the 7-column grid
                // until the weekday labels ran together.
                ColumnLayout {
                    Layout.preferredWidth: Theme.Tokens.scaled(250)
                    Layout.fillWidth: false; Layout.alignment: Qt.AlignTop
                    spacing: Theme.Tokens.spacingMd

                    Text {
                        text: calModel.monthName(calModel.month) + " " + calModel.year
                        color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                        font.bold: true
                    }

                    GridLayout {
                        Layout.fillWidth: true; columns: 7
                        columnSpacing: 0; rowSpacing: 2
                        Repeater {
                            model: calModel.weekdayLabels
                            delegate: Text {
                                required property string modelData
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData; color: Theme.Tokens.textMuted
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }
                        Repeater {
                            model: calModel.firstDayOfMonth(calModel.year, calModel.month)
                            delegate: Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(24)
                            }
                        }
                        Repeater {
                            model: calModel.daysInMonth(calModel.year, calModel.month)
                            delegate: Rectangle {
                                required property int index
                                readonly property int day: index + 1
                                readonly property bool isToday: root.now.getFullYear() === calModel.year
                                    && root.now.getMonth() === calModel.month
                                    && root.now.getDate() === day
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(24)
                                radius: Theme.Tokens.radiusPill
                                color: isToday ? Theme.Tokens.tonalPrimary : "transparent"
                                Text {
                                    anchors.centerIn: parent; text: day
                                    color: isToday ? Theme.Tokens.tonalOnPrimary : Theme.Tokens.textPrimary
                                    font.pixelSize: Theme.Tokens.typographyBodySmall
                                    font.bold: isToday
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 1
                                    width: 3; height: 3; radius: 2
                                    visible: calModel.hasEvents(calModel.year, calModel.month, day)
                                    color: Theme.Tokens.tonalPrimary
                                }
                            }
                        }
                    }

                    Text {
                        text: "Today"; color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyTitleMedium; font.bold: true
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        spacing: Theme.Tokens.spacingXs; clip: true
                        Repeater {
                            model: root.todayEvents
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(32)
                                radius: Theme.Tokens.radiusSm
                                color: Theme.Tokens.surfaceSurfaceContainer
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: Theme.Tokens.spacingSm
                                    Rectangle {
                                        width: 3; height: parent.height; radius: 2
                                        color: Theme.Tokens.tonalPrimary
                                    }
                                    Text {
                                        text: modelData.title || "Event"
                                        color: Theme.Tokens.textPrimary
                                        font.pixelSize: Theme.Tokens.typographyBodySmall
                                        elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    Text {
                                        text: modelData.time || "all day"
                                        color: Theme.Tokens.textMuted
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                }
                            }
                        }
                        Text {
                            text: "No events today"; color: Theme.Tokens.textMuted
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            visible: root.todayEvents.length === 0
                        }
                    }
                }

                // ── Right column: System + Quick actions ──
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    spacing: Theme.Tokens.spacingMd

                    Text {
                        text: "System"; color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyTitleMedium; font.bold: true
                    }
                    Text { text: !systemModel ? "Telemetry unavailable" : systemModel.status === "live" ? "Live · " + systemModel.dataSource : systemModel.status === "stale" ? "Stale · " + Math.round(systemModel.ageMs / 1000) + "s old · " + systemModel.dataSource : systemModel.status === "pending" ? "Waiting for telemetry" : "Telemetry unavailable"; color: systemModel && systemModel.status === "live" ? Theme.Tokens.stateSuccess : systemModel && systemModel.status === "stale" ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyLabelSmall }

                    // CPU tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(64)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: Theme.Tokens.spacingSm; spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "󰻠"; font.family: Theme.Tokens.iconFont
                                    color: (systemModel && systemModel.cpuUsage > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.tonalPrimary
                                    font.pixelSize: Theme.Tokens.iconSm
                                }
                                Text {
                                    text: "CPU"; color: Theme.Tokens.textSecondary
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall; Layout.fillWidth: true
                                }
                                Text {
                                    text: root.systemTelemetryReadable ? systemModel.cpuUsage + "%" : "--"
                                    color: (systemModel && systemModel.cpuUsage > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.textPrimary
                                    font.pixelSize: Theme.Tokens.typographyBodyMedium; font.bold: true
                                }
                            }
                            Components.Slider {
                                Layout.fillWidth: true
                                readOnly: true
                                accessibleName: "CPU usage"
                                value: (root.systemTelemetryReadable ? systemModel.cpuUsage : 0) / 100
                                fillColor: (systemModel && systemModel.cpuUsage > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.tonalPrimary
                            }
                            Text {
                                text: root.systemTelemetryReadable && systemModel.cpuTempAvailable ? systemModel.cpuTemp + "°C" : "Temperature unavailable"
                                color: (systemModel && systemModel.cpuTemp > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.textMuted
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }
                    }

                    // GPU tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(64)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: Theme.Tokens.spacingSm; spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "󰢮"; font.family: Theme.Tokens.iconFont; color: Theme.Tokens.tonalSecondary
                                    font.pixelSize: Theme.Tokens.iconSm
                                }
                                Text {
                                    text: root.systemTelemetryReadable && systemModel.gpuAvailable ? (systemModel.gpuSource === "nvidia" ? "NVIDIA compute" : "Integrated graphics") : "GPU"
                                    color: Theme.Tokens.textSecondary
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall; Layout.fillWidth: true
                                }
                                Text {
                                    text: root.systemTelemetryReadable && systemModel.gpuAvailable ? systemModel.gpuUsage + "%" : "—"
                                    color: Theme.Tokens.textPrimary
                                    font.pixelSize: Theme.Tokens.typographyBodyMedium; font.bold: true
                                }
                            }
                            Components.Slider {
                                Layout.fillWidth: true
                                readOnly: true
                                accessibleName: "GPU usage"
                                value: (root.systemTelemetryReadable && systemModel.gpuAvailable ? systemModel.gpuUsage : 0) / 100
                                fillColor: Theme.Tokens.tonalSecondary
                            }
                            Text {
                                text: root.systemTelemetryReadable && systemModel.gpuAvailable && systemModel.gpuMemTotal > 0
                                    ? Math.round(systemModel.gpuMemUsed / 1024) + "/" + Math.round(systemModel.gpuMemTotal / 1024) + " GB" : ""
                                color: Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }
                    }

                    // RAM tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(64)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: Theme.Tokens.spacingSm; spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "󰍛"; font.family: Theme.Tokens.iconFont
                                    color: (systemModel && systemModel.memPercent > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.tonalTertiary
                                    font.pixelSize: Theme.Tokens.iconSm
                                }
                                Text {
                                    text: "RAM"; color: Theme.Tokens.textSecondary
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall; Layout.fillWidth: true
                                }
                                Text {
                                    text: root.systemTelemetryReadable ? systemModel.memPercent + "%" : "--"
                                    color: (systemModel && systemModel.memPercent > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.textPrimary
                                    font.pixelSize: Theme.Tokens.typographyBodyMedium; font.bold: true
                                }
                            }
                            Components.Slider {
                                Layout.fillWidth: true
                                readOnly: true
                                accessibleName: "Memory usage"
                                value: (root.systemTelemetryReadable ? systemModel.memPercent : 0) / 100
                                fillColor: (systemModel && systemModel.memPercent > 80) ? Theme.Tokens.stateDanger : Theme.Tokens.tonalTertiary
                            }
                            Text {
                                text: root.systemTelemetryReadable
                                    ? Math.round(systemModel.memUsed / 1024 / 1024) + "/" + Math.round(systemModel.memTotal / 1024 / 1024) + " GB" : ""
                                color: Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }
                    }

                    // Battery
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(40)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: Theme.Tokens.spacingMd; anchors.rightMargin: Theme.Tokens.spacingMd
                            Text {
                                text: root.batteryGlyph; font.family: Theme.Tokens.iconFont
                                color: root.batteryReady ? (root.batteryCharging
                                    ? Theme.Tokens.stateSuccess
                                    : battery.critical ? Theme.Tokens.stateDanger
                                    : Theme.Tokens.stateSuccess) : Theme.Tokens.textMuted
                                font.pixelSize: Theme.Tokens.iconMd
                            }
                            Text {
                                visible: root.batteryCharging
                                text: "\uF0E7"
                                color: Theme.Tokens.stateSuccess
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                            }
                            Text {
                                text: "Battery"; color: Theme.Tokens.textPrimary
                                font.pixelSize: Theme.Tokens.typographyBodyMedium; Layout.fillWidth: true
                            }
                            Text {
                                text: root.batteryReady ? root.batteryPercent + "%" : "—"
                                color: Theme.Tokens.textSecondary; font.pixelSize: Theme.Tokens.typographyBodySmall
                            }
                        }
                    }

                    // Network
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(40)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: Theme.Tokens.spacingMd; anchors.rightMargin: Theme.Tokens.spacingMd
                            Text {
                                text: "󰖩"; font.family: Theme.Tokens.iconFont
                                color: network.connectivity === "full" ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                                font.pixelSize: Theme.Tokens.iconMd
                            }
                            Text {
                                text: "Network"; color: Theme.Tokens.textPrimary
                                font.pixelSize: Theme.Tokens.typographyBodyMedium; Layout.fillWidth: true
                            }
                            Text {
                                text: network.connectedSsid || network.connectivity || "—"
                                color: Theme.Tokens.textSecondary
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Audio
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.Tokens.scaled(40)
                        radius: Theme.Tokens.radiusMd
                        color: Theme.Tokens.surfaceSurfaceContainer
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: Theme.Tokens.spacingMd; anchors.rightMargin: Theme.Tokens.spacingMd
                            Text {
                                text: audio.outputMuted ? "󰖁" : "󰕾"; font.family: Theme.Tokens.iconFont
                                color: audio.outputMuted ? Theme.Tokens.stateWarning : Theme.Tokens.stateSuccess
                                font.pixelSize: Theme.Tokens.iconMd
                            }
                            Text {
                                text: "Volume"; color: Theme.Tokens.textPrimary
                                font.pixelSize: Theme.Tokens.typographyBodyMedium; Layout.fillWidth: true
                            }
                            Text {
                                text: audio.outputMuted ? "Muted" : audio.outputVolumePercent + "%"
                                color: Theme.Tokens.textSecondary; font.pixelSize: Theme.Tokens.typographyBodySmall
                            }
                        }
                    }

                    Components.Divider { Layout.fillWidth: true; Layout.topMargin: Theme.Tokens.spacingSm }

                    Text {
                        text: "Quick Actions"; color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyTitleMedium; font.bold: true
                    }

                    Flow {
                        Layout.fillWidth: true; spacing: Theme.Tokens.spacingSm

                        Components.TextButton {
                            text: "Lock"
                            onClicked: {
                                if (root.noxd && root.noxd.connected) root.noxd.runAction({ lock: {} })
                                lifecycle.requestClose("lock")
                            }
                        }
                        Components.TextButton {
                            text: "Suspend"
                            onClicked: {
                                if (root.noxd && root.noxd.connected) root.noxd.runAction({ suspend: {} })
                                lifecycle.requestClose("suspend")
                            }
                        }
                        Components.TextButton {
                            text: "Screenshot"
                            onClicked: lifecycle.requestClose("screenshot")
                        }
                        Components.TextButton {
                            text: "Reload shell"
                            onClicked: {
                                // The unit has no ExecReload (probed), so
                                // "reload" failed silently. Restart is the
                                // only command that actually reapplies config.
                                root.dashProcess.run(["systemctl", "--user", "restart", "noxflow-shell.service"])
                                lifecycle.requestClose("reloadShell")
                            }
                        }
                        Components.TextButton {
                            text: "Refresh"
                            onClicked: {
                                if (root.noxd && root.noxd.connected) root.noxd.runAction({ refresh_providers: {} })
                            }
                        }
                        Components.TextButton {
                            text: "Settings"
                            onClicked: {
                                // Open NoxFlow's own settings panel.
                                // gnome-control-center is not installed here.
                                lifecycle.requestClose("systemSettings")
                                if (shellRoot && typeof shellRoot.openSettings === "function")
                                    shellRoot.openSettings();
                            }
                        }
                    }
                }
            }

            // ── W2.6 Live Dev Resource Drawer ──
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: devDrawer.implicitHeight + Theme.Tokens.spacingLg * 2
                radius: Theme.Tokens.radiusLg
                color: Theme.Tokens.surfaceSurfaceContainer
                border.color: Theme.Tokens.outlineSubtle
                border.width: 1

                ColumnLayout {
                    id: devDrawer
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.Tokens.spacingLg
                    spacing: Theme.Tokens.spacingSm

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingSm

                        Text {
                            text: "\uF0E4"
                            color: Theme.Tokens.tonalPrimary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.iconMd
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Live Dev Resources"
                            color: Theme.Tokens.textPrimary
                            font.pixelSize: Theme.Tokens.typographyTitleMedium
                            font.bold: true
                        }
                        Text {
                            visible: root.devStatus !== ""
                            text: root.devStatus
                            color: Theme.Tokens.stateWarning
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            elide: Text.ElideRight
                            Layout.maximumWidth: Theme.Tokens.scaled(220)
                        }
                        Components.IconButton {
                            iconText: "\uF021"
                            accessibleName: "Refresh dev resources"
                            enabled: !root.portsProbe.busy && !root.processProbe.busy
                                && !root.dockerProbe.busy
                            onClicked: root.probeDev()
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingMd

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: "CPU"
                                    color: Theme.Tokens.textSecondary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                                Text {
                                    text: root.systemTelemetryReadable
                                        ? Math.round(systemModel.cpuUsage) + "%" : "--"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    font.bold: true
                                }
                            }
                            Sparkline {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(26)
                                values: root.cpuHistory
                                lineColor: Theme.Tokens.tonalPrimary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: "RAM"
                                    color: Theme.Tokens.textSecondary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                                Text {
                                    text: root.systemTelemetryReadable
                                        ? Math.round(systemModel.memPercent) + "%" : "--"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    font.bold: true
                                }
                            }
                            Sparkline {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(26)
                                values: root.ramHistory
                                lineColor: Theme.Tokens.tonalTertiary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: "VRAM"
                                    color: Theme.Tokens.textSecondary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                                Text {
                                    text: root.systemTelemetryReadable && systemModel.gpuAvailable
                                        && systemModel.gpuMemTotal > 0
                                        ? Math.round((systemModel.gpuMemUsed / systemModel.gpuMemTotal) * 100) + "%"
                                        : "--"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    font.bold: true
                                }
                            }
                            Sparkline {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(26)
                                values: root.vramHistory
                                lineColor: Theme.Tokens.tonalSecondary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: "Wi-Fi"
                                    color: Theme.Tokens.textSecondary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                }
                                Text {
                                    text: root.network && root.network.signalStrength !== null
                                        && root.network.signalStrength !== undefined
                                        ? Math.round(root.network.signalStrength) + "%" : "--"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    font.bold: true
                                }
                            }
                            Sparkline {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Theme.Tokens.scaled(26)
                                values: root.wifiHistory
                                lineColor: Theme.Tokens.stateSuccess
                            }
                        }
                    }

                    Text {
                        text: "Top memory hogs"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }

                    Text {
                        visible: root.topProcesses.length === 0
                        text: "No process data yet."
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        Layout.fillWidth: true
                    }

                    Repeater {
                        model: root.topProcesses
                        delegate: RowLayout {
                            id: processRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Text {
                                Layout.preferredWidth: Theme.Tokens.scaled(110)
                                text: processRow.modelData.name
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: processRow.modelData.args
                                color: Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                            }
                            Text {
                                text: processRow.modelData.rssMb + " MB"
                                color: Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                            Components.TextButton {
                                text: "Kill"
                                accessibleName: "Kill process " + processRow.modelData.pid
                                enabled: processRow.modelData.pid > 1 && !root.killProcCmd.busy
                                onClicked: root.killPid(processRow.modelData.pid)
                            }
                        }
                    }

                    Text {
                        text: "Active dev ports (PORTS.md)"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }

                    Text {
                        visible: root.devPorts.length === 0
                        text: "No PORTS.md services are listening."
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        Layout.fillWidth: true
                    }

                    Repeater {
                        model: root.devPorts
                        delegate: RowLayout {
                            id: portRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Text {
                                text: "\uF0AC"
                                color: Theme.Tokens.stateSuccess
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.iconXs
                            }
                            Text {
                                Layout.fillWidth: true
                                text: portRow.modelData.service + " · 127.0.0.1:"
                                    + portRow.modelData.port
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                            Components.TextButton {
                                text: "Open"
                                accessibleName: "Open " + portRow.modelData.service
                                    + " on port " + portRow.modelData.port
                                onClicked: root.openPort(portRow.modelData.port)
                            }
                            Components.TextButton {
                                visible: portRow.modelData.pid > 1
                                text: "Stop"
                                accessibleName: "Stop " + portRow.modelData.service
                                    + " on port " + portRow.modelData.port
                                enabled: portRow.modelData.pid > 1 && !root.killProcCmd.busy
                                onClicked: root.killPid(portRow.modelData.pid)
                            }
                        }
                    }

                    Text {
                        text: "Docker containers"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }

                    Text {
                        visible: root.dockerContainers.length === 0
                        text: "No running Docker containers."
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        Layout.fillWidth: true
                    }

                    Repeater {
                        model: root.dockerContainers
                        delegate: RowLayout {
                            id: containerRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Text {
                                text: "󰡨"
                                color: Theme.Tokens.stateInfo
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.iconXs
                            }
                            Text {
                                Layout.fillWidth: true
                                text: containerRow.modelData.name + " · "
                                    + containerRow.modelData.status
                                    + (containerRow.modelData.ports !== ""
                                        ? " · " + containerRow.modelData.ports : "")
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                elide: Text.ElideRight
                            }
                            Components.TextButton {
                                text: "Open"
                                accessibleName: "Open container " + containerRow.modelData.name
                                enabled: containerRow.modelData.port > 0
                                onClicked: root.openPort(containerRow.modelData.port)
                            }
                            Components.TextButton {
                                text: "Stop"
                                accessibleName: "Stop container " + containerRow.modelData.name
                                enabled: !root.dockerStopCmd.busy
                                onClicked: root.stopContainer(containerRow.modelData.name)
                            }
                        }
                    }
                }
            }
        }
        }
    }

    // ── Public API ──
    function toggle() { lifecycle.toggle() }
    function open() { lifecycle.open() }
    function close() { lifecycle.requestClose("close") }

}
