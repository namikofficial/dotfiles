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

    clip: true

    ScreencopyView {
        id: shot
        x: -(view.backdropWidth > 0 ? view.backdropX : 0)
        y: -(view.backdropHeight > 0 ? view.backdropY : 0)
        width: view.backdropWidth > 0 ? view.backdropWidth
            : view.screenWidth > 0 ? view.screenWidth : view.width
        height: view.backdropHeight > 0 ? view.backdropHeight
            : view.screenHeight > 0 ? view.screenHeight : view.height
        captureSource: view.captureSource
        live: true
        paintCursor: false
        // Rendered only through ShaderEffectSource below.
        visible: true
    }

    ShaderEffectSource {
        id: snapshot
        sourceItem: shot
        sourceRect: view.backdropWidth > 0 || view.screenWidth > 0
            ? Qt.rect(view.backdropWidth > 0 ? view.backdropX : 0,
                      view.backdropHeight > 0 ? view.backdropY : 0,
                      view.width, view.height)
            : Qt.rect(0, 0, view.width, view.height)
        live: true
        hideSource: true
        recursive: false
        smooth: true
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent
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
