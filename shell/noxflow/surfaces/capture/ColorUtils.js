.pragma library

// ColorUtils — hex -> OKLCH + WCAG contrast helpers for the Capture 2.0
// eyedropper readout. Pure functions so the conversions can be unit-checked.

function clamp01(v) {
    return Math.max(0, Math.min(1, Number(v) || 0));
}

function normalizeHex(input) {
    var raw = String(input || "").trim();
    if (raw.charAt(0) === "#") raw = raw.slice(1);
    raw = raw.replace(/[^0-9a-fA-F]/g, "").toLowerCase();
    if (raw.length === 3) raw = raw[0] + raw[0] + raw[1] + raw[1] + raw[2] + raw[2];
    if (raw.length !== 6) return "";
    return "#" + raw;
}

function hexToRgb(hex) {
    var h = normalizeHex(hex);
    if (h === "") return null;
    return {
        r: parseInt(h.slice(1, 3), 16) / 255,
        g: parseInt(h.slice(3, 5), 16) / 255,
        b: parseInt(h.slice(5, 7), 16) / 255
    };
}

function toLinear(c) {
    return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function rgbToOklab(rgb) {
    var r = toLinear(rgb.r);
    var g = toLinear(rgb.g);
    var b = toLinear(rgb.b);
    var l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b;
    var m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b;
    var s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b;
    var l_ = Math.cbrt(l);
    var m_ = Math.cbrt(m);
    var s_ = Math.cbrt(s);
    return {
        L: 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        a: 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        b: 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    };
}

function oklch(hex) {
    var rgb = hexToRgb(hex);
    if (!rgb) return { L: 0, C: 0, H: 0 };
    var lab = rgbToOklab(rgb);
    var C = Math.sqrt(lab.a * lab.a + lab.b * lab.b);
    var H = Math.atan2(lab.b, lab.a) * 180 / Math.PI;
    if (H < 0) H += 360;
    return { L: lab.L, C: C, H: H };
}

function oklchString(hex) {
    var v = oklch(hex);
    return "oklch(" + v.L.toFixed(3) + " " + v.C.toFixed(3) + " " + v.H.toFixed(1) + ")";
}

function relativeLuminance(hex) {
    var rgb = hexToRgb(hex);
    if (!rgb) return 0;
    return 0.2126 * toLinear(rgb.r) + 0.7152 * toLinear(rgb.g) + 0.0722 * toLinear(rgb.b);
}

function contrastRatio(a, b) {
    var la = relativeLuminance(a);
    var lb = relativeLuminance(b);
    var hi = Math.max(la, lb);
    var lo = Math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
}

function describe(input) {
    var hex = normalizeHex(input);
    if (hex === "") return null;
    var rgb = hexToRgb(hex);
    var okl = oklch(hex);
    var onBlack = contrastRatio(hex, "#000000");
    var onWhite = contrastRatio(hex, "#ffffff");
    return {
        hex: hex,
        rgb: "rgb(" + Math.round(rgb.r * 255) + ", " + Math.round(rgb.g * 255) + ", " + Math.round(rgb.b * 255) + ")",
        oklch: oklchString(hex),
        onBlack: onBlack.toFixed(2) + ":1",
        onWhite: onWhite.toFixed(2) + ":1",
        best: onBlack >= onWhite ? "black" : "white"
    };
}
