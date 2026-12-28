// NotificationToastOverlay — layer-shell toast stack in the top-right corner.
//
// The persistent presentation queue lives on NotificationModel (`toasts`);
// this surface is the only visual renderer for it. It is mounted lazily by
// shell.qml on the focused screen, which also injects the model and bridge;
// only the shell-mounted instance (with notificationModel/notifModel and an
// assigned screen) is allowed to show.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../theme" as Theme
import "../../components" as Components

PanelWindow {
    id: root

    // ── Inputs (assigned by shell.qml) ──
    property var notificationModel: null
    property var notifModel: null
    property var model: null
    property var bridge: null
    property var noxd: null

    readonly property var store: root.notificationModel || root.notifModel || root.model
    readonly property bool shellMounted: root.notificationModel !== null || root.notifModel !== null
    readonly property bool redacted: !!(root.store && root.store.privacyRedacted)
    readonly property string redactionReason: root.store && root.store.redactionReason
        ? String(root.store.redactionReason) : ""

    readonly property int maxVisibleToasts: 3
    readonly property real cardWidth: Theme.Tokens.scaled(380)
    readonly property int enterDuration: Theme.Tokens.duration(Theme.Tokens.motionContentEnter)
    readonly property int exitDuration: Theme.Tokens.duration(Theme.Tokens.motionContentExit)

    property var pendingDismiss: []
    property real heldHeight: 0

    // ── Layer surface geometry ──
    // Anchored below the bar on the screen assigned by shell.qml
    // (shellRoot.focusedScreen()).
    anchors.top: true
    anchors.right: true
    margins.top: Theme.Tokens.scaled(Theme.Tokens.heightToolbar + Theme.Tokens.spacingSm)
    margins.right: Theme.Tokens.scaled(Theme.Tokens.spacingMd)
    implicitWidth: root.cardWidth
    implicitHeight: Math.max(1, root.heldHeight > 0 && exitHold.running
        ? Math.max(root.heldHeight, toastList.contentHeight)
        : toastList.contentHeight)
    color: "transparent"
    exclusiveZone: 0
    aboveWindows: true
    focusable: false
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "noxflow-notifications"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Redaction hides the surface at once, even mid exit animation, so no
    // app name, timestamp, or body can linger or animate out on screen.
    visible: root.shellMounted && root.store !== null && !root.redacted
        && (toastModel.count > 0 || exitHold.running)

    // Only the visible card stack owns pointer input. Extra height kept alive
    // for the exit transition (heldHeight) and the redacted state stay
    // click-through.
    mask: Region {
        x: 0
        y: 0
        width: root.visible && !root.redacted ? Math.ceil(root.cardWidth) : 0
        height: root.visible && !root.redacted
            ? Math.ceil(Math.min(root.height, toastList.contentHeight)) : 0
    }

    function hasImagePath(raw) {
        if (!raw) return false;
        var s = String(raw).trim();
        return s.indexOf("file://") === 0 || s.indexOf("/") === 0;
    }

    function iconSource(raw) {
        if (!root.hasImagePath(raw)) return "";
        var s = String(raw).trim();
        return s.indexOf("file://") === 0 ? s : "file://" + s;
    }

    function setToastHover(key, hovered) {
        if (root.bridge && typeof root.bridge.setToastHovered === "function")
            root.bridge.setToastHovered(String(key), !!hovered);
    }

    function queueDismiss(key) {
        root.pendingDismiss = root.pendingDismiss.concat([String(key)]);
        dismissTimer.restart();
    }

    /// One-click X on a toast: hide the popup immediately, then tell the
    /// sending application once the exit animation has played. Delaying the
    /// bridge dismiss keeps the shell's lazy toast loader mounted long enough
    /// to finish the exit for the last notification.
    function dismissToast(id) {
        var key = String(id);
        var s = root.store;
        root.setToastHover(key, false);
        if (root.exitDuration <= 0) {
            if (root.bridge && typeof root.bridge.dismiss === "function")
                root.bridge.dismiss(key);
            else if (s && typeof s.removeToast === "function")
                s.removeToast(key);
            return;
        }
        if (s && typeof s.removeToast === "function") s.removeToast(key);
        else root.syncToasts();
        root.queueDismiss(key);
    }

    /// Click on the toast body: invoke the notification's default action when
    /// it has one, otherwise just acknowledge/hide the popup.
    function activateToast(id) {
        var key = String(id);
        var s = root.store;
        root.setToastHover(key, false);
        if (s && typeof s.markSeen === "function") s.markSeen(key);
        var invoked = root.bridge && typeof root.bridge.invokeDefault === "function"
            ? root.bridge.invokeDefault(key) : false;
        if (invoked) {
            root.dismissToast(key);
        } else if (s && typeof s.removeToast === "function") {
            s.removeToast(key);
        }
    }

    function syncToasts() {
        var s = root.store;
        if (root.redacted) {
            // Tear down redacted rows immediately without an exit transition:
            // animating them out would keep protected metadata on screen.
            exitHold.stop();
            if (toastModel.count > 0) toastModel.clear();
            root.heldHeight = 0;
            return;
        }
        var live = [];
        if (root.shellMounted && s && !s.privacyRedacted && s.toasts) {
            var limit = Math.max(1, Math.min(root.maxVisibleToasts,
                s.maxToasts !== undefined && s.maxToasts !== null
                    ? Number(s.maxToasts) : root.maxVisibleToasts));
            live = s.toasts.slice(0, limit);
        }

        var liveKeys = ({});
        for (var i = 0; i < live.length; i++) {
            var candidate = live[i];
            if (candidate && candidate.id !== undefined && candidate.id !== null)
                liveKeys[String(candidate.id)] = true;
        }

        // Retire rows the model dropped. ListView's remove transition plays
        // the OutQuint slide-out; exitHold keeps the surface alive meanwhile.
        var removed = false;
        for (var row = toastModel.count - 1; row >= 0; row--) {
            var rowKey = String(toastModel.get(row).noteId || "");
            if (!liveKeys[rowKey]) {
                root.setToastHover(rowKey, false);
                toastModel.remove(row);
                removed = true;
            }
        }
        if (removed) exitHold.restart();

        // Reconcile order and field updates in place so existing cards keep
        // their delegates (and never replay the entrance animation).
        for (var j = 0; j < live.length; j++) {
            var note = live[j];
            if (!note) continue;
            var key = String(note.id);
            var existing = -1;
            for (var r = 0; r < toastModel.count; r++) {
                if (String(toastModel.get(r).noteId || "") === key) {
                    existing = r;
                    break;
                }
            }
            var values = {
                noteId: key,
                appName: String(note.app_name || "System"),
                appIcon: String(note.app_icon || ""),
                summary: String(note.summary || ""),
                body: String(note.body || ""),
                urgency: String(note.urgency || "normal"),
                timestamp: String(note.timestamp || "")
            };
            if (existing < 0) {
                toastModel.insert(Math.min(j, toastModel.count), values);
                if (s && typeof s.markSeen === "function") s.markSeen(key);
            } else {
                if (existing !== j) toastModel.move(existing, j, 1);
                toastModel.setProperty(j, "appName", values.appName);
                toastModel.setProperty(j, "appIcon", values.appIcon);
                toastModel.setProperty(j, "summary", values.summary);
                toastModel.setProperty(j, "body", values.body);
                toastModel.setProperty(j, "urgency", values.urgency);
                toastModel.setProperty(j, "timestamp", values.timestamp);
            }
        }

        if (toastModel.count > 0) {
            Qt.callLater(function() {
                if (toastModel.count > 0) root.heldHeight = toastList.contentHeight;
            });
        }
    }

    onStoreChanged: {
        toastModel.clear();
        root.heldHeight = 0;
        root.syncToasts();
    }
    Component.onCompleted: root.syncToasts()

    Connections {
        target: root.store
        ignoreUnknownSignals: true
        function onToastsChanged() { root.syncToasts(); }
        function onMaxToastsChanged() { root.syncToasts(); }
        function onPrivacyRedactedChanged() { root.syncToasts(); }
    }

    Connections {
        target: toastList
        function onContentHeightChanged() {
            if (toastModel.count > 0) root.heldHeight = toastList.contentHeight;
        }
    }

    // ── Timers ──
    Timer {
        id: exitHold
        interval: Math.max(1, root.exitDuration + 40)
        repeat: false
    }

    Timer {
        id: dismissTimer
        interval: Math.max(1, root.exitDuration + 24)
        repeat: false
        onTriggered: {
            var ids = root.pendingDismiss;
            root.pendingDismiss = [];
            for (var i = 0; i < ids.length; i++) {
                if (root.bridge && typeof root.bridge.dismiss === "function")
                    root.bridge.dismiss(ids[i]);
            }
        }
    }

    ListModel { id: toastModel }

    ListView {
        id: toastList
        anchors.fill: parent
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        spacing: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
        model: toastModel

        add: Transition {
            NumberAnimation {
                property: "slideOffset"
                from: root.cardWidth
                to: 0
                duration: root.enterDuration
                easing.type: Easing.OutQuint
            }
            NumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                duration: root.enterDuration
                easing.type: Easing.OutQuint
            }
        }

        remove: Transition {
            NumberAnimation {
                property: "slideOffset"
                to: root.cardWidth
                duration: root.exitDuration
                easing.type: Easing.OutQuint
            }
            NumberAnimation {
                property: "opacity"
                to: 0
                duration: root.exitDuration
                easing.type: Easing.OutQuint
            }
        }

        displaced: Transition {
            NumberAnimation {
                property: "y"
                duration: root.exitDuration
                easing.type: Easing.OutQuint
            }
        }

        delegate: Item {
            id: slot
            required property string noteId
            required property string appName
            required property string appIcon
            required property string summary
            required property string body
            required property string urgency
            required property string timestamp

            width: root.cardWidth
            height: card.implicitHeight
            property real slideOffset: 0
            readonly property color accent: urgency === "critical"
                ? Theme.Tokens.stateDanger
                : urgency === "low" ? Theme.Tokens.stateInfo
                : Theme.Tokens.tonalPrimary

            Component.onDestruction: {
                if (slotHover.hovered) root.setToastHover(slot.noteId, false);
            }

            HoverHandler {
                id: slotHover
                onHoveredChanged: root.setToastHover(slot.noteId, hovered)
            }

            Components.NoxGlassCard {
                id: card
                width: parent.width
                height: implicitHeight
                readonly property real cardMargin: Theme.Tokens.scaled(Theme.Tokens.spacingMd)
                implicitHeight: contentLayout.implicitHeight + cardMargin * 2
                cornerRadius: Theme.Tokens.radiusLg
                elevationLevel: Theme.Tokens.elevationOverlay
                tonalColor: Theme.Tokens.surfaceSurfaceContainerHigh
                glassAlpha: Theme.Tokens.glassCardAlpha
                interactive: true
                hovered: slotHover.hovered
                transform: Translate { x: slot.slideOffset }

                // Whole-card click → default action.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    onClicked: root.activateToast(slot.noteId)
                }

                // Urgency stripe.
                Rectangle {
                    anchors.left: parent.left
                    anchors.leftMargin: 1
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: Theme.Tokens.scaled(Theme.Tokens.spacingMd)
                    anchors.bottomMargin: Theme.Tokens.scaled(Theme.Tokens.spacingMd)
                    width: 3
                    radius: 2
                    color: slot.accent
                }

                ColumnLayout {
                    id: contentLayout
                    anchors.fill: parent
                    anchors.margins: card.cardMargin
                    spacing: Theme.Tokens.spacingXs

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingSm

                        Item {
                            Layout.preferredWidth: Theme.Tokens.scaled(24)
                            Layout.preferredHeight: Theme.Tokens.scaled(24)

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.Tokens.radiusPill
                                color: Theme.Tokens.withAlpha(slot.accent, 0.16)

                                Image {
                                    id: toastIconImg
                                    anchors.fill: parent
                                    anchors.margins: Theme.Tokens.scaled(4)
                                    visible: !root.redacted
                                        && root.iconSource(slot.appIcon) !== ""
                                        && status === Image.Ready
                                    source: root.redacted ? "" : root.iconSource(slot.appIcon)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: !toastIconImg.visible
                                    text: slot.urgency === "critical" ? "\uF071" : "\uF0F3"
                                    color: slot.accent
                                    font.family: Theme.Tokens.iconFont
                                    font.pixelSize: Theme.Tokens.scaled(12)
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: slot.appName || "System"
                            color: Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: slot.timestamp !== ""
                            text: slot.timestamp
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }

                        Item {
                            Layout.preferredWidth: Theme.Tokens.scaled(24)
                            Layout.preferredHeight: Theme.Tokens.scaled(24)

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.Tokens.radiusPill
                                color: toastCloseMouse.containsMouse
                                    ? Theme.Tokens.withAlpha(Theme.Tokens.stateHoverOverlay, 0.12)
                                    : "transparent"
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "\uF00D"
                                color: toastCloseMouse.containsMouse
                                    ? Theme.Tokens.textPrimary : Theme.Tokens.textMuted
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.scaled(13)
                            }

                            MouseArea {
                                id: toastCloseMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.dismissToast(slot.noteId)
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.redacted ? "Details hidden" : slot.summary
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodyMedium
                        font.bold: true
                        wrapMode: Text.Wrap
                        visible: text !== ""
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.redacted ? root.redactionReason : slot.body
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        wrapMode: Text.Wrap
                        visible: text !== ""
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
