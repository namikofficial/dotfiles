// ScratchpadNote — quick floating note (Super+N) synced to the Obsidian inbox.
//
// The note is the inbox file itself: opening reads it through FileView, edits
// save automatically after a short debounce, and closing flushes once more so
// nothing is lost when the panel hides. The inbox path is discovered from
// NOXFLOW_OBSIDIAN_INBOX, then the Obsidian vault registry, then a sane
// workspace-local default — never a hardcoded home directory.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../theme" as Theme
import "../../components" as Components

PanelWindow {
    id: root

    property var noxd: null
    property var coordinator: null
    property var clipboardModel: null
    property var hyprland: null
    // Optional override; when empty the discovery process fills it in.
    property string inboxPath: Quickshell.env("NOXFLOW_OBSIDIAN_INBOX") || ""
    readonly property string inboxName: {
        var parts = root.inboxPath.split("/");
        return parts.length > 0 ? parts[parts.length - 1] : "Inbox";
    }

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress {
        NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType }
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusiveZone: 0
    aboveWindows: true
    color: "transparent"
    visible: lifecycle.active
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "noxflow-scratchpad"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    property string noteText: ""
    property bool ready: false
    property bool loading: false
    property bool dirty: false
    property bool saving: false
    property int editRevision: 0
    property int loadRevision: 0
    property int saveRevision: 0
    property string statusText: ""
    property string errorText: ""
    property double lastSavedAt: 0

    property FileView noteFile: FileView {
        id: noteFile
        path: ""
        watchChanges: false
        blockWrites: false
        atomicWrites: true
        printErrors: false
        onLoaded: {
            root.loading = false;
            // A late load that lands after the user has typed must never
            // overwrite their edits: compare the edit revision captured when
            // the load was requested, not just the dirty flag.
            if (root.editRevision !== root.loadRevision || root.dirty) {
                root.ready = true;
                root.statusText = "Kept unsaved edits";
                if (lifecycle.interactive)
                    Qt.callLater(function() { noteInput.forceActiveFocus(); });
                return;
            }
            root.loading = true;
            root.noteText = noteFile.text();
            noteInput.text = root.noteText;
            root.loading = false;
            root.dirty = false;
            root.statusText = "";
            root.ready = true;
            if (lifecycle.interactive)
                Qt.callLater(function() { noteInput.forceActiveFocus(); });
        }
        onLoadFailed: function(error) {
            root.loading = false;
            root.ready = true;
            root.errorText = "Could not read note (" + error + ")";
        }
        onSaved: {
            root.saving = false;
            root.lastSavedAt = Date.now();
            root.errorText = "";
            if (root.editRevision !== root.saveRevision) {
                // The user typed while the write was in flight: keep the
                // surface dirty and flush the newer text immediately.
                root.dirty = true;
                root.saveNow();
                return;
            }
            root.dirty = false;
            root.statusText = "Saved · " + Qt.formatTime(new Date(), "HH:mm");
        }
        onSaveFailed: function(error) {
            root.saving = false;
            root.dirty = true;
            root.statusText = "";
            root.errorText = "Save failed (" + error + ")";
        }
    }

    property Components.Command discoverProcess: Components.Command {
        label: "Discover Obsidian inbox"
        onExited: function(code) {
            var path = root.discoverProcess.output.trim().split("\n")[0] || "";
            if (code === 0 && path !== "") {
                root.inboxPath = path;
                root.loadNote();
            } else {
                root.errorText = root.discoverProcess.failureText();
            }
        }
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function discoverInbox() {
        if (root.inboxPath !== "") {
            root.loadNote();
            return;
        }
        if (discoverProcess.running) return;
        // Ask Python only when the vault registry exists; it is the source of
        // truth for vault paths created by the Obsidian GUI.
        var script = [
            'p="$NOXFLOW_OBSIDIAN_INBOX"',
            'if [ -z "$p" ] && [ -f "$HOME/.config/obsidian/obsidian.json" ]; then',
            '  p="$(python3 - <<\'PY\'\nimport json, os\np=os.path.expanduser("~/.config/obsidian/obsidian.json")\ntry:\n    vaults=json.load(open(p)).get("vaults", {})\nexcept Exception:\n    vaults={}\npaths=[v.get("path") for v in vaults.values() if isinstance(v, dict) and v.get("path")]\nfor path in paths:\n    if os.path.isdir(path):\n        print(os.path.join(path, "Inbox", "Quick Capture.md"))\n        break\nPY\n)"',
            'fi',
            '[ -n "$p" ] || p="$HOME/Documents/notes/Inbox.md"',
            'mkdir -p "$(dirname "$p")" || exit 1',
            '[ -e "$p" ] || : > "$p" || exit 1',
            'printf "%s\\n" "$p"'
        ].join("\n");
        discoverProcess.run(["sh", "-c", script]);
    }

    function loadNote() {
        if (root.inboxPath === "") return;
        // Never refresh from disk while the user still has unsaved edits.
        if (root.dirty || root.saving) return;
        // Make sure the parent exists even when the path was supplied by env.
        root.ensureDir.run(["mkdir", "-p", root.inboxPath.substring(0, root.inboxPath.lastIndexOf("/")) || "."]);
        root.ready = false;
        root.loading = true;
        root.loadRevision = root.editRevision;
        root.errorText = "";
        root.statusText = "Loading…";
        if (noteFile.path !== root.inboxPath) noteFile.path = root.inboxPath;
        else noteFile.reload();
    }

    property Components.Command ensureDir: Components.Command { label: "Ensure inbox directory" }

    function saveNow() {
        if (root.inboxPath === "") return;
        if (!root.ready || root.saving) return;
        if (!root.dirty && noteFile.text() === root.noteText) return;
        root.statusText = "Saving…";
        root.saving = true;
        root.saveRevision = root.editRevision;
        noteFile.setText(root.noteText);
    }

    property Timer saveTimer: Timer {
        interval: 800
        repeat: false
        onTriggered: root.saveNow()
    }

    Connections {
        target: lifecycle
        function onOpened() {
            root.errorText = "";
            if (root.inboxPath === "") root.discoverInbox();
            else if (!root.ready) { if (!root.loading) root.loadNote(); }
            else if (root.dirty || root.saving) root.saveNow();
            else root.loadNote();
            if (root.ready)
                Qt.callLater(function() { noteInput.forceActiveFocus(); });
        }
        function onClosing(reason) {
            root.saveTimer.stop();
            root.saveNow();
        }
    }

    Component.onCompleted: {
        if (root.coordinator) root.coordinator.registerModal(root);
    }
    Component.onDestruction: {
        root.saveTimer.stop();
        root.saveNow();
        if (root.coordinator) root.coordinator.unregisterModal(root);
    }

    FocusScope {
        id: focusRoot
        anchors.fill: parent
        focus: lifecycle.interactive
        Keys.onEscapePressed: lifecycle.requestClose("escape")
    }

    // Scrim
    Rectangle {
        anchors.fill: parent
        color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, Theme.Tokens.glassScrimAlpha)
        opacity: root.openProgress
        TapHandler { onTapped: lifecycle.requestClose("clickOutside") }
    }

    // Floating glass note card
    Rectangle {
        id: card
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: parent.width * 0.12
        width: Math.min(parent.width - Theme.Tokens.scaled(48), Theme.Tokens.scaled(620))
        height: Math.min(parent.height - Theme.Tokens.scaled(80), Theme.Tokens.scaled(460))
        radius: Theme.Tokens.radiusXl
        color: "transparent"
        opacity: root.openProgress
        scale: 0.92 + 0.08 * root.openProgress
        transformOrigin: Item.Center

        Components.NoxLiquidGlass {
            anchors.fill: parent
            mode: Theme.Tokens.glassMode
            tint: Theme.Tokens.surfaceCard
            cornerRadius: Theme.Tokens.radiusXl
            elevationLevel: Theme.Tokens.elevationOverlay
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingSm

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm

                Text {
                    text: "\uF040"
                    color: Theme.Tokens.tonalPrimary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconSm
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: "Quick Note"
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleLarge
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.inboxPath === "" ? "Locating Obsidian inbox…" : root.inboxName + " · Obsidian inbox"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideMiddle
                    }
                }
                Text {
                    text: root.errorText !== "" ? root.errorText
                        : root.dirty ? "Unsaved"
                        : root.saving ? "Saving…"
                        : root.statusText !== "" ? root.statusText
                        : (root.ready ? "" : "Loading…")
                    color: root.errorText !== "" ? Theme.Tokens.stateDanger
                        : root.dirty ? Theme.Tokens.stateWarning
                        : root.saving ? Theme.Tokens.textSecondary
                        : Theme.Tokens.stateSuccess
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
                Components.IconButton {
                    iconText: "\uF0C7"
                    accessibleName: "Save note now"
                    onClicked: root.saveNow()
                }
                Components.IconButton {
                    iconText: "\uF00D"
                    accessibleName: "Close scratchpad"
                    onClicked: lifecycle.requestClose("closeButton")
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.Tokens.outlineSubtle
            }

            Flickable {
                id: noteFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: Math.max(noteInput.implicitHeight, height)
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: Components.NoxScrollBar { policy: ScrollBar.AsNeeded }

                TextEdit {
                    id: noteInput
                    width: noteFlick.width
                    color: Theme.Tokens.textPrimary
                    selectionColor: Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.35)
                    selectedTextColor: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyLarge
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    persistentSelection: true
                    readOnly: !root.ready
                    focus: true
                    onTextChanged: {
                        if (root.loading || !root.ready) return;
                        if (root.noteText !== text) {
                            root.noteText = text;
                            root.dirty = true;
                            root.editRevision += 1;
                            root.saveTimer.restart();
                        }
                    }
                    Keys.onEscapePressed: lifecycle.requestClose("escape")
                    Keys.onPressed: function(event) {
                        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                            root.saveTimer.stop();
                            root.saveNow();
                            event.accepted = true;
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    Layout.fillWidth: true
                    text: "Writes to the Obsidian inbox automatically · Esc closes · Ctrl+Enter saves"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
                Text {
                    text: root.noteText.length + " chars"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
        }
    }

    function toggle() { lifecycle.toggle(); }
    function open() { lifecycle.open(); }
    function close() {
        root.saveTimer.stop();
        root.saveNow();
        lifecycle.requestClose("close");
    }
}
