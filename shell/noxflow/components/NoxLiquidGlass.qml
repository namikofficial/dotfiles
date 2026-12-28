import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../theme" as Theme

// NoxLiquidGlass — Contract A refractive Liquid Glass surface with instant
// fallback.
//
//   liquid  — ScreencopyView backdrop + reflactive ShaderEffect (.qsb)
//   frosted — NoxGlassCard with stronger blur/opacity tokens
//   solid   — NoxGlassCard with fully opaque surface colours
//
// If the compiled shader asset is missing, no capture source is supplied, or
// the ScreencopyView module cannot be loaded, the NoxGlassCard fallback is
// shown and no QML error escapes to the console.

Item {
    id: root

    default property alias content: contentLayer.data

    // ── Configuration ──
    property var captureSource: null
    property color tint: Theme.Tokens.surfaceBase
    property int cornerRadius: Theme.Tokens.radiusLg
    property int elevationLevel: Theme.Tokens.elevationMedium
    property bool interactive: false
    property bool hovered: false
    property bool pressed: false
    property string mode: Theme.Tokens.glassMode
    property real backdropX: 0
    property real backdropY: 0
    property real backdropWidth: 0
    property real backdropHeight: 0
    property real screenWidth: 0
    property real screenHeight: 0
    property real glassAlpha: -1

    readonly property string shaderPath: {
        var url = String(Qt.resolvedUrl("../shaders/noxliquidglass.frag.qsb"));
        if (url.indexOf("file://") === 0) url = url.slice(7);
        return decodeURIComponent(url);
    }

    property bool shaderAvailable: false
    readonly property bool liquidRequested: root.mode === "liquid"
        && root.captureSource !== null && !Theme.Tokens.reducedMotion
    readonly property bool liquidActive: root.liquidRequested && root.shaderAvailable

    FileView {
        id: shaderProbe
        path: root.shaderPath
        watchChanges: false
        preload: true
        printErrors: false
        onLoaded: root.shaderAvailable = true
        onLoadFailed: function(error) { root.shaderAvailable = false; }
    }

    // ── Fallback / frosted / solid card ──
    NoxGlassCard {
        anchors.fill: parent
        visible: !root.liquidActive
        tonalColor: root.tint
        cornerRadius: root.cornerRadius
        elevationLevel: root.elevationLevel
        interactive: root.interactive
        hovered: root.hovered
        pressed: root.pressed
        showShadow: root.mode !== "solid"
        glassAlpha: root.glassAlpha >= 0
            ? root.glassAlpha
            : root.mode === "solid"
                ? 1.0
                : root.mode === "frosted"
                    ? Math.min(0.98, Theme.Tokens.glassCardAlpha + 0.06)
                    : Theme.Tokens.glassCardAlpha
    }

    // ── Liquid backdrop layer ──
    Loader {
        id: liquidLoader
        anchors.fill: parent
        active: root.liquidActive
        visible: root.liquidActive
        source: root.liquidActive ? "NoxLiquidGlassView.qml" : ""
        onStatusChanged: {
            // A missing module or a shader load failure must never surface as a
            // hard error: the glass card above stays visible instead.
            if (status === Loader.Error) root.shaderAvailable = false;
        }

        Binding { target: liquidLoader.item; property: "captureSource"; value: root.captureSource; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "cornerRadius"; value: root.cornerRadius; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "backdropX"; value: root.backdropX; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "backdropY"; value: root.backdropY; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "backdropWidth"; value: root.backdropWidth; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "backdropHeight"; value: root.backdropHeight; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "screenWidth"; value: root.screenWidth; when: liquidLoader.item !== null }
        Binding { target: liquidLoader.item; property: "screenHeight"; value: root.screenHeight; when: liquidLoader.item !== null }
    }

    // Clipped content above the glass body.
    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: "transparent"
        // The liquid view clips itself; the card handles its own rounding.
        clip: root.liquidActive
    }

    Item {
        id: contentLayer
        anchors.fill: parent
        z: 2
    }
}
