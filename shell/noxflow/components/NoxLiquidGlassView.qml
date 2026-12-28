import QtQuick
import Quickshell
import Quickshell.Wayland
import "../theme" as Theme

// NoxLiquidGlassView — the live ScreencopyView + ShaderEffect backdrop layer.
//
// Kept in its own file so the Quickshell.Wayland/_Screencopy dependency is only
// resolved when NoxLiquidGlass actually activates it. If the shader or the
// layer fails, Loader reports an error and NoxLiquidGlass keeps its
// NoxGlassCard fallback visible.

Item {
    id: view

    property var captureSource: null
    property int cornerRadius: Theme.Tokens.radiusLg
    // Screen-space crop of the backdrop behind this item. When left at 0 the
    // ScreencopyView covers the item 1:1 (works for full-width surfaces).
    property real backdropX: 0
    property real backdropY: 0
    property real backdropWidth: 0
    property real backdropHeight: 0
    // When the capture source is a ShellScreen, sourceSize gives its extent so
    // the crop coordinates line up with the captured frame.
    property real screenWidth: 0
    property real screenHeight: 0

    // A live capture is expensive (a full-screen buffer every frame), so it
    // only runs while this item is actually visible with non-zero geometry.
    readonly property bool captureActive: view.visible && view.opacity > 0
        && view.width > 0 && view.height > 0
    readonly property real captureWidth: view.backdropWidth > 0 ? view.backdropWidth
        : view.screenWidth > 0 ? view.screenWidth : view.width
    readonly property real captureHeight: view.backdropHeight > 0 ? view.backdropHeight
        : view.screenHeight > 0 ? view.screenHeight : view.height

    clip: true

    ScreencopyView {
        id: shot
        x: -(view.backdropWidth > 0 ? view.backdropX : 0)
        y: -(view.backdropHeight > 0 ? view.backdropY : 0)
        // Zero geometry and a null source while inactive avoids allocating a
        // full-screen FBO for a surface nobody is looking at.
        width: view.captureActive ? view.captureWidth : 0
        height: view.captureActive ? view.captureHeight : 0
        captureSource: view.captureActive ? view.captureSource : null
        live: view.visible && view.opacity > 0 && view.width > 0 && view.height > 0
        paintCursor: false
        // Rendered only through ShaderEffectSource below.
        visible: view.captureActive
    }

    ShaderEffectSource {
        id: snapshot
        sourceItem: view.captureActive ? shot : null
        sourceRect: view.backdropWidth > 0 || view.screenWidth > 0
            ? Qt.rect(view.backdropWidth > 0 ? view.backdropX : 0,
                      view.backdropHeight > 0 ? view.backdropY : 0,
                      view.width, view.height)
            : Qt.rect(0, 0, view.width, view.height)
        live: view.visible && view.opacity > 0 && view.width > 0 && view.height > 0
        hideSource: true
        recursive: false
        smooth: true
        visible: view.captureActive
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent
        visible: view.captureActive
        property variant source: snapshot
        property real itemWidth: view.width
        property real itemHeight: view.height
        property real cornerRadius: view.cornerRadius
        property real edgeWidth: Theme.Tokens.scaled(22)
        property real distortion: Theme.Tokens.scaled(26)
        property real blurAmount: Math.max(1, Theme.Tokens.glassBlur * 0.5)
        property color tint: Theme.Tokens.withAlpha(Theme.Tokens.surfaceBase, 0.30)
        property color rim: Theme.Tokens.glassRimTop
        fragmentShader: "../shaders/noxliquidglass.frag.qsb"
    }
}
