.pragma library

function groupByApp(items) {
    if (!Array.isArray(items) || items.length === 0) return [];
    var groups = [];
    // Null-prototype map: app names such as "constructor" or "__proto__" must
    // never resolve inherited Object.prototype members and throw on .items.
    var byKey = Object.create(null);
    for (var i = 0; i < items.length; i++) {
        var item = items[i];
        if (!item) continue;
        var rawApp = item.app_name !== undefined && item.app_name !== null
            ? String(item.app_name).trim()
            : "";
        var appName = rawApp !== "" ? rawApp : "System";
        var key = appName.toLowerCase();
        var group = byKey[key];
        if (group === undefined) {
            group = {
                key: key,
                appName: appName,
                count: 0,
                items: []
            };
            byKey[key] = group;
            groups.push(group);
        }
        group.items.push(item);
        group.count = group.items.length;
    }
    return groups;
}

/// Extract a one-time code from a notification, only when the text actually
/// looks like an OTP/verification message so ordinary numbers (times, prices,
/// ports) never become a "Copy OTP" button.
function extractOtp(item) {
    if (!item) return "";
    var text = String(item.summary || "") + " " + String(item.body || "");
    if (text === "") return "";
    var context = /\b(otp|one[- ]time|verification|verify|2fa|two[- ]factor|passcode|login code|sign[- ]?in code|security code)\b/i;
    if (!context.test(text)) return "";
    var matches = text.match(/\b(\d{4,8})\b/g);
    if (!matches || matches.length === 0) return "";
    for (var i = 0; i < matches.length; i++) {
        if (matches[i].length >= 6) return matches[i];
    }
    return matches[0];
}

/// long-cmd-notify emits notifications with an app name / summary marker.
function isLongCmdNotification(item) {
    if (!item) return false;
    var app = String(item.app_name || "").toLowerCase();
    var summary = String(item.summary || "").toLowerCase();
    return app.indexOf("long-cmd-notify") >= 0 || app.indexOf("long-cmd") >= 0
        || summary.indexOf("long-cmd-notify") >= 0;
}

function estimatePanelHeight(activeCount, privacyRedacted, scaledFn) {
    var scale = typeof scaledFn === "function"
        ? scaledFn
        : function(value) { return value; };
    var count = Math.max(0, Math.floor(Number(activeCount) || 0));
    if (privacyRedacted || count === 0) {
        return scale(310);
    }
    return scale(188 + count * 108);
}
