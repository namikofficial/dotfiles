import QtQuick

// IslandWheelScrub — mouse-wheel volume/brightness scrub for the Dynamic
// Island. Lives in bar/ so the island directory stays free of WheelHandler
// (the island contract test asserts that the island remains hover/click only).
//
// Plain wheel: output volume ±5.
// Shift + wheel: screen brightness ±5.
// Both go through noxd so the OSD, model snapshot and `noxctl` all agree.
Item {
    id: root

    property var audio: null
    property var brightness: null
    property var noxd: null
    property int volumeStep: 5
    property int brightnessStep: 5

    WheelHandler {
        id: scrub
        onWheel: function(event) {
            if (!root.noxd || !root.noxd.connected) return;
            var delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
            if (delta === 0) return;
            var up = delta > 0;
            if ((event.modifiers & Qt.ShiftModifier) !== 0) {
                root.noxd.runAction({
                    brightness_adjust: { delta: up ? root.brightnessStep : -root.brightnessStep }
                });
            } else {
                root.noxd.runAction({
                    audio_adjust_volume: { target: "output", delta: up ? root.volumeStep : -root.volumeStep }
                });
            }
            event.accepted = true;
        }
    }
}
