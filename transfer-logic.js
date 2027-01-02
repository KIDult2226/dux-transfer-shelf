.pragma library

// Pure data/geometry helpers shared by the transferShelf QML components and
// the Node tests. Keep this file free of Qt/DMS dependencies.

var MAX_ENTRY_BYTES = 52428800; // DMS clipboard maxEntrySize (50 MiB)
var DEFAULT_DRAG_IMAGE_MAX_BYTES = 16777216; // 16 MiB raw image drag threshold
var DEFAULT_MAX_PINNED = 25;
var DEFAULT_LONG_PRESS_MS = 250;
var FULLSCREEN_CONFIRM_WINDOW_MS = 2000;
var DEFAULT_WIDTH = 360;
var DEFAULT_HEIGHT = 600;
var DEFAULT_MARGIN = 16;

function clamp(value, minValue, maxValue) {
    if (maxValue < minValue)
        return minValue;
    return Math.max(minValue, Math.min(maxValue, value));
}

function fitSize(preferredW, preferredH, screenW, screenH, margin) {
    var m = Math.max(0, Number(margin) || 0);
    var sw = Number(screenW) || 0;
    var sh = Number(screenH) || 0;
    var pw = Number(preferredW) || DEFAULT_WIDTH;
    var ph = Number(preferredH) || DEFAULT_HEIGHT;
    if (sw <= 0 || sh <= 0)
        return { w: Math.round(pw), h: Math.round(ph) };
    var availW = Math.max(0, sw - 2 * m);
    var availH = Math.max(0, sh - 2 * m);
    var w = clamp(Math.round(pw), Math.min(240, availW), availW);
    var h = clamp(Math.round(ph), Math.min(240, availH), availH);
    return { w: Math.round(w), h: Math.round(h) };
}

function clampPosition(x, y, w, h, screenW, screenH, margin) {
    var m = Math.max(0, Number(margin) || 0);
    var sw = Math.max(0, Number(screenW) || 0);
    var sh = Math.max(0, Number(screenH) || 0);
    var fitted = fitSize(w, h, sw, sh, m);
    var fw = fitted.w;
    var fh = fitted.h;
    var maxX = Math.max(m, sw - m - fw);
    var maxY = Math.max(m, sh - m - fh);
    var px = Number.isFinite(Number(x)) ? Number(x) : m;
    var py = Number.isFinite(Number(y)) ? Number(y) : m;
    return {
        x: Math.round(clamp(px, m, maxX)),
        y: Math.round(clamp(py, m, maxY)),
        w: fw,
        h: fh
    };
}

function normalizePosition(x, y, w, h, screenW, screenH, margin) {
    var m = Math.max(0, Number(margin) || 0);
    var sw = Math.max(0, Number(screenW) || 0);
    var sh = Math.max(0, Number(screenH) || 0);
    var p = clampPosition(x, y, w, h, sw, sh, m);
    var travelX = sw - 2 * m - p.w;
    var travelY = sh - 2 * m - p.h;
    return {
        nx: travelX > 0 ? clamp((p.x - m) / travelX, 0, 1) : 0.5,
        ny: travelY > 0 ? clamp((p.y - m) / travelY, 0, 1) : 0.5
    };
}

function denormalizePosition(saved, w, h, screenW, screenH, margin) {
    var m = Math.max(0, Number(margin) || 0);
    var sw = Math.max(0, Number(screenW) || 0);
    var sh = Math.max(0, Number(screenH) || 0);
    var fitted = fitSize(w, h, sw, sh, m);
    var nx = saved && Number.isFinite(Number(saved.nx)) ? clamp(Number(saved.nx), 0, 1) : 1;
    var ny = saved && Number.isFinite(Number(saved.ny)) ? clamp(Number(saved.ny), 0, 1) : 0.5;
    var travelX = Math.max(0, sw - 2 * m - fitted.w);
    var travelY = Math.max(0, sh - 2 * m - fitted.h);
    return clampPosition(m + nx * travelX, m + ny * travelY, fitted.w, fitted.h, sw, sh, m);
}

function defaultPosition(w, h, screenW, screenH, margin) {
    var m = Math.max(0, Number(margin) || 0);
    var sw = Math.max(0, Number(screenW) || 0);
    var sh = Math.max(0, Number(screenH) || 0);
    var fitted = fitSize(w, h, sw, sh, m);
    var x = sw - m - fitted.w;
    var y = Math.round((sh - fitted.h) / 2);
    return clampPosition(x, y, fitted.w, fitted.h, sw, sh, m);
}

function positionKey(screenName) {
    var name = String(screenName || "default").replace(/[^A-Za-z0-9_.-]/g, "_");
    return "position." + name;
}

// Place the collapsed edge handle just inside a bound niri edge-gesture hot
// zone. niri claims touches on the hot zone boundary inclusively, so a 1 px
// logical inset is required beyond the reported width. When the gesture
// service is unavailable (older Dux), disabled, or the edge has no action,
// keep the legacy flush-to-edge position.
function edgeHandleX(screenW, handleW, onLeftHalf, edgeOffset) {
	var sw = Math.max(0, Number(screenW) || 0);
	var hw = Math.max(0, Number(handleW) || 0);
	var maxX = Math.max(0, sw - hw);
	var offset = Math.max(0, Number(edgeOffset) || 0);
	return onLeftHalf ? Math.min(maxX, offset) : Math.max(0, maxX - offset);
}

// Resolve the handle side setting. "auto" follows the shelf card side, while
// "left"/"right" pin the closed handle to that physical edge.
function edgeHandleOnLeft(sideSetting, cardOnLeftHalf) {
	var side = String(sideSetting === undefined || sideSetting === null ? "auto" : sideSetting).trim().toLowerCase();
	if (side === "left")
		return true;
	if (side === "right")
		return false;
	return cardOnLeftHalf === true;
}

// Map a 0..100 vertical handle position to the screen-edge travel range.
// 0% is the top edge, 50% the center and 100% the bottom edge.
function edgeHandleY(screenH, handleH, verticalPercent) {
	var sh = Math.max(0, Number(screenH) || 0);
	var hh = Math.max(0, Number(handleH) || 0);
	var maxY = Math.max(0, sh - hh);
	var pct = Number(verticalPercent);
	if (!Number.isFinite(pct))
		pct = 50;
	pct = clamp(pct, 0, 100);
	return Math.round(maxY * pct / 100);
}

// Effective edge-handle fill opacity (0..1). When fullscreen-transparent is
// enabled and a fullscreen window is active on the screen, the idle handle
// fades to 0 (100% transparent); during the double-swipe confirmation window
// ("hint") it fades to a subtle preview, and during drop hover ("full") it
// restores the user's configured opacity.
function edgeHandleEffectiveOpacity(configuredOpacity, fullscreenTransparent, fullscreenPresent, revealMode) {
	var base = Number(configuredOpacity);
	if (!Number.isFinite(base))
		base = 0.85;
	base = Math.max(0.15, Math.min(1, base));
	if (fullscreenTransparent === true && fullscreenPresent === true) {
		if (revealMode === "full" || revealMode === true)
			return base;
		if (revealMode === "hint")
			return Math.min(base, 0.55);
		return 0;
	}
	return base;
}

// Remaining milliseconds in the fullscreen double-swipe confirmation window.
// Returns 0 when unarmed, expired, or given invalid/backward timestamps.
function edgeHandleConfirmRemainingMs(armedAtMs, nowMs, windowMs) {
	var limit = Number(windowMs);
	if (!Number.isFinite(limit) || limit <= 0)
		limit = FULLSCREEN_CONFIRM_WINDOW_MS;
	var armed = Number(armedAtMs);
	var now = Number(nowMs);
	if (!Number.isFinite(armed) || !Number.isFinite(now) || armed < 0 || now < armed)
		return 0;
	var elapsed = now - armed;
	if (elapsed > limit)
		return 0;
	return limit - elapsed;
}

// Decide whether an inward edge-handle swipe opens the shelf immediately
// ("open") or arms the confirmation window and shows the gesture hint
// ("confirm"). Matches niri's 2000 ms inclusive boundary.
function edgeHandleSwipeAction(fullscreenDoubleSwipe, fullscreenPresent, armedAtMs, nowMs, windowMs) {
	if (fullscreenDoubleSwipe !== true || fullscreenPresent !== true)
		return "open";
	var limit = Number(windowMs);
	if (!Number.isFinite(limit) || limit <= 0)
		limit = FULLSCREEN_CONFIRM_WINDOW_MS;
	var armed = Number(armedAtMs);
	var now = Number(nowMs);
	if (Number.isFinite(armed) && Number.isFinite(now) && armed >= 0 && now >= armed && (now - armed) <= limit)
		return "open";
	return "confirm";
}

function edgeHandleConfirmIcon(handleOnLeft) {
	return handleOnLeft === true ? "swipe_right" : "swipe_left";
}

function edgeHandleConfirmMessageKey(handleOnLeft) {
	return handleOnLeft === true
		? "Swipe right again to open Transfer Shelf"
		: "Swipe left again to open Transfer Shelf";
}

// Swipe distance needed to summon/expand the shelf from its edge handle.
function edgeHandleSwipeThreshold(cardWidth) {
    var width = Number(cardWidth);
    if (!Number.isFinite(width) || width <= 0) {
        return 56;
    }
    return Math.max(44, Math.min(96, width * 0.18));
}

// Outward travel of the hide-by-swipe animation. It mirrors the shift used
// by the open/close reveal so the card tracks the finger one-to-one over this
// range and fades/scales to the same edge rest pose.
function shelfHideShift(cardWidth) {
	var width = Math.max(0, Number(cardWidth) || 0);
	return Math.min(132, width * 0.42);
}

// Outward swipe distance needed to finish hiding on release.
function shelfHideThreshold(cardWidth) {
	return Math.max(36, Math.min(84, shelfHideShift(cardWidth) * 0.42));
}

function shelfHideProgress(distance, cardWidth) {
	var shift = shelfHideShift(cardWidth);
	if (!(shift > 0))
		return 0;
	var d = Number(distance);
	if (!Number.isFinite(d))
		return 0;
	return clamp(d / shift, 0, 1);
}

// Ignore a tiny fingertip/lift retraction (up to 12 logical px) when deciding
// whether to finish the hide, while still letting a deliberate pull-back
// cancel the gesture.
function shelfHideReleaseDistance(peak, current) {
	var p = Math.max(0, Number(peak) || 0);
	var c = Math.max(0, Number(current) || 0);
	return c >= p - 12 ? Math.max(p, c) : c;
}

function shelfHideShouldAccept(peak, current, outwardVelocity, cardWidth) {
	var distance = shelfHideReleaseDistance(peak, current);
	var threshold = shelfHideThreshold(cardWidth);
	var velocity = Number(outwardVelocity) || 0;
	return distance >= threshold
		|| (distance >= threshold * 0.55 && velocity >= 850);
}

function baseMime(mimeType) {
    return String(mimeType || "").split(";")[0].trim().toLowerCase();
}

function classifyEntry(mimeType, isImage, altMimeType) {
    var mime = baseMime(mimeType);
    var alt = baseMime(altMimeType);
    // DMS marks a single local image file URI as IsImage even though its
    // payload is still text/uri-list; the path stays a file, not raw pixels.
    if (mime === "text/uri-list")
        return "files";
    if (isImage === true || mime.indexOf("image/") === 0)
        return "image";
    if (mime === "text/html" || alt === "text/html")
        return "html";
    return "text";
}

function normalizeEntry(raw) {
    if (!raw || typeof raw !== "object")
        return null;
    var id = Number(raw.id);
    if (!Number.isFinite(id) || id <= 0 || Math.floor(id) !== id)
        return null;
    var mimeType = String(raw.mimeType || "text/plain;charset=utf-8");
    var altMimeType = String(raw.altMimeType || "");
    var mime = baseMime(mimeType);
    var isImage = mime !== "text/uri-list" && (raw.isImage === true || mime.indexOf("image/") === 0);
    var size = Number(raw.size);
    if (!Number.isFinite(size) || size < 0)
        size = 0;
    var preview = raw.preview === undefined || raw.preview === null ? "" : String(raw.preview);
    var hash = raw.hash === undefined || raw.hash === null ? "" : String(raw.hash);
    return {
        id: id,
        mimeType: mimeType,
        altMimeType: altMimeType,
        preview: preview,
        size: size,
        timestamp: raw.timestamp || "",
        isImage: isImage,
        kind: classifyEntry(mimeType, isImage, altMimeType),
        pinned: raw.pinned === true,
        hash: hash
    };
}

function normalizeEntries(list) {
    if (!Array.isArray(list))
        return [];
    var out = [];
    for (var i = 0; i < list.length; i++) {
        var entry = normalizeEntry(list[i]);
        if (entry)
            out.push(entry);
    }
    return out;
}

function imageMimeForFormat(format, fallbackMime) {
    var f = String(format || "").toLowerCase();
    var fallback = baseMime(fallbackMime);
    if (fallback.indexOf("image/") === 0)
        return fallback;
    switch (f) {
    case "jpg":
    case "jpeg":
        return "image/jpeg";
    case "svg":
    case "svg+xml":
        return "image/svg+xml";
    case "tif":
    case "tiff":
        return "image/tiff";
    case "png":
    case "webp":
    case "gif":
    case "bmp":
        return "image/" + f;
    default:
        return f.length > 0 ? "image/" + f : "";
    }
}

function imageExtForFormat(format, mimeType) {
    var f = String(format || "").toLowerCase();
    if (!f) {
        var mime = baseMime(mimeType);
        if (mime.indexOf("image/") === 0)
            f = mime.slice(6);
    }
    switch (f) {
    case "jpeg":
    case "jpg":
        return "jpg";
    case "svg+xml":
    case "svg":
        return "svg";
    case "tiff":
    case "tif":
        return "tiff";
    default:
        f = f.replace(/[^a-z0-9]+/g, "");
        return f.length > 0 ? f : "png";
    }
}

function baseNameOf(value) {
    var name = String(value || "").trim();
    if (!name)
        return "";
    var parts = name.split(/[\\/]/);
    return parts[parts.length - 1] || "";
}

// Picks the shape and label of the drag preview that appears as soon as a
// long press arms drag-out. Image entries use their thumbnail, file entries a
// file icon + filename, and text/html entries a text pill.
function dragGhostInfo(entry) {
    if (!entry || typeof entry !== "object")
        return { kind: "text", label: "" };
    var image = imageEntryInfo(entry);
    if (image.isImage)
        return { kind: "image", label: image.fileName || "image" };
    var kind = entry.kind || classifyEntry(entry.mimeType, entry.isImage, entry.altMimeType);
    if (kind === "image") {
        var imageName = baseNameOf(entry.fileName || entry.filename || entry.name || "");
        return { kind: "image", label: imageName || String(entry.preview || "").trim() || "image" };
    }
    var preview = String(entry.preview || "").trim();
    if (kind === "files") {
        var fileName = baseNameOf(entry.fileName || entry.filename || entry.name || "");
        if (!fileName) {
            var fileMatch = /^\[\[\s*file\s+(.+?)\s*\]\]$/i.exec(preview);
            if (fileMatch)
                fileName = baseNameOf(fileMatch[1]);
        }
        return { kind: "files", label: fileName || preview || baseMime(entry.mimeType) || "File" };
    }
    return { kind: "text", label: preview || baseMime(entry.mimeType) || "Text" };
}

// Describes image entries from both raw image clipboard payloads
// (preview "[[ image 29 KiB png 258x129 ]]") and file-URI entries whose
// preview includes decoded image dimensions ("[[ file shot.png png 802x1277 ]]").
// The raw clipboard payload has no original filename, so it gets a stable
// synthetic name such as image-258x129.png; file entries keep their basename.
function imageEntryInfo(entry) {
    if (!entry || typeof entry !== "object")
        return { isImage: false, width: 0, height: 0, format: "", ext: "", fileName: "", mimeType: "", kind: "" };

    var kind = String(entry.kind || "");
    var mime = baseMime(entry.mimeType);
    var preview = String(entry.preview || "").trim();
    var parsedWidth = 0;
    var parsedHeight = 0;
    var format = "";
    var parsedFileName = "";

    var imageMatch = /^\[\[\s*image\s+.+?\s+([a-z0-9.+-]+)(?:\s+(\d+)\s*x\s*(\d+))?\s*\]\]$/i.exec(preview);
    if (imageMatch) {
        format = imageMatch[1] || "";
        parsedWidth = Math.max(0, Math.floor(Number(imageMatch[2]) || 0));
        parsedHeight = Math.max(0, Math.floor(Number(imageMatch[3]) || 0));
    }

    var fileMatch = /^\[\[\s*file\s+(.+?)(?:\s+([a-z0-9.+-]+)\s+(\d+)\s*x\s*(\d+))?\s*\]\]$/i.exec(preview);
    if (fileMatch) {
        parsedFileName = baseNameOf(fileMatch[1]);
        if (fileMatch[2])
            format = fileMatch[2];
        parsedWidth = Math.max(0, Math.floor(Number(fileMatch[3]) || 0));
        parsedHeight = Math.max(0, Math.floor(Number(fileMatch[4]) || 0));
    }

    var explicitName = baseNameOf(entry.fileName || entry.filename || entry.name || "");
    var fileName = explicitName || (kind === "files" || mime === "text/uri-list" ? parsedFileName : "") || "";
    var imageExtension = /\.(png|jpe?g|webp|gif|bmp|tiff?|svg)$/i.test(fileName);
    var rawImage = kind === "image" || (mime.indexOf("image/") === 0 && mime !== "text/uri-list" && kind !== "files");
    if (!rawImage && mime.indexOf("image/") === 0 && kind !== "files")
        rawImage = true;
    var imageFile = !rawImage && (kind === "files" || mime === "text/uri-list")
        && (parsedWidth > 0 && parsedHeight > 0 || imageExtension);
    if (!rawImage && !imageFile)
        return { isImage: false, width: 0, height: 0, format: format, ext: "", fileName: "", mimeType: "", kind: kind };

    var ext = imageExtForFormat(format || fileName.replace(/^.*\./, ""), entry.mimeType);
    var width = parsedWidth > 0 ? parsedWidth : 0;
    var height = parsedHeight > 0 ? parsedHeight : 0;
    if (!fileName) {
        if (width > 0 && height > 0)
            fileName = "image-" + width + "x" + height + "." + ext;
        else
            fileName = "image-" + (entry.id !== undefined && entry.id !== null ? String(entry.id) : "clipboard") + "." + ext;
    }
    var imageMime = imageMimeForFormat(format, entry.mimeType);
    if (!imageMime && rawImage)
        imageMime = mime;
    if (!imageMime && fileName) {
        var extName = (fileName.match(/\.([a-z0-9]+)$/i) || [])[1] || "";
        imageMime = imageMimeForFormat(extName, entry.mimeType);
    }
    return {
        isImage: true,
        kind: imageFile ? "files" : "image",
        width: width,
        height: height,
        format: format || ext,
        ext: ext,
        fileName: fileName,
        mimeType: imageMime || mime,
        sourceName: parsedFileName
    };
}

// Fits an image inside maxWidth/maxHeight while preserving its exact aspect
// ratio. Images are never enlarged, so small clipboard captures stay at their
// native pixel size; tall images shrink to the height cap instead of cropping.
function fitImageSize(naturalWidth, naturalHeight, maxWidth, maxHeight) {
    var mw = Number(maxWidth);
    var mh = Number(maxHeight);
    if (!Number.isFinite(mw) || mw <= 0)
        mw = 1;
    if (!Number.isFinite(mh) || mh <= 0)
        mh = 1;
    var nw = Number(naturalWidth);
    var nh = Number(naturalHeight);
    if (!(Number.isFinite(nw) && nw > 0 && Number.isFinite(nh) && nh > 0)) {
        var fallbackWidth = Math.min(mw, 240);
        var fallbackHeight = Math.min(mh, Math.max(1, Math.round(fallbackWidth * 0.625)));
        return { ok: false, width: fallbackWidth, height: fallbackHeight, scale: 0 };
    }
    var scale = Math.min(1, mw / nw, mh / nh);
    return {
        ok: true,
        width: Math.max(1, Math.round(nw * scale)),
        height: Math.max(1, Math.round(nh * scale)),
        scale: scale
    };
}

function formatSize(bytes) {
    var n = Number(bytes);
    if (!Number.isFinite(n) || n < 0)
        return "";
    if (n < 1024)
        return Math.round(n) + " B";
    if (n < 1024 * 1024)
        return (n / 1024).toFixed(1) + " KiB";
    return (n / (1024 * 1024)).toFixed(1) + " MiB";
}

function parsePinnedLimitError(error) {
    var match = /maximum pinned entries reached \((\d+)\)/i.exec(String(error || ""));
    return match ? Number(match[1]) : 0;
}

function guardSize(bytes, maxBytes) {
    var limit = maxBytes > 0 ? maxBytes : MAX_ENTRY_BYTES;
    var n = Number(bytes) || 0;
    if (n <= 0)
        return { ok: true, bytes: 0 };
    if (n > limit)
        return { ok: false, bytes: n, error: "Payload is larger than the " + formatSize(limit) + " clipboard limit (" + formatSize(n) + ")" };
    return { ok: true, bytes: n };
}

// ── base64 / UTF-8 ─────────────────────────────────────────────────────────

var B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
var B64_LOOKUP = null;

function base64Lookup() {
    if (B64_LOOKUP)
        return B64_LOOKUP;
    var table = new Int16Array(256);
    for (var i = 0; i < 256; i++)
        table[i] = -1;
    for (var j = 0; j < B64_CHARS.length; j++)
        table[B64_CHARS.charCodeAt(j)] = j;
    B64_LOOKUP = table;
    return table;
}

function toUint8Array(value) {
    if (!value)
        return new Uint8Array(0);
    if (value instanceof Uint8Array)
        return value;
    var tag = Object.prototype.toString.call(value);
    if (tag === "[object ArrayBuffer]" || value instanceof ArrayBuffer)
        return new Uint8Array(value);
    if (value.buffer && (Object.prototype.toString.call(value.buffer) === "[object ArrayBuffer]" || value.buffer instanceof ArrayBuffer))
        return new Uint8Array(value.buffer, value.byteOffset || 0, value.byteLength || value.length || 0);
    if (typeof value.length === "number")
        return new Uint8Array(value);
    return new Uint8Array(value);
}

function byteLengthOf(value) {
    if (!value)
        return 0;
    var bytes = toUint8Array(value);
    return bytes.length;
}

function base64ToBytes(input) {
    var str = String(input || "");
    var comma = str.indexOf(",");
    if (str.slice(0, 5) === "data:" && comma !== -1)
        str = str.slice(comma + 1);
    str = str.replace(/\s+/g, "");
    if (str.length === 0)
        return new Uint8Array(0);
    var lookup = base64Lookup();
    var clean = [];
    for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        if (code === 61) // '='
            break;
        var v = code < 256 ? lookup[code] : -1;
        if (v < 0)
            throw new Error("invalid base64 data");
        clean.push(v);
    }
    if (clean.length === 0)
        return new Uint8Array(0);
    var outLen = Math.floor((clean.length * 3) / 4);
    var out = new Uint8Array(outLen);
    var o = 0;
    var i2 = 0;
    while (i2 + 4 <= clean.length) {
        var n = (clean[i2] << 18) | (clean[i2 + 1] << 12) | (clean[i2 + 2] << 6) | clean[i2 + 3];
        out[o++] = (n >> 16) & 255;
        out[o++] = (n >> 8) & 255;
        out[o++] = n & 255;
        i2 += 4;
    }
    var rem = clean.length - i2;
    if (rem === 2) {
        var n2 = (clean[i2] << 18) | (clean[i2 + 1] << 12);
        out[o++] = (n2 >> 16) & 255;
    } else if (rem === 3) {
        var n3 = (clean[i2] << 18) | (clean[i2 + 1] << 12) | (clean[i2 + 2] << 6);
        out[o++] = (n3 >> 16) & 255;
        out[o++] = (n3 >> 8) & 255;
    }
    return out.subarray(0, o);
}

function base64ToArrayBuffer(input) {
    var bytes = base64ToBytes(input);
    var buffer = new ArrayBuffer(bytes.length);
    var view = new Uint8Array(buffer);
    view.set(bytes);
    return buffer;
}

function asciiBytesToString(bytes) {
    if (!bytes || bytes.length === 0)
        return "";
    var parts = [];
    var chunkSize = 32768;
    for (var off = 0; off < bytes.length; off += chunkSize) {
        var end = Math.min(off + chunkSize, bytes.length);
        var chunk = Array.prototype.slice.call(bytes, off, end);
        parts.push(String.fromCharCode.apply(null, chunk));
    }
    return parts.join("");
}

var QT_BTOA_SUPPORTED = null;

function qtBtoaSupported() {
    if (QT_BTOA_SUPPORTED !== null)
        return QT_BTOA_SUPPORTED;
    QT_BTOA_SUPPORTED = false;
    if (typeof Qt === "undefined" || !Qt || typeof Qt.btoa !== "function")
        return false;
    try {
        var probe = new Uint8Array([0, 1, 2, 127, 128, 255]);
        var encoded = Qt.btoa(probe.buffer);
        var text = typeof encoded === "string" ? encoded : asciiBytesToString(toUint8Array(encoded));
        QT_BTOA_SUPPORTED = text === "AAECf4D/";
    } catch (error) {
        QT_BTOA_SUPPORTED = false;
    }
    return QT_BTOA_SUPPORTED;
}

function qtBytesToBase64(value) {
    if (!qtBtoaSupported())
        return null;
    try {
        var bytes = toUint8Array(value);
        var buffer;
        if (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength)
            buffer = bytes.buffer;
        else
            buffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        var encoded = Qt.btoa(buffer);
        if (typeof encoded === "string")
            return encoded;
        return asciiBytesToString(toUint8Array(encoded));
    } catch (error) {
        return null;
    }
}

function bytesToBase64(value) {
    var bytes = toUint8Array(value);
    if (bytes.length === 0)
        return "";
    var fast = qtBytesToBase64(value);
    if (fast !== null)
        return fast;
    return bytesToBase64Js(bytes);
}

function bytesToBase64Js(value) {
    var bytes = toUint8Array(value);
    if (bytes.length === 0)
        return "";
    var parts = [];
    var chunk = "";
    var i = 0;
    while (i + 3 <= bytes.length) {
        var n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
        chunk += B64_CHARS[(n >> 18) & 63] + B64_CHARS[(n >> 12) & 63] + B64_CHARS[(n >> 6) & 63] + B64_CHARS[n & 63];
        i += 3;
        if (chunk.length >= 8192) {
            parts.push(chunk);
            chunk = "";
        }
    }
    var rem = bytes.length - i;
    if (rem === 1) {
        var a = bytes[i];
        chunk += B64_CHARS[(a >> 2) & 63] + B64_CHARS[((a & 3) << 4) & 63] + "==";
    } else if (rem === 2) {
        var b0 = bytes[i];
        var b1 = bytes[i + 1];
        chunk += B64_CHARS[(b0 >> 2) & 63] + B64_CHARS[(((b0 & 3) << 4) | (b1 >> 4)) & 63] + B64_CHARS[((b1 & 15) << 2) & 63] + "=";
    }
    if (chunk.length > 0)
        parts.push(chunk);
    return parts.join("");
}

function utf8Encode(text) {
    var str = String(text === undefined || text === null ? "" : text);
    var length = 0;
    for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        if (code < 0x80) {
            length += 1;
        } else if (code < 0x800) {
            length += 2;
        } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < str.length) {
            var low = str.charCodeAt(i + 1);
            if (low >= 0xDC00 && low <= 0xDFFF) {
                length += 4;
                i++;
            } else {
                length += 3;
            }
        } else {
            length += 3;
        }
    }
    var out = new Uint8Array(length);
    var o = 0;
    for (var j = 0; j < str.length; j++) {
        var code2 = str.charCodeAt(j);
        if (code2 >= 0xD800 && code2 <= 0xDBFF && j + 1 < str.length) {
            var low2 = str.charCodeAt(j + 1);
            if (low2 >= 0xDC00 && low2 <= 0xDFFF) {
                code2 = 0x10000 + ((code2 - 0xD800) << 10) + (low2 - 0xDC00);
                j++;
            } else {
                code2 = 0xFFFD;
            }
        } else if (code2 >= 0xD800 && code2 <= 0xDFFF) {
            code2 = 0xFFFD;
        }
        if (code2 < 0x80) {
            out[o++] = code2;
        } else if (code2 < 0x800) {
            out[o++] = 0xC0 | (code2 >> 6);
            out[o++] = 0x80 | (code2 & 0x3F);
        } else if (code2 < 0x10000) {
            out[o++] = 0xE0 | (code2 >> 12);
            out[o++] = 0x80 | ((code2 >> 6) & 0x3F);
            out[o++] = 0x80 | (code2 & 0x3F);
        } else {
            out[o++] = 0xF0 | (code2 >> 18);
            out[o++] = 0x80 | ((code2 >> 12) & 0x3F);
            out[o++] = 0x80 | ((code2 >> 6) & 0x3F);
            out[o++] = 0x80 | (code2 & 0x3F);
        }
    }
    return out;
}

function utf8Decode(value) {
    var bytes = toUint8Array(value);
    var out = [];
    var i = 0;
    if (bytes.length >= 3 && bytes[0] === 0xEF && bytes[1] === 0xBB && bytes[2] === 0xBF)
        i = 3;
    while (i < bytes.length) {
        var b0 = bytes[i++];
        if (b0 < 0x80) {
            out.push(b0);
        } else if ((b0 & 0xE0) === 0xC0 && i < bytes.length && (bytes[i] & 0xC0) === 0x80) {
            out.push(((b0 & 0x1F) << 6) | (bytes[i++] & 0x3F));
        } else if ((b0 & 0xF0) === 0xE0 && i + 1 < bytes.length && (bytes[i] & 0xC0) === 0x80 && (bytes[i + 1] & 0xC0) === 0x80) {
            out.push(((b0 & 0x0F) << 12) | ((bytes[i++] & 0x3F) << 6) | (bytes[i++] & 0x3F));
        } else if ((b0 & 0xF8) === 0xF0 && i + 2 < bytes.length && (bytes[i] & 0xC0) === 0x80 && (bytes[i + 1] & 0xC0) === 0x80 && (bytes[i + 2] & 0xC0) === 0x80) {
            var cp = ((b0 & 0x07) << 18) | ((bytes[i++] & 0x3F) << 12) | ((bytes[i++] & 0x3F) << 6) | (bytes[i++] & 0x3F);
            cp -= 0x10000;
            out.push(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
        } else {
            out.push(0xFFFD);
        }
    }
    var parts = [];
    for (var off = 0; off < out.length; off += 8192)
        parts.push(String.fromCharCode.apply(null, out.slice(off, off + 8192)));
    return parts.join("");
}

function decodeTextBase64(data) {
    if (data === undefined || data === null)
        return "";
    if (typeof data !== "string")
        return String(data);
    if (data.length === 0)
        return "";
    try {
        return utf8Decode(base64ToBytes(data));
    } catch (error) {
        return data;
    }
}

// ── Drag-out payload planning ──────────────────────────────────────────────

function planDrag(entry, opts) {
    opts = opts || {};
    var maxEntryBytes = opts.maxEntryBytes > 0 ? opts.maxEntryBytes : MAX_ENTRY_BYTES;
    var rawMax = opts.rawImageMaxBytes > 0 ? opts.rawImageMaxBytes : DEFAULT_DRAG_IMAGE_MAX_BYTES;
    if (!entry)
        return { ok: false, error: "No clipboard entry" };
    if (entry.size > maxEntryBytes)
        return { ok: false, error: "Entry is larger than the " + formatSize(maxEntryBytes) + " clipboard limit (" + formatSize(entry.size) + ")" };
    var kind = entry.kind || classifyEntry(entry.mimeType, entry.isImage, entry.altMimeType);
    if (kind === "files")
        return { ok: true, kind: "files", needExport: true, needFullEntry: false, includeRawImage: false };
    if (kind === "image") {
        var includeRaw = entry.size <= rawMax;
        return {
            ok: true,
            kind: "image",
            needExport: true,
            needFullEntry: includeRaw,
            includeRawImage: includeRaw,
            skippedRawReason: includeRaw ? "" : "Image is larger than the " + formatSize(rawMax) + " raw drag limit; dragging as a file only"
        };
    }
    return {
        ok: true,
        kind: kind === "html" ? "html" : "text",
        needExport: false,
        needFullEntry: true,
        includeRawImage: false
    };
}

function buildTextMimeData(entry, fullEntry) {
    if (!entry || !fullEntry || fullEntry.data === undefined || fullEntry.data === null || fullEntry.data === "")
        return { mimeData: null, error: "Clipboard entry text could not be loaded" };
    var primaryBase = baseMime(entry.mimeType || fullEntry.mimeType);
    var altBase = baseMime(entry.altMimeType || fullEntry.altMimeType);
    var primaryText = decodeTextBase64(fullEntry.data);
    var altText = fullEntry.altData ? decodeTextBase64(fullEntry.altData) : "";
    var plain = "";
    var html = "";
    if (primaryBase === "text/html") {
        html = primaryText;
        if (altBase === "text/plain")
            plain = altText;
    } else {
        plain = primaryText;
        if (altBase === "text/html")
            html = altText;
    }
    if (!plain && !html)
        return { mimeData: null, error: "Clipboard entry has no text to drag" };
    var text = plain || html;
    var mimeData = {
        "text/plain": text,
        "text/plain;charset=utf-8": text
    };
    if (html)
        mimeData["text/html"] = html;
    return { mimeData: mimeData, kind: "text" };
}

function parseUriList(text) {
    var raw = String(text || "");
    var lines = raw.split(/\r?\n|\r/);
    var out = [];
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line.length === 0 || line.charAt(0) === "#")
            continue;
        out.push(line);
    }
    return out;
}

function pathsFromUriList(text) {
    var uris = parseUriList(text);
    var paths = [];
    for (var i = 0; i < uris.length; i++) {
        var uri = uris[i];
        if (uri.slice(0, 7) !== "file://")
            continue;
        var path = uri.slice(7);
        if (path.slice(0, 9).toLowerCase() === "localhost")
            path = path.slice(9);
        try {
            path = decodeURIComponent(path);
        } catch (error) {}
        if (path.length > 0)
            paths.push(path);
    }
    return paths;
}

function urisFromPaths(paths) {
    var out = [];
    for (var i = 0; i < paths.length; i++) {
        var path = String(paths[i] || "");
        if (!path)
            continue;
        out.push("file://" + path.split("/").map(function (part) {
            return encodeURIComponent(part);
        }).join("/"));
    }
    return out;
}

function buildFileMimeData(entry, exportInfo) {
    if (!exportInfo || typeof exportInfo !== "object")
        return { mimeData: null, error: "Could not export clipboard entry as a file" };
    var uris = parseUriList(exportInfo.uriList || "");
    if (uris.length === 0 && exportInfo.fileUrl)
        uris = [String(exportInfo.fileUrl)];
    if (uris.length === 0)
        return { mimeData: null, error: "Clipboard entry did not produce a file to drag" };
    var uriList = uris.join("\r\n") + "\r\n";
    var mimeData = {
        "text/uri-list": uriList,
        "x-special/gnome-copied-files": "copy\n" + uris.join("\n") + "\n"
    };
    if (exportInfo.portalKey)
        mimeData["application/vnd.portal.filetransfer"] = String(exportInfo.portalKey);
    return { mimeData: mimeData, kind: "files" };
}

function buildImageMimeData(entry, exportInfo, fullEntry, opts) {
    opts = opts || {};
    var maxEntryBytes = opts.maxEntryBytes > 0 ? opts.maxEntryBytes : MAX_ENTRY_BYTES;
    var rawMax = opts.rawImageMaxBytes > 0 ? opts.rawImageMaxBytes : DEFAULT_DRAG_IMAGE_MAX_BYTES;
    if (!entry)
        return { mimeData: null, error: "No clipboard entry" };
    if (entry.size > maxEntryBytes)
        return { mimeData: null, error: "Entry is larger than the " + formatSize(maxEntryBytes) + " clipboard limit (" + formatSize(entry.size) + ")" };
    var fileBuilt = buildFileMimeData(entry, exportInfo);
    if (!fileBuilt.mimeData)
        return fileBuilt;
    var mimeData = fileBuilt.mimeData;
    var rawIncluded = false;
    var skippedRawReason = "";
    if (entry.size > rawMax) {
        skippedRawReason = "Image is larger than the " + formatSize(rawMax) + " raw drag limit; dragging as a file only";
    } else if (fullEntry && fullEntry.data) {
        try {
            var buffer = base64ToArrayBuffer(fullEntry.data);
            if (buffer.byteLength <= rawMax) {
                var rawMime = baseMime(entry.mimeType || fullEntry.mimeType || "image/png");
                if (rawMime.indexOf("image/") === 0) {
                    mimeData[rawMime] = buffer;
                    rawIncluded = true;
                }
            } else {
                skippedRawReason = "Image is larger than the " + formatSize(rawMax) + " raw drag limit; dragging as a file only";
            }
        } catch (error) {
            skippedRawReason = "Image bytes could not be decoded; dragging as a file only";
        }
    } else {
        skippedRawReason = "Image bytes were not loaded; dragging as a file only";
    }
    return {
        mimeData: mimeData,
        kind: "image",
        rawIncluded: rawIncluded,
        skippedRawReason: skippedRawReason
    };
}

// ── Drop-in planning ───────────────────────────────────────────────────────

function imageMimeFromDragKey(key) {
    var value = String(key || "").trim();
    if (value.length === 0)
        return "";
    var lower = value.toLowerCase();
    if (lower.indexOf("image/") === 0)
        return lower.split(";")[0].trim();
    // Chromium/Thorium on Wayland advertises an image dragged from a web
    // page as application/octet-stream;name="<original>.jpg" with raw bytes.
    if (lower.indexOf("application/octet-stream") !== 0)
        return "";
    var match = /;\s*name\s*=\s*(?:"([^"]+)"|([^;]+))/i.exec(value);
    var name = match ? String(match[1] || match[2] || "").trim() : "";
    var dot = name.lastIndexOf(".");
    if (dot < 0)
        return "";
    var ext = name.slice(dot + 1).toLowerCase();
    var map = {
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "png": "image/png",
        "gif": "image/gif",
        "webp": "image/webp",
        "bmp": "image/bmp",
        "svg": "image/svg+xml",
        "avif": "image/avif",
        "heic": "image/heic",
        "heif": "image/heif",
        "tif": "image/tiff",
        "tiff": "image/tiff"
    };
    return map[ext] || "";
}

function planDrop(input, opts) {
    input = input || {};
    opts = opts || {};
    var maxBytes = opts.maxEntryBytes > 0 ? opts.maxEntryBytes : MAX_ENTRY_BYTES;
    var pinned = input.pinned === true;

    var uris = parseUriList(input.uriList || "");
    var imageMime = input.imageMime && /^image\//i.test(String(input.imageMime)) ? String(input.imageMime) : "";
    var imageLen = Number(input.imageBytesLength) || 0;
    // Browser image drags often put a remote http(s) URL in text/uri-list
    // alongside raw image bytes. Treat a remote-only URI list as a fallback:
    // store the actual image when bytes are available, while local file URIs
    // keep their filename/file-list semantics.
    var remoteUriListOnly = uris.length > 0 && pathsFromUriList(uris.join("\r\n")).length === 0;
    var preferImageOverRemoteUriList = remoteUriListOnly && imageMime.length > 0 && imageLen > 0;
    if (uris.length > 0 && !preferImageOverRemoteUriList) {
        var uriList = uris.join("\r\n") + "\r\n";
        var uriBytes = utf8Encode(uriList);
        if (uriBytes.length > maxBytes)
            return { ok: false, error: "Dropped file list is larger than the " + formatSize(maxBytes) + " limit" };
        return {
            ok: true,
            kind: "files",
            mimeType: "text/uri-list",
            text: uriList,
            paths: pathsFromUriList(uriList),
            pinned: pinned
        };
    }

    if (imageMime.length > 0) {
        if (imageLen <= 0)
            return { ok: false, error: "Dropped image is empty" };
        if (imageLen > maxBytes)
            return { ok: false, error: "Dropped image is larger than the " + formatSize(maxBytes) + " limit (" + formatSize(imageLen) + ")" };
        return {
            ok: true,
            kind: "image",
            mimeType: imageMime,
            byteLength: imageLen,
            pinned: pinned
        };
    }

    var text = input.text === undefined || input.text === null ? "" : String(input.text);
    if (text.length > 0) {
        var textBytes = utf8Encode(text);
        if (textBytes.length > maxBytes)
            return { ok: false, error: "Dropped text is larger than the " + formatSize(maxBytes) + " limit (" + formatSize(textBytes.length) + ")" };
        return {
            ok: true,
            kind: "text",
            mimeType: "text/plain;charset=utf-8",
            text: text,
            byteLength: textBytes.length,
            pinned: pinned
        };
    }

    var html = input.html === undefined || input.html === null ? "" : String(input.html);
    if (html.length > 0) {
        var htmlBytes = utf8Encode(html);
        if (htmlBytes.length > maxBytes)
            return { ok: false, error: "Dropped HTML is larger than the " + formatSize(maxBytes) + " limit (" + formatSize(htmlBytes.length) + ")" };
        return {
            ok: true,
            kind: "html",
            mimeType: "text/html",
            text: html,
            byteLength: htmlBytes.length,
            pinned: pinned
        };
    }

    return { ok: false, error: "" };
}

function dropPlanBase64(plan) {
    if (!plan || !plan.ok || typeof plan.text !== "string")
        return "";
    return bytesToBase64(utf8Encode(plan.text));
}

function buildStorePinnedRequest(plan, imageBytes, opts) {
    opts = opts || {};
    var maxBytes = opts.maxEntryBytes > 0 ? opts.maxEntryBytes : MAX_ENTRY_BYTES;
    if (!plan || plan.ok !== true)
        return { ok: false, error: plan && plan.error ? String(plan.error) : "No dropped content" };
    var mimeType = String(plan.mimeType || "");
    if (mimeType.trim().length === 0)
        return { ok: false, error: "Dropped content has no MIME type" };
    var bytes;
    if (plan.kind === "image") {
        if (!imageBytes)
            return { ok: false, error: "Dropped image has no data" };
        bytes = toUint8Array(imageBytes);
        if (bytes.length === 0)
            return { ok: false, error: "Dropped image is empty" };
    } else {
        bytes = utf8Encode(plan.text === undefined || plan.text === null ? "" : plan.text);
        if (bytes.length === 0)
            return { ok: false, error: "Dropped content is empty" };
    }
    if (bytes.length > maxBytes)
        return { ok: false, error: "Dropped content is larger than the " + formatSize(maxBytes) + " limit (" + formatSize(bytes.length) + ")" };
    return {
        ok: true,
        request: {
            "data": bytesToBase64(bytes),
            "mimeType": mimeType
        },
        byteLength: bytes.length
    };
}

function parseStorePinnedResponse(response) {
    if (!response || typeof response !== "object")
        return { ok: false, kind: "invalid", error: "No response from the clipboard backend" };
    var error = response.error;
    if (error !== undefined && error !== null && error !== "") {
        var errorText = String(error);
        var limit = parsePinnedLimitError(errorText);
        if (limit > 0)
            return { ok: false, kind: "limit", limit: limit, error: errorText };
        if (/unknown method|not supported|unsupported|no such method|not implemented/i.test(errorText))
            return { ok: false, kind: "unsupported", error: errorText };
        return { ok: false, kind: "error", error: errorText };
    }
    var result = response.result;
    if (!result || typeof result !== "object")
        return { ok: false, kind: "invalid", error: "Missing result from the clipboard backend" };
    var id = result.id;
    if (typeof id !== "number" || !Number.isFinite(id) || Math.floor(id) !== id || id <= 0)
        return { ok: false, kind: "invalid", error: "Invalid entry id from the clipboard backend" };
    if (result.pinned !== true)
        return { ok: false, kind: "invalid", error: "Backend did not confirm the entry as pinned" };
    return { ok: true, id: id, pinned: true };
}

function entriesFromClipboardState(state) {
    var out = { pinnedCount: 0, historyCount: 0, revision: 0, current: null };
    if (!state || typeof state !== "object")
        return out;
    out.pinnedCount = Number(state.pinnedCount) || 0;
    out.historyCount = Number(state.historyCount) || 0;
    out.revision = Number(state.revision) || 0;
    out.current = state.current ? normalizeEntry(state.current) : null;
    return out;
}
