import { readFileSync } from "fs";
import { fileURLToPath } from "url";
import { dirname, join } from "path";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
// __dirname is shell/noxflow/tests
// NOXFLOW_ROOT is shell/noxflow (the project root for these tests)
const NOXFLOW_ROOT = join(__dirname, "..");

// ClipboardPanel and ClipboardModel use Author Clipboard for data access.
function testClipboardCopyContract() {
    const panel = readFileSync(join(NOXFLOW_ROOT, "surfaces/clipboard/ClipboardPanel.qml"), "utf8");
    const model = readFileSync(join(NOXFLOW_ROOT, "ClipboardModel.qml"), "utf8");
    if (!model.includes('"author-clipboard-ctl", "history", "--json"')) throw new Error("ClipboardModel must read Author Clipboard history");
    if (!model.includes('"author-clipboard-ctl", "copy", String(id)')) throw new Error("ClipboardModel must copy by backend item ID");
    if (!model.includes("contentType") || !model.includes("mimeType")) throw new Error("ClipboardModel must preserve image and MIME metadata");
    const copyEntryMatch = panel.match(/function copyEntry\(entry\)[\s\S]*?\{[\s\S]*?\}/);
    if (!copyEntryMatch || !copyEntryMatch[0].includes("clipModel.copyEntry(entry.id)")) throw new Error("ClipboardPanel must delegate copy to Author Clipboard");
    console.log("  Author Clipboard integration checks passed");
}

// ── NF-20: QuickShare must use stable device ID, not array index ──
// selectedDeviceIndex is racy when devices reorder between selection and send.
// The fix captures selectedDeviceId at selection time and validates presence
// before sending, using a stable string ID rather than array position.
function testQuickShareStableIdentity() {
    const share = readFileSync(join(NOXFLOW_ROOT, "surfaces/share/QuickShareContent.qml"), "utf8");

    // Must use selectedDeviceId (string) not selectedDeviceIndex (int)
    if (share.includes("property int selectedDeviceIndex")) {
        throw new Error("QuickShareContent must not use selectedDeviceIndex int - use selectedDeviceId string for stable identity");
    }

    // Must have selectedDeviceId property of type string
    if (!share.includes("property string selectedDeviceId")) {
        throw new Error("QuickShareContent must have property string selectedDeviceId");
    }

    // TapHandler must capture modelData.id, not array index
    const tapHandlerMatch = share.match(/onTapped:\s*root\.selectedDeviceId\s*=/);
    if (!tapHandlerMatch) {
        throw new Error("QuickShareContent TapHandler must capture modelData.id as selectedDeviceId");
    }

    // sendFiles must check selectedDeviceId (string), not index
    if (!share.includes("!root.selectedDeviceId")) {
        throw new Error("QuickShareContent sendFiles must guard on selectedDeviceId");
    }

    // onExited handler must verify device is still present by ID before sending
    if (!share.includes("deviceStillPresent") || !share.includes("selectedDeviceId")) {
        throw new Error("QuickShareContent onExited must verify device still present by ID");
    }

    // The send call must use selectedDeviceId, not devices[index].id
    if (share.includes("transfer.send(root.transfer.devices[") ||
        share.includes("transfer.send(root.transfer.devices[root.selectedDeviceIndex]")) {
        throw new Error("QuickShareContent must not send using devices[index] - use captured selectedDeviceId");
    }

    console.log("  quick share stable identity checks passed");
}

// ClipboardModel must remain a view of the backend, not a second store.
function testClipboardModelPersistence() {
    const model = readFileSync(join(NOXFLOW_ROOT, "ClipboardModel.qml"), "utf8");
    if (model.includes("clipboard.json") || model.includes("storagePath")) throw new Error("ClipboardModel must not maintain a second history store");
    if (!model.includes('"author-clipboard-ctl", "clear"')) throw new Error("ClipboardModel clear must use Author Clipboard");
    console.log("  single-backend clipboard checks passed");
}

console.log("testing clipboard and share contract...");

testClipboardCopyContract();
testQuickShareStableIdentity();
testClipboardModelPersistence();

console.log("all clipboard/share contract tests passed");
