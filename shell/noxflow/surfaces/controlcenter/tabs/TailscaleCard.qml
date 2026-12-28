import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components

// TailscaleCard — Tailscale status + 1-click exit-node toggle.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    property bool available: false
    property bool running: false
    property bool binaryChecked: false
    property bool binaryPresent: false
    property string exitNode: ""
    property var exitNodes: []
    property string error: ""

    readonly property string suggestedExitId: {
        if (root.exitNode !== "") return root.exitNode;
        return root.exitNodes.length > 0 ? root.exitNodes[0].id : "";
    }

    function checkBinary() {
        if (check.busy) return;
        check.run(["sh", "-c", "command -v tailscale"]);
    }
    function refresh() {
        if (!root.binaryChecked) { root.checkBinary(); return; }
        if (!root.binaryPresent) {
            root.available = false;
            root.error = "";
            return;
        }
        if (probe.busy) return;
        probe.run(["tailscale", "status", "--json"]);
    }
    function toggleExitNode() {
        if (action.busy || !root.binaryPresent) return;
        if (root.exitNode !== "") {
            action.run(["tailscale", "set", "--exit-node="]);
        } else if (root.running) {
            var id = root.suggestedExitId;
            if (!/^[A-Za-z0-9_.:-]+$/.test(id)) {
                root.error = "No exit node advertised";
                return;
            }
            action.run(["tailscale", "set", "--exit-node=" + id, "--exit-node-allow-lan-access=true"]);
        } else {
            action.run(["tailscale", "up"]);
        }
    }

    Components.Command {
        id: check
        label: "Tailscale availability"
        onExited: function(code) {
            root.binaryChecked = true;
            root.binaryPresent = code === 0;
            if (root.binaryPresent) {
                root.refresh();
            } else {
                root.available = false;
                root.running = false;
                root.exitNode = "";
                root.exitNodes = [];
                root.error = "";
            }
        }
    }
    Components.Command {
        id: probe
        label: "Tailscale status"
        onExited: function(code) {
            if (code !== 0) {
                root.available = false;
                root.error = "";
                return;
            }
            try {
                var data = JSON.parse(probe.output);
                root.available = true;
                root.running = String(data.BackendState || "") === "Running";
                root.exitNode = "";
                var peers = data.Peer && typeof data.Peer === "object" ? Object.keys(data.Peer) : [];
                var candidates = [];
                for (var i = 0; i < peers.length; i++) {
                    var peer = data.Peer[peers[i]];
                    if (!peer || typeof peer !== "object") continue;
                    if (peer.ExitNode === true) root.exitNode = String(peer.ID || peers[i]);
                    if (peer.ExitNodeOption === true) {
                        candidates.push({ id: String(peer.ID || peers[i]),
                            host: String(peer.HostName || peers[i]) });
                    }
                }
                root.exitNodes = candidates;
                root.error = "";
            } catch (error) {
                root.available = false;
                root.error = "Tailscale status parse error";
            }
        }
    }
    Components.Command {
        id: action
        label: "Tailscale exit-node action"
        onExited: function(code) {
            if (code !== 0) root.error = action.failureText();
            else root.error = "";
            refreshTimer.restart();
        }
    }
    Timer {
        id: refreshTimer
        interval: 1200
        repeat: false
        onTriggered: root.refresh()
    }
    Component.onCompleted: Qt.callLater(root.checkBinary)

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
                text: "\uF023"
                color: root.running ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.iconSm
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Tailscale"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    text: !root.available
                        ? (root.binaryChecked && !root.binaryPresent
                            ? "Not installed" : "Unavailable on this system")
                        : !root.running ? "Stopped"
                        : root.exitNode !== "" ? "Exit node active"
                        : "Connected · no exit node"
                    color: root.available && root.running
                        ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            Components.TextButton {
                text: !root.available ? "Retry"
                    : !root.running ? "Connect"
                    : root.exitNode !== "" ? "Disable exit node"
                    : "Use exit node"
                enabled: !action.busy && (root.available ? (root.running ? root.suggestedExitId !== "" : true) : true)
                onClicked: {
                    if (!root.available) {
                        root.binaryChecked = false;
                        root.checkBinary();
                    } else root.toggleExitNode();
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: root.error !== ""
            text: root.error
            color: Theme.Tokens.stateDanger
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            elide: Text.ElideRight
        }
    }
}
