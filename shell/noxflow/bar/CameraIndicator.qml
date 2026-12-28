import QtQuick
import "../theme" as Theme
import "." as Local

// Pulsing amber camera privacy dot. Reads noxd's PipeWire privacy snapshot;
// no idle timer or pw-dump probe runs in the shell.
Local.BarStatusPill {
    id: root

    visible: root.cameraInUse
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(30)
    horizontalPadding: Theme.Tokens.scaled(8)
    tooltipText: "Camera in use"

    property var noxd: null

    function noxdData() {
        var cache = root.noxd && root.noxd.snapshotCache ? root.noxd.snapshotCache : null;
        if (!cache) return null;
        var provider = cache.pipewire || cache.privacy;
        if (!provider || !provider.data) return null;
        return provider.data;
    }

    readonly property bool cameraInUse: {
        var data = root.noxdData();
        if (!data) return false;
        if (data.camera_active !== undefined) return !!data.camera_active;
        if (data.privacy && data.privacy.camera_active !== undefined) return !!data.privacy.camera_active;
        return false;
    }

    Rectangle {
        width: Theme.Tokens.scaled(8)
        height: Theme.Tokens.scaled(8)
        radius: 4
        color: Theme.Tokens.stateWarning
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: root.cameraInUse
            NumberAnimation { from: 1.0; to: 0.3; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.3; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    Text {
        text: "\uF03D"
        color: Theme.Tokens.stateWarning
        font.family: Theme.Tokens.iconFont
        font.pixelSize: Theme.Tokens.typographyLabelMedium
    }
}
