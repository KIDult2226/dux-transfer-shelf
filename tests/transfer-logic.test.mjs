import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { loadQmlJs } from "./qmljs.mjs";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

const Logic = loadQmlJs("transfer-logic.js", [
    "MAX_ENTRY_BYTES",
    "DEFAULT_DRAG_IMAGE_MAX_BYTES",
    "fitSize",
    "clampPosition",
    "normalizePosition",
    "denormalizePosition",
    "defaultPosition",
    "positionKey",
    "edgeHandleX",
    "edgeHandleOnLeft",
    "edgeHandleY",
    "FULLSCREEN_CONFIRM_WINDOW_MS",
    "edgeHandleSwipeThreshold",
    "edgeHandleEffectiveOpacity",
    "edgeHandleConfirmRemainingMs",
    "edgeHandleSwipeAction",
    "edgeHandleConfirmIcon",
    "edgeHandleConfirmMessageKey",
    "shelfHideShift",
    "shelfHideThreshold",
    "shelfHideProgress",
    "shelfHideReleaseDistance",
    "shelfHideShouldAccept",
    "classifyEntry",
    "normalizeEntry",
    "normalizeEntries",
    "imageEntryInfo",
    "dragGhostInfo",
    "fitImageSize",
    "imageMimeFromDragKey",
    "formatSize",
    "parsePinnedLimitError",
    "guardSize",
    "base64ToBytes",
    "byteLengthOf",
    "toUint8Array",
    "base64ToArrayBuffer",
    "bytesToBase64",
    "utf8Encode",
    "utf8Decode",
    "decodeTextBase64",
    "planDrag",
    "buildTextMimeData",
    "parseUriList",
    "pathsFromUriList",
    "buildFileMimeData",
    "buildImageMimeData",
    "planDrop",
    "dropPlanBase64",
    "buildStorePinnedRequest",
    "parseStorePinnedResponse",
    "entriesFromClipboardState"
]);

test("drag ghost info reflects image, file and text entries", () => {
    assert.deepEqual(
        Logic.dragGhostInfo({
            id: 1, mimeType: "image/png", isImage: true, kind: "image",
            preview: "[[ image 1.2 KiB png 320x200 ]]"
        }),
        { kind: "image", label: "image-320x200.png" }
    );
    assert.deepEqual(
        Logic.dragGhostInfo({
            id: 2, mimeType: "text/uri-list", kind: "files",
            preview: "[[ file 季度报告.pdf ]]"
        }),
        { kind: "files", label: "季度报告.pdf" }
    );
    assert.deepEqual(
        Logic.dragGhostInfo({
            id: 3, mimeType: "text/plain;charset=utf-8", kind: "text",
            preview: "hello shelf"
        }),
        { kind: "text", label: "hello shelf" }
    );
    assert.deepEqual(Logic.dragGhostInfo(null), { kind: "text", label: "" });
});

test("manifest declares composite transferShelf with required permissions", () => {
    const manifest = JSON.parse(fs.readFileSync(path.join(repoRoot, "plugin.json"), "utf8"));
    assert.equal(manifest.id, "transferShelf");
    assert.equal(manifest.type, "composite");
    assert.equal(manifest.requires_dms, ">=2.0.0");
    assert.deepEqual(manifest.permissions, ["settings_read", "settings_write", "process"]);
    assert.ok(manifest.components.daemon);
    assert.ok(manifest.components.widget);
    assert.ok(manifest.settings);
    for (const rel of [manifest.components.daemon, manifest.components.widget, manifest.settings]) {
        assert.ok(fs.existsSync(path.join(repoRoot, rel)), `${rel} exists`);
    }
});

test("no legacy clipboard backends are referenced in plugin sources", () => {
    const files = fs.readdirSync(repoRoot).filter(f => f.endsWith(".qml") || f.endsWith(".js"));
    for (const file of files) {
        const text = fs.readFileSync(path.join(repoRoot, file), "utf8");
        assert.equal(/\bcliphist\b|\bwhist\b|\bwl-copy\b|\bwl-paste\b/.test(text), false, `${file} must not use legacy clipboard tools`);
    }
});

test("normalizeEntry classifies text, html, files and images", () => {
    const text = Logic.normalizeEntry({ id: 7, mimeType: "text/plain;charset=utf-8", preview: "hello", size: 5 });
    assert.equal(text.kind, "text");
    assert.equal(text.id, 7);
    assert.equal(text.pinned, false);

    const html = Logic.normalizeEntry({ id: 8, mimeType: "text/plain;charset=utf-8", altMimeType: "text/html", preview: "hi", size: 2 });
    assert.equal(html.kind, "html");

    const files = Logic.normalizeEntry({ id: 9, mimeType: "text/uri-list", preview: "[[ file a]]", size: 20 });
    assert.equal(files.kind, "files");

    // DMS sets isImage=true for a single local image file URI; payload is still text/uri-list.
    const pngUri = Logic.normalizeEntry({ id: 11, mimeType: "text/uri-list", isImage: true, preview: "[[ file a.png 12x34 ]]", size: 20 });
    assert.equal(pngUri.kind, "files");
    assert.equal(pngUri.isImage, false);

    const image = Logic.normalizeEntry({ id: 10, mimeType: "image/png", isImage: true, preview: "[[ image ]]", size: 1234, pinned: true });
    assert.equal(image.kind, "image");
    assert.equal(image.pinned, true);

    assert.equal(Logic.normalizeEntry({ id: 0 }), null);
    assert.equal(Logic.normalizeEntry({ id: "bad" }), null);
    assert.equal(Logic.normalizeEntry(null), null);
    assert.deepEqual(Logic.normalizeEntries([{ id: 1 }, { id: -2 }, { id: 3, mimeType: "text/html" }]).map(e => e.id), [1, 3]);
});

test("imageEntryInfo parses raw and file images with aspect, format and filename", () => {
    const rawPng = Logic.imageEntryInfo(Logic.normalizeEntry({
        id: 207, mimeType: "image/png", isImage: true,
        preview: "[[ image 29 KiB png 258x129 ]]", size: 29431
    }));
    assert.equal(rawPng.isImage, true);
    assert.equal(rawPng.kind, "image");
    assert.equal(rawPng.width, 258);
    assert.equal(rawPng.height, 129);
    assert.equal(rawPng.format, "png");
    assert.equal(rawPng.ext, "png");
    assert.equal(rawPng.fileName, "image-258x129.png");
    assert.equal(rawPng.mimeType, "image/png");

    const rawJpeg = Logic.imageEntryInfo(Logic.normalizeEntry({
        id: 204, mimeType: "image/jpeg", isImage: true,
        preview: "[[ image 247 KiB jpeg 1265x1920 ]]", size: 253158
    }));
    assert.equal(rawJpeg.width, 1265);
    assert.equal(rawJpeg.height, 1920);
    assert.equal(rawJpeg.ext, "jpg");
    assert.equal(rawJpeg.mimeType, "image/jpeg");
    assert.equal(rawJpeg.fileName, "image-1265x1920.jpg");

    const rawNoDims = Logic.imageEntryInfo(Logic.normalizeEntry({
        id: 55, mimeType: "image/webp", isImage: true, preview: "[[ image 7 KiB webp ]]", size: 7000
    }));
    assert.equal(rawNoDims.isImage, true);
    assert.equal(rawNoDims.width, 0);
    assert.equal(rawNoDims.fileName, "image-55.webp");

    const fileImage = Logic.imageEntryInfo(Logic.normalizeEntry({
        id: 181, mimeType: "text/uri-list", isImage: true,
        preview: "[[ file my photo.png png 802x1277 ]]", size: 100
    }));
    assert.equal(fileImage.isImage, true);
    assert.equal(fileImage.kind, "files");
    assert.equal(fileImage.width, 802);
    assert.equal(fileImage.height, 1277);
    assert.equal(fileImage.fileName, "my photo.png");
    assert.equal(fileImage.mimeType, "image/png");

    const explicitName = Logic.imageEntryInfo(Logic.normalizeEntry({
        id: 182, mimeType: "text/uri-list", preview: "[[ file shown.jpg jpeg 10x20 ]]", size: 1
    }));
    assert.equal(explicitName.isImage, true);
    assert.equal(explicitName.fileName, "shown.jpg");

    assert.equal(Logic.imageEntryInfo(Logic.normalizeEntry({ id: 1, mimeType: "text/plain", preview: "hello" })).isImage, false);
    assert.equal(Logic.imageEntryInfo(Logic.normalizeEntry({ id: 2, mimeType: "text/uri-list", preview: "[[ file report.pdf ]]", size: 3 })).isImage, false);
    assert.equal(Logic.imageEntryInfo(null).isImage, false);
});

test("fitImageSize keeps real aspect ratio, never upscales and honors max height", () => {
    const small = Logic.fitImageSize(258, 129, 310, 180);
    assert.equal(small.ok, true);
    assert.equal(small.width, 258);
    assert.equal(small.height, 129);
    assert.equal(small.scale, 1);

    const portrait = Logic.fitImageSize(802, 1277, 310, 180);
    assert.equal(portrait.width, 113);
    assert.equal(portrait.height, 180);
    assert.ok(portrait.width <= 310 && portrait.height <= 180);

    const wide = Logic.fitImageSize(3661, 1140, 310, 180);
    assert.equal(wide.width, 310);
    assert.equal(wide.height, 97);

    const max = Logic.fitImageSize(3840, 2559, 310, 180);
    assert.equal(max.width, 270);
    assert.equal(max.height, 180);

    const tiny = Logic.fitImageSize(20, 10, 310, 180);
    assert.equal(tiny.width, 20);
    assert.equal(tiny.height, 10);

    const unknown = Logic.fitImageSize(0, 0, 310, 180);
    assert.equal(unknown.ok, false);
    assert.equal(unknown.width, 240);
    assert.equal(unknown.height, 150);
    assert.ok(Logic.fitImageSize(NaN, 10, 5, 5).width <= 5);
});

test("size guard and 50 MiB limit", () => {
    assert.equal(Logic.MAX_ENTRY_BYTES, 52428800);
    assert.equal(Logic.guardSize(1024, Logic.MAX_ENTRY_BYTES).ok, true);
    assert.equal(Logic.guardSize(Logic.MAX_ENTRY_BYTES, Logic.MAX_ENTRY_BYTES).ok, true);
    const over = Logic.guardSize(Logic.MAX_ENTRY_BYTES + 1, Logic.MAX_ENTRY_BYTES);
    assert.equal(over.ok, false);
    assert.match(over.error, /50\.0 MiB/);
    assert.equal(Logic.formatSize(0), "0 B");
    assert.equal(Logic.formatSize(1024), "1.0 KiB");
    assert.equal(Logic.formatSize(52428800), "50.0 MiB");
});

test("base64 and UTF-8 round trip including ArrayBuffer and multibyte text", () => {
    const text = "Hello, 世界 👋\nline2";
    const bytes = Logic.utf8Encode(text);
    const b64 = Logic.bytesToBase64(bytes);
    assert.equal(b64, Buffer.from(text, "utf8").toString("base64"));
    assert.equal(Logic.utf8Decode(Logic.base64ToBytes(b64)), text);
    assert.equal(Logic.decodeTextBase64(b64), text);

    const buffer = Logic.base64ToArrayBuffer(b64);
    assert.ok(buffer instanceof ArrayBuffer);
    assert.equal(Buffer.from(buffer).toString("utf8"), text);
    assert.equal(Logic.byteLengthOf(buffer), bytes.length);

    assert.equal(Logic.bytesToBase64(new Uint8Array([0])), "AA==");
    assert.equal(Logic.bytesToBase64(new Uint8Array([0, 1])), "AAE=");
    assert.equal(Logic.bytesToBase64(new Uint8Array([0, 1, 2, 3])), "AAECAw==");
    assert.throws(() => Logic.base64ToBytes("!!!not-base64"));
});

test("base64 preserves binary zero/non-ASCII and matches Node for UTF-8 and Qt ArrayBuffer semantics", () => {
    const binary = Uint8Array.from([0, 0x89, 0x50, 0x4e, 0x47, 0x00, 0xff, 0x80, 0x7f, 0x01]);
    assert.equal(Logic.bytesToBase64(binary), Buffer.from(binary).toString("base64"));
    assert.deepEqual([...Logic.base64ToBytes(Logic.bytesToBase64(binary))], [...binary]);

    for (const text of ["中文\0内容", "emoji 👋 与 accents é", "lone\uD800surrogate", "lone\uDC00low"]) {
        const encoded = Logic.utf8Encode(text);
        assert.deepEqual([...encoded], [...Buffer.from(text, "utf8")], `UTF-8 parity for ${JSON.stringify(text)}`);
        assert.equal(Logic.bytesToBase64(encoded), Buffer.from(text, "utf8").toString("base64"));
    }

    // Subarray views must not include surrounding backing-buffer bytes.
    const backing = Uint8Array.from([9, 9, 1, 2, 3, 9]);
    assert.equal(Logic.bytesToBase64(backing.subarray(2, 5)), Buffer.from([1, 2, 3]).toString("base64"));
    assert.equal(Logic.bytesToBase64(binary.buffer), Buffer.from(binary).toString("base64"));

    // Qt 6.12's Qt.btoa(ArrayBuffer) returns an ArrayBuffer of ASCII base64 bytes.
    const savedQt = globalThis.Qt;
    globalThis.Qt = {
        btoa(input) {
            const ascii = Buffer.from(Buffer.from(input).toString("base64"), "ascii");
            return ascii.buffer.slice(ascii.byteOffset, ascii.byteOffset + ascii.byteLength);
        }
    };
    try {
        const QtLogic = loadQmlJs("transfer-logic.js", ["bytesToBase64"]);
        assert.equal(QtLogic.bytesToBase64(binary), Buffer.from(binary).toString("base64"));
        assert.equal(QtLogic.bytesToBase64(backing.subarray(2, 5)), Buffer.from([1, 2, 3]).toString("base64"));
        assert.equal(QtLogic.bytesToBase64(Logic.utf8Encode("中文👋")), Buffer.from("中文👋", "utf8").toString("base64"));
        assert.equal(QtLogic.bytesToBase64(new Uint8Array(0)), "");
    } finally {
        if (savedQt === undefined)
            delete globalThis.Qt;
        else
            globalThis.Qt = savedQt;
    }
});

test("planDrag maps entry kinds to required requests", () => {
    const textEntry = Logic.normalizeEntry({ id: 1, mimeType: "text/plain", size: 10 });
    assert.deepEqual(Logic.planDrag(textEntry), {
        ok: true,
        kind: "text",
        needExport: false,
        needFullEntry: true,
        includeRawImage: false
    });

    const fileEntry = Logic.normalizeEntry({ id: 2, mimeType: "text/uri-list", size: 30 });
    assert.equal(Logic.planDrag(fileEntry).needExport, true);
    assert.equal(Logic.planDrag(fileEntry).needFullEntry, false);

    const imageEntry = Logic.normalizeEntry({ id: 3, mimeType: "image/png", isImage: true, size: 1024 });
    const imagePlan = Logic.planDrag(imageEntry, { rawImageMaxBytes: 2048 });
    assert.equal(imagePlan.kind, "image");
    assert.equal(imagePlan.includeRawImage, true);
    assert.equal(imagePlan.needFullEntry, true);

    const bigImage = Logic.normalizeEntry({ id: 4, mimeType: "image/png", isImage: true, size: 3000 });
    const bigPlan = Logic.planDrag(bigImage, { rawImageMaxBytes: 2048 });
    assert.equal(bigPlan.ok, true);
    assert.equal(bigPlan.includeRawImage, false);
    assert.match(bigPlan.skippedRawReason, /2\.0 KiB/);

    const huge = Logic.normalizeEntry({ id: 5, mimeType: "image/png", isImage: true, size: Logic.MAX_ENTRY_BYTES + 1 });
    const hugePlan = Logic.planDrag(huge);
    assert.equal(hugePlan.ok, false);
    assert.match(hugePlan.error, /50\.0 MiB/);
});

test("buildTextMimeData emits plain, utf8 and html formats", () => {
    const plain = Buffer.from("hello world", "utf8").toString("base64");
    const entry = Logic.normalizeEntry({ id: 1, mimeType: "text/plain", size: 11 });
    const built = Logic.buildTextMimeData(entry, { data: plain });
    assert.equal(built.mimeData["text/plain"], "hello world");
    assert.equal(built.mimeData["text/plain;charset=utf-8"], "hello world");
    assert.equal(built.mimeData["text/html"], undefined);

    const html = "<b>hi</b>";
    const altEntry = Logic.normalizeEntry({ id: 2, mimeType: "text/plain;charset=utf-8", altMimeType: "text/html", size: 11 });
    const withHtml = Logic.buildTextMimeData(altEntry, {
        data: plain,
        altData: Buffer.from(html, "utf8").toString("base64"),
        altMimeType: "text/html"
    });
    assert.equal(withHtml.mimeData["text/plain"], "hello world");
    assert.equal(withHtml.mimeData["text/html"], html);

    const htmlOnly = Logic.normalizeEntry({ id: 3, mimeType: "text/html", size: 8 });
    const only = Logic.buildTextMimeData(htmlOnly, { data: Buffer.from(html, "utf8").toString("base64") });
    assert.equal(only.mimeData["text/html"], html);
    assert.equal(only.mimeData["text/plain"], html);
});

test("builtin clipboard state normalization", () => {
    const state = Logic.entriesFromClipboardState({
        enabled: true,
        revision: 12,
        historyCount: 5,
        pinnedCount: 2,
        current: { id: 11, mimeType: "image/png", isImage: true, preview: "[[ image ]]", size: 100 }
    });
    assert.equal(state.revision, 12);
    assert.equal(state.historyCount, 5);
    assert.equal(state.pinnedCount, 2);
    assert.equal(state.current.kind, "image");
});

test("file URI list parsing and file drag payload", () => {
    const uris = Logic.parseUriList("# comment\r\nfile:///tmp/a%20b.txt\r\n\r\nfile:///tmp/c.png\r\n");
    assert.deepEqual(uris, ["file:///tmp/a%20b.txt", "file:///tmp/c.png"]);
    assert.deepEqual(Logic.pathsFromUriList("file:///tmp/a%20b.txt\r\nfile://localhost/tmp/c.png\r\n"), ["/tmp/a b.txt", "/tmp/c.png"]);

    const exported = {
        fileUrl: "file:///tmp/a%20b.txt",
        uriList: "file:///tmp/a%20b.txt\r\nfile:///tmp/c.png\r\n",
        portalKey: "portal-key-123"
    };
    const built = Logic.buildFileMimeData(Logic.normalizeEntry({ id: 2, mimeType: "text/uri-list", size: 10 }), exported);
    assert.equal(built.mimeData["text/uri-list"], "file:///tmp/a%20b.txt\r\nfile:///tmp/c.png\r\n");
    assert.equal(built.mimeData["x-special/gnome-copied-files"], "copy\nfile:///tmp/a%20b.txt\nfile:///tmp/c.png\n");
    assert.equal(built.mimeData["application/vnd.portal.filetransfer"], "portal-key-123");
    assert.equal(built.mimeData["text/uri-list"].includes("move"), false);
});

test("image drag includes raw bytes below threshold and skips above it", () => {
    const pngBytes = Buffer.from([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]);
    const b64 = pngBytes.toString("base64");
    const entry = Logic.normalizeEntry({ id: 3, mimeType: "image/png", isImage: true, size: pngBytes.length });
    const exportInfo = { fileUrl: "file:///tmp/img.png", uriList: "file:///tmp/img.png\r\n", portalKey: "k" };
    const built = Logic.buildImageMimeData(entry, exportInfo, { data: b64 }, { rawImageMaxBytes: 1024 });
    assert.equal(built.rawIncluded, true);
    assert.equal(built.mimeData["text/uri-list"], "file:///tmp/img.png\r\n");
    assert.equal(built.mimeData["x-special/gnome-copied-files"], "copy\nfile:///tmp/img.png\n");
    assert.equal(built.mimeData["application/vnd.portal.filetransfer"], "k");
    assert.ok(built.mimeData["image/png"] instanceof ArrayBuffer);
    assert.deepEqual([...new Uint8Array(built.mimeData["image/png"])], [...pngBytes]);

    const overRaw = Logic.buildImageMimeData(entry, exportInfo, { data: b64 }, { rawImageMaxBytes: 4 });
    assert.equal(overRaw.rawIncluded, false);
    assert.equal(overRaw.mimeData["image/png"], undefined);
    assert.equal(overRaw.mimeData["text/uri-list"], "file:///tmp/img.png\r\n");
    assert.match(overRaw.skippedRawReason, /raw drag limit/);

    const huge = Logic.normalizeEntry({ id: 4, mimeType: "image/png", isImage: true, size: Logic.MAX_ENTRY_BYTES + 1 });
    const rejected = Logic.buildImageMimeData(huge, exportInfo, null, {});
    assert.equal(rejected.mimeData, null);
    assert.match(rejected.error, /50\.0 MiB/);
});

test("imageMimeFromDragKey understands image MIME and Chromium octet-stream file names", () => {
    assert.equal(Logic.imageMimeFromDragKey("image/png"), "image/png");
    assert.equal(Logic.imageMimeFromDragKey("image/jpeg;charset=binary"), "image/jpeg");
    assert.equal(Logic.imageMimeFromDragKey('application/octet-stream;name="aafc85c3gy1ikgbtx9o24j20ow0ven5h.jpg"'), "image/jpeg");
    assert.equal(Logic.imageMimeFromDragKey("application/octet-stream;name=photo.PNG"), "image/png");
    assert.equal(Logic.imageMimeFromDragKey('application/octet-stream;name="report.pdf"'), "");
    assert.equal(Logic.imageMimeFromDragKey("text/uri-list"), "");
    assert.equal(Logic.imageMimeFromDragKey(""), "");
});

test("planDrop prioritizes uri-list, image, text, html and enforces limits", () => {
    const files = Logic.planDrop({
        uriList: "file:///tmp/a%20b.txt\r\n",
        text: "/tmp/a b.txt",
        pinned: true
    });
    assert.equal(files.ok, true);
    assert.equal(files.kind, "files");
    assert.equal(files.mimeType, "text/uri-list");
    assert.deepEqual(files.paths, ["/tmp/a b.txt"]);
    assert.equal(files.pinned, true);

    const image = Logic.planDrop({
        imageMime: "image/png",
        imageBytesLength: 2048,
        text: "ignored when an image payload exists"
    });
    assert.equal(image.kind, "image");
    assert.equal(image.byteLength, 2048);

    const text = Logic.planDrop({ text: "hello 世界", html: "<b>hello 世界</b>", pinned: true });
    assert.equal(text.kind, "text");
    assert.equal(text.mimeType, "text/plain;charset=utf-8");
    assert.equal(text.pinned, true);
    assert.equal(Logic.utf8Decode(Logic.base64ToBytes(Logic.dropPlanBase64(text))), "hello 世界");

    const html = Logic.planDrop({ html: "<b>only</b>" });
    assert.equal(html.kind, "html");
    assert.equal(html.mimeType, "text/html");

    const remoteImage = Logic.planDrop({
        uriList: "https://example.com/page.png\r\n",
        imageMime: "image/png",
        imageBytesLength: 2048,
        text: "https://example.com/page.png"
    });
    assert.equal(remoteImage.kind, "image");
    assert.equal(remoteImage.mimeType, "image/png");

    const remoteUriList = Logic.planDrop({
        uriList: "https://example.com/page\r\n"
    });
    assert.equal(remoteUriList.kind, "files");
    assert.deepEqual(remoteUriList.paths, []);
    assert.equal(remoteUriList.mimeType, "text/uri-list");

    const hugeImage = Logic.planDrop({ imageMime: "image/png", imageBytesLength: Logic.MAX_ENTRY_BYTES + 1 });
    assert.equal(hugeImage.ok, false);
    assert.match(hugeImage.error, /50\.0 MiB/);

    const hugeText = Logic.planDrop({ text: "x".repeat(Logic.MAX_ENTRY_BYTES + 1) });
    assert.equal(hugeText.ok, false);

    const empty = Logic.planDrop({});
    assert.equal(empty.ok, false);
    assert.equal(empty.error, "");
});

test("pinned limit errors are parsed", () => {
    assert.equal(Logic.parsePinnedLimitError("maximum pinned entries reached (25)"), 25);
    assert.equal(Logic.parsePinnedLimitError("Maximum pinned entries reached (100)"), 100);
    assert.equal(Logic.parsePinnedLimitError("entry not found"), 0);
    assert.equal(Logic.parsePinnedLimitError(""), 0);
});

test("buildStorePinnedRequest encodes text, HTML, URI-list and raw image bytes with original MIME", () => {
    const textPlan = Logic.planDrop({ text: "中文\n内容", pinned: true });
    const textBuilt = Logic.buildStorePinnedRequest(textPlan);
    assert.equal(textBuilt.ok, true);
    assert.equal(textBuilt.request.mimeType, "text/plain;charset=utf-8");
    assert.equal(textBuilt.request.data, Buffer.from("中文\n内容", "utf8").toString("base64"));
    assert.equal(Buffer.from(textBuilt.request.data, "base64").toString("utf8"), "中文\n内容");

    // Identical MIME+bytes builds the same request; no client-side id generation.
    assert.deepEqual(Logic.buildStorePinnedRequest(textPlan).request, textBuilt.request);

    const htmlPlan = Logic.planDrop({ html: "<b>中文</b>\r\n", pinned: true });
    const htmlBuilt = Logic.buildStorePinnedRequest(htmlPlan);
    assert.equal(htmlBuilt.request.mimeType, "text/html");
    assert.equal(Buffer.from(htmlBuilt.request.data, "base64").toString("utf8"), "<b>中文</b>\r\n");

    // A local PNG URI stays text/uri-list with CRLF, not raw image bytes.
    const uriList = "file:///tmp/a%20b.png\r\nfile:///tmp/%E5%9B%BE.png\r\n";
    const filePlan = Logic.planDrop({
        uriList,
        imageMime: "image/png",
        imageBytesLength: 9,
        pinned: true
    });
    assert.equal(filePlan.kind, "files");
    assert.equal(filePlan.mimeType, "text/uri-list");
    const fileBuilt = Logic.buildStorePinnedRequest(filePlan, null);
    assert.equal(fileBuilt.ok, true);
    assert.equal(fileBuilt.request.mimeType, "text/uri-list");
    assert.equal(Buffer.from(fileBuilt.request.data, "base64").toString("utf8"), uriList);

    const imageBytes = Uint8Array.from([0, 0x89, 0x50, 0x4e, 0x47, 0x00, 0xff, 0x80, 0x01]);
    const imagePlan = Logic.planDrop({
        imageMime: "image/png",
        imageBytesLength: imageBytes.length,
        pinned: true
    });
    const imageBuilt = Logic.buildStorePinnedRequest(imagePlan, imageBytes.buffer);
    assert.equal(imageBuilt.ok, true);
    assert.equal(imageBuilt.request.mimeType, "image/png");
    assert.deepEqual([...Buffer.from(imageBuilt.request.data, "base64")], [...imageBytes]);

    // Same bytes with a different MIME must stay distinguishable.
    const otherPlan = Logic.planDrop({
        imageMime: "image/x-custom",
        imageBytesLength: imageBytes.length,
        pinned: true
    });
    assert.equal(otherPlan.mimeType, "image/x-custom");
    const otherBuilt = Logic.buildStorePinnedRequest(otherPlan, imageBytes.buffer);
    assert.equal(otherBuilt.request.data, imageBuilt.request.data);
    assert.notEqual(otherBuilt.request.mimeType, imageBuilt.request.mimeType);

    const emptyPlan = Logic.planDrop({ imageMime: "image/png", imageBytesLength: 0, pinned: true });
    assert.equal(emptyPlan.ok, false);
    assert.equal(Logic.buildStorePinnedRequest(emptyPlan).ok, false);
    assert.equal(Logic.buildStorePinnedRequest(imagePlan, null).ok, false);

    const maxImage = Logic.planDrop({ imageMime: "image/png", imageBytesLength: Logic.MAX_ENTRY_BYTES, pinned: true });
    assert.equal(maxImage.ok, true);
    const base64AtLimit = 4 * Math.ceil(Logic.MAX_ENTRY_BYTES / 3);
    assert.equal(base64AtLimit, 69905068);
    assert.equal(base64AtLimit > 64 * 1024 * 1024, true);
    assert.equal(base64AtLimit < 96 * 1024 * 1024, true);
    const overImage = Logic.planDrop({ imageMime: "image/png", imageBytesLength: Logic.MAX_ENTRY_BYTES + 1, pinned: true });
    assert.equal(overImage.ok, false);
    const smallLimit = Logic.planDrop({ text: "x".repeat(11) }, { maxEntryBytes: 10 });
    assert.equal(smallLimit.ok, false);
    const oversizedBuild = Logic.buildStorePinnedRequest({ ok: true, kind: "text", text: "x".repeat(11), mimeType: "text/plain;charset=utf-8" }, null, { maxEntryBytes: 10 });
    assert.equal(oversizedBuild.ok, false);
});

test("parseStorePinnedResponse requires pinned true and a positive integer id and classifies failures", () => {
    const ok = Logic.parseStorePinnedResponse({ result: { id: 42, pinned: true } });
    assert.deepEqual(ok, { ok: true, id: 42, pinned: true });
    // Duplicate pin returns the same existing ID (even at capacity); client accepts it.
    assert.deepEqual(Logic.parseStorePinnedResponse({ result: { id: 42, pinned: true } }), ok);
    assert.deepEqual(Logic.parseStorePinnedResponse({ error: "", result: { id: 42, pinned: true } }), ok);

    const limit = Logic.parseStorePinnedResponse({ error: "maximum pinned entries reached (100)" });
    assert.equal(limit.ok, false);
    assert.equal(limit.kind, "limit");
    assert.equal(limit.limit, 100);
    assert.equal(limit.error, "maximum pinned entries reached (100)");

    const unsupported = Logic.parseStorePinnedResponse({ error: "unknown method: clipboard.storePinned" });
    assert.equal(unsupported.ok, false);
    assert.equal(unsupported.kind, "unsupported");
    assert.equal(unsupported.error, "unknown method: clipboard.storePinned");
    assert.equal(Logic.parseStorePinnedResponse({ error: "clipboard.storePinned is not supported" }).kind, "unsupported");

    const backend = Logic.parseStorePinnedResponse({ error: "database not available" });
    assert.equal(backend.ok, false);
    assert.equal(backend.kind, "error");
    assert.equal(backend.error, "database not available");

    for (const response of [
        null,
        { error: "" },
        { result: null },
        { result: {} },
        { result: { id: 42 } },
        { result: { id: 42, pinned: false } },
        { result: { id: 0, pinned: true } },
        { result: { id: -1, pinned: true } },
        { result: { id: 1.5, pinned: true } },
        { result: { id: "42", pinned: true } }
    ]) {
        const parsed = Logic.parseStorePinnedResponse(response);
        assert.equal(parsed.ok, false, JSON.stringify(response));
        assert.equal(parsed.kind, "invalid", JSON.stringify(response));
    }
});

test("pinned drop feedback messages have Chinese translations and unified path has no legacy pinning", () => {
    const zh = JSON.parse(fs.readFileSync(path.join(repoRoot, "translations/zh_CN.json"), "utf8"));
    for (const key of [
        "Stored and pinned",
        "Maximum pinned entries reached (%1)",
        "Pinned drop is not supported by the clipboard backend: %1",
        "Store and pin failed: %1",
        "Store and pin failed: invalid backend response",
        "Pin failed: %1"
    ]) {
        assert.ok(zh[key] && typeof zh[key][key] === "string" && zh[key][key].length > 0, `missing zh translation for ${key}`);
    }
    const panel = fs.readFileSync(path.join(repoRoot, "TransferShelfPanel.qml"), "utf8");
    assert.equal(panel.includes("pinNewestEntry"), false);
    assert.equal(panel.includes("clipboard.import"), false);
    assert.ok(panel.includes("clipboard.storePinned"));
});

test("position clamping, normalization and per-screen key", () => {
    const fitted = Logic.fitSize(360, 600, 1920, 1080, 16);
    assert.deepEqual(fitted, { w: 360, h: 600 });

    const left = Logic.clampPosition(-50, -100, 360, 600, 1920, 1080, 16);
    assert.equal(left.x, 16);
    assert.equal(left.y, 16);

    const right = Logic.clampPosition(5000, 5000, 360, 600, 1920, 1080, 16);
    assert.equal(right.x, 1920 - 16 - 360);
    assert.equal(right.y, 1080 - 16 - 600);

    const saved = Logic.normalizePosition(right.x, right.y, 360, 600, 1920, 1080, 16);
    assert.equal(saved.nx, 1);
    assert.equal(saved.ny, 1);

    const restored = Logic.denormalizePosition(saved, 360, 600, 1920, 1080, 16);
    assert.equal(restored.x, right.x);
    assert.equal(restored.y, right.y);

    // Different resolution keeps the edge intent.
    const smaller = Logic.denormalizePosition(saved, 360, 600, 1280, 720, 16);
    assert.equal(smaller.x, 1280 - 16 - 360);
    assert.equal(smaller.y, 720 - 16 - 600);

    const def = Logic.defaultPosition(360, 600, 1920, 1080, 16);
    assert.equal(def.x, 1920 - 16 - 360);
    assert.equal(def.y, Math.round((1080 - 600) / 2));

    // Oversized card is clamped to the screen.
    const small = Logic.clampPosition(10, 10, 800, 900, 640, 480, 16);
    assert.equal(small.w, 640 - 32);
    assert.equal(small.h, 480 - 32);
    assert.equal(small.x, 16);
    assert.equal(small.y, 16);

    assert.equal(Logic.positionKey("DP-1"), "position.DP-1");
    assert.equal(Logic.positionKey(""), "position.default");
});

test("changing margins re-derives the same normalized shelf position instead of stacking offsets", () => {
	const screenW = 1280;
	const screenH = 800;
	const cardW = 360;
	const cardH = 600;
	const saved = { nx: 1, ny: 0.5 };
	const m16 = Logic.denormalizePosition(saved, cardW, cardH, screenW, screenH, 16);
	const m32 = Logic.denormalizePosition(saved, cardW, cardH, screenW, screenH, 32);
	const m16Again = Logic.denormalizePosition(saved, cardW, cardH, screenW, screenH, 16);
	assert.equal(m16.x, screenW - cardW - 16);
	assert.equal(m32.x, screenW - cardW - 32);
	assert.equal(m16Again.x, m16.x);
	assert.equal(m32.y, m16.y);
});

test("edge handle swipe threshold stays comfortable across shelf widths", () => {
	assert.equal(Logic.edgeHandleSwipeThreshold(240), 44);
	assert.equal(Logic.edgeHandleSwipeThreshold(360), 64.8);
	assert.equal(Logic.edgeHandleSwipeThreshold(640), 96);
	assert.equal(Logic.edgeHandleSwipeThreshold(0), 56);
});

test("edge handle stays flush by default and supports a bounded edge offset", () => {
    assert.equal(Logic.edgeHandleX(1280, 30, true), 0);
    assert.equal(Logic.edgeHandleX(1280, 30, false), 1250);
    assert.equal(Logic.edgeHandleX(1280, 30, true, 0), 0);
    assert.equal(Logic.edgeHandleX(1280, 30, false, 0), 1250);
    assert.equal(Logic.edgeHandleX(1280, 30, true, 12), 12);
    assert.equal(Logic.edgeHandleX(1280, 30, false, 12), 1238);
    assert.equal(Logic.edgeHandleX(60, 30, true, 48), 30);
    assert.equal(Logic.edgeHandleX(60, 30, false, 48), 0);
    assert.equal(Logic.edgeHandleX(20, 30, true), 0);
    assert.equal(Logic.edgeHandleX(20, 30, false), 0);
});

test("edge handle side follows the shelf or pins to either screen edge", () => {
    assert.equal(Logic.edgeHandleOnLeft("auto", true), true);
    assert.equal(Logic.edgeHandleOnLeft("auto", false), false);
    assert.equal(Logic.edgeHandleOnLeft("left", false), true);
    assert.equal(Logic.edgeHandleOnLeft("right", true), false);
    assert.equal(Logic.edgeHandleOnLeft(" LEFT ", false), true);
    assert.equal(Logic.edgeHandleOnLeft("", true), true);
});

test("edge handle vertical position covers the top-to-bottom travel range", () => {
    assert.equal(Logic.edgeHandleY(800, 112, 0), 0);
    assert.equal(Logic.edgeHandleY(800, 112, 25), 172);
    assert.equal(Logic.edgeHandleY(800, 112, 50), 344);
    assert.equal(Logic.edgeHandleY(800, 112, 100), 688);
    assert.equal(Logic.edgeHandleY(800, 112, 150), 688);
    assert.equal(Logic.edgeHandleY(800, 112, -20), 0);
    assert.equal(Logic.edgeHandleY(100, 112, 50), 0);
    assert.equal(Logic.edgeHandleY(800, 112, NaN), 344);
});

test("edge handle becomes fully transparent in fullscreen with hint/full reveal modes", () => {
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, true, true), 0);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.15, true, true), 0);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, true, true, "none"), 0);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, true, true, "hint"), 0.55);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.35, true, true, "hint"), 0.35);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, true, true, "full"), 0.85);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.6, true, true, true), 0.6);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, false, true), 0.85);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, true, false), 0.85);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.6, false, false), 0.6);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.05, false, false), 0.15);
    assert.equal(Logic.edgeHandleEffectiveOpacity(1.5, false, false), 1);
    assert.equal(Logic.edgeHandleEffectiveOpacity(NaN, false, false), 0.85);
    assert.equal(Logic.edgeHandleEffectiveOpacity(0.85, "true", true), 0.85);
});

test("edge handle fullscreen double-swipe state machine and gesture prompts", () => {
    assert.equal(Logic.FULLSCREEN_CONFIRM_WINDOW_MS, 2000);

    // Remaining confirmation window ms
    assert.equal(Logic.edgeHandleConfirmRemainingMs(-1, 1000, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 999, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 1000, 2000), 2000);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 2400, 2000), 600);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 3000, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 3001, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(NaN, 1000, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, NaN, 2000), 0);
    assert.equal(Logic.edgeHandleConfirmRemainingMs(1000, 2500, 0), 500);

    // Swipe decision
    assert.equal(Logic.edgeHandleSwipeAction(true, false, -1, 1000, 2000), "open");
    assert.equal(Logic.edgeHandleSwipeAction(false, true, -1, 1000, 2000), "open");
    assert.equal(Logic.edgeHandleSwipeAction("true", true, -1, 1000, 2000), "open");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, -1, 1000, 2000), "confirm");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, 1000, 2500, 2000), "open");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, 1000, 3000, 2000), "open");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, 1000, 3001, 2000), "confirm");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, 1000, 999, 2000), "confirm");
    assert.equal(Logic.edgeHandleSwipeAction(true, true, NaN, 1000, 2000), "confirm");

    // Direction-matched icon & message key
    assert.equal(Logic.edgeHandleConfirmIcon(true), "swipe_right");
    assert.equal(Logic.edgeHandleConfirmIcon(false), "swipe_left");
    assert.equal(Logic.edgeHandleConfirmMessageKey(true), "Swipe right again to open Transfer Shelf");
    assert.equal(Logic.edgeHandleConfirmMessageKey(false), "Swipe left again to open Transfer Shelf");
});

test("fullscreen handle transparency and double-swipe are wired with translations", () => {
    const settings = fs.readFileSync(path.join(repoRoot, "TransferShelfSettings.qml"), "utf8");
    const panel = fs.readFileSync(path.join(repoRoot, "TransferShelfPanel.qml"), "utf8");
    const zh = JSON.parse(fs.readFileSync(path.join(repoRoot, "translations/zh_CN.json"), "utf8"));

    assert.match(settings, /settingKey: "edgeHandleFullscreenTransparent"/);
    assert.match(settings, /ToggleSetting[\s\S]*edgeHandleFullscreenTransparent/);
    assert.match(settings, /settingKey: "edgeHandleFullscreenDoubleSwipe"/);
    assert.match(settings, /ToggleSetting[\s\S]*edgeHandleFullscreenDoubleSwipe/);
    assert.doesNotMatch(settings, /edgeHandleFullscreenOpaque/);

    assert.match(panel, /load\("edgeHandleFullscreenTransparent", true\)/);
    assert.match(panel, /load\("edgeHandleFullscreenDoubleSwipe", true\)/);
    assert.doesNotMatch(panel, /edgeHandleFullscreenOpaque/);
    assert.match(panel, /CompositorService\.overviewActiveOnScreen/);
    assert.match(panel, /CompositorService\.fullscreenToplevelOnScreen/);
    assert.match(panel, /CompositorService\.visibleNiriFullscreenToplevelOnScreen/);
    assert.match(panel, /Behavior on handleRenderedOpacity[\s\S]*enabled: !Theme\.reduceMotion[\s\S]*NumberAnimation/);
    assert.match(panel, /Behavior on handleDisplayColor[\s\S]*enabled: !Theme\.reduceMotion[\s\S]*ColorAnimation/);
    assert.match(panel, /Theme\.withAlpha\(shelf\.handleDisplayColor, shelf\.handleRenderedOpacity\)/);
    assert.match(panel, /0\.18 \* shelf\.handleVisibilityRatio/);
    assert.match(panel, /opacity: 0\.9 \* shelf\.handleVisibilityRatio/);
    assert.match(panel, /TapHandler\s*\{\s*enabled: !shelf\.fullscreenDoubleSwipeRequired/);
    assert.match(panel, /GestureOsdService\.show\(message, iconName, shelf\.screenName\)/);
    assert.match(panel, /ToastService\.showInfo\(message\)/);
    assert.match(panel, /resumeOrDisarmFullscreenSwipeConfirm/);

    for (const key of [
        "Transparent handle in fullscreen",
        "When a fullscreen window is present on the screen, smoothly fade the edge handle to 100% transparency so it does not obstruct fullscreen content; leaving fullscreen restores the opacity set above.",
        "Require double swipe in fullscreen",
        "While a fullscreen window is active, require two inward swipes within 2 seconds to open the shelf from the edge handle, showing a gesture notification after the first swipe to prevent accidental triggers.",
        "Swipe right again to open Transfer Shelf",
        "Swipe left again to open Transfer Shelf"
    ]) {
        assert.ok(zh[key] && typeof zh[key][key] === "string" && zh[key][key].length > 0, `missing zh_CN translation for: ${key}`);
    }
    assert.equal(zh["Fully opaque handle in fullscreen"], undefined);
});

test("edge handle shares the overlay layer surface namespace and attributes", () => {
    const panel = fs.readFileSync(path.join(repoRoot, "TransferShelfPanel.qml"), "utf8");
    assert.match(panel, /WlrLayershell\.layer: WlrLayer\.Overlay/);
    assert.match(panel, /WlrLayershell\.namespace: "dms-transferShelf-panel"/);
    assert.match(panel, /exclusionMode: ExclusionMode\.Ignore/);
    assert.match(panel, /WlrLayershell\.keyboardFocus: .*WlrKeyboardFocus\.None/);
});

test("shelf hide swipe mirrors reveal travel and tolerates lift jitter", () => {
    assert.equal(Logic.shelfHideShift(360), 132);
    assert.equal(Math.round(Logic.shelfHideShift(240) * 100) / 100, 100.8);
    assert.equal(Logic.shelfHideShift(0), 0);
    assert.equal(Logic.shelfHideShift(-20), 0);

    const threshold = Logic.shelfHideThreshold(360);
    assert.ok(threshold > 40 && threshold < 70, `threshold ${threshold}`);
    assert.equal(Logic.shelfHideThreshold(0), 36);

    assert.equal(Logic.shelfHideProgress(0, 360), 0);
    assert.equal(Logic.shelfHideProgress(66, 360), 0.5);
    assert.equal(Logic.shelfHideProgress(132, 360), 1);
    assert.equal(Logic.shelfHideProgress(500, 360), 1);
    assert.equal(Logic.shelfHideProgress(-10, 360), 0);
    assert.equal(Logic.shelfHideProgress(NaN, 360), 0);
    assert.equal(Logic.shelfHideProgress(20, 0), 0);

    // A fingertip retraction of up to 12 px at lift keeps the peak decision.
    assert.equal(Logic.shelfHideReleaseDistance(60, 50), 60);
    assert.equal(Logic.shelfHideReleaseDistance(60, 48), 60);
    assert.equal(Logic.shelfHideReleaseDistance(60, 47), 47);
    assert.equal(Logic.shelfHideShouldAccept(threshold + 2, threshold - 8, 0, 360), true);
    assert.equal(Logic.shelfHideShouldAccept(threshold + 20, threshold - 20, 0, 360), false);
    assert.equal(Logic.shelfHideShouldAccept(threshold - 2, threshold - 2, 0, 360), false);
    assert.equal(Logic.shelfHideShouldAccept(threshold * 0.58, threshold * 0.58, 900, 360), true);
    assert.equal(Logic.shelfHideShouldAccept(threshold * 0.58, threshold * 0.58, 600, 360), false);
    assert.equal(Logic.shelfHideShouldAccept(threshold * 0.4, threshold * 0.4, 2000, 360), false);
});
