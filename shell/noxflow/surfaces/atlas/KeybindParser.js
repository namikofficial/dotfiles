.pragma library

// KeybindParser — turns the live config sources (Hyprland Lua binds, tmux
// key tables, and Neovim keymaps) into a flat, searchable list for the Atlas
// keybind HUD and the launcher's "?" mode.
//
// Input for parseBundle() is the output of a shell script that prints
//   @@FILE:<label>
//   <file contents>
// for each source. Nothing here reads the filesystem: QML owns the Process.

function normalizeKeys(raw) {
    var text = String(raw || "").trim();
    if (text === "") return "";
    text = text.replace(/\bmainMod\b/g, "SUPER");
    text = text.replace(/\s+\+\s+/g, " + ");
    text = text.replace(/(^|\s)slash(\s|$)/g, "$1/$2");
    text = text.replace(/(^|\s)comma(\s|$)/g, "$1,$2");
    text = text.replace(/(^|\s)period(\s|$)/g, "$1.$2");
    text = text.replace(/(^|\s)backslash(\s|$)/g, "$1\\$2");
    text = text.replace(/\bReturn\b/g, "Enter");
    text = text.replace(/mouse:272/g, "LMB");
    text = text.replace(/mouse:273/g, "RMB");
    text = text.replace(/\s+/g, " ").trim();
    return text;
}

function humanizeAction(raw) {
    var text = String(raw || "").trim();
    if (text === "") return "";
    // `hl.dsp.window.close()` -> `window close`
    var dsp = text.match(/hl\.dsp\.([A-Za-z0-9_.]+)\s*\(/);
    if (dsp) return dsp[1].replace(/\./g, " ").replace(/_/g, " ");
    // A script path: use the file name.
    var strings = extractStrings(text);
    if (strings.length > 0) {
        var last = strings[strings.length - 1];
        if (last.indexOf("/") >= 0) {
            var parts = last.split("/");
            return parts[parts.length - 1].replace(/\.(sh|lua|py|js)$/, "");
        }
        return last;
    }
    return text.replace(/[A-Za-z0-9_]+\./g, " ").replace(/\s+/g, " ").trim();
}

function extractStrings(text) {
    var out = [];
    var re = /"((?:[^"\\]|\\.)*)"/g;
    var match;
    while ((match = re.exec(text)) !== null) {
        out.push(match[1].replace(/\\(["\\])/g, "$1"));
    }
    return out;
}

function splitLuaArgs(body) {
    var args = [];
    var depth = 0;
    var quote = "";
    var current = "";
    for (var i = 0; i < body.length; i++) {
        var ch = body.charAt(i);
        if (quote !== "") {
            current += ch;
            if (ch === "\\") { i++; if (i < body.length) current += body.charAt(i); continue; }
            if (ch === quote) quote = "";
            continue;
        }
        if (ch === '"' || ch === "'") { quote = ch; current += ch; continue; }
        if (ch === "(" || ch === "{" || ch === "[") { depth++; current += ch; continue; }
        if (ch === ")" || ch === "}" || ch === "]") { depth--; current += ch; continue; }
        if (ch === "," && depth === 0) { args.push(current.trim()); current = ""; continue; }
        current += ch;
    }
    if (current.trim() !== "") args.push(current.trim());
    return args;
}

function luaKeyText(firstArg) {
    if (!firstArg) return "";
    // Concatenation expression: collect the string literals and whether it
    // references mainMod.
    if (/mainMod/.test(firstArg)) {
        var strings = extractStrings(firstArg);
        return "SUPER" + strings.join("");
    }
    var values = extractStrings(firstArg);
    if (values.length > 0) return values.join("");
    return "";
}

function luaDescription(args, tail) {
    var desc = tail.match(/description\s*=\s*"((?:[^"\\]|\\.)*)"/);
    if (desc && desc[1]) return desc[1];
    desc = tail.match(/desc\s*=\s*"((?:[^"\\]|\\.)*)"/);
    if (desc && desc[1]) return desc[1];
    return humanizeAction(args.length > 1 ? args.slice(1).join(", ") : "");
}

function parseHyprLua(text, label) {
    var entries = [];
    var lines = String(text || "").split("\n");
    var callRe = /^\s*(bind|exec|workspace|move_workspace)\s*\((.*)\)\s*;?\s*$/;
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (/^\s*--/.test(line)) continue;
        var m = line.match(callRe);
        if (!m) continue;
        var body = m[2];
        var args = splitLuaArgs(body);
        if (args.length === 0) continue;
        var key = luaKeyText(args[0]);
        if (key === "") continue;
        // Strip an options table before looking for human text.
        var tail = args.slice(1).join(", ");
        var description = luaDescription(args, tail);
        if (m[1] === "workspace") description = description || "Workspace switch";
        if (m[1] === "move_workspace") description = description || "Move window to workspace";
        entries.push({
            source: label || "hypr",
            group: "Hyprland",
            keys: normalizeKeys(key),
            description: description || m[1],
            action: m[1]
        });
    }
    return entries;
}

function tmuxPrefix(text) {
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = lines[i].match(/^\s*set(?:-option)?\s+(?:-g\s+)?prefix\s+(\S+)/);
        if (m) return m[1];
    }
    return "C-b";
}

function parseTmux(text, label) {
    var entries = [];
    var prefix = tmuxPrefix(text);
    var lines = String(text || "").split("\n");
    var bindRe = /^\s*bind(?:-key)?\s+((?:-\S+\s+)*)(\S+)\s+(.*)$/;
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (/^\s*#/.test(line)) continue;
        var m = line.match(bindRe);
        if (!m) continue;
        var flags = m[1] || "";
        var key = m[2];
        var command = m[3].trim();
        var rootTable = /(?:^|\s)-n(?:\s|$)/.test(flags);
        var keys = rootTable ? key : prefix + " " + key;
        var pretty = command.replace(/\s+#.*$/, "");
        // Humanize the command name (first token) but keep the arguments.
        entries.push({
            source: label || "tmux",
            group: "tmux",
            keys: normalizeKeys(keys),
            description: pretty,
            action: "tmux"
        });
    }
    return entries;
}

function parseNvim(text, label) {
    var entries = [];
    var lines = String(text || "").split("\n");
    var mapRe = /^\s*(?:map|vim\.keymap\.set)\s*\(\s*(\{[^}]*\}|"[^"]*")\s*,\s*"((?:[^"\\]|\\.)*)"\s*,([\s\S]*)$/;
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (/^\s*--/.test(line)) continue;
        var m = line.match(mapRe);
        if (!m) continue;
        var modes = extractStrings(m[1]);
        var modeLabel = modes.length > 0 ? modes.join("") : "n";
        var key = m[2];
        var desc = line.match(/desc\s*=\s*"((?:[^"\\]|\\.)*)"/);
        var rhs = m[3].trim();
        if (!desc) {
            var rhsStrings = extractStrings(rhs);
            rhs = rhsStrings.length > 0 ? rhsStrings[0] : rhs;
        }
        entries.push({
            source: label || "nvim",
            group: "Neovim",
            keys: "[" + modeLabel + "] " + normalizeKeys(key),
            description: desc ? desc[1] : normalizeKeys(rhs).slice(0, 120),
            action: "nvim"
        });
    }
    return entries;
}

function parse(source, label) {
    var name = String(label || "");
    if (/\.conf$/i.test(name) || /tmux/i.test(name)) return parseTmux(source, name);
    if (/keymaps?\.lua$/i.test(name) || /nvim/i.test(name)) return parseNvim(source, name);
    return parseHyprLua(source, name);
}

/// Parse a combined bundle emitted by the shell scanner using `@@FILE:label`.
function parseBundle(bundle) {
    var out = [];
    var text = String(bundle || "");
    var sections = text.split(/^@@FILE:([^\n]+)\n/m);
    // split() with a capturing group yields [leading, label, body, label, body...]
    for (var i = 1; i + 1 < sections.length; i += 2) {
        var label = String(sections[i] || "").trim();
        var body = sections[i + 1] || "";
        if (body.trim() === "") continue;
        var parsed = parse(body, label);
        for (var j = 0; j < parsed.length; j++) out.push(parsed[j]);
    }
    return out;
}

/// Simple case-insensitive search used by both HUDs.
function matches(entry, query) {
    var q = String(query || "").trim().toLowerCase();
    if (q === "") return true;
    var haystack = (String(entry.keys || "") + " " + String(entry.description || "")
        + " " + String(entry.group || "") + " " + String(entry.source || "")).toLowerCase();
    var terms = q.split(/\s+/);
    for (var i = 0; i < terms.length; i++)
        if (haystack.indexOf(terms[i]) < 0) return false;
    return true;
}
