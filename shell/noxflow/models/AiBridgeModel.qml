import QtQml
import Quickshell
import Quickshell.Io
import "../bar/AiBridgeStatus.js" as AiBridgeStatus

// AiBridgeModel — single shared reader for the nox-browser-bridge control
// socket. Replaces the per-monitor 3s `node ctl.js status --json` spawns with
// one local Unix-socket client that polls adaptively every 15–30 seconds and
// pauses completely when `active` is false.
QtObject {
    id: root

    // ── Public state ──
    property bool active: true
    property bool probed: false
    property bool fastPoll: false
    property bool actionBusy: false
    property bool restarting: false
    property var pendingActions: ({})
    property var status: null
    property var detail: null
    property bool statusAvailable: false
    property bool chromeConnected: false
    property int activeAgents: 0
    property int awaitingHuman: 0
    property bool desktopLocked: false
    property string lastError: ""
    property string socketPath: ""
    readonly property int fastPollMs: 1000
    readonly property string state: AiBridgeStatus.stateOf(root.status)
    readonly property string label: AiBridgeStatus.labelFor(root.status)
    readonly property int minPollMs: 15000
    readonly property int maxPollMs: 30000
    property int pollIntervalMs: minPollMs

    // Candidate control sockets: the daemon defaults to the sibling of its
    // configured socketPath (`$XDG_RUNTIME_DIR/nox-browser-bridge-control.sock`)
    // and older installs place it under the nox-browser-bridge subdirectory.
    readonly property var candidatePaths: {
        var runtime = Quickshell.env("XDG_RUNTIME_DIR") || "";
        var home = Quickshell.env("HOME") || "";
        var paths = [];
        if (runtime !== "") {
            paths.push(runtime + "/nox-browser-bridge-control.sock");
            paths.push(runtime + "/nox-browser-bridge/nox-browser-bridge-control.sock");
        }
        if (home !== "") paths.push(home + "/.cache/nox-browser-bridge/nox-browser-bridge-control.sock");
        return paths;
    }
    property int pathIndex: 0
    property bool requestInFlight: false
    property int unchangedPolls: 0
    property string lastSignature: ""

    function wake() {
        if (!root.active) return;
        if (root.socketPath === "" && root.candidatePaths.length > 0)
            root.socketPath = root.candidatePaths[root.pathIndex];
        root.pollNow();
    }

    function pause() {
        root.pollTimer.stop();
        root.timeoutTimer.stop();
        root.actionTimeoutTimer.stop();
        root.requestInFlight = false;
        root.failPending("bridge inactive");
        if (root.socket.connected) {
            Qt.callLater(function() {
                if (!root.active && root.socket.connected) root.socket.connected = false;
            });
        }
    }

    function pollNow() {
        if (!root.active) return;
        if (!root.socket.connected) {
            root.connectSocket();
            return;
        }
        if (root.requestInFlight) return;
        root.requestInFlight = true;
        root.socket.write("{\"command\":\"status\"}\n");
        root.socket.flush();
        root.timeoutTimer.restart();
    }

    function refresh() {
        root.pollIntervalMs = root.minPollMs;
        root.socket.connected ? root.pollNow() : root.connectSocket();
    }

    function failPending(message) {
        var pending = root.pendingActions;
        root.pendingActions = ({});
        root.actionBusy = false;
        root.actionTimeoutTimer.stop();
        var error = String(message || "bridge action failed");
        for (var key in pending) {
            var callback = pending[key];
            if (typeof callback === "function") callback(false, null, error);
        }
    }

    function sendCommand(command, id, callback) {
        var name = String(command || "").trim();
        if (name === "" || !root.active) {
            if (typeof callback === "function") callback(false, null, "bridge unavailable");
            return false;
        }
        if (!root.socket.connected) {
            root.connectSocket();
            if (typeof callback === "function") callback(false, null, root.lastError || "bridge offline");
            return false;
        }
        var payload = { command: name };
        if (id !== undefined && id !== null && String(id) !== "") payload.id = String(id);
        var pending = {};
        for (var k in root.pendingActions) pending[k] = root.pendingActions[k];
        pending[name] = typeof callback === "function" ? callback : null;
        root.pendingActions = pending;
        root.actionBusy = true;
        root.actionTimeoutTimer.restart();
        root.socket.write(JSON.stringify(payload) + "\n");
        root.socket.flush();
        return true;
    }

    function runAction(command, id, callback) {
        return root.sendCommand(command, id, callback);
    }

    function resolveAction(message) {
        var name = typeof message.command === "string" ? message.command : "";
        var pending = root.pendingActions;
        var callback = pending[name];
        if (callback === undefined) return false;
        var next = {};
        for (var k in pending) if (k !== name) next[k] = pending[k];
        root.pendingActions = next;
        root.actionBusy = false;
        for (var remaining in next) { root.actionBusy = true; break; }
        if (!root.actionBusy) root.actionTimeoutTimer.stop();
        if (typeof callback === "function") {
            callback(message.ok === true, message.result,
                message.ok === true ? "" : String(message.error || "bridge action failed"));
        }
        return true;
    }

    function restartBridge() {
        if (root.restarting) return false;
        root.restarting = true;
        root.failPending("bridge restarting");
        if (root.socket.connected) root.socket.connected = false;
        root.markOffline("Restarting nox-browser-bridge");
        Quickshell.execDetached(["systemctl", "--user", "restart", "nox-browser-bridge.service"]);
        root.restartTimer.restart();
        return true;
    }

    function connectSocket() {
        if (!root.active || root.socket.connected) return;
        if (root.socketPath === "" && root.candidatePaths.length > 0)
            root.socketPath = root.candidatePaths[root.pathIndex];
        if (root.socketPath === "") return;
        root.socket.path = root.socketPath;
        root.socket.connected = true;
    }

    function scheduleNext() {
        root.pollTimer.stop();
        root.pollTimer.interval = root.fastPoll ? root.fastPollMs : root.pollIntervalMs;
        if (root.active) root.pollTimer.restart();
    }

    function markOffline(message) {
        if (message !== undefined && String(message) !== "") root.lastError = String(message);
        root.probed = true;
        root.failPending(root.lastError || "bridge offline");
        root.status = null;
        root.detail = null;
        root.statusAvailable = false;
        root.chromeConnected = false;
        root.activeAgents = 0;
        root.awaitingHuman = 0;
        root.desktopLocked = false;
        root.unchangedPolls = Math.min(root.unchangedPolls + 1, 10);
        root.pollIntervalMs = root.maxPollMs;
    }

    function applyResult(result) {
        if (!result || typeof result !== "object") {
            root.markOffline("empty bridge status");
            return;
        }
        var payload = JSON.stringify({ status: result });
        var parsedDetail = AiBridgeStatus.parseDetail(payload);
        var parsedStatus = AiBridgeStatus.parseStatus(payload);
        if (!parsedDetail && !parsedStatus) {
            root.markOffline("malformed bridge status");
            return;
        }
        root.detail = parsedDetail;
        root.status = parsedStatus;
        root.probed = true;
        root.statusAvailable = true;
        root.lastError = "";
        root.chromeConnected = !!(parsedDetail && parsedDetail.chromeConnected);
        root.activeAgents = parsedStatus ? parsedStatus.active : 0;
        root.awaitingHuman = parsedStatus ? parsedStatus.awaiting : 0;
        root.desktopLocked = parsedStatus ? parsedStatus.locked : false;

        var signature = JSON.stringify({
            chrome: root.chromeConnected,
            active: root.activeAgents,
            awaiting: root.awaitingHuman,
            locked: root.desktopLocked,
            detail: parsedDetail
        });
        if (signature === root.lastSignature) root.unchangedPolls = Math.min(root.unchangedPolls + 1, 10);
        else {
            root.lastSignature = signature;
            root.unchangedPolls = 0;
        }
        var busy = root.chromeConnected || root.activeAgents > 0
            || root.awaitingHuman > 0 || root.desktopLocked;
        root.pollIntervalMs = busy || root.unchangedPolls < 2 ? root.minPollMs : root.maxPollMs;
    }

    function handleLine(line) {
        var text = String(line || "").trim();
        if (text === "") return;
        var message;
        try { message = JSON.parse(text); } catch (error) {
            root.markOffline("malformed bridge response");
            root.scheduleNext();
            return;
        }
        if (message && message.type === "event" && message.event && message.event.status) {
            root.requestInFlight = false;
            root.timeoutTimer.stop();
            root.applyResult(message.event.status);
            root.scheduleNext();
            return;
        }
        if (message && typeof message.command === "string" && message.command !== "status") {
            root.resolveAction(message);
            if (message.result && typeof message.result === "object" && message.result.status)
                root.applyResult(message.result.status);
            root.scheduleNext();
            Qt.callLater(function() { if (root.active) root.pollNow(); });
            return;
        }
        root.requestInFlight = false;
        root.timeoutTimer.stop();
        if (!message || message.ok !== true) {
            root.markOffline(message && typeof message.error === "string" ? message.error : "bridge request failed");
            root.scheduleNext();
            return;
        }
        root.applyResult(message.result);
        root.scheduleNext();
    }

    function handleConnectedChanged() {
        if (root.socket.connected) {
            root.lastError = "";
            if (root.active) {
                root.pollNow();
            }
        } else {
            root.requestInFlight = false;
            root.timeoutTimer.stop();
            if (root.active) {
                root.markOffline();
                root.scheduleNext();
            }
        }
    }

    function handleSocketError(message) {
        root.lastError = String(message || "bridge control socket error");
        if (!root.active) return;
        root.requestInFlight = false;
        root.timeoutTimer.stop();
        // Try the next candidate path once; retry from the first path after
        // the adaptive interval when the daemon is offline.
        if (root.pathIndex + 1 < root.candidatePaths.length) {
            root.pathIndex += 1;
            root.socketPath = root.candidatePaths[root.pathIndex];
        } else {
            root.pathIndex = 0;
            root.socketPath = root.candidatePaths.length > 0 ? root.candidatePaths[0] : "";
        }
        root.markOffline();
        Qt.callLater(function() {
            if (!root.active) return;
            if (root.socket.connected) root.socket.connected = false;
            root.scheduleNext();
        });
    }

    property Socket socket: Socket {
        id: socket
        path: root.socketPath
        connected: false
        parser: SplitParser {
            splitMarker: "\n"
            onRead: message => root.handleLine(message)
        }
        onConnectedChanged: root.handleConnectedChanged()
        onError: error => root.handleSocketError(String(error))
    }

    property Timer pollTimer: Timer {
        id: pollTimer
        interval: root.minPollMs
        repeat: false
        running: false
        onTriggered: root.pollNow()
    }

    property Timer timeoutTimer: Timer {
        id: timeoutTimer
        interval: 5000
        repeat: false
        running: false
        onTriggered: {
            root.requestInFlight = false;
            root.markOffline("bridge status timed out");
            root.scheduleNext();
        }
    }

    property Timer actionTimeoutTimer: Timer {
        id: actionTimeoutTimer
        interval: 12000
        repeat: false
        running: false
        onTriggered: root.failPending("bridge action timed out")
    }

    property Timer restartTimer: Timer {
        id: restartTimer
        interval: 1800
        repeat: false
        running: false
        onTriggered: {
            root.restarting = false;
            root.pathIndex = 0;
            root.socketPath = root.candidatePaths.length > 0 ? root.candidatePaths[0] : "";
            root.pollIntervalMs = root.minPollMs;
            root.connectSocket();
            root.pollNow();
            root.scheduleNext();
        }
    }

    onFastPollChanged: if (root.active && root.socket.connected) root.scheduleNext()

    onActiveChanged: {
        if (root.active) root.wake();
        else root.pause();
    }

    Component.onCompleted: {
        if (root.active) Qt.callLater(root.wake);
    }
}
