pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "transfer-logic.js" as Logic

// One full-output transparent overlay per screen. Only the sidebar card (or
// its collapsed edge handle) is in the input mask and blur region, so the rest
// of the output stays click-through.
PanelWindow {
    id: shelf

    required property var modelData
    required property var daemon
    property string pluginId: "transferShelf"
    property var pluginService: null

    readonly property string screenName: screen && screen.name ? String(screen.name) : "default"
    // The layer surface can briefly report a tiny size before anchors settle.
    // Use the compositor's screen geometry for placement/persistence so the
    // first open does not get stuck at the 16 px clamp with a bogus size.
    readonly property real screenW: (screen && screen.width > 0) ? screen.width : width
    readonly property real screenH: (screen && screen.height > 0) ? screen.height : height
    readonly property bool panelOpen: shelf.daemon ? (shelf.daemon.shelfOpen === true && String(shelf.daemon.activeScreen || "") === shelf.screenName) : false
    readonly property bool collapsed: shelf.daemon ? shelf.daemon.shelfCollapsed === true : false

    // ── Settings (loaded from PluginService data) ───────────────────────────
    property int settingWidth: Logic.DEFAULT_WIDTH
    property int settingHeight: Logic.DEFAULT_HEIGHT
    property int settingMargin: Logic.DEFAULT_MARGIN
    property bool copyOnly: false
    property int longPressMs: Logic.DEFAULT_LONG_PRESS_MS
    property int dragImageMaxMiB: 16
    readonly property int maxEntryBytes: Logic.MAX_ENTRY_BYTES
    readonly property int rawImageMaxBytes: Math.max(1, shelf.dragImageMaxMiB) * 1024 * 1024

    // ── Geometry ────────────────────────────────────────────────────────────
    readonly property var fitted: Logic.fitSize(shelf.settingWidth, shelf.settingHeight, shelf.screenW, shelf.screenH, shelf.settingMargin)
    readonly property real cardW: shelf.fitted.w
    readonly property real cardH: shelf.fitted.h
    readonly property real rowWidth: Math.max(0, shelf.cardW - Theme.spacingS * 2)
    property real posX: 0
    property real posY: 0
    property bool posReady: false
    property bool dragging: false
    property real dragStartX: 0
    property real dragStartY: 0
    property point dragPressScene: Qt.point(0, 0)

    readonly property real handleWidth: 30
    readonly property real handleHeight: 112
    property bool cardOnLeftHalf: true
    // Niri edge-gesture hot zones claim touches at the screen edge before
    // layer-shell apps. Read the optional TouchGestureService API: older Dux
    // versions lack edgeZoneWidth, and disabled/unbound edges have no hot zone.
    readonly property bool touchGestureServiceAvailable: typeof TouchGestureService !== "undefined"
    readonly property bool touchGesturesEnabled: shelf.touchGestureServiceAvailable && typeof TouchGestureService.enabled === "boolean" && TouchGestureService.enabled === true
    readonly property string touchEdgeLeft: shelf.touchGestureServiceAvailable && typeof TouchGestureService.edgeLeft === "string" ? TouchGestureService.edgeLeft.trim() : ""
    readonly property string touchEdgeRight: shelf.touchGestureServiceAvailable && typeof TouchGestureService.edgeRight === "string" ? TouchGestureService.edgeRight.trim() : ""
    readonly property real touchEdgeZoneWidth: {
        if (!shelf.touchGestureServiceAvailable || typeof TouchGestureService.edgeZoneWidth !== "number")
            return 0;
        const width = Number(TouchGestureService.edgeZoneWidth);
        return Number.isFinite(width) && width > 0 ? width : 0;
    }
    readonly property real handleX: Logic.edgeHandleX(
        shelf.screenW,
        shelf.handleWidth,
        shelf.cardOnLeftHalf,
        shelf.touchGesturesEnabled,
        shelf.cardOnLeftHalf ? shelf.touchEdgeLeft : shelf.touchEdgeRight,
        shelf.touchEdgeZoneWidth
    )
    readonly property real handleY: {
        const margin = Math.max(0, shelf.settingMargin);
        const center = shelf.posY + shelf.cardH / 2 - shelf.handleHeight / 2;
        const maxY = Math.max(margin, shelf.screenH - shelf.handleHeight - margin);
        return Math.round(Math.max(margin, Math.min(maxY, center)));
    }

    // ── Clipboard state ─────────────────────────────────────────────────────
    readonly property bool connected: DMSService.isConnected === true
    readonly property bool clipboardCapable: {
        const caps = DMSService.capabilities || [];
        return caps.length === 0 || caps.indexOf("clipboard") !== -1;
    }
    readonly property bool clipboardAvailable: shelf.connected && shelf.clipboardCapable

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
    property bool searchOpen: false
    property bool searchActive: false
    property string activeTab: "recents"
    property bool dropHover: false
    property bool pinnedDropHover: false
    property bool busyImport: false
    property bool dragInProgress: false

    property int activeImageLoads: 0
    property var imageQueue: []
    property var imagePending: ({})
    property var imageThumbCache: ({})
    readonly property int maxConcurrentImageLoads: 2

    property int _fetchSeq: 0
    property string dragGhostPreview: ""
    property string dragGhostImage: ""
    property bool dragGhostIsImage: false

    readonly property var currentEntries: shelf.activeTab === "pinned" ? shelf.pinnedEntries : shelf.recents
    readonly property string statusText: {
        if (!shelf.connected)
            return I18n.trFor("transferShelf", "Clipboard service is not connected");
        if (!shelf.clipboardCapable)
            return I18n.trFor("transferShelf", "DMS clipboard backend is unavailable");
        if (shelf.busyImport)
            return I18n.trFor("transferShelf", "Importing dropped content…");
        if (shelf.errorMessage.length > 0)
            return shelf.errorMessage;
        if (shelf.loading && shelf.currentEntries.length === 0)
            return I18n.trFor("transferShelf", "Loading…");
        if (shelf.noticeText.length > 0)
            return shelf.noticeText;
        if (shelf.currentEntries.length === 0) {
            if (shelf.searchText.trim().length > 0)
                return I18n.trFor("transferShelf", "No matching entries");
            return shelf.activeTab === "pinned" ? I18n.trFor("transferShelf", "No pinned items") : I18n.trFor("transferShelf", "Clipboard history is empty");
        }
        if (shelf.copyOnly || !shelf.pasteSupported)
            return I18n.trFor("transferShelf", "Click to copy · Long-press to drag · Drop here to store");
        return I18n.trFor("transferShelf", "Click to copy + paste · Long-press to drag · Drop here to store");
    }

    function reloadSettings() {
        if (!shelf.pluginService)
            return;
        const load = function (key, fallback) {
            const value = shelf.pluginService.loadPluginData(shelf.pluginId, key, fallback);
            return value === undefined || value === null ? fallback : value;
        };
        shelf.settingWidth = Math.max(240, Math.min(900, Number(load("width", Logic.DEFAULT_WIDTH)) || Logic.DEFAULT_WIDTH));
        shelf.settingHeight = Math.max(300, Math.min(1400, Number(load("height", Logic.DEFAULT_HEIGHT)) || Logic.DEFAULT_HEIGHT));
        shelf.settingMargin = Math.max(0, Math.min(96, Number(load("margin", Logic.DEFAULT_MARGIN)) || 0));
        const lp = Number(load("longPressMs", Logic.DEFAULT_LONG_PRESS_MS));
        shelf.longPressMs = Math.max(150, Math.min(1200, Number.isFinite(lp) ? lp : Logic.DEFAULT_LONG_PRESS_MS));
        shelf.copyOnly = load("copyOnly", false) === true;
        const dragMiB = Number(load("dragImageMaxMiB", 16));
        shelf.dragImageMaxMiB = Math.max(1, Math.min(50, Number.isFinite(dragMiB) ? dragMiB : 16));
    }

    // ── Position persistence ────────────────────────────────────────────────
    function hasUsableScreen() {
        return shelf.screenW >= 100 && shelf.screenH >= 100;
    }

    function syncCardSide() {
        shelf.cardOnLeftHalf = (shelf.posX + shelf.cardW / 2) < (shelf.screenW / 2);
    }

    function loadPosition() {
        if (!shelf.hasUsableScreen())
            return;
        let saved = null;
        try {
            if (shelf.pluginService)
                saved = shelf.pluginService.loadPluginData(shelf.pluginId, Logic.positionKey(shelf.screenName), null);
        } catch (error) {
            saved = null;
        }
        let p;
        if (saved && typeof saved === "object" && saved.nx !== undefined && saved.ny !== undefined)
            p = Logic.denormalizePosition(saved, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        else
            p = Logic.defaultPosition(shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        shelf.posX = p.x;
        shelf.posY = p.y;
        shelf.posReady = true;
        shelf.syncCardSide();
    }

    function clampCurrentPosition() {
        if (!shelf.hasUsableScreen())
            return;
        const p = Logic.clampPosition(shelf.posX, shelf.posY, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        shelf.posX = p.x;
        shelf.posY = p.y;
        shelf.syncCardSide();
    }

    function updatePositionForGeometry() {
        if (!shelf.hasUsableScreen())
            return;
        if (!shelf.posReady)
            shelf.loadPosition();
        else if (!shelf.dragging)
            shelf.clampCurrentPosition();
    }

    function persistPosition() {
        if (!shelf.pluginService)
            return;
        const normalized = Logic.normalizePosition(shelf.posX, shelf.posY, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        shelf.pluginService.savePluginData(shelf.pluginId, Logic.positionKey(shelf.screenName), normalized);
    }

    // ── Feedback / timers ───────────────────────────────────────────────────
    Timer {
        id: refreshTimer
        interval: 120
        repeat: false
        onTriggered: shelf.fetchEntries()
    }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: shelf.noticeText = ""
    }

    Timer {
        id: errorTimer
        interval: 4500
        repeat: false
        onTriggered: shelf.errorMessage = ""
    }

    Timer {
        id: pasteTimer
        interval: 250
        repeat: false
        onTriggered: ClipboardService.sendPasteKeystroke()
    }

    function showError(message) {
        shelf.errorMessage = String(message || I18n.trFor("transferShelf", "Something went wrong"));
        shelf.noticeText = "";
        errorTimer.restart();
        ToastService.showError(shelf.errorMessage);
    }

    function showNotice(message) {
        shelf.errorMessage = "";
        shelf.noticeText = String(message || "");
        noticeTimer.restart();
    }

    // ── Clipboard backend ───────────────────────────────────────────────────
    function scheduleRefresh() {
        refreshTimer.restart();
    }

    function refresh() {
        refreshTimer.stop();
        shelf.fetchEntries();
    }

    function refreshPasteSupport() {
        if (!shelf.connected)
            return;
        DMSService.sendRequest("clipboard.pasteSupported", null, function (response) {
            shelf.pasteSupported = !response.error && response.result && response.result.supported === true;
        });
    }

    function refreshClipboardState() {
        if (!shelf.connected)
            return;
        DMSService.sendRequest("clipboard.getState", null, function (response) {
            if (response.error || !response.result)
                return;
            const parsed = Logic.entriesFromClipboardState(response.result);
            shelf.pinnedCount = parsed.pinnedCount;
            shelf.historyCount = parsed.historyCount;
        });
    }

    function fetchEntries() {
        if (!shelf.clipboardAvailable)
            return;
        shelf.loading = true;
        const seq = ++shelf._fetchSeq;
        const query = shelf.searchText.trim();
        DMSService.sendRequest("clipboard.search", {
            "query": query,
            "type": "",
            "pinned": false,
            "offset": 0,
            "limit": 100
        }, function (response) {
            if (seq !== shelf._fetchSeq)
                return;
            shelf.loading = false;
            if (response.error) {
                shelf.showError("Failed to load clipboard: " + response.error);
                return;
            }
            const result = response.result || {};
            shelf.recents = Logic.normalizeEntries(result.entries || []);
            shelf.recentsTotal = Number(result.total) || shelf.recents.length;
        });
        DMSService.sendRequest("clipboard.search", {
            "query": query,
            "type": "",
            "pinned": true,
            "offset": 0,
            "limit": 200
        }, function (response) {
            if (seq !== shelf._fetchSeq || response.error)
                return;
            const result = response.result || {};
            shelf.pinnedEntries = Logic.normalizeEntries(result.entries || []);
        });
    }

    function releaseSearchFocus() {
        const hadQuery = shelf.searchText.length > 0 || (searchField && searchField.text.length > 0);
        shelf.searchOpen = false;
        shelf.searchActive = false;
        if (searchField) {
            searchField.setFocus(false);
            if (searchField.text.length > 0)
                searchField.text = "";
        }
        if (shelf.searchText.length > 0)
            shelf.searchText = "";
        if (hadQuery && shelf.panelOpen)
            shelf.scheduleRefresh();
    }

    function openSearch() {
        shelf.searchOpen = true;
        shelf.searchActive = true;
        Qt.callLater(function () {
            if (shelf.panelOpen && shelf.searchOpen)
                searchField.forceActiveFocus();
        });
    }

    function closeSearch() {
        shelf.releaseSearchFocus();
        shelf.searchText = "";
        searchField.text = "";
        shelf.scheduleRefresh();
    }

    function toggleSearch() {
        if (shelf.searchActive || shelf.searchOpen)
            shelf.closeSearch();
        else
            shelf.openSearch();
    }

    function setTab(tab) {
        if (shelf.activeTab === tab)
            return;
        shelf.activeTab = tab;
        shelf.refresh();
    }

    function entryMetaText(entry) {
        if (!entry)
            return "";
        const parts = [];
        if (entry.size > 0)
            parts.push(Logic.formatSize(entry.size));
        const mime = String(entry.mimeType || "").split(";")[0];
        if (mime.length > 0)
            parts.push(mime);
        if (entry.pinned)
            parts.push(I18n.trFor("transferShelf", "pinned"));
        return parts.join(" · ");
    }

    function activateEntry(entry) {
        if (!entry)
            return;
        shelf.releaseSearchFocus();
        DMSService.sendRequest("clipboard.copyEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                shelf.showError("Copy failed: " + response.error);
                return;
            }
            shelf.scheduleRefresh();
            if (shelf.copyOnly || !shelf.pasteSupported) {
                shelf.showNotice(I18n.trFor("transferShelf", "Copied"));
                ToastService.showInfo(I18n.trFor("transferShelf", "Copied to clipboard"));
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Copied — pasting"));
            pasteTimer.restart();
        });
    }

    function copyEntry(entry) {
        if (!entry)
            return;
        shelf.releaseSearchFocus();
        DMSService.sendRequest("clipboard.copyEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                shelf.showError("Copy failed: " + response.error);
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Copied"));
            ToastService.showInfo(I18n.trFor("transferShelf", "Copied to clipboard"));
            shelf.scheduleRefresh();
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
                    shelf.showError("Maximum pinned entries reached (" + limit + ")");
                else
                    shelf.showError("Pin failed: " + response.error);
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Pinned"));
            shelf.scheduleRefresh();
        });
    }

    function unpinEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.unpinEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                shelf.showError("Unpin failed: " + response.error);
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Unpinned"));
            shelf.scheduleRefresh();
        });
    }

    function deleteEntry(entry) {
        if (!entry)
            return;
        DMSService.sendRequest("clipboard.deleteEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error) {
                shelf.showError("Delete failed: " + response.error);
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Deleted"));
            shelf.scheduleRefresh();
        });
    }

    function pinNewestEntry() {
        DMSService.sendRequest("clipboard.search", {
            "pinned": false,
            "limit": 1
        }, function (response) {
            if (response.error)
                return;
            const entries = (response.result && response.result.entries) || [];
            if (entries.length === 0)
                return;
            const id = Number(entries[0].id);
            if (!Number.isFinite(id) || id <= 0)
                return;
            DMSService.sendRequest("clipboard.pinEntry", {
                "id": id
            }, function (pinResponse) {
                if (pinResponse.error) {
                    const limit = Logic.parsePinnedLimitError(pinResponse.error);
                    shelf.showError(limit > 0 ? "Maximum pinned entries reached (" + limit + ")" : "Pin failed: " + pinResponse.error);
                } else {
                    shelf.showNotice(I18n.trFor("transferShelf", "Stored and pinned"));
                }
                shelf.scheduleRefresh();
            });
        });
    }

    // ── Thumbnails (exported temp file URLs, never base64 JSON in bulk) ────
    function requestThumbnail(entry, callback) {
        if (!entry || entry.kind !== "image" || entry.id <= 0) {
            callback("");
            return;
        }
        const id = entry.id;
        if (shelf.imageThumbCache[id]) {
            callback(shelf.imageThumbCache[id]);
            return;
        }
        let pending = shelf.imagePending[id];
        if (pending) {
            pending = pending.concat([callback]);
            const nextPending = Object.assign({}, shelf.imagePending);
            nextPending[id] = pending;
            shelf.imagePending = nextPending;
            return;
        }
        const nextPending = Object.assign({}, shelf.imagePending);
        nextPending[id] = [callback];
        shelf.imagePending = nextPending;
        shelf.imageQueue = shelf.imageQueue.concat([{
            "id": id,
            "entry": entry
        }]);
        shelf.drainImageQueue();
    }

    function drainImageQueue() {
        while (shelf.activeImageLoads < shelf.maxConcurrentImageLoads && shelf.imageQueue.length > 0) {
            const job = shelf.imageQueue[0];
            shelf.imageQueue = shelf.imageQueue.slice(1);
            shelf.activeImageLoads++;
            DMSService.sendRequest("clipboard.exportEntryFile", {
                "id": job.id
            }, function (response) {
                shelf.activeImageLoads = Math.max(0, shelf.activeImageLoads - 1);
                let url = "";
                if (response && !response.error && response.result)
                    url = response.result.fileUrl || "";
                if (url) {
                    const nextCache = Object.assign({}, shelf.imageThumbCache);
                    nextCache[job.id] = url;
                    shelf.imageThumbCache = nextCache;
                }
                const pending = shelf.imagePending[job.id] || [];
                const nextPending = Object.assign({}, shelf.imagePending);
                delete nextPending[job.id];
                shelf.imagePending = nextPending;
                for (let i = 0; i < pending.length; i++) {
                    try {
                        pending[i](url);
                    } catch (error) {}
                }
                shelf.drainImageQueue();
            });
        }
    }

    // ── Drag-out ────────────────────────────────────────────────────────────
    function cancelDrag() {
        shelf.dragInProgress = false;
        if (dragLauncher)
            dragLauncher.cancel();
        shelf.dragGhostPreview = "";
        shelf.dragGhostImage = "";
        shelf.dragGhostIsImage = false;
    }

    function launchDrag(entry, mimeData, isImage, imageUrl) {
        shelf.dragGhostIsImage = isImage === true;
        shelf.dragGhostImage = isImage ? (imageUrl || "") : "";
        shelf.dragGhostPreview = entry.preview || entry.mimeType || "Clipboard entry";
        Qt.callLater(function () {
            if (!shelf.dragInProgress)
                return;
            dragLauncher.launch(null, dragGhost, mimeData, Qt.point(dragGhost.width / 2, dragGhost.height / 2), function (action) {
                shelf.dragInProgress = false;
                shelf.dragGhostPreview = "";
                shelf.dragGhostImage = "";
                shelf.dragGhostIsImage = false;
                shelf.scheduleRefresh();
                return false;
            });
        });
    }

    function beginEntryDrag(entry) {
        if (!entry || shelf.dragInProgress)
            return;
        if (!shelf.clipboardAvailable) {
            shelf.showError("Clipboard backend is unavailable");
            return;
        }
        shelf.releaseSearchFocus();
        const plan = Logic.planDrag(entry, {
            "maxEntryBytes": shelf.maxEntryBytes,
            "rawImageMaxBytes": shelf.rawImageMaxBytes
        });
        if (!plan.ok) {
            shelf.showError(plan.error || "Cannot drag this entry");
            return;
        }
        shelf.dragInProgress = true;
        shelf.dragGhostPreview = entry.preview || entry.mimeType || "Clipboard entry";
        shelf.dragGhostImage = "";
        shelf.dragGhostIsImage = false;

        if (plan.kind === "files") {
            DMSService.sendRequest("clipboard.exportEntryFile", {
                "id": entry.id
            }, function (response) {
                if (response.error || !response.result) {
                    shelf.cancelDrag();
                    shelf.showError("Drag failed: " + (response.error || "could not export file"));
                    return;
                }
                const built = Logic.buildFileMimeData(entry, response.result);
                if (!built.mimeData) {
                    shelf.cancelDrag();
                    shelf.showError(built.error || "Drag failed");
                    return;
                }
                shelf.launchDrag(entry, built.mimeData, false, "");
            });
            return;
        }

        if (plan.kind === "image") {
            DMSService.sendRequest("clipboard.exportEntryFile", {
                "id": entry.id
            }, function (response) {
                if (response.error || !response.result) {
                    shelf.cancelDrag();
                    shelf.showError("Drag failed: " + (response.error || "could not export image"));
                    return;
                }
                const exportInfo = response.result;
                const launchWithFull = function (fullEntry) {
                    const built = Logic.buildImageMimeData(entry, exportInfo, fullEntry, {
                        "maxEntryBytes": shelf.maxEntryBytes,
                        "rawImageMaxBytes": shelf.rawImageMaxBytes
                    });
                    if (!built.mimeData) {
                        shelf.cancelDrag();
                        shelf.showError(built.error || "Drag failed");
                        return;
                    }
                    if (built.skippedRawReason)
                        shelf.showNotice(built.skippedRawReason);
                    shelf.launchDrag(entry, built.mimeData, true, exportInfo.fileUrl || "");
                };
                if (!plan.needFullEntry) {
                    launchWithFull(null);
                    return;
                }
                DMSService.sendRequest("clipboard.getEntry", {
                    "id": entry.id
                }, function (fullResponse) {
                    if (fullResponse.error || !fullResponse.result) {
                        launchWithFull(null);
                        return;
                    }
                    launchWithFull(fullResponse.result);
                });
            });
            return;
        }

        // Text / HTML: fetch the full entry only on demand.
        DMSService.sendRequest("clipboard.getEntry", {
            "id": entry.id
        }, function (response) {
            if (response.error || !response.result) {
                shelf.cancelDrag();
                shelf.showError("Drag failed: " + (response.error || "entry unavailable"));
                return;
            }
            const built = Logic.buildTextMimeData(entry, response.result);
            if (!built.mimeData) {
                shelf.cancelDrag();
                shelf.showError(built.error || "Drag failed");
                return;
            }
            shelf.launchDrag(entry, built.mimeData, false, "");
        });
    }

    // ── Drop-in ─────────────────────────────────────────────────────────────
    function handleDrop(drop, pinned) {
        if (!drop)
            return;
        if (!shelf.clipboardAvailable) {
            shelf.showError("Clipboard backend is unavailable");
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
        for (let i = 0; i < keys.length; i++) {
            if (/^image\//i.test(String(keys[i]))) {
                imageMime = String(keys[i]);
                break;
            }
        }
        let imageBuffer = null;
        if (imageMime.length > 0) {
            try {
                imageBuffer = drop.getDataAsArrayBuffer(imageMime);
            } catch (error) {
                imageBuffer = null;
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
            "maxEntryBytes": shelf.maxEntryBytes
        });
        if (!plan.ok) {
            if (plan.error)
                shelf.showError(plan.error);
            return;
        }

        if (plan.kind === "image") {
            if (imageDropProc.running) {
                shelf.showError("Another image drop is still being saved");
                return;
            }
            if (!imageBuffer) {
                shelf.showError("Dropped image has no data");
                return;
            }
            shelf.busyImport = true;
            imageDropProc.pendingPinned = plan.pinned === true;
            // Quickshell Process.write() takes a QString, so writing a Uint8Array
            // would serialize it as comma-separated decimal text. Send base64 via
            // stdin and decode on the other side to keep raw image bytes intact.
            imageDropProc.command = ["/bin/sh", "-c", "/usr/bin/base64 -d | /usr/bin/dms cl copy -t \"$1\"", "sh", plan.mimeType];
            imageDropProc.running = true;
            imageDropProc.write(Logic.bytesToBase64(Logic.toUint8Array(imageBuffer)));
            imageDropProc.stdinEnabled = false;
            return;
        }

        if (plan.kind === "files" && plan.paths && plan.paths.length > 0) {
            shelf.busyImport = true;
            DMSService.sendRequest("clipboard.copyFile", {
                "filePaths": plan.paths,
                "cut": false
            }, function (response) {
                shelf.busyImport = false;
                if (response.error) {
                    shelf.showError("Failed to copy dropped files: " + response.error);
                    return;
                }
                shelf.showNotice(I18n.trFor("transferShelf", "Dropped files copied"));
                if (plan.pinned)
                    shelf.pinNewestEntry();
                shelf.scheduleRefresh();
            });
            return;
        }

        // Text, HTML, or a uri-list whose local files are unavailable: store via
        // the built-in DMS clipboard. Pinned drops use clipboard.import.
        shelf.busyImport = true;
        if (plan.pinned) {
            const entry = {
                "data": Logic.dropPlanBase64(plan),
                "mimeType": plan.mimeType,
                "timestamp": new Date().toISOString(),
                "pinned": true
            };
            DMSService.sendRequest("clipboard.import", {
                "entries": [entry]
            }, function (response) {
                shelf.busyImport = false;
                if (response.error) {
                    shelf.showError("Failed to store dropped content: " + response.error);
                    return;
                }
                shelf.showNotice(I18n.trFor("transferShelf", "Dropped content stored and pinned"));
                shelf.scheduleRefresh();
            });
        } else {
            DMSService.sendRequest("clipboard.store", {
                "data": plan.text,
                "mimeType": plan.mimeType
            }, function (response) {
                shelf.busyImport = false;
                if (response.error) {
                    shelf.showError("Failed to store dropped content: " + response.error);
                    return;
                }
                shelf.showNotice(I18n.trFor("transferShelf", "Dropped content stored"));
                shelf.scheduleRefresh();
            });
        }
    }

    Process {
        id: imageDropProc
        property bool pendingPinned: false
        stdinEnabled: true

        onExited: exitCode => {
            stdinEnabled = true;
            shelf.busyImport = false;
            if (exitCode !== 0) {
                shelf.showError("Failed to store dropped image");
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Dropped image stored"));
            if (pendingPinned)
                shelf.pinNewestEntry();
            shelf.scheduleRefresh();
        }
    }

    // ── Lifecycle / connections ─────────────────────────────────────────────
    function syncShelfOpen() {
        if (shelf.panelOpen) {
            shelf.updatePositionForGeometry();
            shelf.errorMessage = "";
            shelf.noticeText = "";
            shelf.refresh();
            shelf.refreshPasteSupport();
            shelf.refreshClipboardState();
        } else {
            shelf.releaseSearchFocus();
            shelf.cancelDrag();
            shelf.dropHover = false;
            shelf.pinnedDropHover = false;
            shelf.busyImport = false;
        }
    }

    onPanelOpenChanged: shelf.syncShelfOpen()
    onScreenWChanged: shelf.updatePositionForGeometry()
    onScreenHChanged: shelf.updatePositionForGeometry()
    onWidthChanged: shelf.updatePositionForGeometry()
    onHeightChanged: shelf.updatePositionForGeometry()
    onFittedChanged: shelf.updatePositionForGeometry()

    Component.onCompleted: {
        DMSService.addSubscription("clipboard");
        shelf.reloadSettings();
        shelf.updatePositionForGeometry();
        Qt.callLater(function () {
            shelf.updatePositionForGeometry();
            if (shelf.panelOpen) {
                shelf.refresh();
                shelf.refreshPasteSupport();
                shelf.refreshClipboardState();
            }
        });
    }

    Component.onDestruction: {
        shelf.releaseSearchFocus();
        shelf.cancelDrag();
    }

    Connections {
        target: shelf.pluginService
        enabled: shelf.pluginService !== null
        ignoreUnknownSignals: true

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === shelf.pluginId)
                shelf.reloadSettings();
        }
    }

    Connections {
        target: DMSService

        function onIsConnectedChanged() {
            if (shelf.panelOpen && shelf.connected) {
                DMSService.addSubscription("clipboard");
                shelf.refresh();
                shelf.refreshPasteSupport();
                shelf.refreshClipboardState();
            }
        }

        function onCapabilitiesReceived() {
            if (shelf.panelOpen)
                shelf.refresh();
        }

        function onClipboardStateUpdate(data) {
            const parsed = Logic.entriesFromClipboardState(data);
            shelf.pinnedCount = parsed.pinnedCount;
            shelf.historyCount = parsed.historyCount;
            if (shelf.panelOpen)
                shelf.scheduleRefresh();
        }
    }

    // ── Layer-shell surface ─────────────────────────────────────────────────
    screen: shelf.modelData
    visible: shelf.panelOpen
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dms-transferShelf-panel"
    // None in normal use so clicking the shelf does not steal the app's focus.
    // Search explicitly takes keyboard focus (Exclusive) while open: niri gives
    // exclusive layer surfaces focus on commit, whereas a mapped surface moving
    // None -> OnDemand does not receive focus until another pointer press.
    WlrLayershell.keyboardFocus: (shelf.panelOpen && (shelf.searchOpen || shelf.searchActive) && !shelf.collapsed) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property bool blurActive: shelf.panelOpen && !shelf.collapsed && BlurService.enabled && BlurService.available && Theme.floatingWindowSurface.a < 1

    readonly property bool searchInteractive: shelf.panelOpen && (shelf.searchOpen || shelf.searchActive) && !shelf.collapsed

    mask: shelf.searchInteractive ? null : inputMaskRegion
    Region {
        id: inputMaskRegion
        Region {
            x: shelf.panelOpen && !shelf.collapsed ? shelf.posX : 0
            y: shelf.panelOpen && !shelf.collapsed ? shelf.posY : 0
            width: shelf.panelOpen && !shelf.collapsed ? shelf.cardW : 0
            height: shelf.panelOpen && !shelf.collapsed ? shelf.cardH : 0
            radius: Theme.cornerRadiusL
        }
        Region {
            x: shelf.panelOpen && shelf.collapsed ? shelf.handleX : 0
            y: shelf.panelOpen && shelf.collapsed ? shelf.handleY : 0
            width: shelf.panelOpen && shelf.collapsed ? shelf.handleWidth : 0
            height: shelf.panelOpen && shelf.collapsed ? shelf.handleHeight : 0
            radius: Theme.cornerRadiusL
        }
    }

    Region {
        id: sidebarBlurRegion
        x: shelf.posX
        y: shelf.posY
        width: shelf.panelOpen && !shelf.collapsed ? shelf.cardW : 0
        height: shelf.panelOpen && !shelf.collapsed ? shelf.cardH : 0
        radius: Theme.cornerRadiusL
    }

    BackgroundEffect.blurRegion: shelf.blurActive ? sidebarBlurRegion : null

    // While searching, the layer is keyboard-exclusive and full-output so an
    // outside click can dismiss it without leaking to the app underneath.
    MouseArea {
        anchors.fill: parent
        z: -1
        enabled: shelf.searchInteractive
        acceptedButtons: Qt.LeftButton
        onClicked: shelf.closeSearch()
    }

    // Collapsed edge handle.
    Rectangle {
        id: collapsedHandle
        visible: shelf.panelOpen && shelf.collapsed
        x: shelf.handleX
        y: shelf.handleY
        width: shelf.handleWidth
        height: shelf.handleHeight
        radius: Theme.cornerRadiusL
        color: Theme.floatingWindowSurface
        border.width: 1
        border.color: Theme.outlineMedium

        DIcon {
            anchors.centerIn: parent
            name: shelf.cardOnLeftHalf ? "chevron_right" : "chevron_left"
            size: 20
            color: Theme.primary
        }

        TapHandler {
            acceptedButtons: Qt.LeftButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
            onTapped: {
                if (shelf.daemon)
                    shelf.daemon.setCollapsed(false);
            }
        }
    }

    // Expanded sidebar card.
    Rectangle {
        id: card
        visible: shelf.panelOpen && !shelf.collapsed
        x: shelf.posX
        y: shelf.posY
        width: shelf.cardW
        height: shelf.cardH
        radius: Theme.cornerRadiusL
        color: Theme.floatingWindowSurface
        border.width: 1
        border.color: Theme.outlineMedium
        clip: true

        // Whole-sidebar drop target (normal drop; pinned tab is its own zone).
        DropArea {
            id: sidebarDrop
            anchors.fill: parent
            z: 0

            onEntered: drag => {
                drag.accept(Qt.CopyAction);
                shelf.dropHover = true;
            }
            onExited: shelf.dropHover = false
            onDropped: drop => {
                shelf.dropHover = false;
                drop.accept(Qt.CopyAction);
                shelf.handleDrop(drop, shelf.activeTab === "pinned");
            }
        }

        // ── Header ──────────────────────────────────────────────────────────
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 46

            Item {
                id: dragArea
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: headerButtons.left

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingXS

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "drag_indicator"
                        size: 18
                        color: Theme.surfaceVariantText
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.trFor("transferShelf", "Transfer Shelf")
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }

                // Drag by header with mouse and touch. Scene coordinates keep
                // the delta stable while the card moves under the pointer.
                PointHandler {
                    id: headerDrag
                    acceptedButtons: Qt.LeftButton
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad

                    onActiveChanged: {
                        if (active) {
                            shelf.dragging = true;
                            shelf.dragStartX = shelf.posX;
                            shelf.dragStartY = shelf.posY;
                            shelf.dragPressScene = point.scenePosition;
                        } else if (shelf.dragging) {
                            shelf.dragging = false;
                            shelf.persistPosition();
                        }
                    }

                    onPointChanged: {
                        if (!active || !shelf.dragging)
                            return;
                        const dx = point.scenePosition.x - shelf.dragPressScene.x;
                        const dy = point.scenePosition.y - shelf.dragPressScene.y;
                        const p = Logic.clampPosition(shelf.dragStartX + dx, shelf.dragStartY + dy, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
                        shelf.posX = p.x;
                        shelf.posY = p.y;
                        shelf.syncCardSide();
                    }
                }
            }

            Row {
                id: headerButtons
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacingXS
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                TransferShelfIconButton {
                    iconName: "search"
                    active: shelf.searchOpen || shelf.searchActive
                    tooltipText: I18n.trFor("transferShelf", "Search")
                    onClicked: shelf.toggleSearch()
                }

                TransferShelfIconButton {
                    iconName: shelf.cardOnLeftHalf ? "chevron_left" : "chevron_right"
                    tooltipText: I18n.trFor("transferShelf", "Collapse to edge handle")
                    onClicked: {
                        shelf.cancelDrag();
                        shelf.releaseSearchFocus();
                        if (shelf.daemon)
                            shelf.daemon.setCollapsed(true);
                    }
                }
            }
        }

        // ── Search row ──────────────────────────────────────────────────────
        Item {
            id: searchRow
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            height: (shelf.searchOpen || shelf.searchActive) ? 40 : 0
            visible: height > 0
            clip: true

            DTextField {
                id: searchField
                anchors.fill: parent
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
                    if (shelf.searchText !== searchField.text) {
                        shelf.searchText = searchField.text;
                        shelf.scheduleRefresh();
                    }
                }
                onCleared: {
                    shelf.searchText = "";
                    shelf.scheduleRefresh();
                    searchField.forceActiveFocus();
                }
                onFocusStateChanged: hasFocus => {
                    if (hasFocus) {
                        shelf.searchActive = true;
                        return;
                    }
                    const wasActive = shelf.searchActive;
                    shelf.searchActive = false;
                    if (wasActive && shelf.searchOpen)
                        shelf.closeSearch();
                }
                Keys.onEscapePressed: event => {
                    shelf.closeSearch();
                    event.accepted = true;
                }
                Keys.onReturnPressed: event => {
                    shelf.refresh();
                    event.accepted = true;
                }
            }

        }

        // ── Pinned / Recents switch ─────────────────────────────────────────
        Item {
            id: tabsRow
            anchors.top: searchRow.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            anchors.topMargin: Theme.spacingS
            height: 36

            Row {
                anchors.fill: parent
                spacing: Theme.spacingXS

                Rectangle {
                    id: pinnedTab
                    width: (tabsRow.width - Theme.spacingXS) / 2
                    height: tabsRow.height
                    radius: Theme.fullRadius(width, height)
                    color: shelf.activeTab === "pinned" ? Theme.selectedContainer : shelf.pinnedDropHover ? Theme.primarySelected : "transparent"
                    border.width: shelf.pinnedDropHover ? 2 : 0
                    border.color: Theme.primary

                    StyledText {
                        anchors.centerIn: parent
                        text: I18n.trFor("transferShelf", "Pinned") + (shelf.pinnedCount > 0 ? " (" + shelf.pinnedCount + ")" : "")
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: shelf.activeTab === "pinned" ? Theme.fontWeightMedium : Font.Normal
                        color: shelf.activeTab === "pinned" ? Theme.accentOnSelectedContainer : Theme.surfaceText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        width: Math.max(0, parent.width - Theme.spacingS * 2)
                    }

                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
                        onTapped: shelf.setTab("pinned")
                    }

                    // Pinned drop zone: dropping here stores and pins.
                    DropArea {
                        id: pinnedDropArea
                        anchors.fill: parent
                        z: 10

                        onEntered: drag => {
                            drag.accept(Qt.CopyAction);
                            shelf.pinnedDropHover = true;
                        }
                        onExited: shelf.pinnedDropHover = false
                        onDropped: drop => {
                            shelf.pinnedDropHover = false;
                            drop.accept(Qt.CopyAction);
                            shelf.handleDrop(drop, true);
                        }
                    }
                }

                Rectangle {
                    id: recentsTab
                    width: (tabsRow.width - Theme.spacingXS) / 2
                    height: tabsRow.height
                    radius: Theme.fullRadius(width, height)
                    color: shelf.activeTab === "recents" ? Theme.selectedContainer : "transparent"

                    StyledText {
                        anchors.centerIn: parent
                        text: I18n.trFor("transferShelf", "Recents") + (shelf.historyCount > 0 ? " (" + shelf.historyCount + ")" : "")
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: shelf.activeTab === "recents" ? Theme.fontWeightMedium : Font.Normal
                        color: shelf.activeTab === "recents" ? Theme.accentOnSelectedContainer : Theme.surfaceText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        width: Math.max(0, parent.width - Theme.spacingS * 2)
                    }

                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
                        onTapped: shelf.setTab("recents")
                    }
                }
            }
        }

        // ── Entry list ──────────────────────────────────────────────────────
        Item {
            id: listArea
            anchors.top: tabsRow.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Theme.spacingS
            anchors.leftMargin: Theme.spacingS
            anchors.rightMargin: Theme.spacingS
            clip: true

            ListView {
                id: entryList
                anchors.fill: parent
                clip: true
                spacing: 2
                model: shelf.currentEntries
                boundsBehavior: Flickable.StopAtBounds

                delegate: TransferShelfEntry {
                    required property var modelData
                    entry: modelData
                    panel: shelf
                }
            }

            StyledText {
                anchors.centerIn: parent
                width: Math.max(0, parent.width - Theme.spacingXL * 2)
                visible: shelf.currentEntries.length === 0
                text: {
                    if (!shelf.connected)
                        return I18n.trFor("transferShelf", "Clipboard service not connected");
                    if (!shelf.clipboardCapable)
                        return I18n.trFor("transferShelf", "Clipboard backend unavailable");
                    if (shelf.loading)
                        return I18n.trFor("transferShelf", "Loading…");
                    if (shelf.searchText.trim().length > 0)
                        return I18n.trFor("transferShelf", "No matching entries");
                    return shelf.activeTab === "pinned" ? I18n.trFor("transferShelf", "No pinned items") : I18n.trFor("transferShelf", "Nothing here yet");
                }
                horizontalAlignment: Text.AlignHCenter
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeMedium
                wrapMode: Text.WordWrap
            }
        }

        // ── Footer / status ─────────────────────────────────────────────────
        Item {
            id: footer
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.spacingS
            height: 28

            StyledText {
                anchors.fill: parent
                text: shelf.statusText
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: shelf.errorMessage.length > 0 ? Theme.error : Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
        }

        // Visual drop highlight (does not take input).
        Rectangle {
            anchors.fill: parent
            radius: card.radius
            color: Theme.withAlpha(Theme.primary, 0.1)
            border.width: 2
            border.color: Theme.primary
            visible: shelf.dropHover
            z: 50
            enabled: false
        }
    }

    // ── Drag-out ghost and launcher ─────────────────────────────────────────
    Rectangle {
        id: dragGhost

        property string previewText: shelf.dragGhostPreview
        property bool isImage: shelf.dragGhostIsImage
        property string imageSource: shelf.dragGhostImage

        x: -9999
        y: -9999
        visible: true
        opacity: 1
        width: isImage ? 80 : Math.min(220, ghostText.implicitWidth + Theme.spacingM * 2)
        height: isImage ? 80 : 40
        radius: Theme.cornerRadiusL
        color: Theme.chipSurface
        border.width: Theme.outlineWidth
        border.color: Theme.primary
        clip: true

        Image {
            anchors.fill: parent
            anchors.margins: Theme.spacingXS
            visible: dragGhost.isImage && dragGhost.imageSource !== ""
            source: dragGhost.imageSource
            sourceSize.width: dragGhost.width
            sourceSize.height: dragGhost.height
            cache: false
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            smooth: true
        }

        StyledText {
            id: ghostText
            anchors.centerIn: parent
            width: Math.min(200, implicitWidth)
            visible: !dragGhost.isImage
            text: dragGhost.previewText
            color: Theme.surfaceText
            font.pixelSize: Theme.fontSizeSmall
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    DDragLauncher {
        id: dragLauncher
        width: 1
        height: 1
        visible: true
        opacity: 0
        supportedActions: Qt.CopyAction
    }
}
