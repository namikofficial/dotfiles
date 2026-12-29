import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components

// PowerConservationCard — 80% battery charge-conservation toggle.
//
// Capability and state come from the `power` provider: noxd detects the
// hardware's sysfs threshold attribute, reports whether it is supported and
// writable, and performs the write. The card never shells out or pretends a
// root-only/unavailable threshold was applied.
Rectangle {
    id: root
    required property var host
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    readonly property var powerModel: root.host && root.host.power ? root.host.power : null
    readonly property bool supported: !!powerModel && powerModel.chargeLimitSupported === true
    readonly property bool writable: supported && powerModel.chargeLimitWritable === true
    readonly property bool active: supported && powerModel.chargeLimitActive === true
    readonly property int limit: supported && powerModel.chargeLimit !== null
        && powerModel.chargeLimit !== undefined
        ? Math.round(Number(powerModel.chargeLimit)) : -1
    readonly property string status: !powerModel || powerModel.status === "pending"
        ? "Checking charge limit support…"
        : powerModel.status === "unavailable"
            ? "Power provider unavailable"
            : !supported
                ? "Charge limit is not supported by this battery"
                : !writable
                    ? "Charge limit needs write access (run setup/install-charge-limit-udev.sh)"
                    : active
                        ? "Charge limit: " + limit + "%"
                        : "Charge limit off (100%)"

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.Tokens.spacingMd
        spacing: Theme.Tokens.spacingSm

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingSm
            Text {
                text: "\uF240"
                color: root.active
                    ? Theme.Tokens.stateSuccess : Theme.Tokens.textSecondary
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.iconSm
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Battery conservation (80%)"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    Layout.fillWidth: true
                    text: root.status
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
            }
            Components.Toggle {
                accessibleName: "Battery conservation 80 percent"
                enabled: root.writable && !!root.host && !!root.host.noxd && root.host.noxd.connected
                checked: root.active
                onToggled: function(value) {
                    if (root.host && root.host.state) root.host.state.setChargeLimit(value);
                }
            }
        }
    }
}
