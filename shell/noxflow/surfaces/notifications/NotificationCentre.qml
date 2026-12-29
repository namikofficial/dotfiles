// NotificationCentre — notification drawer. Super+N.
// Groups by app, DND toggle, history, clear all, inline actions.

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import "../../theme" as Theme
import "../../components" as Components
import "NotificationGrouping.js" as Grouping

Item {
    id: root
    property var screen
    required property var noxd; required property var notifModel; required property var morphRegistry
    // The bridge owns the live set on the bus; the model is only the
    // shell-side presentation of it. Dismissals and "clear" must go
    // through the bridge so the sending application is actually told.
    required property var bridge

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress { NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType } }

    property bool showHistory: false

    /// Copy an OTP to the Wayland clipboard and dismiss its notification.
    function copyOtp(otp) {
        var code = String(otp || "");
        if (!/^[0-9]{4,8}$/.test(code)) return;
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", code]);
    }

    /// Click-to-focus routing for long-cmd-notify: bring the terminal that
    /// owns the long command back into focus on its workspace.
    function focusLongCmdTerminal() {
        Quickshell.execDetached(["sh", "-c",
            "hyprctl dispatch focuswindow class:kitty >/dev/null 2>&1 "
            + "|| hyprctl dispatch focuswindow class:foot >/dev/null 2>&1 "
            + "|| hyprctl dispatch focuswindow class:Alacritty >/dev/null 2>&1 || true"]);
    }

    readonly property var currentItems: root.showHistory
        ? (notifModel.history || [])
        : (notifModel.notifications || [])
    // Newest → oldest for layout: the model (and history) already publish
    // newest-first, so the newest notification stays at the top and in view.
    readonly property var displayItems: root.currentItems || []
    readonly property var groupedItems: notifModel.privacyRedacted
        ? []
        : Grouping.groupByApp(root.displayItems)
    readonly property bool isEmpty: notifModel.privacyRedacted || currentItems.length === 0

    readonly property string protectionReason: notifModel.redactionReason || ""
    // Unread is seen-state only; retained counts every item kept in the
    // selected list, including notifications that were seen but not cleared.
    readonly property int retainedItems: root.currentItems.length
    readonly property int unreadItems: {
        var count = Number(notifModel.countUnread(root.currentItems)) || 0;
        return Math.max(0, Math.min(root.retainedItems, count));
    }
    readonly property int seenItems: Math.max(0, root.retainedItems - root.unreadItems)

    readonly property string headerSubtitle: {
        if (notifModel.privacyRedacted) {
            return root.protectionReason !== "" ? root.protectionReason : "Protected";
        }
        if (root.showHistory) {
            if (root.retainedItems === 0) return "";
            return root.unreadItems > 0
                ? root.unreadItems + " unread · " + root.retainedItems + " retained"
                : root.retainedItems + " retained";
        }
        if (notifModel.dnd) {
            return root.retainedItems > 0
                ? "Do Not Disturb on · " + root.retainedItems + " retained"
                : "Do Not Disturb on";
        }
        if (root.retainedItems === 0) return "";
        var parts = [root.unreadItems + " unread"];
        if (root.seenItems > 0) parts.push(root.seenItems + " seen");
        parts.push(root.retainedItems + " retained");
        return parts.join(" · ");
    }

    readonly property real headerHeight: headerRow.implicitHeight
    readonly property real controlsHeight: controlsRow.visible
        ? controlsRow.implicitHeight + Theme.Tokens.spacingMd : 0
    readonly property real dividerHeight: dividerItem.implicitHeight + Theme.Tokens.spacingMd
    // Fixed viewport height while populated: arrivals and dismissals scroll
    // inside the list instead of resizing the panel and moving cards around.
    readonly property real listViewportHeight: Theme.Tokens.scaled(360)
    readonly property real bodyPreferredHeight: root.isEmpty
        ? Math.max(Theme.Tokens.scaled(140), emptyState.implicitHeight + Theme.Tokens.scaled(28))
        : root.listViewportHeight
    readonly property real preferredHeight: Math.ceil(
        Theme.Tokens.spacingLg * 2
        + headerHeight
        + Theme.Tokens.spacingMd
        + controlsHeight
        + dividerHeight
        + bodyPreferredHeight
    )

    function scrollToTop() {
        if (!listFlickable) return;
        listFlickable.contentY = 0;
    }

    // Right-side panel
    implicitWidth: Theme.Tokens.scaled(420)
    implicitHeight: preferredHeight
    anchors.fill: parent
    visible: lifecycle.active

    Connections {
        target: lifecycle
        function onOpened() {
            showHistory = false;
            Qt.callLater(root.scrollToTop);
        }
    }

    FocusScope { id: focusRoot; focus: lifecycle.interactive && !notifModel.privacyRedacted; anchors.fill: parent; Keys.onEscapePressed: lifecycle.requestClose("escape") }

    // Panel
    Rectangle {
        anchors.fill: parent; radius: Theme.Tokens.radiusXl
        color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh)
        border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha)
        border.width: 1
        opacity: root.openProgress
        scale: 0.9 + 0.1 * root.openProgress
        transformOrigin: Item.TopRight

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingMd

            // Header
            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: notifModel.privacyRedacted ? "Notifications hidden" : (root.showHistory ? "History" : "Notifications")
                        color: Theme.Tokens.textPrimary
                        font.pixelSize: Theme.Tokens.typographyTitleLarge
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.bold: true
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: root.headerSubtitle !== ""
                        text: root.headerSubtitle
                        color: notifModel.dnd && !root.showHistory && !notifModel.privacyRedacted
                            ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }

                Components.TextButton {
                    text: "Clear"
                    accessibleName: root.showHistory ? "Clear notification history" : "Clear notifications"
                    visible: !notifModel.privacyRedacted && ((!root.showHistory && notifModel.notifications.length > 0) || (root.showHistory && notifModel.history.length > 0))
                    onClicked: root.showHistory ? notifModel.clearHistory() : root.bridge.closeAll()
                }
                Components.IconButton {
                    iconText: "\uF00D"
                    accessibleName: "Close"
                    onClicked: lifecycle.requestClose("closeButton")
                }
            }

            // Segmented tabs + quiet DND switch
            RowLayout {
                id: controlsRow
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingMd
                visible: !notifModel.privacyRedacted

                Rectangle {
                    id: tabTrack
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
                    radius: Theme.Tokens.radiusPill
                    color: Theme.Tokens.surfaceSurfaceContainer
                    border.color: Theme.Tokens.outlineSubtle
                    border.width: 1

                    readonly property int tabInset: Theme.Tokens.scaled(3)
                    readonly property int tabSpacing: Theme.Tokens.scaled(2)
                    readonly property real tabWidth: Math.max(0, (width - tabInset * 2 - tabSpacing) / 2)

                    Components.NoxMotion {
                        anchors.fill: parent
                        itemCount: 2
                        activeIndex: root.showHistory ? 1 : 0
                        itemWidth: tabTrack.tabWidth
                        itemHeight: Math.max(0, tabTrack.height - tabTrack.tabInset * 2)
                        itemSpacing: tabTrack.tabSpacing
                        inset: tabTrack.tabInset
                        pillColor: Theme.Tokens.tonalPrimaryContainer
                        pillBorderColor: Theme.Tokens.tonalPrimary
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.Tokens.scaled(3)
                        spacing: Theme.Tokens.scaled(2)

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.Tokens.radiusPill
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: "Active notifications tab, "
                                + notifModel.notifications.length + " retained"
                            color: "transparent"
                            border.color: activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                            border.width: activeFocus ? 1 : 0
                            Text {
                                anchors.centerIn: parent
                                text: "Active · " + notifModel.notifications.length + " retained"
                                color: !root.showHistory ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelMedium
                                font.bold: !root.showHistory
                            }
                            TapHandler {
                                onTapped: {
                                    root.showHistory = false;
                                    parent.forceActiveFocus();
                                    Qt.callLater(root.scrollToTop);
                                }
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            Keys.onReturnPressed: root.showHistory = false
                            Keys.onSpacePressed: root.showHistory = false
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.Tokens.radiusPill
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: "Notification history tab, "
                                + notifModel.history.length + " retained"
                            color: "transparent"
                            border.color: activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                            border.width: activeFocus ? 1 : 0
                            Text {
                                anchors.centerIn: parent
                                text: "History · " + notifModel.history.length + " retained"
                                color: root.showHistory ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelMedium
                                font.bold: root.showHistory
                            }
                            TapHandler {
                                onTapped: {
                                    root.showHistory = true;
                                    parent.forceActiveFocus();
                                    Qt.callLater(root.scrollToTop);
                                }
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            Keys.onReturnPressed: root.showHistory = true
                            Keys.onSpacePressed: root.showHistory = true
                        }
                    }
                }

                RowLayout {
                    spacing: Theme.Tokens.spacingXs
                    Text {
                        text: "DND"
                        color: notifModel.dnd ? Theme.Tokens.stateWarning : Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelMedium
                        font.bold: notifModel.dnd
                    }
                    Components.Toggle {
                        accessibleName: "Do Not Disturb"
                        checked: notifModel.dnd
                        onToggled: notifModel.toggleDnd()
                    }
                }
            }

            Components.Divider {
                id: dividerItem
                Layout.fillWidth: true
            }

            // List area — fixed-height scrollable viewport.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: root.bodyPreferredHeight
                Layout.minimumHeight: root.bodyPreferredHeight
                Layout.maximumHeight: root.bodyPreferredHeight
                clip: true

                ColumnLayout {
                    id: emptyState
                    anchors.centerIn: parent
                    width: parent.width - Theme.Tokens.scaled(24)
                    spacing: Theme.Tokens.spacingXs
                    visible: root.isEmpty

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: Theme.Tokens.scaled(42)
                        Layout.preferredHeight: Theme.Tokens.scaled(42)
                        Layout.bottomMargin: Theme.Tokens.spacingXs
                        radius: Theme.Tokens.radiusPill
                        color: Theme.Tokens.surfaceSurfaceContainer
                        border.color: Theme.Tokens.outlineSubtle
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: notifModel.privacyRedacted ? "\uF023"
                                : (root.showHistory ? "\uF1DA" : (notifModel.dnd ? "\uF1F6" : "\uF0F3"))
                            color: notifModel.dnd && !root.showHistory && !notifModel.privacyRedacted
                                ? Theme.Tokens.stateWarning : Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.scaled(16)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: notifModel.privacyRedacted ? "Details hidden"
                            : (root.showHistory ? "No history yet"
                            : (notifModel.dnd ? "Do Not Disturb is on" : "You’re all caught up"))
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Text {
                        Layout.fillWidth: true
                        text: notifModel.privacyRedacted
                            ? "Notification content is protected"
                                + (root.protectionReason !== "" ? " — " + root.protectionReason : "") + "."
                            : (root.showHistory ? "Dismissed notifications will appear here."
                            : (notifModel.dnd ? "Incoming alerts are silenced and saved to History." : "New notifications will appear here."))
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                Flickable {
                    id: listFlickable
                    anchors.fill: parent
                    clip: true
                    visible: !root.isEmpty
                    contentWidth: width
                    contentHeight: listCol.implicitHeight + Theme.Tokens.spacingXs
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: Components.NoxScrollBar {
                        id: notifScrollBar
                        policy: ScrollBar.AsNeeded
                    }

                    Column {
                        id: listCol
                        width: listFlickable.width
                            - (listFlickable.contentHeight > listFlickable.height
                                ? Theme.Tokens.scaled(8) : 0)
                        spacing: Theme.Tokens.spacingMd

                        Repeater {
                            model: root.groupedItems
                            delegate: Column {
                                id: groupCol
                                required property var modelData
                                readonly property var groupData: modelData
                                width: listCol.width
                                spacing: Theme.Tokens.spacingXs

                                RowLayout {
                                    width: groupCol.width
                                    visible: groupData.count > 1
                                    spacing: Theme.Tokens.spacingXs

                                    Text {
                                        text: String(groupData.appName || "System").toUpperCase()
                                        color: Theme.Tokens.textMuted
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: true
                                        font.letterSpacing: 0.8
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: countBadgeText.implicitWidth + Theme.Tokens.scaled(12)
                                        Layout.preferredHeight: Theme.Tokens.scaled(18)
                                        radius: Theme.Tokens.radiusPill
                                        color: Theme.Tokens.surfaceSurfaceContainer
                                        border.color: Theme.Tokens.outlineSubtle
                                        border.width: 1
                                        Text {
                                            id: countBadgeText
                                            anchors.centerIn: parent
                                            text: String(groupData.count)
                                            color: Theme.Tokens.textSecondary
                                            font.family: Theme.Tokens.typographyFontFamily
                                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            font.bold: true
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        visible: !root.showHistory
                                        text: "Dismiss app group"
                                        color: Theme.Tokens.tonalPrimary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: true
                                        TapHandler {
                                            onTapped: {
                                                var items = groupData.items || [];
                                                for (var i = 0; i < items.length; i++) {
                                                    root.bridge.dismiss(items[i].id);
                                                }
                                            }
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    }
                                }

                                Repeater {
                                    model: groupData.items
                                    delegate: Column {
                                        id: noteWrap
                                        required property var modelData
                                        readonly property string otp: root.showHistory ? ""
                                            : Grouping.extractOtp(modelData)
                                        readonly property bool longCmd: !root.showHistory
                                            && Grouping.isLongCmdNotification(modelData)
                                        width: groupCol.width
                                        spacing: Theme.Tokens.spacingXs

                                        Components.NotificationItem {
                                            notification: noteWrap.modelData
                                            width: noteWrap.width
                                            privacyRedacted: notifModel.privacyRedacted
                                            redactionReason: root.protectionReason
                                            isHistory: root.showHistory
                                            onActivated: function(notif) {
                                                if (!notif || !root.bridge) return;
                                                if (typeof notifModel.markSeen === "function")
                                                    notifModel.markSeen(notif.id);
                                                // The spec's default action is "default"; only
                                                // dismiss when the sender actually exposed one.
                                                var invoked = typeof root.bridge.invokeDefault === "function"
                                                    ? root.bridge.invokeDefault(notif.id) : false;
                                                if (invoked && typeof root.bridge.dismiss === "function")
                                                    root.bridge.dismiss(notif.id);
                                            }
                                            onDismissed: root.showHistory
                                                ? notifModel.removeFromHistory(noteWrap.modelData.id)
                                                : root.bridge.dismiss(noteWrap.modelData.id)
                                            onActionInvoked: function(notif, actionId) {
                                                if (actionId === "dismiss") {
                                                    root.bridge.dismiss(notif.id);
                                                    return;
                                                }
                                                // A real action goes to the sending
                                                // application, not to the shell's store.
                                                root.bridge.invoke(notif.id, actionId);
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            width: noteWrap.width
                                            spacing: Theme.Tokens.spacingXs
                                            visible: !notifModel.privacyRedacted
                                                && (noteWrap.otp !== "" || noteWrap.longCmd)

                                            Components.TextButton {
                                                visible: noteWrap.otp !== ""
                                                text: "Copy OTP " + noteWrap.otp
                                                accessibleName: "Copy one-time code " + noteWrap.otp
                                                onClicked: {
                                                    root.copyOtp(noteWrap.otp);
                                                    root.bridge.dismiss(noteWrap.modelData.id);
                                                }
                                            }
                                            Components.TextButton {
                                                visible: noteWrap.longCmd
                                                text: "Focus Terminal"
                                                accessibleName: "Focus the terminal running the long command"
                                                onClicked: {
                                                    root.focusLongCmdTerminal();
                                                    root.close();
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    function toggle() { lifecycle.toggle(); }
    function open() { lifecycle.open(); }
    function close() { lifecycle.requestClose("close"); }
}
