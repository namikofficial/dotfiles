import QtQml
import Quickshell
import Quickshell.Io
import "Protocol.js" as Protocol
import "Fallbacks.js" as Fallbacks
import "SnapshotMerge.js" as Merge

QtObject {
    id: root

    // ── Public read-only state ──
    readonly property int protocolVersion: negotiatedVersion
    readonly property bool connected: socket.connected && phase === "subscribed"
    readonly property bool connecting: socket.connected && phase !== "subscribed"
    readonly property int eventCount: receivedEvents
    readonly property string lastEvent: eventDescription
    readonly property string lastError: errorText
    readonly property var providerHealth: health

    // Step 5 — Extended error visibility
    readonly property string connectionState: phase
    readonly property var lastFailedAction: failedAction
    readonly property int reconnectAttempt: reconnectCount
    readonly property int queuedActionCount: coalesceTimer.running ? Object.keys(coalesceSlots).length : 0

    // ── Signals (names must NOT clash with readonly property change signals) ──
    signal snapshotReceived(var snapshots)
    signal eventReceived(var event)
    signal connectionStateUpdated(string state)
    signal providerHealthUpdated(string provider, string status)

    // ── Socket path ──
    property string socketPath: {
        var runtime = Quickshell.env("XDG_RUNTIME_DIR");
        return (runtime ? runtime : "/tmp") + "/noxflow/noxd.sock";
    }

    // ── Private state ──
    property int negotiatedVersion: 0
    property int receivedEvents: 0
    property string eventDescription: "none"
    property string errorText: ""
    property var health: ({})
    // Event frames contain only changed fields. Keep the last complete
    // provider snapshot so models never lose arrays such as available_wifi
    // when a later event only updates connectivity or signal strength.
    property var snapshotCache: ({})
    property string phase: "idle"
    property int retryDelay: 250
    property int requestCounter: 0
    property var pendingRequests: ({})     // { id: { method, callback, errorCallback, deadline, metadata } }
    property var coalesceSlots: ({})       // { group: { action, params } }
    property string streamId: ""
    property string subscriptionId: ""
    property var failedAction: null
    property int reconnectCount: 0
    property bool disconnectPending: false

    // ── Constants ──
    readonly property int requestTimeoutMs: 2000
    readonly property int coalesceDebounceMs: 80
    readonly property int maxCoalesceSlots: 32
    // Unit variants in core/noxflow-ipc/src/lib.rs::Action serialize as bare
    // JSON strings ("lock"), while struct variants are objects
    // ({"media_seek": {...}}). Sending {"lock": {}} makes serde reject the
    // whole RunAction request.
    readonly property var unitActions: [
        "lock", "suspend", "reboot", "power_off", "refresh_providers",
        "network_disconnect_wifi", "network_refresh",
        "media_play", "media_pause", "media_play_pause",
        "media_previous", "media_next"
    ]

    // ── Timer: sweep expired requests ──
    property Timer timeoutTimer: Timer {
        interval: 500
        repeat: true
        onTriggered: root.sweepTimeouts()
    }

    // ── Timer: flush coalesced actions ──
    property Timer coalesceTimer: Timer {
        repeat: false
        onTriggered: root.flushCoalesced()
    }

    // ── Timer: reconnect ──
    property Timer reconnectTimer: Timer {
        repeat: false
        onTriggered: root.connectNow()
    }

    // ── Heartbeat ──
    // noxd silently drops a subscriber whose 256-slot event queue fills, and a
    // half-open socket looks connected forever: the shell keeps rendering the
    // last snapshot it saw and nothing reports the stall. Each tick sends one
    // `ping` with its own bounded timeout, and consecutive missed probes
    // trigger a reconnect so the silent freeze becomes visible.
    readonly property int heartbeatIntervalMs: 15000
    /// Maximum time a single ping may wait for its pong. Bounded below the
    /// interval so a probe always resolves before the next tick is due.
    readonly property int heartbeatProbeTimeoutMs: 4000
    /// Extra time a timer callback may run late before the wait is treated as
    /// a suspend/event-loop pause rather than a missed pong. This is not a
    /// heartbeat grace period: probes that resolve within their bound still
    /// count as misses, and a pause never clears already-recorded misses.
    readonly property int heartbeatDelaySlackMs: 5000
    /// Missed pongs before the link is declared dead. Two, so one dropped
    /// frame does not cause a reconnect storm.
    readonly property int heartbeatMissLimit: 2

    // `double`, not `int`: QML's int is 32-bit and Date.now() (~1.79e12)
    // overflows it.
    property double lastHeartbeatTickAt: 0
    property double heartbeatProbeSentAt: 0
    property int heartbeatMisses: 0
    property bool heartbeatActive: false
    property string heartbeatProbeId: ""

    property Timer heartbeatTimer: Timer {
        interval: root.heartbeatIntervalMs
        repeat: true
        running: root.heartbeatActive
        onTriggered: root.sendHeartbeat()
    }

    property Timer heartbeatProbeTimer: Timer {
        interval: root.heartbeatProbeTimeoutMs
        repeat: false
        onTriggered: root.handleHeartbeatProbeTimeout()
    }

    function startHeartbeat() {
        if (root.heartbeatActive) return;
        root.heartbeatMisses = 0;
        root.heartbeatProbeId = "";
        root.heartbeatProbeTimer.stop();
        root.lastHeartbeatTickAt = Date.now();
        root.heartbeatActive = true;
        root.heartbeatTimer.restart();
    }

    function stopHeartbeat() {
        root.heartbeatActive = false;
        root.heartbeatTimer.stop();
        root.abandonHeartbeatProbe();
    }

    function abandonHeartbeatProbe() {
        if (root.heartbeatProbeId !== "") {
            delete pendingRequests[root.heartbeatProbeId];
        }
        root.heartbeatProbeId = "";
        root.heartbeatProbeTimer.stop();
    }

    function sendHeartbeat() {
        if (!root.heartbeatActive || !root.socket.connected) return;
        var now = Date.now();
        var elapsed = now - root.lastHeartbeatTickAt;
        var delayed = root.lastHeartbeatTickAt > 0
            && elapsed > root.heartbeatIntervalMs + root.heartbeatDelaySlackMs;
        // Track the scheduled tick time separately from Date.now() jumps so a
        // suspend or blocked event loop is not mistaken for a missed pong.
        root.lastHeartbeatTickAt = now;
        if (delayed) {
            // Discard a probe that was waiting across the pause without
            // counting it; recorded misses from earlier probes stay until a
            // pong actually arrives. Probe again immediately with a fresh bound.
            root.abandonHeartbeatProbe();
        } else if (root.heartbeatProbeId !== "") {
            // Never stack a second ping while one probe is still outstanding.
            return;
        }
        root.sendHeartbeatProbe(now);
    }

    function sendHeartbeatProbe(now) {
        if (!root.heartbeatActive || !root.socket.connected) return;
        if (root.heartbeatProbeId !== "") return;
        requestCounter += 1;
        var requestId = "shell-" + requestCounter;
        var request = {
            version: Protocol.protocolVersion,
            id: requestId,
            method: "ping"
        };
        pendingRequests[requestId] = {
            method: "ping",
            callback: root.handleHeartbeatPong,
            errorCallback: root.handleHeartbeatProbeFailure,
            deadline: now + root.heartbeatProbeTimeoutMs,
            metadata: { method: "ping", params: undefined, internal: "heartbeat" }
        };
        root.heartbeatProbeId = requestId;
        root.heartbeatProbeSentAt = now;
        root.heartbeatProbeTimer.restart();
        socket.write(JSON.stringify(request) + "\n");
        socket.flush();
    }

    function handleHeartbeatPong() {
        if (!root.heartbeatActive) return;
        root.heartbeatProbeId = "";
        root.heartbeatProbeTimer.stop();
        root.heartbeatMisses = 0;
    }

    function handleHeartbeatProbeFailure(code, message) {
        if (!root.heartbeatActive || root.heartbeatProbeId === "") return;
        root.abandonHeartbeatProbe();
        root.noteHeartbeatMiss(Date.now());
    }

    function handleHeartbeatProbeTimeout() {
        if (!root.heartbeatActive || root.heartbeatProbeId === "") return;
        var now = Date.now();
        var waited = now - root.heartbeatProbeSentAt;
        delete pendingRequests[root.heartbeatProbeId];
        root.heartbeatProbeId = "";
        root.heartbeatProbeTimer.stop();
        if (waited > root.heartbeatProbeTimeoutMs + root.heartbeatDelaySlackMs) {
            // The timeout timer itself was delayed by a process pause, so this
            // probe never received its bounded wait. Probe again fresh.
            root.lastHeartbeatTickAt = now;
            root.sendHeartbeatProbe(now);
            return;
        }
        root.noteHeartbeatMiss(now);
    }

    function noteHeartbeatMiss(now) {
        root.heartbeatMisses += 1;
        if (root.heartbeatMisses >= root.heartbeatMissLimit) {
            console.warn("noxd heartbeat missed", root.heartbeatMisses + " probes; reconnecting");
            // Force the socket down so the normal disconnect path runs: it
            // cancels pending requests, clears the subscription id and
            // schedules the backoff reconnect.
            root.stopHeartbeat();
            root.disconnectSocketDeferred();
            return;
        }
        console.warn("noxd heartbeat probe missed", root.heartbeatMisses + "/" + root.heartbeatMissLimit);
    }

    // ── Socket ──
    property Socket socket: Socket {
        id: socket
        path: root.socketPath
        connected: false
        parser: SplitParser {
            splitMarker: "\n"
            onRead: message => root.handleFrame(message)
        }
        onConnectedChanged: root.handleConnectionChange()
        onError: error => root.handleSocketError(String(error))
    }

    // ── Public API ──
    function start() {
        timeoutTimer.start();
        connectNow();
    }

    /// Send an action to the daemon. Returns true if accepted (queued or sent immediately).
    /// Accepts either an externally-tagged object ({ audio_toggle_mute: {...} })
    /// or a bare action name ("lock") for unit variants. Optional callbacks run
    /// when the daemon accepts or rejects the action; callers that ignore them
    /// keep the original fire-and-forget behavior.
    function runAction(action, callback, errorCallback) {
        if (typeof action === "string") {
            if (action === "") return false;
            return enqueueAction(action, undefined, callback, errorCallback);
        }
        if (!Protocol.isObject(action)) return false;
        var actionKey = Object.keys(action)[0];
        if (!actionKey) return false;
        return enqueueAction(actionKey, action[actionKey], callback, errorCallback);
    }

    function actionParts(action) {
        if (typeof action === "string") return { key: action, params: undefined };
        if (!Protocol.isObject(action)) return null;
        var keys = Object.keys(action);
        if (keys.length === 0) return null;
        return { key: keys[0], params: action[keys[0]] };
    }

    function isUnitAction(actionKey) {
        return root.unitActions.indexOf(String(actionKey)) >= 0;
    }

    /// Write a setting value. Returns true if queued.
    /// Optional callback(result) fires when the daemon confirms the write
    /// (SettingUpdated). Optional errorCallback(code, message) fires on
    /// validation rejection or transport failure. Callers that ignore the
    /// return value stay backwards compatible — this overload is purely
    /// additive so existing call sites keep working unchanged.
    function setSetting(key, value, callback, errorCallback) {
        return sendRequest("set_setting", { key: key, value: value }, callback, errorCallback);
    }

    /// Read a setting. Calls callback(result) with the setting value result.
    function getSetting(key, callback, errorCallback) {
        return sendRequest("get_setting", { key: key }, callback, errorCallback);
    }

    /// Read all settings. Calls callback(result) with the settings map result.
    /// The result envelope is { type: "settings", data: { settings: {...} } }
    /// — callers should reach into result.data.settings to get the map.
    function getSettings(callback, errorCallback) {
        // The IPC schema defines GetSettings as a unit request. Omitting
        // params is required; sending `{}` is rejected by noxd as an invalid
        // map and leaves the settings panel waiting for a timeout.
        return sendRequest("get_settings", undefined, callback, errorCallback);
    }

    // ── Connection management ──
    function connectNow() {
        reconnectTimer.stop();
        if (socket.connected) return;
        phase = "connecting";
        connectionStateUpdated("connecting");
        socket.path = socketPath;
        socket.connected = true;
    }

    function handleConnectionChange() {
        if (socket.connected) {
            console.info("noxd socket connected", socketPath);
            retryDelay = 250;
            reconnectCount = 0;
            negotiatedVersion = 0;
            eventDescription = "none";
            errorText = "";
            phase = "negotiating";
            connectionStateUpdated("negotiating");
            // Re-send pending requests that were disconnected mid-flight
            resendPendingRequests();
            sendRequest("get_version", undefined, handleVersion, handleVersionError);
        } else {
            console.warn("noxd socket disconnected", socketPath);
            root.stopHeartbeat();
            phase = "disconnected";
            connectionStateUpdated("disconnected");
            subscriptionId = "";
            cancelPendingRequests("disconnected");
            scheduleReconnect();
        }
    }

    function handleVersionError(error) {
        failProtocol("daemon version negotiation failed: " + (error && error.message ? error.message : "timeout"));
    }

    function scheduleReconnect() {
        reconnectTimer.interval = retryDelay;
        reconnectTimer.start();
        retryDelay = Math.min(retryDelay * 2, 8000);
        reconnectCount += 1;
    }

    // Defer socket teardown off the active QLocalSocket signal frame.
    // Mutating `socket.connected = false` synchronously inside `onError` or
    // `SplitParser.onRead` causes Quickshell 0.3.2 to tear down the active
    // QLocalSocket mid-emission (SIGSEGV in QObject::deleteLater).
    function disconnectSocketDeferred() {
        if (disconnectPending) return;
        disconnectPending = true;
        Qt.callLater(function() {
            root.disconnectPending = false;
            if (root.socket.connected) root.socket.connected = false;
            else if (root.phase !== "disconnected" && !root.reconnectTimer.running)
                root.handleConnectionChange();
        });
    }

    function handleSocketError(message) {
        console.error("noxd socket error", message);
        errorText = "socket: " + message;
        root.disconnectSocketDeferred();
    }

    // ── Request system (multi-request, timeouts, retry) ──
    /// Send a request to the daemon. Returns the request id string, or null if failed.
    /// callback(result) is called on success. errorCallback(code, message) on failure.
    function sendRequest(method, params, callback, errorCallback) {
        if (!socket.connected) {
            // Try fallback before failing
            if (tryFallback(method, params, callback, errorCallback)) return "fallback";
            var errCb = errorCallback || defaultErrorCallback;
            errCb("disconnected", "daemon not connected");
            return null;
        }
        requestCounter += 1;
        var requestId = "shell-" + requestCounter;
        var request = {
            version: Protocol.protocolVersion,
            id: requestId,
            method: method
        };
        if (params !== undefined) request.params = params;

        pendingRequests[requestId] = {
            method: method,
            callback: callback || defaultCallback,
            errorCallback: errorCallback || defaultErrorCallback,
            deadline: Date.now() + requestTimeoutMs,
            metadata: { method: method, params: params }
        };

        socket.write(JSON.stringify(request) + "\n");
        socket.flush();
        return requestId;
    }

    function defaultCallback(result) {
        // no-op
    }

    function defaultErrorCallback(code, message) {
        console.warn("noxd request failed:", code, message);
        errorText = message || String(code);
    }

    function sweepTimeouts() {
        var now = Date.now();
        var keys = Object.keys(pendingRequests);
        for (var i = 0; i < keys.length; i++) {
            var id = keys[i];
            var entry = pendingRequests[id];
            // Heartbeat probes have their own bounded one-at-a-time timer and
            // must never enter the generic retry policy below.
            if (entry && entry.metadata && entry.metadata.internal === "heartbeat") continue;
            if (entry && now >= entry.deadline) {
                // Request timed out
                console.warn("noxd request timed out:", id, entry.method);
                var ecb = entry.errorCallback;
                delete pendingRequests[id];

                // Retry policy: retry once for idempotent requests
                if (canRetry(entry.method, entry.metadata)) {
                    entry.retryCount = (entry.retryCount || 0) + 1;
                    if (entry.retryCount <= 1) {
                        entry.deadline = now + requestTimeoutMs;
                        pendingRequests[id] = entry;
                        // Re-send the request
                        var request = {
                            version: Protocol.protocolVersion,
                            id: id,
                            method: entry.method
                        };
                        if (entry.metadata && entry.metadata.params !== undefined)
                            request.params = entry.metadata.params;
                        if (socket.connected) {
                            socket.write(JSON.stringify(request) + "\n");
                            socket.flush();
                        }
                        continue;  // keep sweeping other entries
                    }
                }

                failedAction = { action: entry.method, error: "timeout", timestamp: now };
                ecb("timeout", "request timed out after " + requestTimeoutMs + "ms");
            }
        }
    }

    function canRetry(method, metadata) {
        // `subscribe` must never be replayed on the same connection. The daemon
        // treats a second subscribe as a second registration, so the shell
        // would receive two copies of every event from that point on — audio
        // callbacks, network transitions and power updates all applied twice,
        // with no error anywhere to explain it. Declining the retry routes into
        // handleSubscription's error callback, which fails the protocol and
        // drops the socket; the normal reconnect path then subscribes exactly
        // once on a fresh connection.
        if (method === "subscribe" || method === "ping") return false;

        // Never retry actions whose outcome depends on a human or device
        // handshake. Replaying one after a socket reconnect can create a
        // second pairing prompt or answer an already-expired agent request.
        if (method === "run_action" && metadata && metadata.params
                && metadata.params.action !== undefined) {
            var parts = root.actionParts(metadata.params.action);
            var actionKey = parts ? parts.key : "";
            if (actionKey === "reboot" || actionKey === "power_off"
                || actionKey === "suspend" || actionKey === "lock"
                || actionKey === "bluetooth_pair"
                || actionKey === "bluetooth_pairing_response"
                || actionKey === "bluetooth_cancel_pairing") {
                return false;
            }
        }
        return true;
    }

    function cancelPendingRequests(reason) {
        var now = Date.now();
        var keys = Object.keys(pendingRequests);
        for (var i = 0; i < keys.length; i++) {
            var id = keys[i];
            var entry = pendingRequests[id];
            if (entry) {
                failedAction = { action: entry.method, error: reason, timestamp: now };
                entry.errorCallback(reason, "disconnected before response");
            }
        }
        pendingRequests = {};
    }

    function resendPendingRequests() {
        // Re-send any requests that were waiting mid-flight
        var keys = Object.keys(pendingRequests);
        for (var i = 0; i < keys.length; i++) {
            var id = keys[i];
            var entry = pendingRequests[id];
            if (entry && entry.metadata && entry.metadata.internal === "heartbeat")
                continue;
            if (entry && entry.metadata) {
                var request = {
                    version: Protocol.protocolVersion,
                    id: id,
                    method: entry.method
                };
                if (entry.metadata.params !== undefined)
                    request.params = entry.metadata.params;
                socket.write(JSON.stringify(request) + "\n");
                socket.flush();
            }
        }
    }

    // ── Action coalescing (Step 4) ──
    function enqueueAction(actionKey, actionParams, callback, errorCallback) {
        // Determine coalesce group
        var group = coalesceGroup(actionKey, actionParams);

        if (group) {
            // Coalescable: store latest value, schedule flush
            coalesceSlots[group] = {
                actionKey: actionKey,
                params: actionParams,
                callback: callback,
                errorCallback: errorCallback
            };
            if (!coalesceTimer.running) {
                coalesceTimer.interval = coalesceDebounceMs;
                coalesceTimer.start();
            }
            return true;
        }

        // Non-coalescable: send immediately
        return doSendAction(actionKey, actionParams, callback, errorCallback);
    }

    function flushCoalesced() {
        var slots = coalesceSlots;
        coalesceSlots = {};
        var keys = Object.keys(slots);
        for (var i = 0; i < keys.length; i++) {
            var slot = slots[keys[i]];
            doSendAction(slot.actionKey, slot.params, slot.callback, slot.errorCallback);
        }
    }

    function coalesceGroup(actionKey, params) {
        if (actionKey === "brightness_set" || actionKey === "brightness_adjust")
            return "brightness";
        if (actionKey === "audio_set_volume" || actionKey === "audio_adjust_volume") {
            var target = (params && params.target) || "output";
            return "volume::" + target;
        }
        if (actionKey === "network_refresh")
            return "refresh::network";
        return null; // not coalesced
    }

    function doSendAction(actionKey, params, callback, errorCallback) {
        var actionPayload;
        if (root.isUnitAction(actionKey)) {
            actionPayload = actionKey;
        } else {
            actionPayload = {};
            actionPayload[actionKey] = params || {};
        }
        return sendRequest("run_action", { action: actionPayload }, callback, errorCallback);
    }

    // ── Fallback system (Step 7) ──
    function tryFallback(method, params, callback, errorCallback) {
        if (method !== "run_action" || !params || params.action === undefined) return false;
        var parts = root.actionParts(params.action);
        if (!parts) return false;
        var actionKey = parts.key;
        var actionParams = parts.params;

        var fallback = Fallbacks.get(actionKey);
        if (!fallback) return false;

        console.log("noxd: using fallback for", actionKey);
        errorText = "daemon unavailable; using fallback for " + actionKey;
        failedAction = { action: actionKey, error: "fallback", timestamp: Date.now() };

        try {
            fallback(actionParams, runDetached);
            if (callback) callback({ type: "action_accepted", data: { action: params.action } });
            return true;
        } catch (err) {
            console.error("noxd: fallback failed for", actionKey, err);
            failedAction = { action: actionKey, error: String(err), timestamp: Date.now() };
            if (errorCallback) errorCallback("fallback_failed", String(err));
            return true; // we tried, don't also send to daemon
        }
    }

    // Launcher used by Fallbacks.js. A .pragma library file cannot reach
    // Quickshell itself, so the exec primitive is injected from here.
    function runDetached(cmd, args) {
        var argv = [cmd];
        if (args && args.length) argv = argv.concat(args);
        Quickshell.execDetached(argv);
    }

    // ── Protocol handshake ──
    function handleVersion(result) {
        var info = Protocol.responseData(result, "version");
        if (!info || info.protocol_version !== Protocol.protocolVersion) {
            failProtocol("daemon did not negotiate protocol v1");
            return;
        }
        negotiatedVersion = info.protocol_version;
        phase = "state";
        connectionStateUpdated("state");
        sendRequest("get_state", undefined, handleState, function(error, msg) {
            failProtocol("get_state failed: " + msg);
        });
    }

    function handleState(result) {
        var state = Protocol.responseData(result, "state");
        if (!state || !Protocol.isObject(state.providers)) {
            failProtocol("daemon returned malformed initial state");
            return;
        }
        // Load settings if present. Settings are observable through the
        // explicit set_setting / get_setting requests (and the
        // SettingUpdated response on writes); the QML surfaces do not yet
        // subscribe to live setting events. Skipping the synthetic-event
        // fan-out avoids sending envelopes into a void — when a future
        // surface needs them, add "settings" to Protocol.providers and
        // route the resulting eventReceived in shell.qml.
        // The initial state is a complete snapshot of every provider, so it
        // replaces provider state rather than merging into an empty cache.
        publishSnapshots(state.providers, true);
        phase = "subscribing";
        connectionStateUpdated("subscribing");
        sendRequest("subscribe", { providers: [], event_types: [] }, handleSubscription, function(error, msg) {
            failProtocol("subscribe failed: " + msg);
        });
    }

    function handleSubscription(result) {
        var subscription = Protocol.responseData(result, "subscription");
        if (!subscription || typeof subscription.subscription_id !== "string"
                || typeof subscription.stream_id !== "string" || !Protocol.isObject(subscription.snapshots)) {
            failProtocol("daemon returned malformed subscription acknowledgement");
            return;
        }
        streamId = subscription.stream_id;
        subscriptionId = subscription.subscription_id;
        publishSnapshots(subscription.snapshots, true);
        phase = "subscribed";
        connectionStateUpdated("subscribed");
        root.startHeartbeat();
        console.info("noxd IPC subscribed", streamId, subscriptionId);
    }

    // ── Frame handling ──
    function handleFrame(text) {
        var parsed = Protocol.validateFrame(String(text));
        if (!parsed.ok) { errorText = parsed.error; return; }
        if (parsed.kind === "response") handleResponse(parsed.value);
        else handleEvent(parsed.value);
    }

    function handleResponse(response) {
        var entry = pendingRequests[response.id];
        if (!entry) {
            // Could be a timed-out response — ignore
            return;
        }
        delete pendingRequests[response.id];
        if (response.error !== undefined) {
            var errMsg = response.error.message || "daemon request failed";
            console.error("noxd request failed", response.id, errMsg);
            errorText = errMsg;
            failedAction = { action: entry.method, error: errMsg, timestamp: Date.now() };
            entry.errorCallback(response.error.code || "error", errMsg);
            return;
        }
        entry.callback(response.result);
    }

    function handleEvent(event) {
        if (!Protocol.isAllowedProvider(event.provider)) return;
        if (event.stream_id !== streamId) {
            errorText = "daemon stream changed; reconnecting";
            root.disconnectSocketDeferred();
            return;
        }
        receivedEvents += 1;
        eventDescription = event.provider + ":" + event.event_type + " (#" + event.sequence + ")";

        // An event carries data only — EventEnvelope has no status field — so it
        // must not assert the provider is healthy. Forcing "available" here
        // flipped a provider that noxd had marked error/unavailable back to
        // green on every event it emitted, so the bar and `noxctl status`
        // disagreed with the daemon. A provider we have never heard of counts
        // as available, because receiving data from it is that evidence.
        var known = snapshotCache[event.provider];
        var snapshot = {
            provider: event.provider,
            status: Merge.statusAfterEvent(known),
            data: event.data
        };

        eventReceived(event);
        var updates = {};
        updates[event.provider] = snapshot;
        publishSnapshots(updates, false);
    }

    // ── Snapshot dispatching ──
    /// Dispatch provider snapshots to the models.
    ///
    /// `replaceProviderState` distinguishes the two callers:
    ///
    ///   * A **subscription** snapshot is the provider's complete state as of
    ///     right now. Merging it into the cache resurrected keys the provider
    ///     had dropped — a network snapshot that no longer lists an SSID kept
    ///     the old one, and a provider that emptied a list kept it populated
    ///     forever. It replaces.
    ///   * An **event** carries a partial update for one provider, so it merges
    ///     into the cached state.
    function publishSnapshots(snapshots, replaceProviderState) {
        var nextCache = {};
        for (var cached in snapshotCache) nextCache[cached] = snapshotCache[cached];

        var mergedSnapshots = {};
        for (var provider in snapshots) {
            var snapshot = snapshots[provider];
            if (!Protocol.providerSnapshot(snapshot)) continue;
            var previous = nextCache[provider];
            var merged = Merge.apply(previous, snapshot, replaceProviderState);
            nextCache[provider] = merged;
            mergedSnapshots[provider] = merged;
            updateHealth(merged);
        }
        // Reassign rather than mutating in place: a plain JS object gains no
        // change notification, so `snapshotCache[provider] = ...` left every
        // reader looking at a stale map.
        snapshotCache = nextCache;
        root.snapshotReceived(mergedSnapshots);
    }

    function updateHealth(snapshot) {
        var prev = health[snapshot.provider];
        var next = {};
        for (var k in health) next[k] = health[k];
        next[snapshot.provider] = snapshot.status;
        health = next;
        if (prev !== snapshot.status) {
            providerHealthUpdated(snapshot.provider, snapshot.status);
        }
    }

    // ── Error handling ──
    function failProtocol(message) {
        console.error("noxd protocol failure", message);
        errorText = message;
        phase = "disconnected";
        connectionStateUpdated("disconnected");
        root.stopHeartbeat();
        cancelPendingRequests("protocol_failure");
        root.disconnectSocketDeferred();
    }
}
