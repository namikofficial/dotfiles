// AiClient.qml — the shell's single AI path.
//
// Launcher ("Ask AI") and Capture (analyze recognised text) both use this
// client. There is no `ai_query` daemon action: noxd rejects it.
//
// Configuration comes from noxd settings — `ai.endpoint`, `ai.model`,
// `ai.provider` — so the shell and the daemon can never disagree about which
// model is in use. Env vars are only the boot-time default before the daemon
// answers, never a silent override once settings are known.
//
// The configured endpoint may be an API root (`http://127.0.0.1:8080/v1`),
// a bare origin, or a full `/chat/completions` URL; chatUrl normalises it the
// same way noxctl does. Health is probed against the endpoint's `/health`
// (llama-router) with `/models` fallbacks for generic OpenAI-compatible
// servers, and every real chat response also refreshes that health state.

import QtQml
import QtQuick

QtObject {
    id: root

    /// The NoxdClient. Assigned by shell.qml.
    property var noxd: null

    // ── Configuration ──
    // Defaults exist so the client is usable before noxd subscribes. They are
    // overwritten by the daemon's settings as soon as getSettings returns.
    property string endpoint: "http://127.0.0.1:8080/v1/chat/completions"
    property string model: "qwen35-4b-224k"
    property string provider: "openai-compatible"

    property bool configuredFromDaemon: false

    readonly property int timeoutMs: 30000

    // ── Request state ──
    // status: 0 idle | 1 loading | 2 ok | 3 error
    property int status: 0
    property string response: ""
    property string errorDetail: ""
    property bool loading: false
    property string lastQuery: ""

    // Bumped on every new request and on reset so a late XHR callback for a
    // superseded query can never overwrite current state.
    property int generation: 0

    property var xhr: null
    property bool settingsInFlight: false

    // ── Endpoint health ──
    // healthState: 0 unknown | 1 checking | 2 healthy | 3 unhealthy
    property int healthState: 0
    property string healthError: ""
    property var healthXhr: null
    property int healthGeneration: 0
    readonly property bool healthKnown: root.healthState === 2 || root.healthState === 3
    readonly property bool healthChecking: root.healthState === 1
    readonly property bool endpointHealthy: root.healthState === 2
    readonly property string healthLabel: {
        if (String(root.endpoint || "").trim() === "") return "not configured";
        if (root.healthState === 1) return "checking…";
        if (root.healthState === 2) return "online";
        if (root.healthState === 3)
            return "unreachable" + (root.healthError !== "" ? " (" + root.healthError + ")" : "");
        return "health unknown";
    }

    function apiRoot(raw) {
        var trimmed = String(raw || "").trim().replace(/\/+$/, "");
        if (trimmed === "") return "";
        if (trimmed.endsWith("/chat/completions"))
            return trimmed.slice(0, -"/chat/completions".length);
        if (trimmed.endsWith("/v1")) return trimmed;
        return trimmed + "/v1";
    }

    readonly property string apiRootUrl: root.apiRoot(root.endpoint)
    readonly property string chatUrl: {
        var trimmed = String(root.endpoint || "").trim().replace(/\/+$/, "");
        if (trimmed === "") return "";
        if (trimmed.endsWith("/chat/completions")) return trimmed;
        return root.apiRootUrl + "/chat/completions";
    }
    readonly property string originUrl: {
        var trimmed = String(root.endpoint || "").trim();
        var match = trimmed.match(/^(https?:\/\/[^\/]+)/);
        return match ? match[1] : "";
    }
    readonly property string healthUrl: root.originUrl !== "" ? root.originUrl + "/health" : ""
    readonly property string modelsUrl: root.apiRootUrl !== "" ? root.apiRootUrl + "/models" : ""

    function healthCandidates() {
        var list = [];
        if (root.healthUrl !== "") list.push(root.healthUrl);
        if (root.modelsUrl !== "" && list.indexOf(root.modelsUrl) < 0) list.push(root.modelsUrl);
        if (root.originUrl !== "") {
            var originModels = root.originUrl + "/models";
            if (list.indexOf(originModels) < 0) list.push(originModels);
        }
        return list;
    }

    function abortHealth() {
        root.healthGeneration += 1;
        if (root.healthXhr) {
            try { root.healthXhr.abort(); } catch (error) {}
            root.healthXhr = null;
        }
    }

    function settleHealth(ok, detail) {
        root.abortHealth();
        root.healthState = ok ? 2 : 3;
        root.healthError = ok ? "" : String(detail || "unreachable");
    }

    function finishHealth(ok, detail, gen) {
        if (gen !== root.healthGeneration) return;
        root.healthState = ok ? 2 : 3;
        root.healthError = ok ? "" : String(detail || "unreachable");
    }

    function probeHealthUrl(url, candidates, index, gen) {
        if (gen !== root.healthGeneration) return;
        var request = new XMLHttpRequest();
        root.healthXhr = request;
        request.open("GET", url, true);
        request.timeout = 4000;
        request.ontimeout = function() {
            if (gen !== root.healthGeneration) return;
            if (root.healthXhr === request) root.healthXhr = null;
            if (index + 1 < candidates.length)
                root.probeHealthUrl(candidates[index + 1], candidates, index + 1, gen);
            else
                root.finishHealth(false, "timed out", gen);
        };
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) return;
            if (gen !== root.healthGeneration) return;
            if (root.healthXhr === request) root.healthXhr = null;
            if (request.status >= 200 && request.status < 400) {
                root.finishHealth(true, "", gen);
                return;
            }
            if (index + 1 < candidates.length) {
                root.probeHealthUrl(candidates[index + 1], candidates, index + 1, gen);
                return;
            }
            root.finishHealth(false,
                request.status === 0 ? "endpoint unreachable" : "HTTP " + request.status, gen);
        };
        try {
            request.send();
        } catch (error) {
            if (root.healthXhr === request) root.healthXhr = null;
            if (index + 1 < candidates.length)
                root.probeHealthUrl(candidates[index + 1], candidates, index + 1, gen);
            else
                root.finishHealth(false, String(error), gen);
        }
    }

    /// Probe the configured endpoint. Call with force=true to re-check even if
    /// a previous probe reported online.
    function checkHealth(force) {
        if (!force && (root.healthState === 1 || root.healthState === 2)) return;
        if (String(root.endpoint || "").trim() === "") {
            root.settleHealth(false, "no endpoint configured");
            return;
        }
        root.abortHealth();
        root.healthState = 1;
        root.healthError = "";
        var gen = ++root.healthGeneration;
        var candidates = root.healthCandidates();
        if (candidates.length === 0) {
            root.healthState = 3;
            root.healthError = "invalid endpoint URL";
            return;
        }
        root.probeHealthUrl(candidates[0], candidates, 0, gen);
    }

    property Timer timeout: Timer {
        interval: root.timeoutMs
        repeat: false
        onTriggered: {
            if (root.xhr) { try { root.xhr.abort() } catch (e) {} root.xhr = null }
            root.loading = false;
            root.status = 3;
            root.response = "AI timed out after " + (root.timeoutMs / 1000) + "s";
            root.errorDetail = "Endpoint: " + root.chatUrl;
            root.settleHealth(false, "request timed out");
        }
    }

    function reset() {
        generation++;
        timeout.stop();
        if (xhr) { try { xhr.abort() } catch (e) {} xhr = null }
        loading = false;
        status = 0;
        response = "";
        errorDetail = "";
        lastQuery = "";
    }

    /// Read the AI configuration from noxd settings. Safe to call repeatedly;
    /// an in-flight read is not duplicated.
    function refreshSettings() {
        if (!noxd || !noxd.connected || settingsInFlight) return false;
        settingsInFlight = true;
        noxd.getSettings(function(result) {
            root.settingsInFlight = false;
            var data = result && result.data && result.data.settings;
            if (!data) return;
            var previousEndpoint = root.endpoint;
            if (data["ai.endpoint"] !== undefined && String(data["ai.endpoint"]) !== "")
                endpoint = String(data["ai.endpoint"]);
            if (data["ai.model"] !== undefined && String(data["ai.model"]) !== "")
                model = String(data["ai.model"]);
            if (data["ai.provider"] !== undefined && String(data["ai.provider"]) !== "")
                provider = String(data["ai.provider"]);
            configuredFromDaemon = true;
            if (root.endpoint !== previousEndpoint) {
                root.abortHealth();
                root.healthState = 0;
                root.healthError = "";
            }
            if (String(root.endpoint || "").trim() !== "")
                root.checkHealth(true);
        }, function() {
            root.settingsInFlight = false;
        });
        return true;
    }

    /// Send immediately, for surfaces with an explicit submit action (Launcher
    /// Enter, Capture actions). Any previous in-flight request is cancelled.
    function ask(prompt, systemPrompt) {
        return send(String(prompt || "").trim(), systemPrompt);
    }

    function send(query, systemPrompt) {
        var trimmed = String(query || "").trim();
        if (trimmed === "") { reset(); return false }
        if (root.chatUrl === "") {
            loading = false;
            status = 3;
            response = "AI is not configured";
            errorDetail = "Set ai.endpoint in noxd settings (setup/check-shell.sh can show it)";
            settleHealth(false, "no endpoint configured");
            return false;
        }

        var gen = ++generation;
        timeout.stop();
        if (xhr) { try { xhr.abort() } catch (e) {} xhr = null }
        loading = true;
        status = 1;
        response = "";
        errorDetail = "";
        lastQuery = trimmed;

        var request = new XMLHttpRequest();
        xhr = request;
        request.open("POST", root.chatUrl, true);
        request.setRequestHeader("Content-Type", "application/json");
        request.timeout = timeoutMs;
        request.ontimeout = function() {
            if (gen !== generation) return;
            xhr = null;
            loading = false;
            status = 3;
            response = "AI timed out after " + (timeoutMs / 1000) + "s";
            errorDetail = "Endpoint: " + root.chatUrl;
            root.settleHealth(false, "request timed out");
        };
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) return;
            if (gen !== generation) return;
            timeout.stop();
            xhr = null;
            loading = false;
            if (request.status === 200) {
                try {
                    var parsed = JSON.parse(request.responseText);
                    response = parsed.choices[0].message.content || "No response";
                    status = 2;
                    root.settleHealth(true, "");
                } catch (e) {
                    response = "Failed to parse the AI response";
                    errorDetail = String(e);
                    status = 3;
                    root.settleHealth(true, "");
                }
            } else if (request.status === 0) {
                response = "AI endpoint unreachable";
                errorDetail = "Nothing answered at " + root.chatUrl;
                status = 3;
                root.settleHealth(false, "endpoint unreachable");
            } else {
                response = "AI request failed (HTTP " + request.status + ")";
                errorDetail = root.chatUrl;
                status = 3;
                root.settleHealth(true, "");
            }
        };
        timeout.start();
        request.send(JSON.stringify({
            model: model,
            messages: [
                { role: "system", content: systemPrompt || "You are a helpful assistant. Answer concisely." },
                { role: "user", content: trimmed }
            ],
            temperature: 0.7,
            max_tokens: 512,
            stream: false
        }));
        return true;
    }
}
