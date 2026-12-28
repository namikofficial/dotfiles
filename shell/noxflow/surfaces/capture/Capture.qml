// Capture 2.0 — wayfreeze -> grim + slurp -> floating bottom-right preview.
//
// The overlay still supports classic drag selection (and falls back to it
// whenever slurp/wayfreeze is unavailable). A successful selection is frozen
// to a temp file and presented in a CleanShot-style preview card with 1-click
// Copy, Annotate in satty, Redact (API-key blur), Pin-to-Screen, OCR,
// Eyedropper (hyprpicker hex + OKLCH + WCAG), Screen Translate and Ask AI.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../theme" as Theme
import "../../config" as Config
import "../../components" as Components
import "OcrText.js" as OcrText
import "ColorUtils.js" as ColorUtils

PanelWindow {
    id: root

    required property var noxd
    // Shared AI client owned by shell.qml. Capture analysis and the launcher's
    // "Ask AI" mode use the same endpoint, read from noxd settings.
    property var aiClient: null

    signal fullScreenCaptureRequested(string destinationPath)

    property bool captureHidden: false
    property var pendingCapture: null

    // ── Lifecycle ──
    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress {
        NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType }
    }

    // ── Tool availability probe ──
    property bool toolsProbed: false
    property bool grimAvailable: false
    property bool slurpAvailable: false
    property bool wayfreezeAvailable: false
    property bool hyprpickerAvailable: false
    property bool tesseractAvailable: false
    property bool redactAvailable: false

    // ── Selection ──
    property real selX: 0
    property real selY: 0
    property real selW: 0
    property real selH: 0
    property bool selecting: false
    property bool hasSelection: false
    property real dragStartX: 0
    property real dragStartY: 0

    // ── Preview card ──
    property string captureFile: ""
    property string captureRegion: ""
    property int captureStamp: 0
    property bool showPreview: false
    property bool previewBusy: false
    property string previewNotice: ""
    property string previewError: ""
    property string resultTitle: ""
    property string resultText: ""
    property bool resultBusy: false
    property string pendingAiKind: ""
    property var visionXhr: null
    property string pickedHex: ""
    property string pickedRgb: ""
    property string pickedOklch: ""
    property string pickedWcag: ""

    // ── OCR / analysis ──
    property bool showOcrResult: false
    property bool showWordOverlay: false
    property string ocrText: ""
    property string ocrLanguage: "eng"
    property var ocrWords: []
    property string analysisType: ""

    readonly property var settings: typeof shellRoot !== "undefined" && shellRoot.quickSnipSettings
        ? shellRoot.quickSnipSettings : null

    readonly property string redactScriptPath: {
        var url = String(Qt.resolvedUrl("redact.py"));
        if (url.indexOf("file://") === 0) url = url.slice(7);
        return decodeURIComponent(url);
    }
    readonly property string pinnedConfigPath: {
        var url = String(Qt.resolvedUrl("PinnedImage.qml"));
        if (url.indexOf("file://") === 0) url = url.slice(7);
        return decodeURIComponent(url);
    }

    function initSettings() {
        if (typeof shellRoot !== "undefined" && shellRoot && shellRoot.quickSnipSettings)
            root.ocrLanguage = shellRoot.quickSnipSettings.ocrLanguage;
    }
    Component.onCompleted: {
        initSettings();
        probeTools();
    }

    anchors.top: true; anchors.bottom: true; anchors.left: true; anchors.right: true
    // The normal bar reserves 40px, so explicitly pull this fullscreen
    // capture surface back over that band. Otherwise drag selection starts
    // below the topbar and y=0 can never be selected.
    margins.top: -Theme.Tokens.scaled(Theme.Tokens.heightToolbar)
    margins.bottom: 0
    exclusiveZone: 0; aboveWindows: true; color: "transparent"
    visible: lifecycle.active
    contentItem.visible: !root.captureHidden
    // Request the keyboard seat on open rather than on click; see the long
    // explanation in core/MorphSurface.qml.
    WlrLayershell.keyboardFocus: lifecycle.active && !root.captureHidden
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None
    WlrLayershell.namespace: "noxflow-capture"

    // Clears the complete layer before grim reads the compositor.
    Timer {
        id: captureDelay
        interval: 100
        onTriggered: {
            var action = root.pendingCapture;
            root.pendingCapture = null;
            if (action && lifecycle.active) action();
        }
    }

    function captureWithoutOverlay(action) {
        if (captureHidden || !lifecycle.active) return;
        pendingCapture = action;
        captureHidden = true;
        captureDelay.start();
    }

    function completeCapture(success) {
        if (success) lifecycle.requestClose("captureDone");
        else captureHidden = false;
    }

    function playSound(name) {
        if (typeof shellRoot !== "undefined" && shellRoot && shellRoot.sound && shellRoot.sound.play)
            shellRoot.sound.play(name);
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function nextTempPath(prefix) {
        return "/tmp/" + prefix + "-" + Date.now() + "-" + Math.floor(Math.random() * 1000000) + ".png";
    }

    function selectionSizeLabel() {
        if (root.selW <= 0 || root.selH <= 0) return "";
        return Math.round(root.selW) + " × " + Math.round(root.selH);
    }

    // ── Tool probe ──
    property Components.Command toolProbe: Components.Command {
        label: "Capture tools"
        onExited: function(code) {
            root.toolsProbed = true;
            var lines = root.toolProbe.output.split("\n");
            for (var i = 0; i < lines.length; i++) {
                var line = lines[i].trim();
                if (line === "grim=1") root.grimAvailable = true;
                else if (line === "slurp=1") root.slurpAvailable = true;
                else if (line === "wayfreeze=1") root.wayfreezeAvailable = true;
                else if (line === "hyprpicker=1") root.hyprpickerAvailable = true;
                else if (line === "tesseract=1") root.tesseractAvailable = true;
                else if (line === "python3=1") root.redactAvailable = true;
            }
        }
    }
    function probeTools() {
        if (toolProbe.running) return;
        toolProbe.run(["sh", "-c",
            'for b in grim slurp wayfreeze hyprpicker tesseract python3; do '
            + 'command -v "$b" >/dev/null 2>&1 && printf "%s=1\\n" "$b"; done; true']);
    }

    // ── wayfreeze + slurp flow ──
    Process {
        id: wayfreezeProcess
        running: false
        command: ["wayfreeze"]
    }
    function stopWayfreeze() {
        if (wayfreezeProcess.running) wayfreezeProcess.running = false;
    }

    Timer {
        id: slurpDelay
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.lifecycleActive()) return;
            if (!root.slurpAvailable) {
                root.stopWayfreeze();
                root.captureHidden = false;
                return;
            }
            if (!slurpProcess.run(["slurp"])) {
                root.stopWayfreeze();
                root.captureHidden = false;
            }
        }
    }
    function lifecycleActive() {
        return typeof lifecycle !== "undefined" && lifecycle.active === true;
    }

    property Components.Command slurpProcess: Components.Command {
        label: "Region selection"
        onExited: function(code) {
            if (code !== 0) {
                root.stopWayfreeze();
                root.captureHidden = false;
                return;
            }
            var region = String(root.slurpProcess.output || "").trim().split("\n")[0] || "";
            var m = region.match(/^(-?\d+),(-?\d+)\s+(\d+)x(\d+)$/);
            if (!m) {
                root.stopWayfreeze();
                root.captureHidden = false;
                root.previewError = "Could not read the selected region";
                return;
            }
            var gx = parseInt(m[1], 10);
            var gy = parseInt(m[2], 10);
            var gw = parseInt(m[3], 10);
            var gh = parseInt(m[4], 10);
            var sx = root.screen && root.screen.x !== undefined ? Number(root.screen.x) : 0;
            var sy = root.screen && root.screen.y !== undefined ? Number(root.screen.y) : 0;
            root.selX = gx - sx;
            root.selY = gy - sy;
            root.selW = gw;
            root.selH = gh;
            root.hasSelection = true;
            root.selecting = false;
            root.captureRegion = region;
            root.captureFile = root.nextTempPath("nox-capture");
            root.captureStamp++;
            root.showPreview = false;
            root.previewNotice = "Capturing…";
            root.previewError = "";
            if (!root.regionGrimProcess.run(["grim", "-g", region, root.captureFile])) {
                root.stopWayfreeze();
                root.captureHidden = false;
                root.previewError = "Could not start grim";
            }
        }
    }

    property Components.Command regionGrimProcess: Components.Command {
        label: "Region capture"
        onExited: function(code) {
            root.stopWayfreeze();
            root.captureHidden = false;
            if (code !== 0) {
                root.showPreview = false;
                root.previewError = root.regionGrimProcess.failureText();
                return;
            }
            root.showPreview = true;
            root.previewNotice = root.selectionSizeLabel() + " · capture ready";
            root.previewError = "";
            root.playSound("shutter");
        }
    }

    function startSlurpCapture() {
        if (!root.slurpAvailable || !root.grimAvailable) {
            Qt.callLater(function() { focusRoot.forceActiveFocus(); });
            return;
        }
        root.captureHidden = true;
        root.showPreview = false;
        root.showOcrResult = false;
        root.showWordOverlay = false;
        root.hasSelection = false;
        root.selecting = false;
        root.previewError = "";
        root.previewNotice = "";
        root.resultText = "";
        root.resultBusy = false;
        root.pendingAiKind = "";
        if (root.wayfreezeAvailable) wayfreezeProcess.running = true;
        slurpDelay.restart();
    }

    function startManualRegionCapture() {
        var region = root.globalRegion();
        root.captureRegion = region;
        root.captureFile = root.nextTempPath("nox-capture");
        root.captureStamp++;
        root.showPreview = false;
        root.previewError = "";
        root.captureWithoutOverlay(function() {
            root.playSound("shutter");
            root.regionGrimProcess.run(["grim", "-g", region, root.captureFile]);
        });
    }

    // ── Preview actions ──
    function actionList() {
        return [
            { id: "copy", glyph: "\uF0EA", label: "Copy", enabled: root.captureFile !== "" },
            { id: "save", glyph: "\uF0C7", label: "Save", enabled: root.captureFile !== "" },
            { id: "annotate", glyph: "\uF040", label: "Annotate", enabled: root.captureFile !== "" && Config.Apps.isAvailable("satty") },
            { id: "redact", glyph: "\uF06E", label: "Redact", enabled: root.captureFile !== "" && root.tesseractAvailable && root.redactAvailable },
            { id: "pin", glyph: "\uF08D", label: "Pin", enabled: root.captureFile !== "" },
            { id: "ocr", glyph: "\uF031", label: "OCR", enabled: root.hasSelection && root.grimAvailable && root.tesseractAvailable && Config.Apps.isAvailable("tesseract") },
            { id: "eyedropper", glyph: "\uF1FB", label: "Pick", enabled: root.hyprpickerAvailable },
            { id: "translate", glyph: "\uF0AC", label: "Translate", enabled: root.captureFile !== "" },
            { id: "askai", glyph: "\uF002", label: "Ask AI", enabled: root.captureFile !== "" }
        ];
    }

    function handlePreviewAction(action) {
        root.previewError = "";
        switch (action) {
        case "copy": root.copyCapture(); break;
        case "save": root.saveCapture(); break;
        case "annotate": root.annotateCapture(); break;
        case "redact": root.redactCapture(); break;
        case "pin": root.pinCapture(); break;
        case "ocr": root.performOcr(); break;
        case "eyedropper": root.startEyedropper(); break;
        case "translate": root.performTranslate(); break;
        case "askai": root.performAskAi(); break;
        }
    }

    function copyCapture() {
        if (root.captureFile === "" || root.previewBusy) return;
        root.previewBusy = true;
        root.copyFileProcess.run(["sh", "-c", "wl-copy < " + root.shellQuote(root.captureFile)]);
    }
    property Components.Command copyFileProcess: Components.Command {
        label: "Copy screenshot"
        onExited: function(code) {
            root.previewBusy = false;
            if (code === 0) {
                root.previewNotice = "Copied to clipboard";
                root.previewError = "";
                root.playSound("copy");
            } else {
                root.previewError = root.copyFileProcess.failureText();
            }
        }
    }

    function saveCapture() {
        if (root.captureFile === "" || root.previewBusy) return;
        var base = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures");
        var ts = new Date().toISOString().replace(/[:T]/g, "-").replace(/\..*$/, "");
        var dest = base + "/Screenshots/Screenshot-" + ts + ".png";
        root.previewBusy = true;
        if (!root.saveFileProcess.run(["install", "-D", "-m", "0644", root.captureFile, dest])) {
            root.previewBusy = false;
            root.previewError = "Save already in progress";
            return;
        }
        root.previewNotice = "Saving…";
    }
    property Components.Command saveFileProcess: Components.Command {
        label: "Save screenshot"
        onExited: function(code) {
            root.previewBusy = false;
            if (code !== 0) {
                root.previewError = root.saveFileProcess.failureText();
                return;
            }
            var dir = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures");
            root.previewNotice = "Saved to ~/Pictures/Screenshots";
            root.previewError = "";
            root.notifyProcess.run(["notify-send", "Screenshot saved",
                dir + "/Screenshots", "-t", "3000"]);
        }
    }

    function annotateCapture() {
        if (root.captureFile === "") return;
        if (!Config.Apps.isAvailable("satty")) {
            root.previewError = Config.Apps.unavailableReason("satty");
            return;
        }
        var base = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures");
        var ts = new Date().toISOString().replace(/[:T]/g, "-").replace(/\..*$/, "");
        root.annotationInputFile = root.captureFile;
        root.annotationOutputFile = base + "/Screenshots/Annotated-" + ts + ".png";
        root.captureWithoutOverlay(function() {
            root.annotationCommand.run(["satty",
                "--filename", root.annotationInputFile,
                "--output-filename", root.annotationOutputFile,
                "--floating-hack"]);
        });
    }

    function redactCapture() {
        if (root.captureFile === "" || root.previewBusy) return;
        if (!root.tesseractAvailable || !root.redactAvailable) {
            root.previewError = "Redaction needs tesseract and python3 with Pillow";
            return;
        }
        root.previewBusy = true;
        root.redactedOutputFile = root.captureFile.replace(/\.png$/i, "") + "-redacted.png";
        if (!root.redactProcess.run(["python3", root.redactScriptPath, root.captureFile, root.redactedOutputFile])) {
            root.previewBusy = false;
            root.previewError = "Redaction already running";
        }
    }
    property string redactedOutputFile: ""
    property Components.Command redactProcess: Components.Command {
        label: "Redact sensitive tokens"
        onExited: function(code) {
            root.previewBusy = false;
            if (code !== 0) {
                root.previewError = root.redactProcess.failureText();
                return;
            }
            var out = String(root.redactProcess.output || "").trim();
            var m = out.match(/redacted=(\d+)/);
            var count = m ? parseInt(m[1], 10) : 0;
            if (root.redactedOutputFile !== "") {
                root.captureFile = root.redactedOutputFile;
                root.captureStamp++;
            }
            root.previewNotice = count > 0
                ? "Blurred " + count + " sensitive line" + (count === 1 ? "" : "s")
                : "No API-key-like tokens found";
            root.previewError = "";
        }
    }

    function pinCapture() {
        if (root.captureFile === "") return;
        Quickshell.execDetached(["sh", "-c",
            "NOX_PIN_IMAGE=" + root.shellQuote(root.captureFile)
            + " exec quickshell -p " + root.shellQuote(root.pinnedConfigPath)]);
        root.previewNotice = "Pinned to screen";
        root.previewError = "";
    }

    function startEyedropper() {
        if (!root.hyprpickerAvailable) {
            root.previewError = "hyprpicker is not installed";
            return;
        }
        root.pickedHex = "";
        root.pickedRgb = "";
        root.pickedOklch = "";
        root.pickedWcag = "";
        root.previewNotice = "Pick a colour on the screen…";
        root.previewError = "";
        root.previewBusy = true;
        root.captureHidden = true;
        if (!root.eyedropperProcess.run(["hyprpicker", "-f", "hex", "-b"])) {
            root.captureHidden = false;
            root.previewBusy = false;
            root.previewError = "hyprpicker is already running";
        }
    }
    property Components.Command eyedropperProcess: Components.Command {
        label: "Eyedropper"
        onExited: function(code) {
            root.captureHidden = false;
            root.previewBusy = false;
            if (code !== 0) {
                root.previewError = root.eyedropperProcess.failureText();
                return;
            }
            var raw = String(root.eyedropperProcess.output || "").trim().split("\n")[0] || "";
            var described = ColorUtils.describe(raw);
            if (!described) {
                root.previewError = "Could not read colour: " + raw;
                return;
            }
            root.pickedHex = described.hex;
            root.pickedRgb = described.rgb;
            root.pickedOklch = described.oklch;
            root.pickedWcag = "on black " + described.onBlack + " · on white " + described.onWhite;
            root.previewNotice = "Picked " + described.hex;
            root.previewError = "";
        }
    }

    function copyPickedHex() {
        if (root.pickedHex === "") return;
        root.pickedCopyProcess.run(["sh", "-c", "printf %s " + root.shellQuote(root.pickedHex) + " | wl-copy"]);
    }
    property Components.Command pickedCopyProcess: Components.Command {
        label: "Copy picked colour"
        onExited: function(code) {
            if (code === 0) root.previewNotice = "Copied " + root.pickedHex;
        }
    }

    // ── Screen Translate / Ask AI about Region ──
    function performTranslate() {
        if (root.captureFile === "") {
            root.previewError = "No capture to translate";
            return;
        }
        if (!root.aiClient || String(root.aiClient.endpoint || "") === "") {
            root.previewError = "AI is not configured · set ai.endpoint in noxd settings";
            return;
        }
        if (root.resultBusy) return;
        root.resultTitle = "Screen Translate";
        root.resultText = "";
        root.resultBusy = true;
        root.pendingAiKind = "";
        root.previewError = "";
        if (!root.translateOcrProcess.run(["tesseract", root.captureFile, "stdout",
            "-l", OcrText.validLanguage(root.ocrLanguage) || "eng", "--oem", "1", "--psm", "3"])) {
            root.resultBusy = false;
            root.previewError = "OCR is already running";
        }
    }
    property Components.Command translateOcrProcess: Components.Command {
        label: "Translate OCR"
        onExited: function(code) {
            if (code !== 0) {
                root.resultBusy = false;
                root.resultText = "OCR failed: " + root.translateOcrProcess.failureText();
                return;
            }
            var text = OcrText.normalize(root.translateOcrProcess.output, false, false);
            if (text === "") {
                root.resultBusy = false;
                root.resultText = "No text recognised in the capture";
                return;
            }
            root.pendingAiKind = "translate";
            root.aiClient.ask(text, "Translate the following text into English. Return only the translation.");
        }
    }

    function performAskAi() {
        if (root.captureFile === "") {
            root.previewError = "No capture to analyse";
            return;
        }
        if (!root.aiClient || String(root.aiClient.endpoint || "") === "") {
            root.previewError = "AI is not configured · set ai.endpoint in noxd settings";
            return;
        }
        if (root.resultBusy) return;
        root.resultTitle = "Ask AI about Region";
        root.resultText = "";
        root.resultBusy = true;
        root.pendingAiKind = "vision";
        root.previewError = "";
        if (!root.base64Process.run(["base64", "-w", "0", root.captureFile])) {
            root.resultBusy = false;
            root.previewError = "Image encoding is already running";
        }
    }
    property Components.Command base64Process: Components.Command {
        label: "Encode region for vision AI"
        onExited: function(code) {
            if (code !== 0) {
                root.resultBusy = false;
                root.pendingAiKind = "";
                root.resultText = "Could not encode image: " + root.base64Process.failureText();
                return;
            }
            root.sendVisionRequest(String(root.base64Process.output || "").replace(/\s+/g, ""));
        }
    }

    function sendVisionRequest(b64) {
        if (root.visionXhr) {
            try { root.visionXhr.abort(); } catch (e) {}
            root.visionXhr = null;
        }
        var request = new XMLHttpRequest();
        root.visionXhr = request;
        request.open("POST", root.aiClient.endpoint, true);
        request.setRequestHeader("Content-Type", "application/json");
        request.timeout = root.aiClient.timeoutMs || 30000;
        request.ontimeout = function() {
            if (root.visionXhr !== request) return;
            root.visionXhr = null;
            root.resultText = "Vision request timed out";
            root.resultBusy = false;
            root.pendingAiKind = "";
        };
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) return;
            if (root.visionXhr === request) root.visionXhr = null;
            root.pendingAiKind = "";
            root.resultBusy = false;
            if (request.status === 200) {
                try {
                    var parsed = JSON.parse(request.responseText);
                    root.resultText = parsed.choices[0].message.content || "No response";
                } catch (e) {
                    root.resultText = "Failed to parse the AI response";
                }
            } else if (request.status === 0) {
                root.resultText = "AI endpoint unreachable (" + root.aiClient.endpoint + ")";
            } else {
                root.resultText = "AI request failed (HTTP " + request.status + ")";
            }
        };
        request.send(JSON.stringify({
            model: root.aiClient.model,
            messages: [
                { role: "system", content: "You are a concise vision assistant. Answer questions about the provided screenshot region." },
                { role: "user", content: [
                    { type: "text", text: "Describe and explain anything important in this screenshot region." },
                    { type: "image_url", image_url: { url: "data:image/png;base64," + b64 } }
                ] }
            ],
            temperature: 0.4,
            max_tokens: 512,
            stream: false
        }));
    }

    Connections {
        target: root.aiClient
        enabled: root.aiClient !== null
        function onStatusChanged() {
            if (!root.aiClient || root.pendingAiKind !== "translate") return;
            var status = root.aiClient.status;
            if (status === 2) {
                root.resultText = root.aiClient.response || "No translation returned";
                root.resultBusy = false;
                root.pendingAiKind = "";
            } else if (status === 3) {
                root.resultText = root.aiClient.errorDetail || root.aiClient.response || "Translation failed";
                root.resultBusy = false;
                root.pendingAiKind = "";
            }
        }
    }

    // ── Annotations / notifications ──
    property Components.Command annotationCommand: Components.Command {
        label: "Screenshot annotation"
        onExited: function(code) {
            if (code !== 0) {
                root.annotationCleanup.run(["rm", "-f", root.annotationInputFile]);
                root.notifyProcess.run(["notify-send", "Annotation failed",
                    root.annotationCommand.failureText(), "-u", "critical"]);
                root.lifecycle.requestClose("annotationFailed");
                return;
            }
            root.annotationFinalize.runShell(
                "if [ -s " + root.shellQuote(root.annotationOutputFile) + " ]; then printf saved; fi"
                + "; rm -f " + root.shellQuote(root.annotationInputFile));
        }
    }
    property Components.Command annotationFinalize: Components.Command {
        label: "Finish screenshot annotation"
        onExited: function(code) {
            if (code !== 0) {
                root.notifyProcess.run(["notify-send", "Annotation cleanup failed",
                    root.annotationFinalize.failureText(), "-u", "critical"]);
                root.lifecycle.requestClose("annotationFinalizeFailed");
            } else if (root.annotationFinalize.output.trim() === "saved") {
                root.annotationCopy.runShell("wl-copy < " + root.shellQuote(root.annotationOutputFile));
            } else {
                root.lifecycle.requestClose("annotationCancelled");
            }
        }
    }
    property Components.Command annotationCopy: Components.Command {
        label: "Copy annotated screenshot"
        onExited: function(code) {
            if (code !== 0) {
                root.notifyProcess.run(["notify-send", "Screenshot saved, copy failed",
                    root.annotationCopy.failureText(), "-u", "critical"]);
            } else {
                root.notifyProcess.run(["notify-send", "Annotated screenshot saved",
                    root.annotationOutputFile, "-t", "3000"]);
            }
            root.lifecycle.requestClose("annotationDone");
        }
    }
    property Components.Command annotationCleanup: Components.Command {
        label: "Clean up screenshot annotation"
    }
    property Components.Command notifyProcess: Components.Command { label: "Desktop notification" }

    // ── Lifecycle resets ──
    Connections {
        target: lifecycle
        function onClosed() {
            captureDelay.stop();
            slurpDelay.stop();
            root.stopWayfreeze();
            root.pendingCapture = null;
            root.captureHidden = false;
            root.showPreview = false;
            root.resultBusy = false;
            root.pendingAiKind = "";
            if (root.visionXhr) {
                try { root.visionXhr.abort(); } catch (e) {}
                root.visionXhr = null;
            }
        }
        function onOpened() {
            captureDelay.stop();
            slurpDelay.stop();
            root.showOcrResult = false;
            root.showWordOverlay = false;
            root.hasSelection = false;
            root.selecting = false;
            root.selX = 0; root.selY = 0; root.selW = 0; root.selH = 0;
            root.showPreview = false;
            root.captureFile = "";
            root.captureRegion = "";
            root.previewBusy = false;
            root.previewNotice = "";
            root.previewError = "";
            root.resultTitle = "";
            root.resultText = "";
            root.resultBusy = false;
            root.pendingAiKind = "";
            root.pickedHex = "";
            root.pickedRgb = "";
            root.pickedOklch = "";
            root.pickedWcag = "";
            root.analysisType = "";
            root.ocrWords = [];
            root.captureHidden = false;
            if (root.slurpAvailable && root.grimAvailable) root.startSlurpCapture();
            else Qt.callLater(function() { focusRoot.forceActiveFocus(); });
        }
    }

    // ── Focus + nested Escape ──
    FocusScope {
        id: focusRoot
        focus: lifecycle.interactive && !root.captureHidden
        anchors.fill: parent
        Keys.onEscapePressed: root.handleEscape()
        Keys.onPressed: function(event) {
            if (!root.showPreview) return;
            if (event.key === Qt.Key_C) { root.copyCapture(); event.accepted = true; }
            else if (event.key === Qt.Key_S) { root.saveCapture(); event.accepted = true; }
            else if (event.key === Qt.Key_O) { root.performOcr(); event.accepted = true; }
            else if (event.key === Qt.Key_E) { root.startEyedropper(); event.accepted = true; }
            else if (event.key === Qt.Key_P) { root.pinCapture(); event.accepted = true; }
            else if (event.key === Qt.Key_R) { root.redactCapture(); event.accepted = true; }
        }
    }

    function handleEscape() {
        if (showWordOverlay) { showWordOverlay = false; showOcrResult = true; return; }
        if (showOcrResult) { showOcrResult = false; return; }
        if (showPreview) { lifecycle.requestClose("escape"); return; }
        if (selecting) { selecting = false; return; }
        lifecycle.requestClose("escape");
    }

    // Keep the desktop at its original brightness while selecting.
    Item {
        anchors.fill: parent

        Rectangle {
            x: root.selX; y: root.selY; width: root.selW; height: root.selH
            color: "transparent"; border.color: Theme.Tokens.tonalPrimary
            border.width: 2; radius: 4
            visible: root.hasSelection || root.selecting

            Rectangle {
                anchors.left: parent.left; anchors.top: parent.top
                anchors.margins: -3; width: 6; height: 6; radius: 3
                color: Theme.Tokens.tonalPrimary
            }
            Rectangle {
                anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: -3; width: 6; height: 6; radius: 3
                color: Theme.Tokens.tonalPrimary
            }
            Rectangle {
                anchors.left: parent.left; anchors.bottom: parent.bottom
                anchors.margins: -3; width: 6; height: 6; radius: 3
                color: Theme.Tokens.tonalPrimary
            }
            Rectangle {
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: -3; width: 6; height: 6; radius: 3
                color: Theme.Tokens.tonalPrimary
            }
            Text {
                anchors.bottom: parent.top; anchors.left: parent.left
                anchors.margins: 4
                text: Math.round(root.selW) + "×" + Math.round(root.selH)
                color: Theme.Tokens.textPrimary
                font.pixelSize: Theme.Tokens.typographyLabelSmall
                style: Text.Outline; styleColor: "#000000"
            }
        }
    }

    // ── Mouse region selector (manual fallback) ──
    MouseArea {
        anchors.fill: parent
        enabled: lifecycle.active && !root.captureHidden && !root.showPreview
            && !root.showOcrResult && !root.showWordOverlay
        cursorShape: lifecycle.active && !root.captureHidden && !root.showPreview
            && !root.showOcrResult ? Qt.CrossCursor : Qt.ArrowCursor

        onPressed: function(mouse) {
            if (root.showPreview || root.showOcrResult) return
            root.dragStartX = mouse.x; root.dragStartY = mouse.y
            root.selX = mouse.x; root.selY = mouse.y
            root.selW = 0; root.selH = 0
            root.selecting = true; root.hasSelection = false
            root.previewError = ""
        }
        onPositionChanged: function(mouse) {
            if (!root.selecting) return
            var x1 = Math.min(root.dragStartX, mouse.x)
            var y1 = Math.min(root.dragStartY, mouse.y)
            var x2 = Math.max(root.dragStartX, mouse.x)
            var y2 = Math.max(root.dragStartY, mouse.y)
            root.selX = x1; root.selY = y1
            root.selW = x2 - x1; root.selH = y2 - y1
        }
        onReleased: function(mouse) {
            if (!root.selecting) return
            root.selecting = false
            if (root.selW < 10 || root.selH < 10) {
                root.hasSelection = false
                return
            }
            root.hasSelection = true
            root.startManualRegionCapture()
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.Tokens.scaled(Theme.Tokens.heightToolbar + Theme.Tokens.spacingLg)
        implicitWidth: selectionHint.implicitWidth + Theme.Tokens.scaled(Theme.Tokens.spacingXl)
        height: Theme.Tokens.scaled(Theme.Tokens.heightChip)
        radius: Theme.Tokens.radiusPill
        color: Theme.Tokens.surfaceSurfaceContainerHigh
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1
        visible: lifecycle.active && !root.hasSelection && !root.selecting && !root.showPreview && !root.showOcrResult
        opacity: lifecycle.openProgress
        Accessible.name: "Drag to select a region. Escape cancels capture."

        Text {
            id: selectionHint
            anchors.centerIn: parent
            text: root.slurpAvailable
                ? "Drag to select a region  ·  Esc cancels  ·  slurp is ready"
                : "Drag to select a region  ·  Esc to cancel"
            color: Theme.Tokens.textPrimary
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelMedium
        }
    }

    // ── Floating bottom-right preview card ──
    Rectangle {
        id: previewCard
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: Theme.Tokens.scaled(Theme.Tokens.spacingXl)
        anchors.bottomMargin: Theme.Tokens.scaled(Theme.Tokens.spacingXl)
        width: Math.min(parent.width - Theme.Tokens.scaled(48), Theme.Tokens.scaled(440))
        height: previewColumn.implicitHeight + Theme.Tokens.spacingLg * 2
        color: "transparent"
        visible: root.showPreview && !root.captureHidden && !root.showOcrResult
        opacity: visible ? 1 : 0
        z: 20

        Components.NoxLiquidGlass {
            anchors.fill: parent
            mode: Theme.Tokens.glassMode
            tint: Theme.Tokens.surfaceCard
            cornerRadius: Theme.Tokens.radiusXl
            elevationLevel: Theme.Tokens.elevationOverlay
            glassAlpha: 0.96
        }

        ColumnLayout {
            id: previewColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingSm

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingSm
                Text {
                    text: "\uF030"
                    color: Theme.Tokens.tonalPrimary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconSm
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: root.selectionSizeLabel() !== "" ? "Capture · " + root.selectionSizeLabel() : "Capture"
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.captureFile === "" ? "" : root.captureFile.split("/").pop()
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideMiddle
                    }
                }
                Components.IconButton {
                    iconText: "\uF00D"
                    accessibleName: "Close capture"
                    onClicked: root.lifecycle.requestClose("closeButton")
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.Tokens.scaled(150)
                radius: Theme.Tokens.radiusMd
                color: Theme.Tokens.surfaceSurfaceContainerHighest
                clip: true
                border.color: Theme.Tokens.outlineSubtle
                border.width: 1

                Image {
                    anchors.fill: parent
                    anchors.margins: 2
                    source: root.captureFile !== "" ? ("file://" + root.captureFile) : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    smooth: true
                }
                Text {
                    anchors.centerIn: parent
                    visible: root.captureFile === ""
                    text: "\uF03E"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconLg
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingXs

                Repeater {
                    model: root.actionList()
                    delegate: Rectangle {
                        id: actionChip
                        required property var modelData
                        readonly property bool ho: chipHover.hovered
                        width: chipRow.implicitWidth + Theme.Tokens.spacingMd * 2
                        height: Theme.Tokens.scaled(30)
                        radius: Theme.Tokens.radiusPill
                        color: root.previewBusy && !modelData.enabled
                            ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.5)
                            : chipHover.hovered && modelData.enabled
                                ? Theme.Tokens.tonalPrimaryContainer
                                : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.78)
                        border.color: chipHover.hovered && modelData.enabled
                            ? Theme.Tokens.tonalPrimary : Theme.Tokens.glass(Theme.Tokens.outlineSubtle, 0.7)
                        border.width: 1
                        opacity: modelData.enabled ? 1.0 : Theme.Tokens.opacityDisabled

                        Row {
                            id: chipRow
                            anchors.centerIn: parent
                            spacing: Theme.Tokens.spacingXs
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: actionChip.modelData.glyph
                                color: Theme.Tokens.tonalPrimary
                                font.family: Theme.Tokens.iconFont
                                font.pixelSize: Theme.Tokens.typographyBodySmall
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: actionChip.modelData.label
                                color: Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                            }
                        }

                        HoverHandler {
                            id: chipHover
                            enabled: actionChip.modelData.enabled
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            enabled: actionChip.modelData.enabled
                            onTapped: root.handlePreviewAction(actionChip.modelData.id)
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.previewNotice !== "" || root.previewError !== ""
                text: root.previewError !== "" ? root.previewError : root.previewNotice
                color: root.previewError !== "" ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyLabelSmall
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 2
            }

            // Eyedropper readout: swatch + hex + OKLCH + WCAG contrast.
            Rectangle {
                Layout.fillWidth: true
                visible: root.pickedHex !== ""
                Layout.preferredHeight: visible ? colorRow.implicitHeight + Theme.Tokens.spacingSm * 2 : 0
                radius: Theme.Tokens.radiusSm
                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.8)
                border.color: Theme.Tokens.outlineSubtle
                border.width: 1

                RowLayout {
                    id: colorRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.Tokens.spacingSm
                    spacing: Theme.Tokens.spacingSm

                    Rectangle {
                        width: Theme.Tokens.scaled(34)
                        height: width
                        radius: Theme.Tokens.radiusSm
                        color: root.pickedHex
                        border.color: Theme.Tokens.textPrimary
                        border.width: 1
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            text: root.pickedHex + "  ·  " + root.pickedRgb
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.typographyLabelMedium
                        }
                        Text {
                            text: root.pickedOklch
                            color: Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                        Text {
                            text: "WCAG " + root.pickedWcag
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }
                    Components.IconButton {
                        iconText: "\uF0C5"
                        accessibleName: "Copy hex colour"
                        implicitWidth: Theme.Tokens.scaled(30)
                        implicitHeight: Theme.Tokens.scaled(30)
                        onClicked: root.copyPickedHex()
                    }
                }
            }

            // Translation / Ask AI result.
            Rectangle {
                Layout.fillWidth: true
                visible: root.resultBusy || root.resultText !== ""
                Layout.preferredHeight: visible ? resultColumn.implicitHeight + Theme.Tokens.spacingSm * 2 : 0
                radius: Theme.Tokens.radiusSm
                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.8)
                border.color: Theme.Tokens.outlineSubtle
                border.width: 1

                ColumnLayout {
                    id: resultColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.Tokens.spacingSm
                    spacing: Theme.Tokens.spacingXs

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.Tokens.spacingXs
                        Components.LoadingIndicator { visible: root.resultBusy }
                        Text {
                            Layout.fillWidth: true
                            text: root.resultTitle !== "" ? root.resultTitle : "Result"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                        }
                        Components.IconButton {
                            iconText: "\uF00D"
                            accessibleName: "Close result"
                            implicitWidth: Theme.Tokens.scaled(26)
                            implicitHeight: Theme.Tokens.scaled(26)
                            visible: !root.resultBusy
                            onClicked: {
                                root.resultText = "";
                                root.resultTitle = "";
                                root.resultBusy = false;
                            }
                        }
                    }
                    Flickable {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(Theme.Tokens.scaled(130),
                            Math.max(Theme.Tokens.scaled(24), resultBody.implicitHeight))
                        clip: true
                        contentWidth: width
                        contentHeight: resultBody.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        Text {
                            id: resultBody
                            width: parent.width
                            text: root.resultText !== "" ? root.resultText : "Thinking…"
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }

    // ── OCR result overlay ──
    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.5, Theme.Tokens.scaled(500))
        height: Math.min(parent.height * 0.4, Theme.Tokens.scaled(300))
        radius: Theme.Tokens.radiusXl
        color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, Theme.Tokens.glassPanelAlpha)
        border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha); border.width: 1
        visible: root.showOcrResult
        opacity: root.showOcrResult ? 1 : 0
        z: 30

        ColumnLayout {
            anchors.fill: parent; anchors.margins: Theme.Tokens.spacingLg
            spacing: Theme.Tokens.spacingMd

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "OCR Result"; color: Theme.Tokens.textPrimary
                    font.pixelSize: Theme.Tokens.typographyTitleLarge; font.bold: true
                    font.family: Theme.Tokens.typographyDisplayFamily
                    Layout.fillWidth: true
                }
                Rectangle {
                    visible: root.analysisType !== ""
                    height: Theme.Tokens.scaled(Theme.Tokens.heightChip)
                    implicitWidth: analysisTypeLabel.width + Theme.Tokens.scaled(Theme.Tokens.spacingMd)
                    radius: Theme.Tokens.radiusPill
                    color: Theme.Tokens.surfaceSurfaceVariant
                    Text {
                        id: analysisTypeLabel; anchors.centerIn: parent
                        text: root.analysisType.toUpperCase()
                        color: Theme.Tokens.tonalPrimary
                        font.pixelSize: Theme.Tokens.typographyLabelSmall; font.bold: true
                    }
                }
                Components.IconButton {
                    iconText: "\uF0EA"; accessibleName: "Copy OCR text"
                    onClicked: root.copyText(root.ocrText)
                }
                Components.IconButton {
                    iconText: "\uF0C1"; accessibleName: "Open URL"
                    visible: root.analysisType === "url"
                    onClicked: root.openAnalyzedText()
                }
                Components.IconButton {
                    iconText: "\uF0EB"; accessibleName: "Ask AI"
                    visible: root.analysisType === "ai"
                    onClicked: root.openAnalyzedText()
                }
                Components.IconButton {
                    iconText: "\uF017"; accessibleName: "Translate text"
                    onClicked: root.performTranslate()
                }
                Components.IconButton {
                    iconText: "\uF00D"; accessibleName: "Close OCR"
                    onClicked: root.handleEscape()
                }
            }

            RowLayout {
                Layout.fillWidth: true; visible: root.ocrWords.length > 0
                Components.Toggle {
                    accessibleName: "Show word highlights"
                    checked: root.showWordOverlay
                    onToggled: root.showWordOverlay = !root.showWordOverlay
                }
                Text {
                    text: "Show word highlights (" + root.ocrWords.length + " words)"
                    color: Theme.Tokens.textSecondary
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }

            Flickable {
                Layout.fillWidth: true; Layout.fillHeight: true
                contentHeight: ocrBody.height + Theme.Tokens.spacingMd; clip: true

                TextEdit {
                    id: ocrBody
                    width: parent ? parent.width : 0
                    text: root.ocrText || "No text detected."
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                    wrapMode: Text.Wrap; readOnly: true; selectByMouse: true
                }
            }
        }
    }

    // ── Word overlay ──
    WordOverlay {
        id: wordOverlay
        visible: root.showWordOverlay && root.ocrWords.length > 0
        z: 40; words: root.ocrWords
        regionX: root.selX; regionY: root.selY; scaleFactor: 1.0
        onWordCopied: function(text) { root.copyText(text) }
        onWordSelected: function(index, text) { root.ocrText = text; root.showOcrResult = true }
    }

    // ── Regions + actions ──
    function globalRegion() {
        var ox = root.screen && root.screen.x !== undefined ? Number(root.screen.x) : 0
        var oy = root.screen && root.screen.y !== undefined ? Number(root.screen.y) : 0
        return Math.round(ox + root.selX) + "," + Math.round(oy + root.selY) + " "
            + Math.round(root.selW) + "x" + Math.round(root.selH)
    }

    function performAction(action) {
        root.captureWithoutOverlay(function() { root.playSound("shutter"); root.executeAction(action) })
    }

    function executeAction(action) {
        var region = root.globalRegion();
        var ts = new Date().toISOString().replace(/[:T]/g, "-").replace(/\..*$/, "")
            + "-" + Math.floor(Math.random() * 1000000);
        switch (action) {
        case "copy":
            copyToClipboard.run(["bash", "-o", "pipefail", "-c",
                "grim -g \"" + region + "\" - | wl-copy"]);
            break;
        case "save": {
            var base = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures");
            var file = base + "/Screenshots/" + ts + ".png";
            saveScreenshot.runShell(
                "mkdir -p \"$(dirname '" + file.replace(/'/g, "'\\''") + "')\""
                + " && grim -g \"" + region + "\" \"" + file + "\""
                + " && notify-send 'Screenshot saved' \"" + file + "\" -t 3000"
                + " || exit 1");
            break;
        }
        case "annotate": {
            var base2 = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures");
            annotationInputFile = "/tmp/nox-capture-annotation-" + ts + ".png";
            annotationOutputFile = base2 + "/Screenshots/Annotated-" + ts + ".png";
            annotationCommand.runShell(
                "mkdir -p " + root.shellQuote(base2 + "/Screenshots")
                + " && grim -g " + root.shellQuote(region) + " " + root.shellQuote(annotationInputFile)
                + " && satty --filename " + root.shellQuote(annotationInputFile)
                + " --output-filename " + root.shellQuote(annotationOutputFile));
            break;
        }
        }
    }

    property string annotationInputFile: ""
    property string annotationOutputFile: ""

    property Components.Command copyToClipboard: Components.Command {
        label: "Copy image"
        stdinEnabled: false
        onExited: function(code) {
            root.completeCapture(code === 0);
            if (code !== 0) root.showCopyFailure(root.copyToClipboard);
            else { root.showCopySuccess(); lifecycle.requestClose("copyDone"); }
        }
    }
    property Components.Command saveScreenshot: Components.Command {
        label: "Save screenshot"
        onExited: function(code) {
            root.completeCapture(code === 0);
            if (code !== 0) root.notifyProcess.run(["notify-send", "Save failed",
                root.saveScreenshot.failureText(), "-u", "critical"]);
            else lifecycle.requestClose("saveDone");
        }
    }
    property Components.Command textCopyProcess: Components.Command {
        label: "Copy text"
        stdinEnabled: true
        onExited: function(code) {
            if (code !== 0) root.showCopyFailure(root.textCopyProcess);
            else { root.showCopySuccess(); lifecycle.requestClose("textCopyDone"); }
        }
    }

    property bool copyFailureVisible: false
    property bool copySuccessVisible: false
    function showCopyFailure(failed) {
        copyFailureVisible = true
        notifyProcess.run(["notify-send", "Copy failed",
            failed ? failed.failureText() : "Copy failed", "-u", "critical"])
        Qt.callLater(function() { copyFailureVisible = false })
    }
    function showCopySuccess() {
        copySuccessVisible = true
        Qt.callLater(function() { copySuccessVisible = false })
    }

    function copyText(text) {
        if (!text || text === "" || text === "Recognizing text…" || text === "OCR failed. Is tesseract installed?") return
        textCopyProcess.stdinEnabled = true
        textCopyProcess.run(["wl-copy"])
        Qt.callLater(function() {
            if (textCopyProcess.running) {
                textCopyProcess.process.write(text)
                textCopyProcess.stdinEnabled = false
            }
        })
    }

    // ── OCR pipeline ──
    property string ocrCaptureFile: ""
    property string ocrPageSegmentationMode: "3"
    property bool ocrBusy: false

    function performOcr() {
        if (ocrBusy || captureHidden || !lifecycle.active) return
        if (!OcrText.validLanguage(ocrLanguage)) {
            showOcrResult = true
            ocrText = "OCR language setting is invalid"
            return
        }
        ocrBusy = true
        root.captureWithoutOverlay(function() { root.executeOcr() })
    }

    function executeOcr() {
        var region = root.globalRegion()
        root.showOcrResult = true
        root.ocrText = "Recognizing text…"; root.ocrWords = []; root.analysisType = ""

        // Fail loudly and specifically when a required binary is absent,
        // instead of running a pipeline that dies on its first command.
        if (!Config.Apps.isAvailable("grim")) { root.ocrText = "Cannot capture: grim is not installed"; root.ocrBusy = false; root.completeCapture(false); return }
        if (!Config.Apps.isAvailable("tesseract")) { root.ocrText = "OCR unavailable: tesseract is not installed"; root.ocrBusy = false; root.completeCapture(false); return }

        var w = Math.round(root.selW); var h = Math.round(root.selH)
        ocrPageSegmentationMode = root.settings && root.settings.rawMode ? "6"
            : (h < 30 || w / h > 10) ? "7" : "3"

        // Capture once to a temp file, then derive both the OCR text and the
        // TSV word boxes from it. No second grim capture.
        var ts = String(Date.now())
        ocrCaptureFile = "/tmp/nox-ocr-" + ts + ".png"

        ocrCaptureProcess.run(["grim", "-g", region, ocrCaptureFile])
    }

    property Components.Command ocrCaptureProcess: Components.Command {
        label: "Capture OCR region"
        onExited: function(code) {
            if (code !== 0) {
                root.ocrText = "Capture failed: " + root.ocrCaptureProcess.failureText()
                root.ocrBusy = false
                root.completeCapture(false)
                root.cleanupOcrCapture()
                return
            }
            if (!root.ocrProcess.run(["tesseract", root.ocrCaptureFile, "stdout",
                "-l", OcrText.validLanguage(root.ocrLanguage), "--oem", "1",
                "--psm", root.ocrPageSegmentationMode])) {
                root.ocrText = "OCR could not start"
                root.ocrBusy = false
                root.completeCapture(false)
                root.cleanupOcrCapture()
            }
        }
    }

    property Components.Command ocrProcess: Components.Command {
        label: "OCR"
        onExited: function(code) {
            root.completeCapture(false)
            var text = OcrText.normalize(root.ocrProcess.output,
                root.settings && root.settings.rawMode,
                root.settings && root.settings.singleLine)
            if (code !== 0 || text === "") {
                root.ocrText = code !== 0
                    ? "OCR failed: " + root.ocrProcess.failureText()
                    : "No text recognised in the selection"
                root.ocrBusy = false
                root.cleanupOcrCapture()
                return
            }
            root.ocrText = text; root.analysisType = root.analyzeText(text)
            notifyProcess.run(["notify-send", "OCR ready", "Select the result to copy it", "-t", "3000"])
            // Use the same captured file for TSV word boxes - no second grim capture
            if (!tsvProcess.run(["tesseract", root.ocrCaptureFile, "stdout", "-l",
                OcrText.validLanguage(root.ocrLanguage), "tsv"])) {
                root.ocrBusy = false
                root.cleanupOcrCapture()
            }
        }
    }

    property Components.Command tsvProcess: Components.Command {
        label: "OCR word boxes"
        onExited: function(code) {
            if (code === 0) root.parseTsv(root.tsvProcess.output)
            root.ocrBusy = false
            root.cleanupOcrCapture()
        }
    }

    property Components.Command ocrCleanup: Components.Command { label: "OCR cleanup" }

    function cleanupOcrCapture() {
        if (!ocrCaptureFile) return
        ocrCleanup.run(["rm", "-f", ocrCaptureFile])
        ocrCaptureFile = ""
    }

    function parseTsv(tsv) {
        var lines = tsv.split("\n"); var words = []; var header = true
        var colLevel = -1, colX = -1, colY = -1, colW = -1, colH = -1, colText = -1, colConf = -1
        for (var i = 0; i < lines.length; i++) {
            var parts = lines[i].split("\t")
            if (parts.length < 5) continue
            if (header) {
                for (var c = 0; c < parts.length; c++) {
                    if (parts[c] === "level") colLevel = c
                    else if (parts[c] === "left") colX = c
                    else if (parts[c] === "top") colY = c
                    else if (parts[c] === "width") colW = c
                    else if (parts[c] === "height") colH = c
                    else if (parts[c] === "text") colText = c
                    else if (parts[c] === "conf") colConf = c
                }
                header = false; continue
            }
            var level = parseInt(parts[colLevel])
            if (level !== 5) continue
            var conf = parseInt(parts[colConf])
            if (conf < 10) continue
            words.push({
                x: parseFloat(parts[colX]) || 0,
                y: parseFloat(parts[colY]) || 0,
                w: parseFloat(parts[colW]) || 0,
                h: parseFloat(parts[colH]) || 0,
                text: parts[colText] || "",
                confidence: conf,
                line: 0
            })
        }
        root.ocrWords = words
    }

    function analyzeText(text) {
        if (!text || text === "") return ""
        if (/^https?:\/\/[^\s]{4,}$/i.test(text.trim())) return "url"
        if (/^[a-z0-9]([a-z0-9-]*[a-z0-9])?\.[a-z]{2,}(\/\S*)?$/i.test(text.trim().split("\n")[0]))
            return "url"
        var codeCount = 0; var lines = text.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim()
            if (/^(function|const|let|var|if|for|while|import|export|def |class |int |String|public |private |=>)/.test(line))
                codeCount++
            if (/[{}().;]$/.test(line)) codeCount++
            if (/^[a-zA-Z_]\w*\s*\(/.test(line)) codeCount++
        }
        if (codeCount >= 3 || (codeCount >= 2 && lines.length >= 3)) return "code"
        if (lines.length === 1 && text.trim().split(/\s+/).length <= 2 && text.length < 60)
            return "dictionary"
        var wordCount = text.split(/\s+/).length
        var aiThreshold = (root.settings && root.settings.aiThreshold) || 15
        if (wordCount >= aiThreshold) return "ai"
        if (wordCount > 2) return "search"
        return ""
    }

    function openAnalyzedText() {
        if (root.analysisType === "url") {
            var url = root.ocrText.trim()
            if (!url.startsWith("http")) url = "https://" + url
            Config.Apps.invoke("xdgOpen", [url])
        } else if (root.analysisType === "ai") {
            // Shared AI client — noxd has no `ai_query` action and rejects it
            // with invalid_request (probed).
            if (root.aiClient) root.aiClient.ask(root.ocrText, "Explain or summarise the following text concisely.")
            else console.warn("capture: AI analysis requested but no AI client is wired")
        }
    }

    function fullScreenSave() {
        var base = Quickshell.env("XDG_PICTURES_DIR") || (Quickshell.env("HOME") + "/Pictures")
        var file = base + "/Screenshots/" + new Date().toISOString().replace(/[:T]/g, "-").replace(/\..*$/, "") + ".png"
        root.captureWithoutOverlay(function() { root.fullScreenCaptureRequested(file) })
    }

    // ── Public API ──
    function toggle() { lifecycle.toggle() }
    function open() { lifecycle.open() }
    function close() { lifecycle.requestClose("close"); }
}
