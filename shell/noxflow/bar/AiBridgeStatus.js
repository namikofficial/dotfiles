.pragma library

// Parse the JSON printed by `nox-bridge ctl status --json`.
//
// The control socket is owned by nox-browser-bridge, so accept both compact
// counters and list shapes; a missing field is idle/off, and a malformed or
// empty payload returns null so the pill hides instead of lying.

function countOf(value) {
    if (typeof value === "number" && isFinite(value)) return Math.max(0, Math.floor(value));
    if (Array.isArray(value)) return value.length;
    if (value && typeof value === "object") {
        if (typeof value.count === "number" && isFinite(value.count)) return Math.max(0, Math.floor(value.count));
        if (typeof value.active === "number" && isFinite(value.active)) return Math.max(0, Math.floor(value.active));
    }
    return -1;
}

function firstCount(data, keys) {
    for (var i = 0; i < keys.length; i++) {
        var found = countOf(data[keys[i]]);
        if (found >= 0) return found;
    }
    return -1;
}

function flagOf(value) {
    if (typeof value === "boolean") return value;
    if (value && typeof value === "object") {
        if (typeof value.active === "boolean") return value.active;
        if (typeof value.locked === "boolean") return value.locked;
        if (typeof value.held === "boolean") return value.held;
    }
    return null;
}

function firstFlag(data, keys) {
    for (var i = 0; i < keys.length; i++) {
        var found = flagOf(data[keys[i]]);
        if (found !== null) return found;
    }
    return false;
}

function parseStatus(text) {
    var data;
    try {
        data = JSON.parse(String(text || ""));
    } catch (error) {
        return null;
    }
    if (!data || typeof data !== "object" || Array.isArray(data)) return null;
    if (data.status && typeof data.status === "object" && !Array.isArray(data.status)) {
        data = data.status;
    }

    var active = firstCount(data, [
        "activeTabs", "activeAgents", "aiTabs", "activeCount", "agentCount",
        "connectedClients", "agents", "clients", "tabLocks", "locks", "tabs", "sessions"
    ]);
    var awaiting = firstCount(data, [
        "awaitingHuman", "awaiting_human", "awaitingCount", "awaiting",
        "pendingHuman", "humanRequests", "pendingHumanRequests"
    ]);
    var locked = firstFlag(data, [
        "desktopLockActive", "desktopLocked", "desktop_locked", "desktopLock", "locked", "lock"
    ]);

    if (Array.isArray(data.agents)) {
        var pendingFromAgents = 0;
        for (var i = 0; i < data.agents.length; i++) {
            var agent = data.agents[i];
            if (agent && (agent.state === "awaiting_human" || agent.status === "awaiting_human")) {
                pendingFromAgents++;
            }
        }
        if (awaiting < 0) awaiting = pendingFromAgents;
        if (active < 0) active = data.agents.length;
    }

    return {
        active: active > 0 ? active : 0,
        awaiting: awaiting > 0 ? awaiting : 0,
        locked: locked === true
    };
}

function stateOf(status) {
    if (!status) return "offline";
    if (status.locked) return "locked";
    if (status.awaiting > 0) return "awaiting";
    if (status.active > 0) return "active";
    return "idle";
}

function labelFor(status) {
    if (!status) return "AI";
    if (status.locked) return "CU LOCK";
    if (status.awaiting > 0) return "AI !" + status.awaiting;
    if (status.active > 0) return "AI " + status.active;
    return "AI";
}

// ── Detailed status for the AI Control Center panel ──
//
// The control socket's `status` result (AgentHubStatus in
// nox-browser-bridge/src/server/agent-hub.ts) is the real wire shape:
//
//   { chromeConnected, aiWindowId, clients[], locks[], awaitingHuman[] }
//
// parseDetail keeps only those fields. A payload without any known status
// field is rejected (null) so the panel reports offline instead of drawing an
// empty dashboard from an error envelope.

function isObject(value) {
    return !!value && typeof value === "object" && !Array.isArray(value);
}

function asString(value, fallback) {
    return typeof value === "string" ? value : fallback;
}

function asOptionalNumber(value) {
    return typeof value === "number" && isFinite(value) ? value : null;
}

function sanitizeUrl(raw) {
    if (typeof raw !== "string") return "";
    var value = raw.trim();
    if (value === "" || value === "unknown") return "";
    var hash = value.indexOf("#");
    if (hash >= 0) value = value.slice(0, hash);
    var query = value.indexOf("?");
    if (query >= 0) value = value.slice(0, query);
    var scheme = value.match(/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//);
    if (scheme) {
        var rest = value.slice(scheme[0].length);
        var slash = rest.indexOf("/");
        var authority = slash >= 0 ? rest.slice(0, slash) : rest;
        var path = slash >= 0 ? rest.slice(slash) : "";
        var at = authority.lastIndexOf("@");
        if (at >= 0) authority = authority.slice(at + 1);
        value = scheme[0] + authority + path;
    }
    return value.length > 300 ? value.substring(0, 297) + "..." : value;
}

function parseDetail(text) {
    var data;
    try {
        data = JSON.parse(String(text || ""));
    } catch (error) {
        return null;
    }
    if (!isObject(data)) return null;
    if (data.ok === false) return null;
    if (isObject(data.result)) data = data.result;
    if (isObject(data.status)) data = data.status;
    var hasStatusField = "chromeConnected" in data || "aiWindowId" in data
        || "clients" in data || "locks" in data || "awaitingHuman" in data;
    if (!hasStatusField) return null;

    var clients = [];
    if (Array.isArray(data.clients)) {
        for (var i = 0; i < data.clients.length; i++) {
            var client = data.clients[i];
            if (!isObject(client)) continue;
            clients.push({
                id: asString(client.id, ""),
                agentName: asString(client.agentName, "agent"),
                groupColor: asString(client.groupColor, "blue")
            });
        }
    }

    var locks = [];
    if (Array.isArray(data.locks)) {
        for (var j = 0; j < data.locks.length; j++) {
            var lock = data.locks[j];
            if (!isObject(lock)) continue;
            var tabId = asOptionalNumber(lock.tabId);
            if (tabId === null) continue;
            locks.push({
                tabId: tabId,
                clientId: asString(lock.clientId, ""),
                agentName: asString(lock.agentName, "unknown"),
                wireId: asString(lock.wireId, ""),
                lease: lock.lease === true
            });
        }
    }

    var tabs = [];
    if (Array.isArray(data.tabs)) {
        for (var t = 0; t < data.tabs.length; t++) {
            var tab = data.tabs[t];
            if (!isObject(tab)) continue;
            var tabId = asOptionalNumber(tab.id !== undefined ? tab.id : tab.tabId);
            if (tabId === null) continue;
            tabs.push({
                id: tabId,
                title: asString(tab.title, "Untitled tab"),
                url: sanitizeUrl(tab.url),
                active: tab.active === true,
                isAiWindow: tab.isAiWindow === true,
                windowId: asOptionalNumber(tab.windowId),
                groupTitle: asString(tab.groupTitle, ""),
                groupColor: asString(tab.groupColor, "")
            });
        }
    }

    var awaitingHuman = [];
    if (Array.isArray(data.awaitingHuman)) {
        for (var k = 0; k < data.awaitingHuman.length; k++) {
            var item = data.awaitingHuman[k];
            if (!isObject(item)) continue;
            var id = asString(item.id, "");
            if (id === "") continue;
            var pendingTabId = asOptionalNumber(item.tabId);
            awaitingHuman.push({
                id: id,
                state: asString(item.state, "awaiting_human"),
                agentName: asString(item.agentName, "agent"),
                kind: asString(item.kind, "approval"),
                reason: asString(item.reason, ""),
                tabId: pendingTabId,
                url: sanitizeUrl(item.url),
                suggestedAction: asString(item.suggestedAction, ""),
                createdAt: asString(item.createdAt, ""),
                deadlineAt: asString(item.deadlineAt, "")
            });
        }
    }

    return {
        chromeConnected: data.chromeConnected === true,
        aiWindowId: asOptionalNumber(data.aiWindowId),
        clients: clients,
        locks: locks,
        awaitingHuman: awaitingHuman,
        tabs: tabs
    };
}

var GROUP_COLORS = {
    blue: "#8AB4F8",
    purple: "#C58AF9",
    cyan: "#78D9E8",
    green: "#A9D3A7",
    orange: "#E5A970",
    pink: "#F2A6C2",
    yellow: "#E5C184",
    red: "#E79A9A"
};

function groupColorFor(name) {
    var key = String(name || "").toLowerCase();
    return GROUP_COLORS[key] || GROUP_COLORS.blue;
}
