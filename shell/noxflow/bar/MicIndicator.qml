import QtQuick
import "../theme" as Theme
import "." as Local

// MicIndicator.qml — pulsing amber privacy dot while an application captures
// the microphone. Reads noxd's PipeWire privacy snapshot; the shell runs no
// timer or external process probe for this state.
Local.BarStatusPill {
    id: root

    visible: root.micInUse
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(30)
    horizontalPadding: Theme.Tokens.scaled(8)
    tooltipText: "Microphone in use" + (root.captureNames.length > 0 ? " by " + root.captureNames.join(", ") : "")

    property var noxd: null

    function noxdData() {
        var cache = root.noxd && root.noxd.snapshotCache ? root.noxd.snapshotCache : null;
        if (!cache) return null;
        var provider = cache.pipewire || cache.privacy || cache.audio;
        if (!provider || !provider.data) return null;
        return provider.data;
    }

    readonly property bool micInUse: {
        var data = root.noxdData();
        if (!data) return false;
        if (data.mic_active !== undefined) return !!data.mic_active;
        if (data.privacy && data.privacy.mic_active !== undefined) return !!data.privacy.mic_active;
        return false;
    }

    readonly property var captureNames: {
        var data = root.noxdData();
        if (!data || !Array.isArray(data.streams)) return [];
        var names = [];
        for (var i = 0; i < data.streams.length; i++) {
            var stream = data.streams[i];
            if (!stream || String(stream.direction) !== "input") continue;
            var label = String(stream.application || stream.app || stream.name || "").trim();
            if (label !== "" && names.indexOf(label) < 0) names.push(label);
        }
        return names;
    }

    Rectangle {
        width: Theme.Tokens.scaled(8)
        height: Theme.Tokens.scaled(8)
        radius: 4
        color: Theme.Tokens.stateWarning
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: root.micInUse
            NumberAnimation { from: 1.0; to: 0.3; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.3; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    Text {
        text: "\uF130"
        color: Theme.Tokens.stateWarning
        font.family: Theme.Tokens.iconFont
        font.pixelSize: Theme.Tokens.typographyLabelMedium
    }
}
