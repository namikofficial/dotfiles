import QtQuick
import QtQuick.Layouts
import "../../theme" as Theme
import "../../components" as Components

// ControlTabBar — the sliding-pill tab strip above the control centre.
//
// Seven fixed-width cells share one NoxMotion pill that slides between tabs,
// so switching tabs reads as one continuous movement instead of seven
// independent repaints. The strip scrolls horizontally when the panel is
// narrow (the default Quick Settings width).
Flickable {
    required property var host
    id: tabScroller
    visible: true
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.Tokens.scaled(36)
    clip: true
    contentWidth: tabRow.implicitWidth + tabScroller.inset * 2
    contentHeight: height
    interactive: contentWidth > width
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick

    readonly property int cellWidth: Theme.Tokens.scaled(58)
    readonly property int cellHeight: Theme.Tokens.scaled(30)
    readonly property int inset: Theme.Tokens.scaled(3)
    readonly property int spacing: Theme.Tokens.scaled(2)
    readonly property var tabLabels: ["Quick", "Audio", "Net", "BT", "System", "Input", "Power"]

    Rectangle {
        width: tabScroller.contentWidth
        height: tabScroller.height
        radius: Theme.Tokens.radiusPill
        color: Theme.Tokens.surfaceSurface2
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1
    }

    Components.NoxMotion {
        x: 0
        y: 0
        itemCount: tabScroller.tabLabels.length
        activeIndex: host.state.activeTab
        itemWidth: tabScroller.cellWidth
        itemHeight: tabScroller.cellHeight
        itemSpacing: tabScroller.spacing
        inset: tabScroller.inset
        pillColor: Theme.Tokens.tonalPrimaryContainer
        pillBorderColor: Theme.Tokens.tonalPrimary
    }

    Row {
        id: tabRow
        x: tabScroller.inset
        y: tabScroller.inset
        spacing: tabScroller.spacing
        Repeater {
            model: tabScroller.tabLabels
            delegate: Rectangle {
                required property int index
                required property string modelData
                readonly property bool selected: tabScroller.host.state.activeTab === index
                width: tabScroller.cellWidth
                height: tabScroller.cellHeight
                radius: Theme.Tokens.radiusPill
                color: "transparent"
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: modelData + " tab"
                Accessible.description: selected ? "Selected" : ""
                Text {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(8))
                    text: modelData
                    color: parent.selected
                        ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.family: Theme.Tokens.typographyFontFamily
                    font.bold: parent.selected
                    elide: Text.ElideRight
                }
                TapHandler {
                    onTapped: {
                        tabScroller.host.state.activeTab = index;
                        parent.forceActiveFocus();
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                Keys.onReturnPressed: tabScroller.host.state.activeTab = index
                Keys.onSpacePressed: tabScroller.host.state.activeTab = index
                Keys.onLeftPressed: tabScroller.host.state.activeTab = Math.max(0, index - 1)
                Keys.onRightPressed: tabScroller.host.state.activeTab = Math.min(tabScroller.tabLabels.length - 1, index + 1)
                Components.NoxFocusRing { cornerRadius: Theme.Tokens.radiusPill }
            }
        }
    }
}
