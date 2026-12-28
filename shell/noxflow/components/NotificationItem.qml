// NotificationItem — single notification card.
//
// Swipe-to-dismiss is locked to the horizontal axis so it never fights the
// centre's vertical scrolling: dragging past 140px (or pressing Delete)
// plays a crisp 180ms OutQuint exit, instant under reduced motion.

import QtQuick
import QtQuick.Layouts
import "../theme" as Theme

FocusScope {
    id: root

    required property var notification
    property bool hovered: false
    property bool privacyRedacted: false
    property string redactionReason: ""
    property bool isHistory: false

    signal dismissed(var notification)
    signal actionInvoked(var notification, string actionId)
    signal activated(var notification)

    function hasImagePath(raw) {
        if (!raw) return false;
        var s = String(raw).trim();
        return s.indexOf("file://") === 0 || s.indexOf("/") === 0;
    }

    function iconSource(raw) {
        if (!hasImagePath(raw)) return "";
        var s = String(raw).trim();
        return s.indexOf("file://") === 0 ? s : "file://" + s;
    }

    function shortGlyph(raw) {
        if (!raw) return "";
        var s = String(raw).trim();
        if (s === "" || s.indexOf("/") >= 0) return "";
        return s.length <= 2 ? s : "";
    }

    // The content margin is named so the card can measure itself without
    // referring to the layout's *height*.
    readonly property int contentMargin: Theme.Tokens.scaled(Theme.Tokens.spacingMd)
    readonly property real dismissThreshold: Theme.Tokens.scaled(140)
    // motionContentEnter is 180ms; Tokens.duration() collapses it to 0 when
    // reduced motion is enabled.
    readonly property int dismissDuration: Theme.Tokens.duration(Theme.Tokens.motionContentEnter)
    readonly property int returnDuration: Theme.Tokens.duration(Theme.Tokens.motionHover)
    readonly property string redactedSummary: root.redactionReason !== ""
        ? "Details hidden — " + root.redactionReason
        : "Details hidden"
    readonly property string redactedDescription: root.redactionReason !== ""
        ? "Details hidden — " + root.redactionReason
        : "Notification details are hidden"

    // ── Horizontal drag state ──
    property real dragOffset: 0
    property real dragStartOffset: 0
    property bool dragging: false
    property bool dismissing: false
    property real dismissTargetX: 0

    function returnToRest() {
        if (Theme.Tokens.reducedMotion) {
            root.dragOffset = 0;
            return;
        }
        returnAnimation.restart();
    }

    function finishDismiss() {
        if (!root.dismissing) return;
        root.dismissed(root.notification);
    }

    function dismiss() {
        if (root.dismissing) return;
        root.dragging = false;
        root.dismissing = true;
        if (root.dismissDuration <= 0) {
            root.finishDismiss();
            return;
        }
        root.dismissTargetX = root.dragOffset < 0
            ? -(root.width + Theme.Tokens.scaled(48))
            : (root.width + Theme.Tokens.scaled(48));
        dismissAnimation.restart();
    }

    implicitWidth: parent ? parent.width : Theme.Tokens.scaled(360)
    // layout.implicitHeight, not layout.height: the layout is
    // `anchors.fill: parent`, so its height is this card's height — reading it
    // here is a circular binding that resolves to 0.
    implicitHeight: layout.implicitHeight + contentMargin * 2

    activeFocusOnTab: true

    Accessible.role: Accessible.Notification
    Accessible.name: privacyRedacted
        ? "Notification details hidden" + (redactionReason !== "" ? ": " + redactionReason : "")
        : (notification.summary || "") + " " + (notification.body || "")
    Accessible.description: privacyRedacted
        ? root.redactedDescription
        : "Notification from " + (notification.app_name || "System")

    transform: Translate { x: root.dragOffset }

    ParallelAnimation {
        id: dismissAnimation
        NumberAnimation {
            target: root
            property: "dragOffset"
            to: root.dismissTargetX
            duration: root.dismissDuration
            easing.type: Easing.OutQuint
        }
        NumberAnimation {
            target: root
            property: "opacity"
            to: 0
            duration: root.dismissDuration
            easing.type: Easing.OutQuint
        }
        onFinished: root.finishDismiss()
    }

    NumberAnimation {
        id: returnAnimation
        target: root
        property: "dragOffset"
        to: 0
        duration: root.returnDuration
        easing.type: Easing.OutQuint
    }

    // Horizontal-only drag. yAxis disabled means a vertical scroll gesture
    // belongs entirely to the parent Flickable.
    DragHandler {
        id: dragHandler
        target: null
        acceptedButtons: Qt.LeftButton
        xAxis.enabled: true
        yAxis.enabled: false
        onActiveChanged: {
            if (dragHandler.active) {
                if (root.dismissing) return;
                root.dragging = true;
                root.dragStartOffset = root.dragOffset;
                dismissAnimation.stop();
                returnAnimation.stop();
            } else if (root.dragging) {
                root.dragging = false;
                if (Math.abs(root.dragOffset) >= root.dismissThreshold) root.dismiss();
                else root.returnToRest();
            }
        }
        onActiveTranslationChanged: {
            if (root.dismissing || !root.dragging) return;
            root.dragOffset = root.dragStartOffset + dragHandler.activeTranslation.x;
        }
    }

    // ── Urgency border ──
    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 3
        radius: 2
        color: notification.urgency === "critical" ? Theme.Tokens.stateDanger
             : notification.urgency === "low" ? Theme.Tokens.stateInfo
             : Theme.Tokens.tonalPrimary
    }

    Rectangle {
        id: card
        anchors.fill: parent
        anchors.leftMargin: 3
        radius: Theme.Tokens.radiusMd
        color: root.hovered ? Theme.Tokens.surfaceSurfaceContainerHighest
                           : Theme.Tokens.surfaceSurfaceContainer
        border.color: root.activeFocus ? Theme.Tokens.outlineFocus : Theme.Tokens.outlineSubtle
        border.width: root.activeFocus ? 2 : 1

        // Card activation (default action). Child MouseAreas on the close and
        // action controls sit above this and consume their own clicks.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: {
                if (!root.privacyRedacted) root.activated(root.notification);
            }
        }

        ColumnLayout {
            id: layout
            anchors.fill: parent
            anchors.margins: root.contentMargin
            spacing: Theme.Tokens.spacingXs

            // Header: app icon + name + timestamp + close
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm

                Item {
                    Layout.preferredWidth: Theme.Tokens.scaled(18)
                    Layout.preferredHeight: Theme.Tokens.scaled(18)

                    Image {
                        id: appIconImg
                        anchors.fill: parent
                        visible: !root.privacyRedacted
                            && root.iconSource(root.notification.app_icon) !== ""
                            && status === Image.Ready
                        source: root.privacyRedacted ? "" : root.iconSource(root.notification.app_icon)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !appIconImg.visible
                        readonly property string customGlyph: !root.privacyRedacted
                            ? root.shortGlyph(root.notification.app_icon) : ""
                        text: root.privacyRedacted ? "\uF023"
                            : (customGlyph !== "" ? customGlyph : "\uF0F3")
                        color: root.notification.urgency === "critical"
                            ? Theme.Tokens.stateDanger : Theme.Tokens.tonalPrimary
                        font.family: customGlyph !== "" ? Theme.Tokens.typographyFontFamily
                            : Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.scaled(13)
                    }
                }

                Text {
                    text: root.privacyRedacted ? "Notification" : (root.notification.app_name || "System")
                    color: Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: true
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                Text {
                    visible: text !== ""
                    text: root.privacyRedacted ? "" : (root.notification.timestamp || "")
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }

                Item {
                    id: closeButton
                    Layout.preferredWidth: Theme.Tokens.scaled(24)
                    Layout.preferredHeight: Theme.Tokens.scaled(24)

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.Tokens.radiusPill
                        color: closeMouse.containsMouse
                            ? Theme.Tokens.withAlpha(Theme.Tokens.stateHoverOverlay, 0.12)
                            : "transparent"
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "\uF00D"
                        color: closeMouse.containsMouse ? Theme.Tokens.textPrimary
                            : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.scaled(13)
                    }

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dismiss()
                    }
                }
            }

            // Summary
            Text {
                text: root.privacyRedacted
                    ? root.redactedSummary
                    : (root.notification.summary || "")
                color: Theme.Tokens.textPrimary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyBodyMedium
                font.bold: true
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                visible: text !== ""
            }

            // Body
            Text {
                text: root.privacyRedacted ? "" : (root.notification.body || "")
                color: Theme.Tokens.textSecondary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyBodySmall
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                visible: text !== ""
                maximumLineCount: 3
                elide: Text.ElideRight
            }

            // Inline action buttons
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.Tokens.spacingXs
                spacing: Theme.Tokens.spacingXs
                visible: !root.isHistory && !root.privacyRedacted && root.notification.actions
                    && root.notification.actions.length > 0

                Repeater {
                    model: notification.actions
                    delegate: Rectangle {
                        id: actionButton
                        required property var modelData
                        readonly property string actionId: typeof modelData === "string"
                            ? modelData : (modelData.id || modelData)
                        implicitHeight: Theme.Tokens.scaled(28)
                        implicitWidth: actionLabel.implicitWidth + Theme.Tokens.scaled(20)
                        Layout.preferredHeight: implicitHeight
                        Layout.preferredWidth: implicitWidth
                        radius: Theme.Tokens.radiusPill
                        color: actionMouse.containsMouse
                            ? Theme.Tokens.surfaceSurfaceContainerHighest
                            : Theme.Tokens.surfaceSurfaceVariant
                        border.color: Theme.Tokens.outlineSubtle
                        border.width: 1

                        Text {
                            id: actionLabel
                            anchors.centerIn: parent
                            text: typeof modelData === "string"
                                ? modelData : (modelData.label || modelData.id || modelData)
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                        }

                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.actionInvoked(root.notification, actionButton.actionId)
                        }
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    HoverHandler { onHoveredChanged: root.hovered = hovered }

    // Delete dismisses the focused card. Escape is deliberately NOT handled
    // here so it reaches NotificationCentre's FocusScope and closes the panel.
    Keys.onDeletePressed: root.dismiss()
    Keys.onReturnPressed: {
        if (!root.privacyRedacted) root.activated(root.notification);
    }
}
