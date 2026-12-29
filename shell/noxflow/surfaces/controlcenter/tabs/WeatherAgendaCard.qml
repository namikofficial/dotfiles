import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../theme" as Theme

// WeatherAgendaCard — weather + today's calendar agenda in Quick Settings.
//
// Reads the shared WeatherModel/CalendarModel cache files in
// $XDG_STATE_HOME/noxflow so the panel adds no duplicate network or sync work.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    readonly property string stateHome: {
        var configured = Quickshell.env("XDG_STATE_HOME") || "";
        return configured !== "" ? configured : (Quickshell.env("HOME") || "") + "/.local/state";
    }
    property string weatherLocation: ""
    property string weatherCondition: ""
    property real weatherTemp: 0
    property real weatherHigh: 0
    property real weatherLow: 0
    property bool weatherLoaded: false
    property double weatherUpdatedMs: 0
    property int freshnessTick: 0
    readonly property int staleAfterMs: 3600000
    readonly property bool weatherStale: {
        freshnessTick;
        return weatherLoaded && weatherUpdatedMs > 0
            && (Date.now() - weatherUpdatedMs) > staleAfterMs;
    }
    readonly property string weatherStatusText: {
        freshnessTick;
        // The primary line already says "Weather unavailable"; only annotate
        // loaded conditions with their freshness.
        if (!weatherLoaded || weatherUpdatedMs <= 0) return "";
        var age = Math.max(0, Date.now() - weatherUpdatedMs);
        var relative = age < 60000 ? "just now"
            : age < 3600000 ? Math.floor(age / 60000) + "m ago"
            : age < 86400000 ? Math.floor(age / 3600000) + "h ago"
            : Math.floor(age / 86400000) + "d ago";
        return (weatherStale ? "Stale \u00b7 updated " : "Updated ") + relative;
    }
    property Timer freshnessTimer: Timer {
        interval: 60000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.freshnessTick++
    }
    property var events: []

    readonly property string todayKey: {
        var d = new Date();
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0")
            + "-" + String(d.getDate()).padStart(2, "0");
    }
    readonly property var todayEvents: {
        var out = [];
        for (var i = 0; i < root.events.length; i++) {
            if (root.events[i] && String(root.events[i].date || "") === root.todayKey)
                out.push(root.events[i]);
        }
        return out;
    }

    FileView {
        id: weatherFile
        path: root.stateHome + "/noxflow/weather.json"
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                var payload = JSON.parse(weatherFile.text() || "{}");
                // WeatherModel wraps the wttr.in payload with a fetch time;
                // accept a bare payload too for older caches.
                var data = payload && payload.data && typeof payload.fetchedAt === "number"
                    ? payload.data : payload;
                root.weatherUpdatedMs = payload && typeof payload.fetchedAt === "number"
                    ? payload.fetchedAt : 0;
                var current = data.current_condition && data.current_condition[0]
                    ? data.current_condition[0] : null;
                var area = data.nearest_area && data.nearest_area[0]
                    && data.nearest_area[0].areaName && data.nearest_area[0].areaName[0]
                    ? data.nearest_area[0].areaName[0].value : "";
                if (current) {
                    root.weatherTemp = Number(current.temp_C) || 0;
                    root.weatherCondition = current.weatherDesc && current.weatherDesc[0]
                        ? String(current.weatherDesc[0].value || "") : "";
                    root.weatherLocation = String(area || "");
                    root.weatherLoaded = true;
                }
                var day = data.weather && data.weather[0] ? data.weather[0] : null;
                if (day) {
                    root.weatherHigh = Number(day.maxtempC) || 0;
                    root.weatherLow = Number(day.mintempC) || 0;
                }
                root.freshnessTick++;
            } catch (error) {
                root.weatherLoaded = false;
                root.weatherUpdatedMs = 0;
            }
        }
        onLoadFailed: function(error) { root.weatherLoaded = false; }
    }
    FileView {
        id: calendarFile
        path: root.stateHome + "/noxflow/calendar.json"
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                var data = JSON.parse(calendarFile.text() || "{}");
                root.events = Array.isArray(data.events) ? data.events : [];
            } catch (error) {
                root.events = [];
            }
        }
        onLoadFailed: function(error) { root.events = []; }
    }

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.Tokens.spacingMd
        spacing: Theme.Tokens.spacingSm

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingMd

            RowLayout {
                spacing: Theme.Tokens.spacingSm
                Text {
                    text: "\uF185"
                    color: Theme.Tokens.stateWarning
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconSm
                }
                ColumnLayout {
                    spacing: 0
                    Text {
                        text: root.weatherLoaded
                            ? Math.round(root.weatherTemp) + "°C · " + root.weatherCondition
                            : "Weather unavailable"
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                    }
                    Text {
                        visible: root.weatherLocation !== "" || root.weatherHigh > 0
                        text: [root.weatherLocation,
                               root.weatherHigh > 0 ? Math.round(root.weatherHigh) + "° / " + Math.round(root.weatherLow) + "°" : ""]
                            .filter(function(s) { return s !== ""; }).join(" · ")
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    Text {
                        visible: root.weatherStatusText !== ""
                        text: root.weatherStatusText
                        color: root.weatherStale ? Theme.Tokens.stateWarning : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                }
            }

            Item { Layout.fillWidth: true }

            ColumnLayout {
                spacing: 0
                Text {
                    text: "Agenda"
                    color: Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    horizontalAlignment: Text.AlignRight
                    Layout.fillWidth: true
                }
                Text {
                    text: root.todayEvents.length === 0
                        ? "No events today" : root.todayEvents.length + " event"
                          + (root.todayEvents.length === 1 ? "" : "s")
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    horizontalAlignment: Text.AlignRight
                    Layout.fillWidth: true
                }
            }
        }

        Repeater {
            model: root.todayEvents.slice(0, 3)
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Rectangle {
                    Layout.preferredWidth: 3
                    Layout.preferredHeight: Theme.Tokens.scaled(16)
                    radius: 1
                    color: Theme.Tokens.tonalPrimary
                }
                Text {
                    Layout.fillWidth: true
                    text: modelData.title || "Event"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
                Text {
                    text: modelData.time || "all day"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
        }
    }
}
