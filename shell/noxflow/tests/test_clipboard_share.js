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
    const copyEntryMatch = panel.match(/function copyEntry\(entry, closeAfterCopy\)\s*\{[\s\S]*?\n    \}/);
    if (!copyEntryMatch || !copyEntryMatch[0].includes("clipModel.copyEntry(entry.id)")) throw new Error("ClipboardPanel must delegate copy to Author Clipboard");
    if (/wtype|ydotool/.test(panel)) throw new Error("ClipboardPanel must not paste into an unconfirmed focus target");
    console.log("  Author Clipboard integration checks passed");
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
testClipboardModelPersistence();

console.log("all clipboard/share contract tests passed");
