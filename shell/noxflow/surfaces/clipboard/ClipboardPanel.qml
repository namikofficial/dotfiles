// ClipboardPanel — Author Clipboard history drawer. SUPER+V (strictly preserved).
//
// Author Clipboard owns the history backend; this panel only presents it:
// live image thumbnails (Author's thumbnails directory), inline hex colour
// swatch dots, locally pinned snippets (a lightweight state overlay in
// ~/.local/state/noxflow/clipboard-pins.json), and closes on Enter once the
// backend copy succeeded so the user can paste in the destination app.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../theme" as Theme
import "../../components" as Components

Item {
    id: root
    property var screen
    required property var noxd
    required property var clipModel

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress { NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType } }

    implicitWidth: Theme.Tokens.scaled(440)
    anchors.fill: parent
    visible: lifecycle.active

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string authorDataDir: homeDir + "/.local/share/author-clipboard"
    readonly property string thumbnailsDir: authorDataDir + "/thumbnails"
    readonly property string stateDir: {
        var state = Quickshell.env("XDG_STATE_HOME") || "";
        if (state === "") state = homeDir + "/.local/state";
        return state + "/noxflow";
    }
    readonly property string pinsPath: stateDir + "/clipboard-pins.json"

    property var pins: []
    property string copyKind: ""
    property bool closeOnCopy: false
    property bool confirmClear: false
    property string statusText: ""
    property string errorText: ""
    property string pendingSnippetText: ""

    // Pinned snippets are shown first, then the live history. A snippet is
    // presented as a pseudo-entry so a single ListView handles both.
    readonly property var pinnedEntries: {
        var out = [];
        for (var i = 0; i < root.pins.length; i++) {
            var p = root.pins[i];
            if (!p || !p.text) continue;
            out.push({
                id: "pin-" + i,
                text: String(p.text),
                timestamp: Number(p.timestamp) || 0,
                contentType: "text",
                mimeType: "text/plain",
                pinnedSnippet: true
            });
        }
        return out;
    }
    readonly property var displayEntries: root.pinnedEntries.concat(clipModel.history || [])

    property Components.Command ensureStateDir: Components.Command {
        label: "Ensure clipboard state directory"
        onExited: function(code) {
            if (code === 0) root.pinsFile.path = root.pinsPath;
            else root.errorText = root.ensureStateDir.failureText();
        }
    }
    property FileView pinsFile: FileView {
        id: pinsFile
        path: ""
        watchChanges: false
        blockWrites: false
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                var data = JSON.parse(pinsFile.text() || "[]");
                if (Array.isArray(data)) root.pins = data.filter(function(p) {
                    return p && typeof p.text === "string" && p.text.length > 0;
                }).slice(0, 24);
            } catch (e) { root.pins = []; }
        }
        onSaveFailed: function(error) { root.errorText = "Could not save pinned snippets"; }
    }

    property Timer statusClearTimer: Timer {
        interval: 2200
        repeat: false
        onTriggered: root.statusText = ""
    }

    Connections {
        target: lifecycle
        function onOpened() {
            clipModel.refresh();
            root.errorText = "";
            root.statusText = "";
            root.closeOnCopy = false;
            root.confirmClear = false;
            list.currentIndex = root.displayEntries.length > 0 ? 0 : -1;
            if (pinsFile.path === "") ensureStateDir.run(["mkdir", "-p", root.stateDir]);
            else pinsFile.reload();
            Qt.callLater(function() { list.forceActiveFocus(); });
        }
    }

    // Backend copy completion belongs to the request that started it; stale
    // completions are ignored rather than paired with a newer panel action.
    Connections {
        target: clipModel.copyCommand
        function onExited(code) {
            root.finishCopyRequest("backend", code);
        }
    }

    property Components.Command textCopyProcess: Components.Command {
        label: "Copy clipboard snippet"
        stdinEnabled: true
        onExited: function(code) {
            root.finishCopyRequest("snippet", code);
        }
    }

    function copyBusy() {
        return root.clipModel.copyCommand.running || root.textCopyProcess.running;
    }

    function reportBusy() {
        root.flashStatus(root.copyBusy() ? "Copy in progress" : "Copy unavailable");
        return false;
    }

    function finishCopyRequest(kind, code) {
        if (root.copyKind !== kind) return;
        root.copyKind = "";
        var shouldClose = root.closeOnCopy;
        root.closeOnCopy = false;
        if (code !== 0) {
            if (kind === "backend") root.errorText = root.clipModel.copyCommand.failureText();
            else root.errorText = root.textCopyProcess.failureText();
            return;
        }
        if (shouldClose) lifecycle.requestClose("copy");
        else root.flashStatus("Copied");
    }

    function flashStatus(message) {
        statusText = message;
        statusClearTimer.restart();
    }

    function copyEntry(entry, closeAfterCopy) {
        if (!entry || !entry.id) return false;
        if (root.textCopyProcess.running) return root.reportBusy();
        if (!clipModel.copyEntry(entry.id)) return root.reportBusy();
        root.copyKind = "backend";
        root.closeOnCopy = closeAfterCopy;
        return true;
    }

    function copySnippet(entry, closeAfterCopy) {
        if (!entry || !entry.text || root.copyBusy()) return root.reportBusy();
        root.pendingSnippetText = String(entry.text);
        root.textCopyProcess.stdinEnabled = true;
        if (!root.textCopyProcess.run(["wl-copy"])) return root.reportBusy();
        root.copyKind = "snippet";
        root.closeOnCopy = closeAfterCopy;
        Qt.callLater(function() {
            if (root.textCopyProcess.running && root.textCopyProcess.stdinEnabled) {
                root.textCopyProcess.process.write(root.pendingSnippetText);
                root.textCopyProcess.stdinEnabled = false;
            }
        });
        return true;
    }

    function activateEntry(entry, closeAfterCopy) {
        if (!entry) return;
        errorText = "";
        if (entry.pinnedSnippet) {
            copySnippet(entry, closeAfterCopy);
            return;
        }
        root.copyEntry(entry, closeAfterCopy);
    }

    function isPinnedText(text) {
        for (var i = 0; i < root.pins.length; i++)
            if (root.pins[i] && root.pins[i].text === text) return true;
        return false;
    }

    function togglePin(entry) {
        if (!entry || !entry.text) return;
        var next = [];
        var removed = false;
        for (var i = 0; i < root.pins.length; i++) {
            var p = root.pins[i];
            if (!p || !p.text) continue;
            if (p.text === entry.text) { removed = true; continue; }
            next.push(p);
        }
        if (!removed) {
            next.unshift({ text: String(entry.text), timestamp: Date.now() });
            if (next.length > 24) next = next.slice(0, 24);
            flashStatus("Pinned snippet");
        } else {
            flashStatus("Unpinned snippet");
        }
        root.pins = next;
        if (pinsFile.path !== "") pinsFile.setText(JSON.stringify(next));
    }

    // ── Preview helpers ──
    function preview(text) {
        if (!text) return "";
        var firstLine = String(text).split("\n")[0] || "";
        return firstLine.length > 90 ? firstLine.substring(0, 87) + "..." : firstLine;
    }
    function timeLabel(ts) { return clipModel.formatTime ? clipModel.formatTime(ts) : ""; }
    function thumbnailSource(entry) {
        if (!entry || entry.contentType !== "image") return "";
        var name = String(entry.text || "").trim();
        if (!/^[A-Za-z0-9][A-Za-z0-9._-]*\.(png|jpe?g|webp|gif|bmp)$/i.test(name)) return "";
        return "file://" + root.thumbnailsDir + "/" + name;
    }
    function hexColors(text) {
        var found = [];
        if (!text) return found;
        var re = /#[0-9a-fA-F]{3,8}\b/g;
        var m;
        while ((m = re.exec(String(text))) !== null && found.length < 4) {
            var raw = m[0].slice(1);
            if (raw.length === 3 || raw.length === 4)
                raw = raw.slice(0, 3).split("").map(function(c) { return c + c; }).join("");
            if (raw.length === 6 || raw.length === 8)
                found.push({ label: m[0], color: "#" + raw.slice(0, 6) });
        }
        return found;
    }
    function kindIcon(entry) {
        if (entry.contentType === "image") return "\uF03E";
        if (String(entry.mimeType || "").indexOf("html") >= 0) return "\uF121";
        if (/^https?:\/\//i.test(String(entry.text || "").trim())) return "\uF0C1";
        return "\uF0EA";
    }

    FocusScope {
        id: focusRoot; focus: lifecycle.interactive; anchors.fill: parent
        Keys.onEscapePressed: lifecycle.requestClose("escape")

        Rectangle {
            anchors.fill: parent; radius: Theme.Tokens.radiusXl
            color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh)
            border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha); border.width: 1
            opacity: root.openProgress; scale: 0.9 + 0.1 * root.openProgress
            transformOrigin: Item.TopRight

            ColumnLayout {
                anchors.fill: parent; anchors.margins: Theme.Tokens.spacingLg
                spacing: Theme.Tokens.spacingMd

                // Header
                RowLayout { Layout.fillWidth: true; spacing: Theme.Tokens.spacingSm
                    Text { text: "Clipboard"; color: Theme.Tokens.textPrimary; font.pixelSize: Theme.Tokens.typographyTitleLarge; font.family: Theme.Tokens.typographyDisplayFamily; font.bold: true; Layout.fillWidth: true }
                    Text {
                        visible: root.statusText !== ""
                        text: root.statusText
                        color: Theme.Tokens.stateSuccess
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    Components.TextButton { text: root.confirmClear ? "Confirm clear" : "Clear"
                        accessibleName: root.confirmClear ? "Confirm clearing clipboard history" : "Clear clipboard history"
                        visible: clipModel.count > 0
                        onClicked: {
                            if (!root.confirmClear) root.confirmClear = true;
                            else if (clipModel.clearAll()) root.confirmClear = false;
                        } }
                    Components.TextButton {
                        text: "Cancel"
                        visible: root.confirmClear
                        onClicked: root.confirmClear = false
                    }
                    Components.IconButton { iconText: "\uF00D"; accessibleName: "Close clipboard"; onClicked: lifecycle.requestClose("closeButton") }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.Tokens.spacingSm
                    Text {
                        text: root.pinnedEntries.length > 0
                            ? root.pinnedEntries.length + " pinned · " + clipModel.count + " recent"
                            : clipModel.count + " items"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "Enter copy and close · Space copy · P pin · Esc close"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                }

                // Empty state
                Text { text: "Clipboard is empty"; color: Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyBodyMedium
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignHCenter; visible: clipModel.count === 0
                    Layout.topMargin: Theme.Tokens.spacingXl }

                Text { text: root.errorText !== "" ? root.errorText : clipModel.error
                    color: Theme.Tokens.stateDanger; font.pixelSize: Theme.Tokens.typographyBodySmall
                    Layout.fillWidth: true; wrapMode: Text.Wrap; visible: text !== "" }

                // List
                ListView {
                    id: list
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    model: root.displayEntries
                    spacing: Theme.Tokens.spacingXs
                    focus: lifecycle.interactive
                    boundsBehavior: Flickable.StopAtBounds
                    keyNavigationWraps: true
                    currentIndex: -1

                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool isPinnedSnippet: !!modelData.pinnedSnippet
                        readonly property bool selected: list.currentIndex === index
                        readonly property var swatches: root.hexColors(modelData.text)
                        readonly property string thumb: root.thumbnailSource(modelData)
                        readonly property bool hasThumb: thumb !== "" && thumbImage.status === Image.Ready

                        width: list.width
                        height: modelData.contentType === "image" || root.isPinnedText(modelData.text)
                            ? Theme.Tokens.scaled(62) : Theme.Tokens.scaled(56)
                        radius: Theme.Tokens.radiusMd
                        color: selected ? Theme.Tokens.surfaceSurfaceContainerHigh : "transparent"
                        border.color: selected ? Theme.Tokens.outlineSubtle : "transparent"
                        border.width: 1
                        clip: true

                        RowLayout {
                            anchors.fill: parent; anchors.margins: Theme.Tokens.spacingSm
                            spacing: Theme.Tokens.spacingMd

                            // Thumbnail / kind icon
                            Item {
                                Layout.preferredWidth: Theme.Tokens.scaled(40)
                                Layout.preferredHeight: Theme.Tokens.scaled(40)
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.Tokens.radiusSm
                                    color: Theme.Tokens.surfaceSurfaceContainerHighest
                                    visible: !row.hasThumb
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.kindIcon(row.modelData)
                                        color: Theme.Tokens.tonalPrimary
                                        font.family: Theme.Tokens.iconFont
                                        font.pixelSize: Theme.Tokens.iconSm
                                    }
                                }
                                Image {
                                    id: thumbImage
                                    anchors.fill: parent
                                    source: row.thumb
                                    visible: row.hasThumb
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    sourceSize: Qt.size(Theme.Tokens.scaled(80), Theme.Tokens.scaled(80))
                                }
                            }

                            ColumnLayout { Layout.fillWidth: true; spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.Tokens.spacingXs
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.contentType === "image"
                                            ? "Image · " + root.preview(row.modelData.text)
                                            : root.preview(row.modelData.text)
                                        color: Theme.Tokens.textPrimary
                                        font.pixelSize: Theme.Tokens.typographyBodyMedium
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                    // Inline hex colour swatch dots.
                                    Repeater {
                                        model: row.swatches
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: Theme.Tokens.scaled(14)
                                            height: width
                                            radius: width / 2
                                            color: modelData.color
                                            border.color: Theme.Tokens.outlineStrong
                                            border.width: 1
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.Tokens.spacingXs
                                    Text {
                                        visible: root.isPinnedText(row.modelData.text) || row.isPinnedSnippet
                                        text: "\uF08D"
                                        color: Theme.Tokens.tonalPrimary
                                        font.family: Theme.Tokens.iconFont
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                    Text {
                                        text: row.isPinnedSnippet ? "Pinned snippet"
                                            : root.timeLabel(row.modelData.timestamp)
                                        color: Theme.Tokens.textMuted
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                    Text {
                                        visible: row.modelData.contentType !== "text"
                                        text: row.modelData.contentType.toUpperCase()
                                            + (row.modelData.mimeType ? " · " + row.modelData.mimeType : "")
                                        color: Theme.Tokens.textMuted
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Components.IconButton {
                                iconText: row.isPinnedSnippet || root.isPinnedText(row.modelData.text)
                                    ? "\uF08D" : "\uF08D"
                                checked: row.isPinnedSnippet || root.isPinnedText(row.modelData.text)
                                accessibleName: "Pin snippet"
                                implicitWidth: Theme.Tokens.scaled(32)
                                implicitHeight: Theme.Tokens.scaled(32)
                                onClicked: root.togglePin(row.modelData)
                            }
                        }

                        TapHandler {
                            onTapped: {
                                list.currentIndex = index;
                                root.activateEntry(row.modelData, false);
                            }
                        }
                        HoverHandler {
                            onHoveredChanged: { if (hovered) list.currentIndex = index; }
                            cursorShape: Qt.PointingHandCursor
                        }
                    }

                    // Keyboard: Enter copies and closes; Space copies only;
                    // P toggles the pinned snippet.
                    Keys.onReturnPressed: {
                        if (list.currentIndex >= 0 && list.currentIndex < root.displayEntries.length)
                            root.activateEntry(root.displayEntries[list.currentIndex], true);
                    }
                    Keys.onEnterPressed: {
                        if (list.currentIndex >= 0 && list.currentIndex < root.displayEntries.length)
                            root.activateEntry(root.displayEntries[list.currentIndex], true);
                    }
                    Keys.onSpacePressed: {
                        if (list.currentIndex >= 0 && list.currentIndex < root.displayEntries.length)
                            root.activateEntry(root.displayEntries[list.currentIndex], false);
                    }
                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_P) {
                            if (list.currentIndex >= 0 && list.currentIndex < root.displayEntries.length)
                                root.togglePin(root.displayEntries[list.currentIndex]);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Up) {
                            list.currentIndex = Math.max(0, list.currentIndex - 1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Down) {
                            list.currentIndex = Math.min(root.displayEntries.length - 1, list.currentIndex + 1);
                            event.accepted = true;
                        }
                    }

                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }
            }
        }
    }

    Connections {
        target: clipModel
        function onHistoryChanged() {
            if (list.currentIndex < 0 && root.displayEntries.length > 0) list.currentIndex = 0;
        }
    }

    function toggle() { lifecycle.toggle(); }
    function open() { lifecycle.open(); }
    function close() { lifecycle.requestClose("close"); }
}
