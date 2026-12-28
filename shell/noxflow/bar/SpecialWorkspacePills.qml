import QtQuick
import QtQuick.Layouts
import Quickshell
import "../theme" as Theme
import "../components" as Components

// SpecialWorkspacePills — populated special:* workspace indicators.
//
// Each occupied special workspace (term/ai/music/phone/browser/logs/notes/db)
// gets a compact pill with a Nerd Font glyph. Clicking toggles that special
// workspace through Hyprland's Lua API; names are validated before they reach
// hyprctl eval.
Row {
    id: root

    property var hyprland: null
    property string activeSpecial: ""

    readonly property var entries: {
        var out = [];
        var seen = {};
        var spaces = root.hyprland && root.hyprland.workspaces ? root.hyprland.workspaces : [];
        for (var i = 0; i < spaces.length; i++) {
            var ws = spaces[i];
            if (!ws) continue;
            var name = ws.name !== undefined && ws.name !== null ? String(ws.name) : String(ws.id || "");
            if (name.indexOf("special:") !== 0) continue;
            if (Number(ws.windows || 0) <= 0) continue;
            var shortName = name.slice("special:".length);
            var key = shortName.toLowerCase();
            if (!/^[A-Za-z0-9_-]+$/.test(shortName) || seen[key]) continue;
            seen[key] = true;
            out.push({ key: key, name: shortName, full: name, windows: Number(ws.windows || 0) });
        }
        return out;
    }
    spacing: Theme.Tokens.scaled(4)
    visible: entries.length > 0

    function glyphFor(name) {
        var key = String(name || "").toLowerCase();
        if (key === "phone" || key === "call") return "\uF095";
        if (key === "music" || key === "media") return "\uF001";
        if (key === "ai" || key === "agent") return "\uF0E7";
        if (key === "term" || key === "terminal" || key === "scratchpad") return "\uF120";
        if (key === "browser" || key === "web") return "\uF0AC";
        if (key === "logs") return "\uF0AE";
        if (key === "notes") return "\uF044";
        if (key === "db" || key === "database") return "\uF1C0";
        return "\uF0C9";
    }

    function toggleSpecial(name) {
        var shortName = String(name || "");
        if (!/^[A-Za-z0-9_-]+$/.test(shortName)) return;
        Quickshell.execDetached([
            "hyprctl", "eval",
            'hl.dispatch(hl.dsp.workspace.toggle_special("' + shortName + '"))'
        ]);
    }

    Repeater {
        model: root.entries
        delegate: FocusScope {
            id: pill
            required property var modelData
            readonly property bool active: root.activeSpecial === modelData.full
                || root.activeSpecial === modelData.name
            property bool hovered: false
            width: Math.max(Theme.Tokens.scaled(Theme.Tokens.heightChip),
                            content.implicitWidth + Theme.Tokens.scaled(14))
            height: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: modelData.name + " special workspace, " + modelData.windows + " windows"

            Rectangle {
                anchors.fill: parent
                radius: Theme.Tokens.radiusMd
                color: pill.active ? Theme.Tokens.tonalPrimary
                    : pill.hovered ? Theme.Tokens.surfaceSurfaceHighest : "transparent"
                border.color: pill.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                border.width: pill.activeFocus ? 2 : 0
            }
            Row {
                id: content
                anchors.centerIn: parent
                spacing: Theme.Tokens.scaled(4)
                Text {
                    text: root.glyphFor(pill.modelData.name)
                    color: pill.active ? Theme.Tokens.tonalOnPrimary : Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconXs
                }
                Text {
                    visible: pill.modelData.windows > 1
                    text: pill.modelData.windows > 1 ? String(pill.modelData.windows) : ""
                    color: pill.active ? Theme.Tokens.tonalOnPrimary : Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: pill.hovered = hovered
            }
            TapHandler { onTapped: root.toggleSpecial(pill.modelData.name) }
            Keys.onReturnPressed: root.toggleSpecial(pill.modelData.name)
            Keys.onSpacePressed: root.toggleSpecial(pill.modelData.name)

            Components.Tooltip {
                target: pill
                text: "special:" + pill.modelData.name + " · " + pill.modelData.windows + " window"
                    + (pill.modelData.windows === 1 ? "" : "s") + " · click to toggle"
            }
        }
    }
}
