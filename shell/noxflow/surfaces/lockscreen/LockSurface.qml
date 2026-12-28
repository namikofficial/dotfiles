// LockSurface — per-output lockscreen presentation.
// Painted above the compositor's session-lock surface; every interactive
// element is local to the surface while PAM/session state lives in LockScreen.

import QtQuick
import QtQuick.Layouts
import "../../theme" as Theme
import "../../components" as Components

Item {
    id: root

    required property var lockScreen
    property var screenInfo: null

    property real keyGlow: 0
    property real rippleProgress: 1
    property real shakeOffset: 0

    readonly property var now: root.lockScreen.now
    readonly property string timeText: Qt.formatTime(root.now, "HH:mm")
    readonly property string dateText: {
        var days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        var months = ["January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December"];
        return days[root.now.getDay()] + " · " + root.now.getDate() + " " + months[root.now.getMonth()];
    }

    function noteKeystroke() {
        if (Theme.Tokens.reducedMotion) return;
        glowAnim.restart();
        rippleAnim.restart();
    }

    function submit() {
        var value = passwordField.text;
        if (value === "" || root.lockScreen.busy) return;
        root.lockScreen.submitPassword(value);
    }

    Connections {
        target: root.lockScreen
        function onShakeTokenChanged() {
            if (root.lockScreen.shakeToken > 0) shakeAnim.restart();
        }
        function onClearInputTokenChanged() {
            passwordField.text = "";
            Qt.callLater(function() { passwordField.focusInput(); });
        }
        function onLockedChanged() {
            if (root.lockScreen.locked) Qt.callLater(function() { passwordField.focusInput(); });
        }
    }

    // ── Wallpaper backdrop ──
    Rectangle {
        anchors.fill: parent
        color: Theme.Tokens.tonalBackground
    }
    Image {
        id: backdrop
        anchors.fill: parent
        source: root.lockScreen.wallpaperPath
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        visible: status === Image.Ready
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.58) }
            GradientStop { position: 0.45; color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.28) }
            GradientStop { position: 1.0; color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, 0.72) }
        }
    }

    // ── Top bar ──
    Item {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.Tokens.scaled(32)
        height: Theme.Tokens.scaled(32)

        RowLayout {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.Tokens.spacingSm

            LockChip {
                glyph: root.lockScreen.authenticated ? "\uF3C1" : "\uF023"
                label: "LOCKED · NOXFLOW"
                accent: Theme.Tokens.tonalPrimary
                active: false
            }
            LockChip {
                visible: root.lockScreen.secure
                glyph: "\uF132"
                label: "Session secured"
            }
        }

        RowLayout {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.Tokens.spacingSm

            LockChip {
                visible: root.lockScreen.weatherTemp !== "" || root.lockScreen.weatherCondition !== ""
                glyph: root.lockScreen.weatherGlyph(root.lockScreen.weatherCondition)
                label: root.lockScreen.weatherTemp + (root.lockScreen.weatherCondition !== ""
                    ? "  " + root.lockScreen.weatherCondition : "")
            }
            LockChip {
                visible: root.lockScreen.batteryAvailable
                glyph: root.lockScreen.batteryGlyph
                label: root.lockScreen.batteryPercent + "%"
                accent: root.lockScreen.batteryPercent <= 15
                    ? Theme.Tokens.stateDanger
                    : root.lockScreen.batteryCharging
                        ? Theme.Tokens.stateSuccess : Theme.Tokens.textSecondary
                active: root.lockScreen.batteryPercent <= 15
            }
            LockChip {
                visible: root.lockScreen.capsLock
                glyph: "\uF084"
                label: "CAPS LOCK"
                accent: Theme.Tokens.stateWarning
                active: true
            }
        }
    }

    // ── Center: clock, date, glass auth card ──
    ColumnLayout {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -Theme.Tokens.scaled(16)
        spacing: Theme.Tokens.scaled(14)

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.timeText
            color: Theme.Tokens.textPrimary
            font.family: Theme.Tokens.typographyDisplayFamily
            font.pixelSize: Theme.Tokens.scaled(104)
            font.weight: Font.Light
            style: Text.Outline
            styleColor: Theme.Tokens.withAlpha(Theme.Tokens.shadowAmbient, 0.25)
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.dateText
            color: Theme.Tokens.textSecondary
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyTitleMedium
            font.letterSpacing: 0.4
        }

        Item {
            id: card
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Theme.Tokens.scaled(10)
            width: Theme.Tokens.scaled(430)
            height: Theme.Tokens.scaled(254)
            transform: Translate { x: root.shakeOffset }

            // Liquid Glass shell with the NoxGlassCard fallback inside.
            Components.NoxLiquidGlass {
                anchors.fill: parent
                mode: Theme.Tokens.glassMode
                tint: Theme.Tokens.surfaceCard
                cornerRadius: Theme.Tokens.radiusXl
                elevationLevel: Theme.Tokens.elevationOverlay
                glassAlpha: Math.min(0.94, Theme.Tokens.glassCardAlpha + 0.08)
            }

            // Keystroke-reactive specular rim.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -Theme.Tokens.scaled(2)
                radius: Theme.Tokens.radiusXl + 2
                color: "transparent"
                border.color: Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary,
                    0.16 + root.keyGlow * 0.62)
                border.width: 1 + root.keyGlow * 2
            }

            // Expanding ripple from the card centre on each keystroke.
            Rectangle {
                anchors.centerIn: parent
                width: Theme.Tokens.scaled(160)
                height: width
                radius: width / 2
                color: "transparent"
                border.color: Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary,
                    (1 - root.rippleProgress) * 0.42)
                border.width: 2
                scale: 0.55 + root.rippleProgress * 2.2
                opacity: root.rippleProgress < 1 ? (1 - root.rippleProgress) : 0
                visible: opacity > 0.01
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.Tokens.spacingXl
                spacing: Theme.Tokens.spacingMd

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    width: Theme.Tokens.scaled(88)
                    height: Theme.Tokens.scaled(88)

                    Canvas {
                        id: pamRing
                        anchors.fill: parent
                        property bool busy: root.lockScreen.busy
                        property bool done: root.lockScreen.authenticated
                        property real arcFraction: done ? 1.0 : busy ? 0.3 : 0.72
                        property color ringColor: done
                            ? Theme.Tokens.stateSuccess
                            : busy ? Theme.Tokens.tonalPrimary
                            : Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.72)
                        onArcFractionChanged: requestPaint()
                        onRingColorChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            var cx = width / 2;
                            var cy = height / 2;
                            var r = Math.min(width, height) / 2 - 4;
                            // Track ring
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, 0, Math.PI * 2);
                            ctx.strokeStyle = Theme.Tokens.withAlpha(Theme.Tokens.outlineSubtle, 0.55);
                            ctx.lineWidth = 4;
                            ctx.stroke();
                            // Progress arc
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * arcFraction);
                            ctx.strokeStyle = ringColor;
                            ctx.lineWidth = 4;
                            ctx.lineCap = "round";
                            ctx.stroke();
                        }
                    }

                    RotationAnimator {
                        target: pamRing
                        from: 0
                        to: 360
                        duration: 1500
                        loops: Animation.Infinite
                        running: root.lockScreen.busy && !Theme.Tokens.reducedMotion
                        onRunningChanged: if (!running) pamRing.rotation = 0
                    }

                    Text {
                        anchors.centerIn: parent
                        text: root.lockScreen.authenticated ? "\uF3C1" : "\uF023"
                        color: root.lockScreen.authenticated
                            ? Theme.Tokens.stateSuccess : Theme.Tokens.tonalPrimary
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.iconLg
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignHCenter
                    text: root.lockScreen.errorText !== ""
                        ? root.lockScreen.errorText
                        : root.lockScreen.busy ? "Authenticating…" : "Enter your password to unlock"
                    color: root.lockScreen.errorText !== ""
                        ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                Components.TextField {
                    id: passwordField
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignHCenter
                    label: ""
                    placeholderText: "Password"
                    password: true
                    showPasswordToggle: false
                    focus: true
                    onTextChanged: root.noteKeystroke()
                    onAccepted: root.submit()
                    Keys.onEscapePressed: {
                        if (passwordField.text !== "") passwordField.text = "";
                        else root.lockScreen.clearInputToken++;
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignHCenter
                    visible: root.lockScreen.capsLock
                    text: "\uF084  Caps Lock is on"
                    color: Theme.Tokens.stateWarning
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    // ── Bottom: media/idle indicator, next event, cava spectrum ──
    ColumnLayout {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: Theme.Tokens.scaled(28)
        spacing: Theme.Tokens.spacingSm

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Theme.Tokens.spacingSm

            LockChip {
                readonly property bool playing: root.lockScreen.mediaPlaying
                Layout.maximumWidth: Theme.Tokens.scaled(520)
                clip: true
                glyph: playing ? "\uF04B" : "\uF017"
                label: root.lockScreen.mediaTitle !== ""
                    ? root.lockScreen.mediaTitle
                        + "  ·  " + (root.lockScreen.idleInhibited ? "Idle inhibited" : "Idle armed")
                    : (root.lockScreen.idleInhibited ? "Idle inhibited" : "Idle timer armed")
                accent: root.lockScreen.idleInhibited
                    ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                active: root.lockScreen.idleInhibited
            }

            LockChip {
                visible: root.lockScreen.nextEvent !== ""
                glyph: "\uF073"
                label: "Next · " + root.lockScreen.nextEvent
            }
        }

        // Live cava spectrum
        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: Theme.Tokens.scaled(3)
            height: Theme.Tokens.scaled(38)

            Repeater {
                model: 32
                delegate: Item {
                    required property int index
                    width: Theme.Tokens.scaled(6)
                    height: parent ? parent.height : Theme.Tokens.scaled(38)

                    readonly property real value: {
                        var bars = root.lockScreen.spectrum;
                        if (!bars || index >= bars.length) return 0;
                        return Number(bars[index]) || 0;
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        height: Math.max(Theme.Tokens.scaled(3),
                            Theme.Tokens.scaled(3) + parent.value * Theme.Tokens.scaled(33))
                        radius: width / 2
                        color: Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary,
                            root.lockScreen.spectrumAvailable ? 0.32 + parent.value * 0.68 : 0.22)
                        Behavior on height {
                            enabled: !Theme.Tokens.reducedMotion
                            NumberAnimation { duration: Theme.Tokens.durationShort; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
        }
    }

    // ── Animations ──
    NumberAnimation {
        id: glowAnim
        target: root
        property: "keyGlow"
        from: 1
        to: 0
        duration: 480
        easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: rippleAnim
        target: root
        property: "rippleProgress"
        from: 0
        to: 1
        duration: 520
        easing.type: Easing.OutCubic
    }
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeOffset"; to: -16; duration: 55; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: 14; duration: 55; easing.type: Easing.InQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: -10; duration: 55; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: 55; easing.type: Easing.InQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: -4; duration: 50; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 70; easing.type: Easing.OutElastic }
    }

    Component.onCompleted: {
        Qt.callLater(function() { passwordField.focusInput(); });
    }
}
