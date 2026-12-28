import QtQuick
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "transfer-logic.js" as Logic

// Transfer Shelf content rendered inside the widget's DPopout (bar/dock pure
// Transfer Shelf popout). It mirrors the sidebar's data actions and entry cards
// while letting DPopout provide the native anchored surface and animation.
FocusScope {
    id: root

    property bool popupOpen: false
    property string pluginId: "transferShelf"
    property var dragHost: null
    signal closeRequested

    readonly property int maxEntryBytes: Logic.MAX_ENTRY_BYTES
    readonly property int maxConcurrentImageLoads: 2
    readonly property real rowWidth: Math.max(0, width - Theme.spacingS * 2)
    readonly property real imageHeightLimit: Math.max(60, Math.min(400, Number(imageMaxHeight) || 180))

    property int dragImageMaxMiB: 16
    property int longPressMs: Logic.DEFAULT_LONG_PRESS_MS
    property int imageMaxHeight: 180
    property bool copyOnly: false
    readonly property int rawImageMaxBytes: Math.max(1, root.dragImageMaxMiB) * 1024 * 1024

    readonly property bool connected: DMSService.isConnected === true
    readonly property bool clipboardCapable: {
        const caps = DMSService.capabilities || [];
        return caps.length === 0 || caps.indexOf("clipboard") !== -1;
    }
    readonly property bool clipboardAvailable: root.connected && root.clipboardCapable

    property bool pasteSupported: false
    property int pinnedCount: 0
    property int historyCount: 0
    property bool loading: false
    property string errorMessage: ""
    property string noticeText: ""
    property var recents: []
    property var pinnedEntries: []
    property int recentsTotal: 0
    property string searchText: ""
    property string activeTab: "recents"
    property bool dropHover: false
    property bool pinnedDropHover: false
    property bool busyImport: false
    property bool dragInProgress: false
    property int dragEntryId: -1
    property var pendingDragLaunch: null
    property bool dragLaunchRequested: false
    property bool nativeDragActive: false
    property bool dragGhostVisible: false
    property real dragGhostAnchorX: 0
    property real dragGhostAnchorY: 0
    property string dragGhostKind: "text"
    property int activeImageLoads: 0
    property var imageQueue: []
    property var imagePending: ({})
    property var imageThumbCache: ({})
    property int _fetchSeq: 0
    property string dragGhostPreview: ""
    property string dragGhostImage: ""

    readonly property var currentEntries: root.activeTab === "pinned" ? root.pinnedEntries : root.recents
    readonly property string statusText: {
        if (root.errorMessage.length > 0)
            return root.errorMessage;
        if (root.noticeText.length > 0)
            return root.noticeText;
        if (!root.connected)
            return I18n.trFor("transferShelf", "Clipboard service is not connected");
        if (!root.clipboardCapable)
            return I18n.trFor("transferShelf", "DMS clipboard backend is unavailable");
        if (root.busyImport)
            return I18n.trFor("transferShelf", "Importing dropped content…");
        if (root.loading && root.currentEntries.length === 0)
            return I18n.trFor("transferShelf", "Loading…");
        if (root.currentEntries.length === 0) {
            if (root.searchText.trim().length > 0)
                return I18n.trFor("transferShelf", "No matching entries");
            return root.activeTab === "pinned"
                ? I18n.trFor("transferShelf", "No pinned items")
                : I18n.trFor("transferShelf", "Clipboard history is empty");
        }
        if (root.copyOnly || !root.pasteSupported)
            return I18n.trFor("transferShelf", "Click to copy · Long-press to drag · Drop here to store");
        return I18n.trFor("transferShelf", "Click to copy + paste · Long-press to drag · Drop here to store");
    }

    implicitWidth: 400
    implicitHeight: 560
    width: parent ? parent.width : implicitWidth
    height: implicitHeight
    focus: true
    Accessible.name: I18n.trFor("transferShelf", "Transfer Shelf")

    Keys.onEscapePressed: event => {
        root.closeRequested();
        event.accepted = true;
    }

    function reloadSettings() {
        const load = function (key, fallback) {
            const value = PluginService.loadPluginData(root.pluginId, key, fallback);
            return value === undefined || value === null ? fallback : value;
        };
        const lp = Number(load("longPressMs", Logic.DEFAULT_LONG_PRESS_MS));
        root.longPressMs = Math.max(150, Math.min(1200, Number.isFinite(lp) ? lp : Logic.DEFAULT_LONG_PRESS_MS));
        const dragMiB = Number(load("dragImageMaxMiB", 16));
        root.dragImageMaxMiB = Math.max(1, Math.min(50, Number.isFinite(dragMiB) ? dragMiB : 16));
        const imgH = Number(load("imageMaxHeight", 180));
        root.imageMaxHeight = Math.round(Math.max(60, Math.min(400, Number.isFinite(imgH) ? imgH : 180)));
        root.copyOnly = load("copyOnly", false) === true;
    }

    function showError(message) {
        root.errorMessage = String(message || I18n.trFor("transferShelf", "Something went wrong"));
        root.noticeText = "";
        errorTimer.restart();
        ToastService.showError(root.errorMessage);
    }

    function showNotice(message) {
        root.errorMessage = "";
        root.noticeText = String(message || "");
        noticeTimer.restart();
    }

    function scheduleRefresh() {
        refreshTimer.restart();
    }

    function refresh() {
        refreshTimer.stop();
        root.fetchEntries();
    }

    function refreshAll() {
        root.refresh();
        root.refreshPasteSupport();
        root.refreshClipboardState();
    }

    function refreshPasteSupport() {
        if (!root.connected)
            return;
        DMSService.sendRequest("clipboard.pasteSupported", null, function (response) {
            root.pasteSupported = !response.error && response.result && response.result.supported === true;
        });
    }

    function refreshClipboardState() {
        if (!root.connected)
            return;
        DMSService.sendRequest("clipboard.getState", null, function (response) {
            if (response.error || !response.result)
                return;
            const parsed = Logic.entriesFromClipboardState(response.result);
            root.pinnedCount = parsed.pinnedCount;
            root.historyCount = parsed.historyCount;
        });
    }

    function fetchEntries() {
        if (!root.clipboardAvailable)
            return;
        root.loading = true;
        const seq = ++root._fetchSeq;
        const query = root.searchText.trim();
        DMSService.sendRequest("clipboard.search", {
            "query": query,
            "type": "",
            "pinned": false,
            "offset": 0,
            "limit": 100
        }, function (response) {
            if (seq !== root._fetchSeq)
                return;
            root.loading = false;
            if (response.error) {
                root.showError("Failed to load clipboard: " + response.error);
                return;
            }
            const result = response.result || {};
            root.recents = Logic.normalizeEntries(result.entries || []);
            root.recentsTotal = Number(result.total) || root.recents.length;
        });
        DMSService.sendRequest("clipboard.search", {
            "query": query,
            "type": "",
            "pinned": true,
            "offset": 0,
            "limit": 200
        }, function (response) {
            if (seq !== root._fetchSeq || response.error)
                return;
            const result = response.result || {};
            root.pinnedEntries = Logic.normalizeEntries(result.entries || []);
        });
    }

    function setTab(tab) {
        if (root.activeTab === tab)
            return;
        root.activeTab = tab;
        root.scheduleRefresh();
    }

    function entryMetaText(entry) {
        if (!entry)
            return "";
        const parts = [];
        if (entry.size > 0)
            parts.push(Logic.formatSize(entry.size));
        const image = Logic.imageEntryInfo(entry);
        if (image.isImage) {
            if (image.mimeType)
                parts.push(image.mimeType);
            if (image.width > 0 && image.height > 0)
                parts.push(image.width + "×" + image.height);
        } else {
            const mime = String(entry.mimeType || "").split(";")[0];
            if (mime.length > 0)
                parts.push(mime);
        }
        if (entry.pinned)
            parts.push(I18n.trFor("transferShelf", "pinned"));
        return parts.join(" · ");
    }

    function activateEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.copyEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                root.showError("Copy failed: " + response.error);
                return;
            }
            root.scheduleRefresh();
            root.closeRequested();
            if (root.copyOnly || !root.pasteSupported) {
                ToastService.showInfo(I18n.trFor("transferShelf", "Copied to clipboard"));
                return;
            }
            pasteTimer.restart();
        });
    }

    function copyEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.copyEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                root.showError("Copy failed: " + response.error);
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Copied"));
            ToastService.showInfo(I18n.trFor("transferShelf", "Copied to clipboard"));
            root.scheduleRefresh();
        });
    }

    function pinEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.pinEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                const limit = Logic.parsePinnedLimitError(response.error);
                if (limit > 0)
                    root.showError(I18n.trFor("transferShelf", "Maximum pinned entries reached (%1)").arg(limit));
                else
                    root.showError(I18n.trFor("transferShelf", "Pin failed: %1").arg(response.error));
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Pinned"));
            root.scheduleRefresh();
        });
    }

    function unpinEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.unpinEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                root.showError("Unpin failed: " + response.error);
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Unpinned"));
            root.scheduleRefresh();
        });
    }

    function deleteEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.deleteEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                root.showError("Delete failed: " + response.error);
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Deleted"));
            root.scheduleRefresh();
        });
    }

    // ── Thumbnails (exported temp-file URLs) ───────────────────────────────
    function requestThumbnail(entry, callback) {
        const image = Logic.imageEntryInfo(entry);
        if (!entry || !image.isImage || entry.id <= 0) {
            callback("");
            return;
        }
        const id = entry.id;
        if (root.imageThumbCache[id]) {
            callback(root.imageThumbCache[id]);
            return;
        }
        let pending = root.imagePending[id];
        if (pending) {
            pending = pending.concat([callback]);
            const nextPending = Object.assign({}, root.imagePending);
            nextPending[id] = pending;
            root.imagePending = nextPending;
            return;
        }
        const nextPending = Object.assign({}, root.imagePending);
        nextPending[id] = [callback];
        root.imagePending = nextPending;
        root.imageQueue = root.imageQueue.concat([{ "id": id, "entry": entry }]);
        root.drainImageQueue();
    }

    function drainImageQueue() {
        while (root.activeImageLoads < root.maxConcurrentImageLoads && root.imageQueue.length > 0) {
            const job = root.imageQueue[0];
            root.imageQueue = root.imageQueue.slice(1);
            root.activeImageLoads++;
            DMSService.sendRequest("clipboard.exportEntryFile", {
                "id": job.id
            }, function (response) {
                root.activeImageLoads = Math.max(0, root.activeImageLoads - 1);
                let url = "";
                if (response && !response.error && response.result)
                    url = response.result.fileUrl || "";
                if (url) {
                    const nextCache = Object.assign({}, root.imageThumbCache);
                    nextCache[job.id] = url;
                    root.imageThumbCache = nextCache;
                }
                const pending = root.imagePending[job.id] || [];
                const nextPending = Object.assign({}, root.imagePending);
                delete nextPending[job.id];
                root.imagePending = nextPending;
                for (let i = 0; i < pending.length; i++) {
                    try {
                        pending[i](url);
                    } catch (error) {}
                }
                root.drainImageQueue();
            });
        }
    }

    // ── Drag-out (same MIME payloads as the sidebar) ───────────────────────
    function setDragGhost(kind, imageSource, label) {
        root.dragGhostKind = kind === "image" || kind === "files" ? kind : "text";
        root.dragGhostPreview = label || "";
        root.dragGhostImage = root.dragGhostKind === "image" ? (imageSource || "") : "";
    }

    function moveEntryDragAnchor(entry, anchor) {
        if (!anchor || !root.dragInProgress || !entry || root.dragEntryId !== entry.id || !root.dragGhostVisible)
            return;
        root.dragGhostAnchorX = anchor.x;
        root.dragGhostAnchorY = anchor.y;
    }

    function cancelDrag() {
        const id = root.dragEntryId;
        root.pendingDragLaunch = null;
        root.dragLaunchRequested = false;
        root.nativeDragActive = false;
        root.dragInProgress = false;
        root.dragEntryId = -1;
        if (dragLauncher)
            dragLauncher.cancel();
        root.dragGhostVisible = false;
        root.dragGhostAnchorX = 0;
        root.dragGhostAnchorY = 0;
        root.dragGhostKind = "text";
        root.dragGhostPreview = "";
        root.dragGhostImage = "";
        if (id > 0)
            dragPrep.discard(id);
    }

    function prefetchEntryDrag(entry) {
        dragPrep.prefetch(entry);
    }

    function discardPreparedDrag(entry) {
        if (root.dragInProgress || !entry || entry.id <= 0)
            return;
        dragPrep.discard(entry.id);
    }

    function requestEntryDrag(entry) {
        if (!root.dragInProgress || !entry || root.dragEntryId !== entry.id)
            return;
        root.dragLaunchRequested = true;
        if (root.pendingDragLaunch)
            root.flushPendingDrag();
    }

    function abortEntryDrag(entry) {
        if (!root.dragInProgress || (entry && root.dragEntryId !== entry.id))
            return;
        if (dragLauncher && dragLauncher.dragging)
            return;
        root.cancelDrag();
    }

    function flushPendingDrag() {
        const job = root.pendingDragLaunch;
        if (!job || !root.dragInProgress || !root.dragLaunchRequested)
            return;
        if (job.ghostKind === "image" && job.imageUrl !== "" && !dragGhost.imageReady)
            return;
        root.pendingDragLaunch = null;
        const entryId = root.dragEntryId;
        const host = root.dragHost || null;
        const started = dragLauncher.launch(host, dragGhost, job.mimeData, Qt.point(dragGhost.width / 2, dragGhost.height / 2), function (action) {
            root.dragInProgress = false;
            root.dragEntryId = -1;
            root.pendingDragLaunch = null;
            root.dragLaunchRequested = false;
            root.nativeDragActive = false;
            root.dragGhostVisible = false;
            root.dragGhostKind = "text";
            root.dragGhostPreview = "";
            root.dragGhostImage = "";
            dragPrep.discard(entryId);
            root.scheduleRefresh();
            if (host && typeof host.instantClose === "function") {
                // Let DDragLauncher finish its own reset before the popout
                // closes and triggers onPopupOpenChanged -> cancelDrag().
                Qt.callLater(function () {
                    host.instantClose();
                });
                return true;
            }
            return false;
        });
        if (!started) {
            root.cancelDrag();
            root.showError(I18n.trFor("transferShelf", "Something went wrong"));
        }
    }

    function launchDrag(entry, mimeData, ghostKind, imageUrl, label) {
        const info = Logic.dragGhostInfo(entry);
        root.setDragGhost(ghostKind, imageUrl || (ghostKind === "image" ? (root.imageThumbCache[entry.id] || "") : ""), label || info.label);
        root.pendingDragLaunch = {
            "entryId": entry.id,
            "mimeData": mimeData,
            "ghostKind": root.dragGhostKind,
            "imageUrl": ghostKind === "image" ? (imageUrl || "") : ""
        };
        if (!root.dragLaunchRequested)
            return;
        Qt.callLater(root.flushPendingDrag);
    }

    function beginEntryDrag(entry, anchor, fallbackImageUrl) {
        if (!entry || root.dragInProgress)
            return;
        if (!root.clipboardAvailable) {
            root.showError("Clipboard backend is unavailable");
            return;
        }
        root.dragInProgress = true;
        root.dragEntryId = entry.id;
        root.dragLaunchRequested = false;
        root.nativeDragActive = false;
        root.dragGhostAnchorX = anchor ? anchor.x : root.width / 2;
        root.dragGhostAnchorY = anchor ? anchor.y : root.height / 2;
        const info = Logic.dragGhostInfo(entry);
        const imageCard = Logic.imageEntryInfo(entry).isImage === true;
        const thumb = imageCard ? (root.imageThumbCache[entry.id] || fallbackImageUrl || "") : "";
        root.setDragGhost(imageCard ? "image" : info.kind, thumb, info.label);
        root.dragGhostVisible = true;

        dragPrep.resolve(entry, function (prepared) {
            if (!root.dragInProgress || root.dragEntryId !== entry.id)
                return;
            if (!prepared || !prepared.ok) {
                root.cancelDrag();
                root.showError("Drag failed: " + ((prepared && prepared.error) || "Cannot drag this entry"));
                return;
            }
            const plan = prepared.plan;
            const exportInfo = prepared.exported;
            if (plan.kind === "files") {
                const built = Logic.buildFileMimeData(entry, exportInfo);
                if (!built.mimeData) {
                    root.cancelDrag();
                    root.showError(built.error || "Drag failed");
                    return;
                }
                const imageCard = Logic.imageEntryInfo(entry).isImage === true;
                root.launchDrag(
                    entry,
                    built.mimeData,
                    imageCard ? "image" : "files",
                    imageCard ? ((exportInfo && exportInfo.fileUrl) || "") : "",
                    info.label
                );
                return;
            }
            if (plan.kind === "image") {
                const built = Logic.buildImageMimeData(entry, exportInfo, prepared.full, {
                    "maxEntryBytes": root.maxEntryBytes,
                    "rawImageMaxBytes": root.rawImageMaxBytes
                });
                if (!built.mimeData) {
                    root.cancelDrag();
                    root.showError(built.error || "Drag failed");
                    return;
                }
                if (built.skippedRawReason)
                    root.showNotice(built.skippedRawReason);
                root.launchDrag(
                    entry,
                    built.mimeData,
                    "image",
                    (exportInfo && exportInfo.fileUrl) || "",
                    info.label
                );
                return;
            }
            const built = Logic.buildTextMimeData(entry, prepared.full);
            if (!built.mimeData) {
                root.cancelDrag();
                root.showError(built.error || "Drag failed");
                return;
            }
            root.launchDrag(entry, built.mimeData, "text", "", info.label);
        });
    }

    // ── Drop-in ─────────────────────────────────────────────────────────────
    function storePinnedErrorMessage(outcome) {
        if (!outcome || outcome.ok)
            return "";
        if (outcome.kind === "limit")
            return I18n.trFor("transferShelf", "Maximum pinned entries reached (%1)").arg(outcome.limit);
        if (outcome.kind === "unsupported")
            return I18n.trFor("transferShelf", "Pinned drop is not supported by the clipboard backend: %1").arg(outcome.error);
        if (outcome.kind === "invalid")
            return I18n.trFor("transferShelf", "Store and pin failed: invalid backend response");
        return I18n.trFor("transferShelf", "Store and pin failed: %1").arg(outcome.error || "");
    }

    function storePinnedDrop(plan, imageBuffer) {
        const built = Logic.buildStorePinnedRequest(plan, imageBuffer, {
            "maxEntryBytes": root.maxEntryBytes
        });
        if (!built.ok) {
            root.showError(I18n.trFor("transferShelf", "Store and pin failed: %1").arg(built.error || "invalid dropped content"));
            return;
        }
        root.busyImport = true;
        DMSService.sendRequest("clipboard.storePinned", built.request, function (response) {
            root.busyImport = false;
            const outcome = Logic.parseStorePinnedResponse(response);
            if (!outcome.ok) {
                root.showError(root.storePinnedErrorMessage(outcome));
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Stored and pinned"));
            root.scheduleRefresh();
        }, 120000);
    }

    // Qt's Wayland clipboard caches each MIME payload in QWaylandMimeData on
    // first read. Chromium tears down the drag source as soon as the drop is
    // acknowledged, racing Qt's drop-time read; read (and thereby cache) the
    // offered payloads while the drag is still hovering over the popup.
    function prefetchDragData(drag) {
        if (!drag)
            return;
        const keys = drag.keys || [];
        const textKeys = ["text/uri-list", "text/plain;charset=utf-8", "text/plain", "text/html"];
        for (let i = 0; i < keys.length; i++) {
            const key = String(keys[i]);
            try {
                if (Logic.imageMimeFromDragKey(key))
                    drag.getDataAsArrayBuffer(key);
                else if (textKeys.indexOf(key) !== -1)
                    drag.getDataAsString(key);
            } catch (error) {
            }
        }
    }

    function handleDrop(drop, pinned) {
        if (!drop)
            return;
        if (!root.clipboardAvailable) {
            root.showError("Clipboard backend is unavailable");
            return;
        }

        const keys = drop.keys || [];
        let uriList = "";
        try {
            if (drop.hasUrls && drop.urls && drop.urls.length > 0) {
                const urls = [];
                for (let i = 0; i < drop.urls.length; i++)
                    urls.push(String(drop.urls[i]));
                uriList = urls.filter(url => url.length > 0).join("\r\n") + "\r\n";
            }
            if (!uriList && keys.indexOf("text/uri-list") !== -1)
                uriList = drop.getDataAsString("text/uri-list") || "";
        } catch (error) {
            uriList = "";
        }

        let text = "";
        try {
            if (drop.hasText)
                text = drop.text || "";
            else if (keys.indexOf("text/plain;charset=utf-8") !== -1)
                text = drop.getDataAsString("text/plain;charset=utf-8") || "";
            if (!text && keys.indexOf("text/plain") !== -1)
                text = drop.getDataAsString("text/plain") || "";
        } catch (error) {
            text = "";
        }

        let html = "";
        try {
            if (drop.hasHtml)
                html = drop.html || "";
            else if (keys.indexOf("text/html") !== -1)
                html = drop.getDataAsString("text/html") || "";
        } catch (error) {
            html = "";
        }

        let imageMime = "";
        let imageBuffer = null;
        for (let i = 0; i < keys.length; i++) {
            const key = String(keys[i]);
            const mimeFor = Logic.imageMimeFromDragKey(key);
            if (!mimeFor)
                continue;
            try {
                const buffer = drop.getDataAsArrayBuffer(key);
                if (buffer && Logic.byteLengthOf(buffer) > 0) {
                    imageMime = mimeFor;
                    imageBuffer = buffer;
                    break;
                }
            } catch (error) {
            }
        }

        const plan = Logic.planDrop({
            "uriList": uriList,
            "text": text,
            "html": html,
            "imageMime": imageMime,
            "imageBytesLength": imageBuffer ? Logic.byteLengthOf(imageBuffer) : 0,
            "pinned": pinned === true
        }, {
            "maxEntryBytes": root.maxEntryBytes
        });
        if (!plan.ok) {
            if (plan.error)
                root.showError(plan.error);
            return;
        }

        if (plan.pinned) {
            root.storePinnedDrop(plan, plan.kind === "image" ? imageBuffer : null);
            return;
        }

        if (plan.kind === "image") {
            if (imageDropProc.running) {
                root.showError("Another image drop is still being saved");
                return;
            }
            if (!imageBuffer) {
                root.showError("Dropped image has no data");
                return;
            }
            root.busyImport = true;
            imageDropProc.command = ["/bin/sh", "-c", "/usr/bin/base64 -d | /usr/bin/dms cl copy -t \"$1\"", "sh", plan.mimeType];
            imageDropProc.running = true;
            imageDropProc.write(Logic.bytesToBase64(imageBuffer));
            imageDropProc.stdinEnabled = false;
            return;
        }

        if (plan.kind === "files" && plan.paths && plan.paths.length > 0) {
            root.busyImport = true;
            DMSService.sendRequest("clipboard.copyFile", {
                "filePaths": plan.paths,
                "cut": false
            }, function (response) {
                root.busyImport = false;
                if (response.error) {
                    root.showError("Failed to copy dropped files: " + response.error);
                    return;
                }
                root.showNotice(I18n.trFor("transferShelf", "Dropped files copied"));
                root.scheduleRefresh();
            });
            return;
        }

        root.busyImport = true;
        DMSService.sendRequest("clipboard.store", {
            "data": plan.text,
            "mimeType": plan.mimeType
        }, function (response) {
            root.busyImport = false;
            if (response.error) {
                root.showError("Failed to store dropped content: " + response.error);
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Dropped content stored"));
            root.scheduleRefresh();
        });
    }

    onPopupOpenChanged: {
        if (popupOpen) {
            root.refreshAll();
            Qt.callLater(function () {
                if (root.popupOpen && searchField)
                    searchField.forceActiveFocus();
            });
        } else {
            root.cancelDrag();
            root.dropHover = false;
            root.pinnedDropHover = false;
        }
    }

    Component.onCompleted: {
        DMSService.addSubscription("clipboard");
        root.reloadSettings();
        root.refreshAll();
    }

    Component.onDestruction: root.cancelDrag()

    Connections {
        target: PluginService
        enabled: true

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                root.reloadSettings();
        }
    }

    Connections {
        target: DMSService

        function onIsConnectedChanged() {
            if (root.connected)
                root.refreshAll();
        }

        function onCapabilitiesReceived() {
            root.refreshAll();
        }

        function onClipboardStateUpdate(data) {
            const parsed = Logic.entriesFromClipboardState(data);
            root.pinnedCount = parsed.pinnedCount;
            root.historyCount = parsed.historyCount;
            if (root.popupOpen)
                root.scheduleRefresh();
        }
    }

    Timer {
        id: refreshTimer
        interval: 120
        repeat: false
        onTriggered: root.fetchEntries()
    }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: root.noticeText = ""
    }

    Timer {
        id: errorTimer
        interval: 4500
        repeat: false
        onTriggered: root.errorMessage = ""
    }

    Timer {
        id: pasteTimer
        interval: Timing.settle
        repeat: false
        onTriggered: ClipboardService.sendPasteKeystroke()
    }

    Process {
        id: imageDropProc
        stdinEnabled: true

        onExited: exitCode => {
            stdinEnabled = true;
            root.busyImport = false;
            if (exitCode !== 0) {
                root.showError("Failed to store dropped image");
                return;
            }
            root.showNotice(I18n.trFor("transferShelf", "Dropped image stored"));
            root.scheduleRefresh();
        }
    }

    // Whole-popup drop target (behind child controls).
    DropArea {
        id: popupDrop
        anchors.fill: parent
        z: 0
        enabled: root.popupOpen

        onEntered: drag => {
            drag.accept(Qt.CopyAction);
            root.prefetchDragData(drag);
            root.dropHover = true;
        }
        onExited: root.dropHover = false
        onDropped: drop => {
            root.dropHover = false;
            drop.accept(Qt.CopyAction);
            root.handleDrop(drop, root.activeTab === "pinned");
        }
    }

    // ── Header ─────────────────────────────────────────────────────────────
    Item {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 36

        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingS
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingS

            DIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: "content_paste"
                size: 19
                color: Theme.primary
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.trFor("transferShelf", "Transfer Shelf")
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
                elide: Text.ElideRight
            }
        }
    }

    // ── Search ─────────────────────────────────────────────────────────────
    DTextField {
        id: searchField
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        height: 36
        placeholderText: I18n.trFor("transferShelf", "Search clipboard…")
        textColor: Theme.surfaceText
        backgroundColor: Theme.chipSurface
        normalBorderColor: Theme.outlineMedium
        focusedBorderColor: Theme.primary
        placeholderColor: Theme.surfaceVariantText
        leftIconName: "search"
        leftIconSize: 18
        leftIconColor: Theme.surfaceVariantText
        leftIconFocusedColor: Theme.primary
        showClearButton: true
        font.pixelSize: Theme.fontSizeMedium

        onTextEdited: {
            if (root.searchText !== searchField.text) {
                root.searchText = searchField.text;
                root.scheduleRefresh();
            }
        }
        onCleared: {
            root.searchText = "";
            root.scheduleRefresh();
            searchField.forceActiveFocus();
        }
        Keys.onEscapePressed: event => {
            if (searchField.text.length > 0) {
                searchField.text = "";
                root.searchText = "";
                root.scheduleRefresh();
            } else {
                root.closeRequested();
            }
            event.accepted = true;
        }
        Keys.onReturnPressed: event => {
            root.refresh();
            event.accepted = true;
        }
    }

    // ── Pinned / Recents tabs ──────────────────────────────────────────────
    Item {
        id: tabsRow
        anchors.top: searchField.bottom
        anchors.topMargin: Theme.spacingS
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        height: 34

        Row {
            anchors.fill: parent
            spacing: Theme.spacingXS

            Rectangle {
                width: (tabsRow.width - Theme.spacingXS) / 2
                height: tabsRow.height
                radius: Theme.fullRadius(width, height)
                color: root.activeTab === "pinned" ? Theme.selectedContainer : "transparent"
                border.width: root.pinnedDropHover ? 2 : 0
                border.color: Theme.primary
                scale: root.pinnedDropHover ? 1.035 : 1

                Behavior on color {
                    enabled: !Theme.reduceMotion
                    ColorAnimation { duration: 150 }
                }
                Behavior on scale {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                StyledText {
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - Theme.spacingS * 2)
                    text: I18n.trFor("transferShelf", "Pinned") + (root.pinnedCount > 0 ? " (" + root.pinnedCount + ")" : "")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: root.activeTab === "pinned" ? Theme.fontWeightMedium : Font.Normal
                    color: root.activeTab === "pinned" ? Theme.accentOnSelectedContainer : Theme.surfaceText
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
                    onTapped: root.setTab("pinned")
                }

                DropArea {
                    id: pinnedDropArea
                    anchors.fill: parent
                    z: 10
                    enabled: root.popupOpen

                    onEntered: drag => {
                        drag.accept(Qt.CopyAction);
                        root.prefetchDragData(drag);
                        root.pinnedDropHover = true;
                    }
                    onExited: root.pinnedDropHover = false
                    onDropped: drop => {
                        root.pinnedDropHover = false;
                        drop.accept(Qt.CopyAction);
                        root.handleDrop(drop, true);
                    }
                }
            }

            Rectangle {
                width: (tabsRow.width - Theme.spacingXS) / 2
                height: tabsRow.height
                radius: Theme.fullRadius(width, height)
                color: root.activeTab === "recents" ? Theme.selectedContainer : "transparent"

                Behavior on color {
                    enabled: !Theme.reduceMotion
                    ColorAnimation { duration: 150 }
                }

                StyledText {
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - Theme.spacingS * 2)
                    text: I18n.trFor("transferShelf", "Recents") + (root.historyCount > 0 ? " (" + root.historyCount + ")" : "")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: root.activeTab === "recents" ? Theme.fontWeightMedium : Font.Normal
                    color: root.activeTab === "recents" ? Theme.accentOnSelectedContainer : Theme.surfaceText
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
                    onTapped: root.setTab("recents")
                }
            }
        }
    }

    // ── Entry list ─────────────────────────────────────────────────────────
    Item {
        id: listArea
        anchors.top: tabsRow.bottom
        anchors.topMargin: Theme.spacingS
        anchors.bottom: footer.top
        anchors.bottomMargin: Theme.spacingXS
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingS
        anchors.rightMargin: Theme.spacingS
        clip: true

        ListView {
            id: entryList
            anchors.fill: parent
            clip: true
            spacing: 2
            interactive: !root.dragInProgress
            model: root.currentEntries
            boundsBehavior: Flickable.StopAtBounds

            delegate: TransferShelfEntry {
                required property var modelData
                entry: modelData
                panel: root
            }
        }

        StyledText {
            anchors.centerIn: parent
            width: Math.max(0, parent.width - Theme.spacingXL * 2)
            visible: root.currentEntries.length === 0
            text: {
                if (!root.connected)
                    return I18n.trFor("transferShelf", "Clipboard service not connected");
                if (!root.clipboardCapable)
                    return I18n.trFor("transferShelf", "Clipboard backend unavailable");
                if (root.loading)
                    return I18n.trFor("transferShelf", "Loading…");
                if (root.searchText.trim().length > 0)
                    return I18n.trFor("transferShelf", "No matching entries");
                return root.activeTab === "pinned"
                    ? I18n.trFor("transferShelf", "No pinned items")
                    : I18n.trFor("transferShelf", "Clipboard history is empty");
            }
            horizontalAlignment: Text.AlignHCenter
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeMedium
            wrapMode: Text.WordWrap
        }
    }

    // ── Footer / status ────────────────────────────────────────────────────
    Item {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        height: 26

        StyledText {
            anchors.fill: parent
            text: root.statusText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: root.errorMessage.length > 0 ? Theme.error : Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    // Drop feedback overlay (decorative, does not consume input).
    Rectangle {
        id: dropOverlay
        anchors.fill: parent
        z: 50
        enabled: false
        visible: opacity > 0.01
        opacity: (root.dropHover || root.pinnedDropHover) ? 1 : 0
        radius: Theme.cornerRadiusL
        color: root.pinnedDropHover ? Theme.withAlpha(Theme.tertiary, 0.16) : Theme.withAlpha(Theme.primary, 0.14)
        border.width: (root.dropHover || root.pinnedDropHover) ? 2 : 0
        border.color: root.pinnedDropHover ? Theme.tertiary : Theme.primary

        Behavior on opacity {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.spacingM
            width: dropBadge.implicitWidth + Theme.spacingL
            height: 32
            radius: Theme.fullRadius(width, height)
            color: Theme.floatingWindowSurface
            border.width: 1
            border.color: root.pinnedDropHover ? Theme.tertiary : Theme.primary

            Row {
                id: dropBadge
                anchors.centerIn: parent
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.pinnedDropHover ? "push_pin" : "download"
                    size: 16
                    color: root.pinnedDropHover ? Theme.tertiary : Theme.primary
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.pinnedDropHover
                        ? I18n.trFor("transferShelf", "Release to pin")
                        : I18n.trFor("transferShelf", "Release to store")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    color: Theme.surfaceText
                }
            }
        }
    }

    // ── Drag ghost / native launcher ───────────────────────────────────────
    // Visible as soon as the long press reaches full; hides when the native
    // drag takes over after movement begins.
    Rectangle {
        id: dragGhost
        property string kind: root.dragGhostKind
        property string previewText: root.dragGhostPreview
        property string imageSource: root.dragGhostImage
        readonly property bool isImage: kind === "image"
        readonly property bool imageReady: !isImage || imageSource === ""
            || ghostImage.status === Image.Ready || ghostImage.status === Image.Error

        x: Math.max(4, Math.min(root.width - width - 4, root.dragGhostAnchorX - width / 2))
        y: Math.max(4, Math.min(root.height - height - 4, root.dragGhostAnchorY - height - 14))
        z: 200
        enabled: false
        visible: root.dragGhostVisible
        opacity: visible ? 1 : 0
        width: isImage ? 112 : Math.min(240, ghostRow.implicitWidth + Theme.spacingM * 2)
        height: isImage ? 84 : 40
        radius: Theme.cornerRadiusL
        color: Theme.chipSurface
        border.width: isImage ? 2 : Theme.outlineWidth
        border.color: Theme.primary
        clip: true

        Behavior on opacity {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 90 }
        }

        Image {
            id: ghostImage
            anchors.fill: parent
            anchors.margins: dragGhost.isImage ? 4 : Theme.spacingXS
            visible: dragGhost.isImage && dragGhost.imageSource !== "" && status === Image.Ready
            source: dragGhost.imageSource
            sourceSize.width: Math.max(1, Math.round(dragGhost.width * 2))
            sourceSize.height: Math.max(1, Math.round(dragGhost.height * 2))
            cache: false
            fillMode: Image.PreserveAspectFit
            asynchronous: false
            smooth: true

            onStatusChanged: {
                if ((status === Image.Ready || status === Image.Error) && root.pendingDragLaunch)
                    root.flushPendingDrag();
            }
        }

        DIcon {
            anchors.centerIn: parent
            visible: dragGhost.isImage && !ghostImage.visible
            name: "image"
            size: 30
            color: Theme.primary
        }

        Row {
            id: ghostRow
            anchors.centerIn: parent
            spacing: Theme.spacingS
            visible: !dragGhost.isImage

            DIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: dragGhost.kind === "files" ? "insert_drive_file" : "notes"
                size: 18
                color: Theme.primary
            }

            StyledText {
                id: ghostText
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(180, implicitWidth)
                text: dragGhost.previewText
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    TransferShelfDragPrep {
        id: dragPrep
        clipboardAvailable: root.clipboardAvailable
        maxEntryBytes: root.maxEntryBytes
        rawImageMaxBytes: root.rawImageMaxBytes
    }

    DDragLauncher {
        id: dragLauncher
        width: 1
        height: 1
        visible: true
        opacity: 0
        supportedActions: Qt.CopyAction

        onDragStarted: {
            root.nativeDragActive = true;
            root.dragGhostVisible = false;
        }
    }
}
