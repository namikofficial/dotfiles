import QtQml
import Quickshell
import Quickshell.Io
import "../bar/AiBridgeStatus.js" as AiBridgeStatus

// AiBridgeModel — single shared reader for the nox-browser-bridge control
// socket. Replaces the per-monitor 3s `node ctl.js status --json` spawns with
// one local Unix-socket client that polls adaptively every 15–30 seconds and
// pauses completely when `active` is false.
//
// All requests (status polls and user actions) share one FIFO queue and one
// in-flight socket request. Repeated clicks therefore never overwrite an
// earlier callback, and an action clicked while the daemon is offline waits
// for the reconnect attempt until the action timeout returns a clear error.
QtObject {
    id: root

    // ── Public state ──
    property bool active: true
    property bool probed: false
    property bool fastPoll: false
    property bool actionBusy: false
    property bool restarting: false
    property bool restartProbePending: false
    property int lastRestartExitCode: -1
    property string restartDetail: ""
    property string restartStderr: ""
    property var restartCallbacks: []
    property var requestQueue: []
    property var inFlightRequest: null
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
    property int reconnectRetries: 0

    function hasPendingAction() {
        if (root.inFlightRequest !== null && root.inFlightRequest.kind === "action") return true;
        var queue = root.requestQueue || [];
        for (var i = 0; i < queue.length; i++)
            if (queue[i] && queue[i].kind === "action") return true;
        return false;
    }

    function hasQueuedStatus() {
        if (root.inFlightRequest !== null && root.inFlightRequest.kind === "status") return true;
        var queue = root.requestQueue || [];
        for (var i = 0; i < queue.length; i++)
            if (queue[i] && queue[i].kind === "status") return true;
        return false;
    }

    function queuePush(entry) {
        var next = (root.requestQueue || []).slice();
        next.push(entry);
        root.requestQueue = next;
    }

    function syncActionBusy() {
        var busy = (root.inFlightRequest !== null && root.inFlightRequest.kind === "action")
            || root.hasPendingAction();
        root.actionBusy = busy;
        if (!busy) root.actionTimeoutTimer.stop();
    }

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
        root.reconnectTimer.stop();
        root.restartTimer.stop();
        root.restartWatchdog.stop();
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
        if (root.hasQueuedStatus()) return;
        if (!root.socket.connected) {
            root.connectSocket();
            return;
        }
        root.queuePush({ kind: "status", command: "status", id: undefined, callback: null });
        root.drainQueue();
    }

    function refresh() {
        if (!root.active) return;
        root.pollIntervalMs = root.minPollMs;
        if (root.socket.connected) root.pollNow();
        else root.connectSocket();
    }

    function failCurrentRequest(message) {
        var req = root.inFlightRequest;
        root.inFlightRequest = null;
        root.requestInFlight = false;
        root.timeoutTimer.stop();
        if (req && req.kind === "action" && typeof req.callback === "function")
            req.callback(false, null, String(message || "bridge request failed"));
        root.syncActionBusy();
    }

    function failPending(message) {
        var error = String(message || "bridge action failed");
        var active = root.inFlightRequest;
        root.inFlightRequest = null;
        root.requestInFlight = false;
        root.timeoutTimer.stop();
        if (active && active.kind === "action" && typeof active.callback === "function")
            active.callback(false, null, error);
        var queue = root.requestQueue || [];
        root.requestQueue = [];
        for (var i = 0; i < queue.length; i++) {
            var item = queue[i];
            if (item && item.kind === "action" && typeof item.callback === "function")
                item.callback(false, null, error);
        }
        root.actionTimeoutTimer.stop();
        root.reconnectTimer.stop();
        root.reconnectRetries = 0;
        root.actionBusy = false;
    }

    function enqueueAction(command, id, callback) {
        var name = String(command || "").trim();
        if (name === "" || !root.active) {
            if (typeof callback === "function")
                callback(false, null, root.active ? "invalid bridge command" : "bridge unavailable");
            return false;
        }
        var entry = {
            kind: "action",
            command: name,
            id: id === undefined || id === null || String(id) === "" ? undefined : String(id),
            callback: typeof callback === "function" ? callback : null
        };
        root.queuePush(entry);
        root.actionTimeoutTimer.restart();
        root.syncActionBusy();
        if (root.socket.connected) {
            root.drainQueue();
        } else {
            root.reconnectRetries = 0;
            root.connectSocket();
        }
        return true;
    }

    function sendCommand(command, id, callback) {
        return root.enqueueAction(command, id, callback);
    }

    function runAction(command, id, callback) {
        return root.sendCommand(command, id, callback);
    }

    function drainQueue() {
        if (!root.active) return;
        if (root.inFlightRequest !== null) return;
        var queue = root.requestQueue || [];
        if (queue.length === 0) {
            root.syncActionBusy();
            return;
        }
        if (!root.socket.connected) {
            root.connectSocket();
            return;
        }
        var next = queue[0];
        root.requestQueue = queue.slice(1);
        root.inFlightRequest = next;
        root.requestInFlight = true;
        if (next.kind === "action") {
            root.timeoutTimer.stop();
            root.actionTimeoutTimer.restart();
        } else {
            root.timeoutTimer.restart();
        }
        var payload = { command: next.command };
        if (next.id !== undefined && next.id !== null && String(next.id) !== "")
            payload.id = String(next.id);
        try {
            root.socket.write(JSON.stringify(payload) + "\n");
            root.socket.flush();
        } catch (error) {
            var message = "bridge write failed: " + String(error);
            root.inFlightRequest = null;
            root.requestInFlight = false;
            root.timeoutTimer.stop();
            if (next.kind === "action") {
                if (typeof next.callback === "function") next.callback(false, null, message);
                root.syncActionBusy();
                root.drainQueue();
            } else {
                root.markOffline(message);
                root.scheduleNext();
            }
            return;
        }
        root.syncActionBusy();
    }

    function finishActionRequest(request, message) {
        root.inFlightRequest = null;
        root.requestInFlight = false;
        root.timeoutTimer.stop();
        var ok = !!(message && message.ok === true);
        var result = message ? message.result : null;
        var error = ok ? "" : String((message && message.error) || "bridge action failed");
        if (typeof request.callback === "function") request.callback(ok, result, error);
        if (ok && result && typeof result === "object" && result.status)
            root.applyResult(result.status);
        root.syncActionBusy();
        root.scheduleNext();
        if (root.actionBusy) root.actionTimeoutTimer.restart();
        root.drainQueue();
        if (root.active && !root.actionBusy)
            Qt.callLater(function() { if (root.active) root.pollNow(); });
    }

    function restartBridge(callback) {
        if (root.restarting) return false;
        root.restarting = true;
        root.restartProbePending = false;
        root.lastRestartExitCode = -1;
        root.restartDetail = "";
        root.restartStderr = "";
        root.restartCallbacks = typeof callback === "function" ? [callback] : [];
        root.failPending("bridge restarting");
        if (root.socket.connected) root.socket.connected = false;
        root.markOffline("Restarting nox-browser-bridge");
        root.pollTimer.stop();
        root.reconnectTimer.stop();
        root.restartWatchdog.restart();
        root.restartProcess.running = true;
        return true;
    }

    function notifyRestart(success, detail) {
        var callbacks = root.restartCallbacks || [];
        root.restartCallbacks = [];
        for (var i = 0; i < callbacks.length; i++) {
            if (typeof callbacks[i] === "function")
                callbacks[i](success, root.lastRestartExitCode, detail);
        }
    }

    function finishRestartProbe(success) {
        if (!root.restartProbePending) return;
        root.restartProbePending = false;
        root.restarting = false;
        root.restartWatchdog.stop();
        var code = root.lastRestartExitCode;
        var detail;
        if (success) {
            detail = "Bridge restarted (systemctl exit " + code + ") — status online";
            root.restartDetail = detail;
            root.lastError = "";
        } else {
            detail = "systemctl exit " + code + " but bridge status probe failed"
                + (root.lastError !== "" ? ": " + root.lastError : "");
            root.restartDetail = detail;
            root.lastError = detail;
        }
        root.notifyRestart(success, detail);
    }

    function handleRestartExited(exitCode) {
        root.restartWatchdog.stop();
        root.lastRestartExitCode = exitCode;
        var stderrText = String(root.restartStderr || "").trim();
        root.restartStderr = "";
        if (exitCode !== 0) {
            var detail = "systemctl restart failed (exit " + exitCode + ")"
                + (stderrText !== "" ? ": " + stderrText : "");
            root.restartDetail = detail;
            root.lastError = detail;
            root.restarting = false;
            root.restartProbePending = false;
            root.notifyRestart(false, detail);
            root.restartTimer.interval = 400;
            root.restartTimer.restart();
            return;
        }
        root.restartDetail = "systemctl restart exited 0 — re-probing status";
        root.restartProbePending = true;
        root.restartTimer.interval = 700;
        root.restartTimer.restart();
    }

    function handleRestartWatchdog() {
        if (!root.restarting) return;
        if (root.restartProcess.running) root.restartProcess.running = false;
        var detail = "Bridge restart timed out after 20s";
        root.lastRestartExitCode = -1;
        root.restartDetail = detail;
        root.lastError = detail;
        root.restarting = false;
        root.restartProbePending = false;
        root.notifyRestart(false, detail);
        if (root.active) {
            root.markOffline(detail);
            root.scheduleNext();
        }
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
        if (root.active && !root.restarting) root.pollTimer.restart();
    }

    function markOffline(message, keepPending) {
        if (message !== undefined && String(message) !== "") root.lastError = String(message);
        root.probed = true;
        if (keepPending !== true) root.failPending(root.lastError || "bridge offline");
        root.status = null;
        root.detail = null;
        root.statusAvailable = false;
        root.chromeConnected = false;
        root.activeAgents = 0;
        root.awaitingHuman = 0;
        root.desktopLocked = false;
        root.unchangedPolls = Math.min(root.unchangedPolls + 1, 10);
        root.pollIntervalMs = root.maxPollMs;
        if (root.restartProbePending) root.finishRestartProbe(false);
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
        root.reconnectRetries = 0;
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
        if (root.restartProbePending) root.finishRestartProbe(true);
    }

    function handleLine(line) {
        var text = String(line || "").trim();
        if (text === "") return;
        var message;
        try { message = JSON.parse(text); } catch (error) {
            root.failCurrentRequest("malformed bridge response");
            root.markOffline("malformed bridge response");
            root.scheduleNext();
            return;
        }
        if (message && message.type === "event" && message.event && message.event.status) {
            root.applyResult(message.event.status);
            root.scheduleNext();
            return;
        }
        var request = root.inFlightRequest;
        if (message && typeof message.command === "string" && message.command !== "status") {
            if (request && request.kind === "action") {
                root.finishActionRequest(request, message);
            } else {
                if (message.ok === true && message.result
                        && typeof message.result === "object" && message.result.status)
                    root.applyResult(message.result.status);
                root.scheduleNext();
            }
            return;
        }
        if (request && request.kind === "status") {
            root.inFlightRequest = null;
            root.requestInFlight = false;
            root.timeoutTimer.stop();
        }
        root.syncActionBusy();
        if (!message || message.ok !== true) {
            root.markOffline(message && typeof message.error === "string"
                ? message.error : "bridge request failed");
            root.scheduleNext();
            return;
        }
        root.applyResult(message.result);
        root.scheduleNext();
        if (!root.restarting) Qt.callLater(function() { if (root.active) root.drainQueue(); });
    }

    function handleConnectedChanged() {
        if (root.socket.connected) {
            root.lastError = "";
            root.reconnectRetries = 0;
            root.reconnectTimer.stop();
            if (root.active) {
                root.drainQueue();
                root.pollNow();
            }
            return;
        }
        if (!root.active) return;
        root.failCurrentRequest(root.lastError || "bridge disconnected");
        var pending = root.hasPendingAction();
        root.markOffline(root.lastError || "bridge disconnected", pending);
        if (root.restarting) return;
        if (pending) {
            root.reconnectRetries += 1;
            root.reconnectTimer.restart();
        } else {
            root.scheduleNext();
        }
    }

    function handleSocketError(message) {
        var error = String(message || "bridge control socket error");
        root.lastError = error;
        if (!root.active) return;
        root.failCurrentRequest(error);
        // Try the next candidate path once; retry from the first path after
        // the adaptive interval when the daemon is offline.
        if (root.pathIndex + 1 < root.candidatePaths.length) {
            root.pathIndex += 1;
            root.socketPath = root.candidatePaths[root.pathIndex];
        } else {
            root.pathIndex = 0;
            root.socketPath = root.candidatePaths.length > 0 ? root.candidatePaths[0] : "";
        }
        var pending = root.hasPendingAction();
        root.markOffline(error, pending);
        Qt.callLater(function() {
            if (!root.active) return;
            if (root.socket.connected) root.socket.connected = false;
            if (root.restarting) return;
            if (root.hasPendingAction()) {
                root.reconnectRetries += 1;
                root.reconnectTimer.restart();
            } else {
                root.scheduleNext();
            }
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

    property Process restartProcess: Process {
        id: restartProcess
        command: ["systemctl", "--user", "restart", "nox-browser-bridge.service"]
        stderr: SplitParser {
            splitMarker: ""
            onRead: function(data) {
                root.restartStderr += String(data === undefined || data === null ? "" : data);
            }
        }
        onExited: function(exitCode) { root.handleRestartExited(exitCode); }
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
            root.failCurrentRequest("bridge status timed out");
            root.markOffline("bridge status timed out");
            root.scheduleNext();
        }
    }

    property Timer actionTimeoutTimer: Timer {
        id: actionTimeoutTimer
        interval: 12000
        repeat: false
        running: false
        onTriggered: {
            var reason = root.lastError !== ""
                ? "bridge action timed out: " + root.lastError
                : "bridge action timed out";
            root.failPending(reason);
            if (root.socket.connected && !root.restarting) root.pollNow();
        }
    }

    property Timer reconnectTimer: Timer {
        id: reconnectTimer
        interval: 400
        repeat: false
        running: false
        onTriggered: {
            if (!root.active || root.socket.connected) return;
            root.connectSocket();
        }
    }

    property Timer restartTimer: Timer {
        id: restartTimer
        interval: 700
        repeat: false
        running: false
        onTriggered: {
            root.pathIndex = 0;
            root.socketPath = root.candidatePaths.length > 0 ? root.candidatePaths[0] : "";
            root.pollIntervalMs = root.minPollMs;
            root.reconnectRetries = 0;
            if (root.socket.connected) root.pollNow();
            else root.connectSocket();
            if (!root.restartProbePending) root.scheduleNext();
        }
    }

    property Timer restartWatchdog: Timer {
        id: restartWatchdog
        interval: 20000
        repeat: false
        running: false
        onTriggered: root.handleRestartWatchdog()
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
