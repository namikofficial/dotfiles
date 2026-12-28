import QtQuick
import "../theme" as Theme

// NoxMotion — the shell's shared motion vocabulary and sliding tab pill.
//
// Surfaces and controls read the hover/press tokens from here instead of
// carrying their own scale/duration literals. List delegates use
// `delayFor(index)` for the Contract A 15ms/item stagger, and segmented tabs
// can place one NoxMotion indicator behind their labels for a sliding active
// pill instead of repainting each tab's background.

Item {
    id: root

    // ── Shared hover / press tokens ──
    readonly property real hoverScale: 1.03
    readonly property real pressScale: 0.96
    readonly property int hoverDuration: Theme.Tokens.duration(Theme.Tokens.motionHover)
    readonly property int pressDuration: Theme.Tokens.duration(Theme.Tokens.motionMicro)
    readonly property int enterDuration: Theme.Tokens.duration(Theme.Tokens.motionContentEnter)
    readonly property int staggerMs: 15

    /// Staggered list entrance delay for item `index`.
    function delayFor(index) {
        return Math.max(0, Math.round(Number(index) || 0)) * root.staggerMs;
    }
    /// Total duration of a staggered entrance at `index`.
    function enterDurationFor(index) {
        return root.enterDuration + root.delayFor(index);
    }

    // ── Sliding active-tab pill indicator ──
    property int itemCount: 0
    property int activeIndex: 0
    property real itemWidth: 0
    property real itemHeight: 0
    property real itemSpacing: Theme.Tokens.scaled(2)
    property real inset: Theme.Tokens.scaled(3)
    property color pillColor: Theme.Tokens.tonalPrimaryContainer
    property color pillBorderColor: Theme.Tokens.tonalPrimary
    readonly property int clampedIndex: root.itemCount > 0
        ? Math.max(0, Math.min(root.itemCount - 1, Math.round(root.activeIndex)))
        : 0
    readonly property bool pillActive: root.itemCount > 0 && root.itemWidth > 0 && root.itemHeight > 0
    visible: root.pillActive
    implicitWidth: root.pillActive
        ? root.itemCount * root.itemWidth + Math.max(0, root.itemCount - 1) * root.itemSpacing + root.inset * 2
        : 0
    implicitHeight: root.pillActive ? root.itemHeight + root.inset * 2 : 0

    Rectangle {
        id: slug
        visible: root.pillActive
        x: root.inset + root.clampedIndex * (root.itemWidth + root.itemSpacing)
        y: root.inset
        width: root.itemWidth
        height: root.itemHeight
        radius: Theme.Tokens.radiusPill
        color: root.pillColor
        border.color: root.pillBorderColor
        border.width: 1

        Behavior on x {
            enabled: !Theme.Tokens.reducedMotion
            NumberAnimation { duration: Theme.Tokens.duration(Theme.Tokens.motionSurface); easing.type: Easing.OutQuint }
        }
        Behavior on width {
            enabled: !Theme.Tokens.reducedMotion
            NumberAnimation { duration: Theme.Tokens.duration(Theme.Tokens.motionSurface); easing.type: Easing.OutQuint }
        }
    }
}
