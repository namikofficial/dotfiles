import QtQuick
import "../theme" as Theme
import "." as Local

// Pulsing amber screen-share privacy dot. Shares one capture state with the
// notification privacy redaction so the dot, the pill and the redaction all
// agree.
Local.BarStatusPill {
    id: root

    property var notificationModel: null
    property var noxd: null

    readonly property bool sharingActive: {
        var cache = root.noxd && root.noxd.snapshotCache ? root.noxd.snapshotCache : null;
        if (cache) {
            var provider = cache.pipewire || cache.privacy;
            if (provider && provider.data) {
                var data = provider.data;
                if (data.screen_share_active !== undefined) return !!data.screen_share_active;
                if (data.privacy && data.privacy.screen_share_active !== undefined)
                    return !!data.privacy.screen_share_active;
            }
        }
        return !!(root.notificationModel && root.notificationModel.screenCaptureStatusKnown
            && root.notificationModel.screenCaptureActive);
    }

    visible: root.sharingActive
        || !root.notificationModel
        || !root.notificationModel.screenCaptureStatusKnown
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(30)
    horizontalPadding: Theme.Tokens.scaled(8)
    tooltipText: !root.notificationModel || !root.notificationModel.screenCaptureStatusKnown
        ? "Screen capture status unavailable — notifications are hidden"
        : "Screen capture or sharing is active — notification details are hidden"

    Rectangle {
        width: Theme.Tokens.scaled(8)
        height: Theme.Tokens.scaled(8)
        radius: 4
        color: root.notificationModel && root.notificationModel.screenCaptureStatusKnown
            ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: root.sharingActive
            NumberAnimation { from: 1.0; to: 0.3; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.3; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    Text {
        text: "\uF108"
        color: root.notificationModel && root.notificationModel.screenCaptureStatusKnown
            ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted
        font.family: Theme.Tokens.iconFont
        font.pixelSize: Theme.Tokens.typographyLabelMedium
    }
}
