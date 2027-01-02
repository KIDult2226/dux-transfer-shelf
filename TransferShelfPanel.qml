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
    readonly property bool isOverlayWindow: true
    readonly property bool panelOpen: shelf.daemon ? (shelf.daemon.shelfOpen === true && String(shelf.daemon.activeScreen || "") === shelf.screenName) : false
    readonly property bool collapsed: shelf.daemon ? shelf.daemon.shelfCollapsed === true : false

    // ── Settings (loaded from PluginService data) ───────────────────────────
    property int settingWidth: Logic.DEFAULT_WIDTH
    property int settingHeight: Logic.DEFAULT_HEIGHT
    property int settingMargin: Logic.DEFAULT_MARGIN
    property bool settingEdgeHandleEnabled: true
    property int settingEdgeHandleWidth: 30
    property int settingEdgeHandleHeight: 112
    property int settingEdgeHandleOffset: 0
    property string settingEdgeHandleSide: "auto"
    property int settingEdgeHandleVertical: 50
    property bool settingEdgeHandleFollowTheme: true
    property bool settingEdgeHandleColorCustom: false
    property color settingEdgeHandleColor: Theme.primary
    property real settingEdgeHandleOpacity: 0.85
    property bool settingEdgeHandleFullscreenTransparent: true
    property bool settingEdgeHandleFullscreenDoubleSwipe: true
    property bool copyOnly: false
    property int longPressMs: Logic.DEFAULT_LONG_PRESS_MS
    property int dragImageMaxMiB: 16
    property int imageMaxHeight: 180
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
    property real appliedMargin: -1
    property int appliedLayoutWidth: -1
    property int appliedLayoutHeight: -1
    property real appliedScreenW: -1
    property real appliedScreenH: -1
    property bool settingsReloading: false
    property string _settingsSignature: "__uninitialized__"
    readonly property var pluginSettingsSnapshot: SettingsData.pluginSettings
    onPluginSettingsSnapshotChanged: shelf.syncSettingsFromStore()
    property bool dragging: false
    property real dragStartX: 0
    property real dragStartY: 0
    property point dragPressScene: Qt.point(0, 0)

    property bool handleDragging: false
    property bool handleDropHover: false
    property bool fullscreenSwipeArmed: false
    property double fullscreenSwipeArmedAt: -1
    property real handleSlide: 0
    property real handleSwipeProgress: 0
    property real handleDragStartSceneX: 0
    property real handleDragInward: 0
    property real panelReveal: 0
    property real handleReveal: 0
    property bool hideDragging: false
    property bool hideCommitting: false
    property bool hideCommitted: false
    property bool hideInstant: false
    property real hidePeak: 0
    property real hideOffset: 0
    property real hideProgress: 0
    readonly property bool previewMode: shelf.daemon ? shelf.daemon.previewActive === true : false
    readonly property bool panelExpanded: (shelf.panelOpen && !shelf.collapsed) || shelf.previewMode
    readonly property bool externalDragActive: shelf.daemon ? (shelf.daemon.externalDragActive === true && (String(shelf.daemon.activeScreen || "") === "" || String(shelf.daemon.activeScreen || "") === shelf.screenName)) : false
    readonly property bool externalDragPeekActive: shelf.externalDragActive && !shelf.panelExpanded && !shelf.previewMode
    property bool peekExpandedByDrag: false
    property real peekReveal: 0
    readonly property real peekWidth: Math.round(Math.max(88, Math.min(156, shelf.cardW * 0.42)))
    readonly property real peekX: shelf.cardOnLeftHalf ? -shelf.cardW + shelf.peekWidth : shelf.screenW - shelf.peekWidth
    readonly property real handleActive: shelf.settingEdgeHandleEnabled && (!(shelf.panelOpen && !shelf.collapsed) || shelf.previewMode) && !shelf.externalDragActive
    readonly property real handleWidth: Math.max(12, Math.min(64, shelf.settingEdgeHandleWidth))
    readonly property real handleHeight: Math.max(48, Math.min(320, shelf.settingEdgeHandleHeight))
    readonly property real handleOpacityValue: Math.max(0.15, Math.min(1, shelf.settingEdgeHandleOpacity))
    // Fullscreen window on this output: niri-managed fullscreen toplevel or any
    // compositor's active fullscreen toplevel. Bindings track live changes.
    readonly property bool fullscreenWindowPresent: {
        if (typeof CompositorService === "undefined" || !CompositorService)
            return false;
        if (typeof CompositorService.overviewActiveOnScreen === "function"
                && CompositorService.overviewActiveOnScreen(shelf.screenName) === true)
            return false;
        const targetScreen = shelf.screen || shelf.modelData;
        if (typeof CompositorService.fullscreenToplevelOnScreen === "function"
                && CompositorService.fullscreenToplevelOnScreen(targetScreen) === true)
            return true;
        if (typeof CompositorService.visibleNiriFullscreenToplevelOnScreen === "function"
                && CompositorService.visibleNiriFullscreenToplevelOnScreen(targetScreen) === true)
            return true;
        return false;
    }
    readonly property bool fullscreenActive: shelf.fullscreenWindowPresent && !shelf.previewMode
    readonly property bool fullscreenDoubleSwipeRequired: shelf.fullscreenActive && shelf.settingEdgeHandleFullscreenDoubleSwipe
    readonly property string handleFullscreenRevealMode: shelf.handleDropHover ? "full" : (shelf.fullscreenSwipeArmed ? "hint" : "none")
    readonly property real handleTargetOpacity: Logic.edgeHandleEffectiveOpacity(
        shelf.handleOpacityValue, shelf.settingEdgeHandleFullscreenTransparent, shelf.fullscreenActive, shelf.handleFullscreenRevealMode)
    property real handleRenderedOpacity: shelf.handleTargetOpacity
    readonly property real handleVisibilityRatio: Math.max(0, Math.min(1, shelf.handleRenderedOpacity / Math.max(0.15, shelf.handleOpacityValue)))
    readonly property color handleColor: (shelf.settingEdgeHandleFollowTheme || !shelf.settingEdgeHandleColorCustom)
        ? Theme.primary
        : shelf.settingEdgeHandleColor
    property color handleDisplayColor: shelf.handleColor
    readonly property color handleForeground: shelf.handleColor.hslLightness > 0.55 ? "#1b1b1f" : "#ffffff"
    readonly property real cardReveal: Math.max(shelf.panelReveal, shelf.handleSwipeProgress)
    readonly property real visualReveal: Math.max(shelf.cardReveal, shelf.peekReveal)
    readonly property real handleSwipeThreshold: Logic.edgeHandleSwipeThreshold(shelf.cardW)
    readonly property real handleSwipeRevealDistance: Math.max(104, Math.min(220, shelf.cardW * 0.4))
    readonly property real handleFollowLimit: Math.max(96, Math.min(150, shelf.cardW * 0.35))
    readonly property bool handleOnLeft: Logic.edgeHandleOnLeft(shelf.settingEdgeHandleSide, shelf.cardOnLeftHalf)
    readonly property real handleVisualX: shelf.handleX + (shelf.handleOnLeft ? shelf.handleSlide : -shelf.handleSlide)
    readonly property real hideShift: Logic.shelfHideShift(shelf.cardW)
    readonly property real hideThreshold: Logic.shelfHideThreshold(shelf.cardW)
    readonly property real hideDirection: shelf.cardOnLeftHalf ? -1 : 1
    readonly property real hideVisual: Math.max(0, Math.min(1, shelf.hideProgress))
    readonly property real cardShiftX: (1 - shelf.cardReveal) * (shelf.cardOnLeftHalf ? -1 : 1) * Logic.shelfHideShift(shelf.cardW)
    readonly property real expandedX: shelf.posX + shelf.cardShiftX
    readonly property real cardVisualX: shelf.expandedX * (1 - shelf.peekReveal) + shelf.peekX * shelf.peekReveal
        + shelf.hideDirection * shelf.hideShift * shelf.hideVisual
    readonly property real cardVisualScale: (0.94 + 0.06 * shelf.visualReveal) * (1 - 0.06 * shelf.hideVisual)
        * (shelf.dropHover ? 1.018 : shelf.pinnedDropHover ? 1.01 : 1)
    readonly property real cardVisualOpacity: shelf.visualReveal * (1 - shelf.hideVisual)
    property bool cardOnLeftHalf: true

    Behavior on panelReveal {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    Behavior on peekReveal {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
    }
    Behavior on handleReveal {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on handleRenderedOpacity {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    Behavior on handleDisplayColor {
        enabled: !Theme.reduceMotion
        ColorAnimation { duration: 160 }
    }
    Behavior on handleSlide {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: shelf.handleDragging ? 70 : 190; easing.type: Easing.OutCubic }
    }
    Behavior on handleSwipeProgress {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: shelf.handleDragging ? 90 : 230; easing.type: Easing.OutCubic }
    }
    Behavior on hideProgress {
        enabled: !Theme.reduceMotion && !shelf.hideInstant
        NumberAnimation { duration: shelf.hideDragging ? 60 : 180; easing.type: Easing.OutCubic }
    }
    onPanelExpandedChanged: {
        shelf.panelReveal = shelf.panelExpanded ? 1 : 0;
        if (shelf.panelExpanded)
            shelf.disarmFullscreenSwipeConfirm();
        if (shelf.panelExpanded && !shelf.hideDragging && !shelf.hideCommitting)
            shelf.resetHideState();
    }
    onPanelRevealChanged: {
        if (!shelf.panelExpanded && shelf.panelReveal <= 0.001
                && (shelf.hideDragging || shelf.hideCommitting || shelf.hideCommitted || shelf.hideProgress > 0.001))
            shelf.resetHideState();
    }
    onExternalDragPeekActiveChanged: shelf.peekReveal = shelf.externalDragPeekActive ? 1 : 0
    onExternalDragActiveChanged: {
        if (!shelf.externalDragActive) {
            peekCollapseTimer.stop();
            if (shelf.peekExpandedByDrag)
                externalDragEndTimer.restart();
        } else {
            externalDragEndTimer.stop();
        }
    }
    onSettingMarginChanged: shelf.updatePositionForGeometry()
    onSettingWidthChanged: shelf.updatePositionForGeometry()
    onSettingHeightChanged: shelf.updatePositionForGeometry()
    onHandleActiveChanged: {
        shelf.handleReveal = shelf.handleActive ? 1 : 0;
        if (!shelf.handleActive) {
            shelf.cancelHandleSwipe();
            shelf.disarmFullscreenSwipeConfirm();
        }
    }
    onFullscreenActiveChanged: {
        if (!shelf.fullscreenActive)
            shelf.disarmFullscreenSwipeConfirm();
    }
    onSettingEdgeHandleFullscreenDoubleSwipeChanged: {
        if (!shelf.settingEdgeHandleFullscreenDoubleSwipe)
            shelf.disarmFullscreenSwipeConfirm();
    }
    // Some compositors arm touchscreen edge gestures before layer-shell input.
    // The panel is an Overlay layer and registers its input region for the
    // handle/card; on patched niri that layer owns edge touches, so the handle
    // stays flush with the screen edge instead of adding an inset.
    readonly property real handleX: Logic.edgeHandleX(shelf.screenW, shelf.handleWidth, shelf.handleOnLeft, shelf.settingEdgeHandleOffset)

    readonly property real handleY: Logic.edgeHandleY(shelf.screenH, shelf.handleHeight, shelf.settingEdgeHandleVertical)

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
    readonly property int maxConcurrentImageLoads: 2

    property int _fetchSeq: 0
    property string dragGhostPreview: ""
    property string dragGhostImage: ""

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

    function syncSettingsFromStore() {
        if (!shelf.pluginService)
            return;
        let signature = "{}";
        try {
            const settings = SettingsData.pluginSettings ? SettingsData.pluginSettings[shelf.pluginId] : null;
            signature = JSON.stringify(settings || {});
        } catch (error) {
            signature = "{}";
        }
        if (signature === shelf._settingsSignature)
            return;
        shelf._settingsSignature = signature;
        shelf.reloadSettings();
    }

    function reloadSettings() {
        if (!shelf.pluginService)
            return;
        shelf.settingsReloading = true;
        const load = function (key, fallback) {
            const value = shelf.pluginService.loadPluginData(shelf.pluginId, key, fallback);
            return value === undefined || value === null ? fallback : value;
        };
        shelf.settingWidth = Math.max(240, Math.min(900, Number(load("width", Logic.DEFAULT_WIDTH)) || Logic.DEFAULT_WIDTH));
        shelf.settingHeight = Math.max(300, Math.min(1400, Number(load("height", Logic.DEFAULT_HEIGHT)) || Logic.DEFAULT_HEIGHT));
        shelf.settingMargin = Math.max(0, Math.min(96, Number(load("margin", Logic.DEFAULT_MARGIN)) || 0));
        shelf.settingEdgeHandleEnabled = load("edgeHandleEnabled", true) === true;
        shelf.settingEdgeHandleWidth = Math.max(12, Math.min(64, Number(load("edgeHandleWidth", 30)) || 30));
        shelf.settingEdgeHandleHeight = Math.max(48, Math.min(320, Number(load("edgeHandleHeight", 112)) || 112));
        shelf.settingEdgeHandleOffset = Math.max(0, Math.min(64, Number(load("edgeHandleOffset", 0)) || 0));
        const handleSide = String(load("edgeHandleSide", "auto")).trim().toLowerCase();
        shelf.settingEdgeHandleSide = (handleSide === "left" || handleSide === "right") ? handleSide : "auto";
        const handleVertical = Number(load("edgeHandleVertical", 50));
        shelf.settingEdgeHandleVertical = Math.round(Math.max(0, Math.min(100, Number.isFinite(handleVertical) ? handleVertical : 50)));
        const edgeOpacity = Number(load("edgeHandleOpacity", 85));
        shelf.settingEdgeHandleOpacity = Math.max(0.15, Math.min(1, (Number.isFinite(edgeOpacity) ? edgeOpacity : 85) / 100));
        shelf.settingEdgeHandleFullscreenTransparent = load("edgeHandleFullscreenTransparent", true) === true;
        shelf.settingEdgeHandleFullscreenDoubleSwipe = load("edgeHandleFullscreenDoubleSwipe", true) === true;
        shelf.settingEdgeHandleFollowTheme = load("edgeHandleFollowTheme", true) === true;
        const edgeColor = load("edgeHandleColor", "");
        const hasEdgeColor = typeof edgeColor === "string" && edgeColor.length > 0;
        shelf.settingEdgeHandleColorCustom = hasEdgeColor;
        shelf.settingEdgeHandleColor = hasEdgeColor ? edgeColor : Theme.primary;
        const lp = Number(load("longPressMs", Logic.DEFAULT_LONG_PRESS_MS));
        shelf.longPressMs = Math.max(150, Math.min(1200, Number.isFinite(lp) ? lp : Logic.DEFAULT_LONG_PRESS_MS));
        shelf.copyOnly = load("copyOnly", false) === true;
        const dragMiB = Number(load("dragImageMaxMiB", 16));
        shelf.dragImageMaxMiB = Math.max(1, Math.min(50, Number.isFinite(dragMiB) ? dragMiB : 16));
        const imageHeight = Number(load("imageMaxHeight", 180));
        shelf.imageMaxHeight = Math.round(Math.max(60, Math.min(400, Number.isFinite(imageHeight) ? imageHeight : 180)));
        shelf.settingsReloading = false;
        if (!shelf.dragging && shelf.hasUsableScreen())
            shelf.loadPosition();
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
        shelf.appliedMargin = shelf.settingMargin;
        shelf.appliedLayoutWidth = shelf.settingWidth;
        shelf.appliedLayoutHeight = shelf.settingHeight;
        shelf.appliedScreenW = shelf.screenW;
        shelf.appliedScreenH = shelf.screenH;
        shelf.syncCardSide();
    }

    function clampCurrentPosition() {
        if (!shelf.hasUsableScreen())
            return;
        const p = Logic.clampPosition(shelf.posX, shelf.posY, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        shelf.posX = p.x;
        shelf.posY = p.y;
        shelf.appliedMargin = shelf.settingMargin;
        shelf.appliedScreenW = shelf.screenW;
        shelf.appliedScreenH = shelf.screenH;
        shelf.syncCardSide();
    }

    function updatePositionForGeometry() {
        if (shelf.settingsReloading || !shelf.hasUsableScreen())
            return;
        const geometryChanged = Math.abs(shelf.appliedScreenW - shelf.screenW) > 0.5
            || Math.abs(shelf.appliedScreenH - shelf.screenH) > 0.5;
        const settingsChanged = !shelf.posReady
            || Math.abs(shelf.appliedMargin - shelf.settingMargin) > 0.001
            || shelf.appliedLayoutWidth !== shelf.settingWidth
            || shelf.appliedLayoutHeight !== shelf.settingHeight;
        if (settingsChanged || geometryChanged) {
            // Re-derive from the saved normalized position so changing the
            // screen margin, card size, output orientation or login-session
            // geometry never leaves a coordinate clamped for the old screen.
            if (!shelf.dragging)
                shelf.loadPosition();
            return;
        }
        if (!shelf.dragging)
            shelf.clampCurrentPosition();
    }

    function persistPosition() {
        if (!shelf.pluginService)
            return;
        const normalized = Logic.normalizePosition(shelf.posX, shelf.posY, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        shelf.appliedMargin = shelf.settingMargin;
        shelf.appliedLayoutWidth = shelf.settingWidth;
        shelf.appliedLayoutHeight = shelf.settingHeight;
        shelf.appliedScreenW = shelf.screenW;
        shelf.appliedScreenH = shelf.screenH;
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

    Timer {
        id: springOpenTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!shelf.handleDropHover)
                return;
            shelf.openShelfFromHandle();
            shelf.handleDropHover = false;
        }
    }

    Timer {
        id: swipeReleaseTimer
        interval: 260
        repeat: false
        onTriggered: shelf.handleSwipeProgress = 0
    }

    Timer {
        id: fullscreenConfirmTimer
        interval: Logic.FULLSCREEN_CONFIRM_WINDOW_MS
        repeat: false
        onTriggered: shelf.disarmFullscreenSwipeConfirm()
    }

    Timer {
        id: hideCommitTimer
        interval: Theme.reduceMotion ? 0 : 200
        repeat: false
        onTriggered: shelf.finishHideCommit()
    }

    Timer {
        id: peekCollapseTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (!shelf.externalDragActive || !shelf.peekExpandedByDrag)
                return;
            if (peekDropArea.containsDrag || shelf.dropHover || shelf.pinnedDropHover)
                return;
            shelf.collapsePeekForDrag();
        }
    }

    // dragEnd can arrive from an external drag source (or the compositor hook)
    // right at pointer release, before the Wayland drop event and its data
    // transfer finish. Keep a drag-expanded shelf alive briefly so the drop
    // handler can store the payload and clear peekExpandedByDrag itself.
    Timer {
        id: externalDragEndTimer
        interval: Theme.reduceMotion ? 200 : 600
        repeat: false
        onTriggered: {
            if (shelf.externalDragActive)
                return;
            if (shelf.peekExpandedByDrag) {
                shelf.peekExpandedByDrag = false;
                if (shelf.panelOpen && shelf.daemon)
                    shelf.daemon.closeShelf();
            }
        }
    }

    function alignShelfToPinnedHandleSide() {
        if (!shelf.posReady || !shelf.hasUsableScreen() || shelf.previewMode)
            return;
        if (shelf.settingEdgeHandleSide !== "left" && shelf.settingEdgeHandleSide !== "right")
            return;
        const targetLeft = shelf.settingEdgeHandleSide === "left";
        if (shelf.cardOnLeftHalf === targetLeft)
            return;
        const targetX = targetLeft ? shelf.settingMargin : shelf.screenW - shelf.settingMargin - shelf.cardW;
        const p = Logic.clampPosition(targetX, shelf.posY, shelf.cardW, shelf.cardH, shelf.screenW, shelf.screenH, shelf.settingMargin);
        if (Math.abs(p.x - shelf.posX) <= 0.5)
            return;
        shelf.posX = p.x;
        shelf.posY = p.y;
        shelf.syncCardSide();
        shelf.persistPosition();
    }

    function openShelfFromHandle() {
        if (!shelf.daemon)
            return;
        shelf.handleDropHover = false;
        shelf.alignShelfToPinnedHandleSide();
        if (shelf.panelOpen && shelf.collapsed) {
            shelf.daemon.setCollapsed(false);
            return;
        }
        if (typeof shelf.daemon.openShelfOn === "function")
            shelf.daemon.openShelfOn(shelf.screenName);
        else
            shelf.daemon.openShelf();
    }

    function beginHideDrag() {
        shelf.hideDragging = true;
        shelf.hideCommitting = false;
        shelf.hideCommitted = false;
        shelf.hidePeak = 0;
        shelf.hideOffset = 0;
        shelf.hideProgress = 0;
    }

    function updateHideDrag(xTranslation) {
        if (!shelf.hideDragging)
            return;
        const raw = shelf.hideDirection * Number(xTranslation || 0);
        const distance = Math.max(0, Math.min(shelf.hideShift, raw));
        shelf.hideOffset = distance;
        if (distance > shelf.hidePeak)
            shelf.hidePeak = distance;
        shelf.hideProgress = Logic.shelfHideProgress(distance, shelf.cardW);
    }

    function finishHideDrag(velocityX) {
        if (!shelf.hideDragging)
            return;
        const outwardVelocity = shelf.hideDirection * Number(velocityX || 0);
        const accept = Logic.shelfHideShouldAccept(shelf.hidePeak, shelf.hideOffset, outwardVelocity, shelf.cardW);
        shelf.hideDragging = false;
        shelf.hidePeak = 0;
        shelf.hideOffset = 0;
        if (accept) {
            shelf.hideCommitting = true;
            shelf.hideProgress = 1;
            hideCommitTimer.restart();
        } else {
            shelf.hideProgress = 0;
        }
    }

    function finishHideCommit() {
        if (!shelf.hideCommitting)
            return;
        shelf.hideCommitting = false;
        shelf.hideCommitted = true;
        if (shelf.daemon && shelf.panelOpen) {
            if (typeof shelf.daemon.setCollapsed === "function")
                shelf.daemon.setCollapsed(true);
            else
                shelf.daemon.closeShelf();
        }
        if (!shelf.panelExpanded && shelf.panelReveal <= 0.001)
            shelf.resetHideState();
    }

    function cancelHideGesture() {
        hideCommitTimer.stop();
        shelf.hideDragging = false;
        shelf.hideCommitting = false;
        shelf.hideCommitted = false;
        shelf.hidePeak = 0;
        shelf.hideOffset = 0;
        shelf.hideProgress = 0;
    }

    function resetHideState() {
        hideCommitTimer.stop();
        shelf.hideDragging = false;
        shelf.hideCommitting = false;
        shelf.hideCommitted = false;
        shelf.hidePeak = 0;
        shelf.hideOffset = 0;
        shelf.hideInstant = true;
        shelf.hideProgress = 0;
        shelf.hideInstant = false;
    }

    function cancelHandleSwipe() {
        shelf.handleDragging = false;
        shelf.handleSlide = 0;
        shelf.handleDragInward = 0;
        shelf.handleSwipeProgress = 0;
        swipeReleaseTimer.stop();
    }

    function disarmFullscreenSwipeConfirm() {
        fullscreenConfirmTimer.stop();
        shelf.fullscreenSwipeArmed = false;
        shelf.fullscreenSwipeArmedAt = -1;
    }

    function resumeOrDisarmFullscreenSwipeConfirm() {
        if (!shelf.fullscreenSwipeArmed)
            return;
        const remaining = Logic.edgeHandleConfirmRemainingMs(
            shelf.fullscreenSwipeArmedAt, Date.now(), Logic.FULLSCREEN_CONFIRM_WINDOW_MS);
        if (remaining > 0) {
            fullscreenConfirmTimer.interval = Math.max(1, Math.round(remaining));
            fullscreenConfirmTimer.restart();
        } else {
            shelf.disarmFullscreenSwipeConfirm();
        }
    }

    function showFullscreenSwipeHint() {
        const message = I18n.trFor("transferShelf", Logic.edgeHandleConfirmMessageKey(shelf.handleOnLeft));
        const iconName = Logic.edgeHandleConfirmIcon(shelf.handleOnLeft);
        if (typeof GestureOsdService !== "undefined" && GestureOsdService
                && typeof GestureOsdService.show === "function") {
            GestureOsdService.show(message, iconName, shelf.screenName);
        } else if (typeof ToastService !== "undefined" && ToastService
                && typeof ToastService.showInfo === "function") {
            ToastService.showInfo(message);
        }
    }

    function triggerFullscreenSwipeConfirm() {
        shelf.fullscreenSwipeArmed = true;
        shelf.fullscreenSwipeArmedAt = Date.now();
        fullscreenConfirmTimer.interval = Logic.FULLSCREEN_CONFIRM_WINDOW_MS;
        fullscreenConfirmTimer.restart();
        shelf.showFullscreenSwipeHint();
    }

    function expandPeekForDrag() {
        if (!shelf.externalDragActive || shelf.previewMode)
            return;
        if (!shelf.panelExpanded) {
            externalDragEndTimer.stop();
            shelf.peekExpandedByDrag = true;
            if (shelf.daemon)
                shelf.daemon.openShelfOn(shelf.screenName);
        }
    }

    function schedulePeekCollapse() {
        if (!shelf.peekExpandedByDrag)
            return;
        peekCollapseTimer.restart();
    }

    function collapsePeekForDrag() {
        if (!shelf.peekExpandedByDrag)
            return;
        shelf.peekExpandedByDrag = false;
        if (shelf.panelOpen && shelf.daemon)
            shelf.daemon.closeShelf();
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
                    shelf.showError(I18n.trFor("transferShelf", "Maximum pinned entries reached (%1)").arg(limit));
                else
                    shelf.showError(I18n.trFor("transferShelf", "Pin failed: %1").arg(response.error));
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

    // ── Thumbnails (exported temp file URLs, never base64 JSON in bulk) ────
    function requestThumbnail(entry, callback) {
        const image = Logic.imageEntryInfo(entry);
        if (!entry || !image.isImage || entry.id <= 0) {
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
    function setDragGhost(kind, imageSource, label) {
        shelf.dragGhostKind = kind === "image" || kind === "files" ? kind : "text";
        shelf.dragGhostPreview = label || "";
        shelf.dragGhostImage = shelf.dragGhostKind === "image" ? (imageSource || "") : "";
    }

    function moveEntryDragAnchor(entry, anchor) {
        if (!anchor || !shelf.dragInProgress || !entry || shelf.dragEntryId !== entry.id || !shelf.dragGhostVisible)
            return;
        shelf.dragGhostAnchorX = anchor.x;
        shelf.dragGhostAnchorY = anchor.y;
    }

    function cancelDrag() {
        const id = shelf.dragEntryId;
        shelf.pendingDragLaunch = null;
        shelf.dragLaunchRequested = false;
        shelf.nativeDragActive = false;
        shelf.dragInProgress = false;
        shelf.dragEntryId = -1;
        if (dragLauncher)
            dragLauncher.cancel();
        shelf.dragGhostVisible = false;
        shelf.dragGhostAnchorX = 0;
        shelf.dragGhostAnchorY = 0;
        shelf.dragGhostKind = "text";
        shelf.dragGhostPreview = "";
        shelf.dragGhostImage = "";
        if (id > 0)
            dragPrep.discard(id);
    }

    function prefetchEntryDrag(entry) {
        dragPrep.prefetch(entry);
    }

    function discardPreparedDrag(entry) {
        if (shelf.dragInProgress || !entry || entry.id <= 0)
            return;
        dragPrep.discard(entry.id);
    }

    function requestEntryDrag(entry) {
        if (!shelf.dragInProgress || !entry || shelf.dragEntryId !== entry.id)
            return;
        shelf.dragLaunchRequested = true;
        if (shelf.pendingDragLaunch)
            shelf.flushPendingDrag();
    }

    function abortEntryDrag(entry) {
        if (!shelf.dragInProgress || (entry && shelf.dragEntryId !== entry.id))
            return;
        // once the compositor owns the native drag, releasing the pointer is
        // the normal way to finish it; only abort a drag that is still being
        // prepared/grabbed.
        if (dragLauncher && dragLauncher.dragging)
            return;
        shelf.cancelDrag();
    }

    function flushPendingDrag() {
        const job = shelf.pendingDragLaunch;
        if (!job || !shelf.dragInProgress || !shelf.dragLaunchRequested)
            return;
        if (job.ghostKind === "image" && job.imageUrl !== "" && !dragGhost.imageReady)
            return;
        shelf.pendingDragLaunch = null;
        shelf.releaseSearchFocus();
        const entryId = shelf.dragEntryId;
        const started = dragLauncher.launch(null, dragGhost, job.mimeData, Qt.point(dragGhost.width / 2, dragGhost.height / 2), function (action) {
            shelf.dragInProgress = false;
            shelf.dragEntryId = -1;
            shelf.pendingDragLaunch = null;
            shelf.dragLaunchRequested = false;
            shelf.nativeDragActive = false;
            shelf.dragGhostVisible = false;
            shelf.dragGhostKind = "text";
            shelf.dragGhostPreview = "";
            shelf.dragGhostImage = "";
            dragPrep.discard(entryId);
            shelf.scheduleRefresh();
            return false;
        });
        if (!started) {
            shelf.cancelDrag();
            shelf.showError(I18n.trFor("transferShelf", "Something went wrong"));
        }
    }

    function launchDrag(entry, mimeData, ghostKind, imageUrl, label) {
        const info = Logic.dragGhostInfo(entry);
        shelf.setDragGhost(ghostKind, imageUrl || (ghostKind === "image" ? (shelf.imageThumbCache[entry.id] || "") : ""), label || info.label);
        shelf.pendingDragLaunch = {
            "entryId": entry.id,
            "mimeData": mimeData,
            "ghostKind": shelf.dragGhostKind,
            "imageUrl": ghostKind === "image" ? (imageUrl || "") : ""
        };
        if (!shelf.dragLaunchRequested)
            return;
        Qt.callLater(shelf.flushPendingDrag);
    }

    function beginEntryDrag(entry, anchor, fallbackImageUrl) {
        if (!entry || shelf.dragInProgress)
            return;
        if (!shelf.clipboardAvailable) {
            shelf.showError("Clipboard backend is unavailable");
            return;
        }
        shelf.dragInProgress = true;
        shelf.dragEntryId = entry.id;
        shelf.dragLaunchRequested = false;
        shelf.nativeDragActive = false;
        shelf.dragGhostAnchorX = anchor ? anchor.x : shelf.posX + shelf.cardW / 2;
        shelf.dragGhostAnchorY = anchor ? anchor.y : shelf.posY + shelf.cardH / 2;
        const info = Logic.dragGhostInfo(entry);
        const imageCard = Logic.imageEntryInfo(entry).isImage === true;
        const thumb = imageCard ? (shelf.imageThumbCache[entry.id] || fallbackImageUrl || "") : "";
        shelf.setDragGhost(imageCard ? "image" : info.kind, thumb, info.label);
        shelf.dragGhostVisible = true;
        shelf.releaseSearchFocus();

        dragPrep.resolve(entry, function (prepared) {
            if (!shelf.dragInProgress || shelf.dragEntryId !== entry.id)
                return;
            if (!prepared || !prepared.ok) {
                shelf.cancelDrag();
                shelf.showError("Drag failed: " + ((prepared && prepared.error) || "Cannot drag this entry"));
                return;
            }
            const plan = prepared.plan;
            const exportInfo = prepared.exported;
            if (plan.kind === "files") {
                const built = Logic.buildFileMimeData(entry, exportInfo);
                if (!built.mimeData) {
                    shelf.cancelDrag();
                    shelf.showError(built.error || "Drag failed");
                    return;
                }
                const imageCard = Logic.imageEntryInfo(entry).isImage === true;
                shelf.launchDrag(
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
                shelf.launchDrag(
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
                shelf.cancelDrag();
                shelf.showError(built.error || "Drag failed");
                return;
            }
            shelf.launchDrag(entry, built.mimeData, "text", "", info.label);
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
            "maxEntryBytes": shelf.maxEntryBytes
        });
        if (!built.ok) {
            shelf.showError(I18n.trFor("transferShelf", "Store and pin failed: %1").arg(built.error || "invalid dropped content"));
            return;
        }
        shelf.busyImport = true;
        // DSocket JSON + DMS server MaxLineSize (96 MiB) fit a 50 MiB entry's
        // base64 payload; give the large request a bounded wait for its reply.
        DMSService.sendRequest("clipboard.storePinned", built.request, function (response) {
            shelf.busyImport = false;
            const outcome = Logic.parseStorePinnedResponse(response);
            if (!outcome.ok) {
                shelf.showError(shelf.storePinnedErrorMessage(outcome));
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Stored and pinned"));
            shelf.scheduleRefresh();
        }, 120000);
    }

    // Qt's Wayland clipboard caches each MIME payload in QWaylandMimeData on
    // first read. Chromium tears down the drag source as soon as the drop is
    // acknowledged, racing Qt's drop-time read; read (and thereby cache) the
    // offered payloads while the drag is still hovering over the shelf.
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
        let imageBuffer = null;
        for (let i = 0; i < keys.length; i++) {
            const key = String(keys[i]);
            const mimeFor = Logic.imageMimeFromDragKey(key);
            if (!mimeFor)
                continue;
            try {
                const buffer = drop.getDataAsArrayBuffer(key);
                const length = buffer ? Logic.byteLengthOf(buffer) : 0;
                if (length > 0) {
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
            "maxEntryBytes": shelf.maxEntryBytes
        });
        if (!plan.ok) {
            if (plan.error)
                shelf.showError(plan.error);
            return;
        }

        if (plan.pinned) {
            shelf.storePinnedDrop(plan, plan.kind === "image" ? imageBuffer : null);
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
            // Quickshell Process.write() takes a QString, so writing a Uint8Array
            // would serialize it as comma-separated decimal text. Send base64 via
            // stdin and decode on the other side to keep raw image bytes intact.
            imageDropProc.command = ["/bin/sh", "-c", "/usr/bin/base64 -d | /usr/bin/dms cl copy -t \"$1\"", "sh", plan.mimeType];
            imageDropProc.running = true;
            imageDropProc.write(Logic.bytesToBase64(imageBuffer));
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
                shelf.scheduleRefresh();
            });
            return;
        }

        // Text, HTML, or a uri-list whose local files are unavailable: store via
        // the built-in DMS clipboard.
        shelf.busyImport = true;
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

    Process {
        id: imageDropProc
        stdinEnabled: true

        onExited: exitCode => {
            stdinEnabled = true;
            shelf.busyImport = false;
            if (exitCode !== 0) {
                shelf.showError("Failed to store dropped image");
                return;
            }
            shelf.showNotice(I18n.trFor("transferShelf", "Dropped image stored"));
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
            shelf.peekExpandedByDrag = false;
            shelf.dropHover = false;
            shelf.pinnedDropHover = false;
            shelf.handleDropHover = false;
            shelf.handleDragging = false;
            shelf.handleSlide = 0;
            shelf.handleSwipeProgress = 0;
            shelf.cancelHideGesture();
            shelf.busyImport = false;
            springOpenTimer.stop();
            swipeReleaseTimer.stop();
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
        shelf.syncSettingsFromStore();
        shelf.updatePositionForGeometry();
        shelf.panelReveal = shelf.panelExpanded ? 1 : 0;
        shelf.handleReveal = shelf.handleActive ? 1 : 0;
        shelf.peekReveal = shelf.externalDragPeekActive ? 1 : 0;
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
        shelf.disarmFullscreenSwipeConfirm();
        shelf.releaseSearchFocus();
        shelf.cancelDrag();
    }

    Connections {
        target: shelf.pluginService
        enabled: shelf.pluginService !== null
        ignoreUnknownSignals: true

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === shelf.pluginId)
                shelf.syncSettingsFromStore();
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
    visible: shelf.panelOpen || shelf.settingEdgeHandleEnabled || shelf.panelReveal > 0.01 || shelf.externalDragActive || shelf.peekReveal > 0.01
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

    readonly property bool blurActive: (shelf.panelExpanded || shelf.externalDragPeekActive)
        && shelf.cardVisualOpacity > 0.05
        && BlurService.enabled && BlurService.available && Theme.floatingWindowSurface.a < 1

    readonly property bool searchInteractive: shelf.panelOpen && (shelf.searchOpen || shelf.searchActive) && !shelf.collapsed

    mask: shelf.searchInteractive ? null : inputMaskRegion
    Region {
        id: inputMaskRegion
        Region {
            x: shelf.panelExpanded && !shelf.previewMode ? shelf.posX : 0
            y: shelf.panelExpanded && !shelf.previewMode ? shelf.posY : 0
            width: shelf.panelExpanded && !shelf.previewMode ? shelf.cardW : 0
            height: shelf.panelExpanded && !shelf.previewMode ? shelf.cardH : 0
            radius: Theme.cornerRadiusL
        }
        Region {
            x: shelf.handleActive ? shelf.handleVisualX : 0
            y: shelf.handleActive ? shelf.handleY : 0
            width: shelf.handleActive ? shelf.handleWidth : 0
            height: shelf.handleActive ? shelf.handleHeight : 0
            radius: Theme.cornerRadiusL
        }
        Region {
            x: shelf.cardOnLeftHalf ? 0 : shelf.screenW - shelf.peekWidth
            y: shelf.posY
            width: (shelf.externalDragActive && !shelf.previewMode && (shelf.externalDragPeekActive || shelf.peekExpandedByDrag)) ? shelf.peekWidth : 0
            height: (shelf.externalDragActive && !shelf.previewMode && (shelf.externalDragPeekActive || shelf.peekExpandedByDrag)) ? shelf.cardH : 0
            radius: Theme.cornerRadiusL
        }
    }

    Region {
        id: sidebarBlurRegion
        x: shelf.cardVisualX
        y: shelf.posY
        width: (shelf.panelExpanded || shelf.externalDragPeekActive) ? shelf.cardW : 0
        height: (shelf.panelExpanded || shelf.externalDragPeekActive) ? shelf.cardH : 0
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

    // Persistent edge handle: click or swipe inward to summon/expand the shelf.
    // Its size, colour and opacity are live-adjustable from plugin settings.
    Rectangle {
        id: edgeHandle
        visible: shelf.settingEdgeHandleEnabled && shelf.handleReveal > 0.01
        x: shelf.handleVisualX
        y: shelf.handleY
        width: shelf.handleWidth
        height: shelf.handleHeight
        radius: Theme.cornerRadiusL
        color: Theme.withAlpha(shelf.handleDisplayColor, shelf.handleRenderedOpacity)
        opacity: shelf.handleReveal * (shelf.handleDragging ? Math.max(0, 1 - 1.35 * shelf.handleSwipeProgress) : 1)
        border.width: shelf.handleDragging || shelf.handleDropHover || handleHover.hovered ? 2 : 1
        border.color: Theme.withAlpha(shelf.handleDisplayColor, Math.min(1, shelf.handleRenderedOpacity + 0.18 * shelf.handleVisibilityRatio))
        scale: shelf.handleDragging
            ? 1.08 - 0.25 * shelf.handleSwipeProgress
            : (shelf.handleDropHover ? 1.1 : (handleHover.hovered ? 1.04 : 1.0))
        z: 20
        Accessible.name: I18n.trFor("transferShelf", "Open Transfer Shelf")
        Accessible.role: Accessible.Button

        Behavior on scale {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 5
            radius: Theme.cornerRadiusM
            color: "transparent"
            border.width: 1
            border.color: Theme.withAlpha(shelf.handleForeground, 0.16)
            opacity: 0.9 * shelf.handleVisibilityRatio
        }

        DIcon {
            id: handleIcon
            anchors.centerIn: parent
            visible: shelf.handleDropHover
            name: "download"
            size: Math.min(24, Math.max(16, shelf.handleWidth - 10))
            color: shelf.handleForeground
            scale: shelf.handleDropHover ? 1.12 : 1
            Behavior on scale {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
            }
        }

        HoverHandler {
            id: handleHover
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        TapHandler {
            enabled: !shelf.fullscreenDoubleSwipeRequired
            acceptedButtons: Qt.LeftButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
            onTapped: shelf.openShelfFromHandle()
        }

        PointHandler {
            id: handleSwipe
            acceptedButtons: Qt.LeftButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
            property bool interrupted: false
            property bool dragRequiresConfirm: false
            property bool dragArmedAtStart: false
            property bool confirmTriggeredThisDrag: false

            onActiveChanged: {
                if (active) {
                    interrupted = false;
                    confirmTriggeredThisDrag = false;
                    const action = Logic.edgeHandleSwipeAction(
                        shelf.settingEdgeHandleFullscreenDoubleSwipe,
                        shelf.fullscreenActive,
                        shelf.fullscreenSwipeArmed ? shelf.fullscreenSwipeArmedAt : -1,
                        Date.now(),
                        Logic.FULLSCREEN_CONFIRM_WINDOW_MS);
                    dragRequiresConfirm = (action === "confirm");
                    dragArmedAtStart = shelf.fullscreenDoubleSwipeRequired && !dragRequiresConfirm;
                    if (dragArmedAtStart)
                        fullscreenConfirmTimer.stop();
                    shelf.alignShelfToPinnedHandleSide();
                    shelf.handleDragging = true;
                    shelf.handleDragStartSceneX = point.scenePosition.x;
                    shelf.handleDragInward = 0;
                    shelf.handleSlide = 0;
                    shelf.handleSwipeProgress = 0;
                    swipeReleaseTimer.stop();
                    return;
                }
                if (!shelf.handleDragging)
                    return;
                const wasRequiresConfirm = dragRequiresConfirm;
                const wasArmedAtStart = dragArmedAtStart;
                const wasConfirmTriggered = confirmTriggeredThisDrag;
                dragRequiresConfirm = false;
                dragArmedAtStart = false;
                confirmTriggeredThisDrag = false;
                shelf.handleDragging = false;
                if (interrupted) {
                    interrupted = false;
                    shelf.cancelHandleSwipe();
                    if (wasArmedAtStart)
                        shelf.resumeOrDisarmFullscreenSwipeConfirm();
                    return;
                }
                const inward = shelf.handleDragInward;
                const velocity = point.velocity ? point.velocity.x : 0;
                const inwardVelocity = shelf.handleOnLeft ? velocity : -velocity;
                const accepted = inward >= shelf.handleSwipeThreshold
                    || (inward >= shelf.handleSwipeThreshold * 0.6 && inwardVelocity >= 900);
                shelf.handleSlide = 0;
                shelf.handleDragInward = 0;
                if (wasRequiresConfirm) {
                    shelf.handleSwipeProgress = 0;
                    if (!wasConfirmTriggered && accepted)
                        shelf.triggerFullscreenSwipeConfirm();
                    return;
                }
                if (accepted) {
                    shelf.disarmFullscreenSwipeConfirm();
                    shelf.handleSwipeProgress = 1;
                    shelf.openShelfFromHandle();
                    swipeReleaseTimer.restart();
                } else {
                    shelf.handleSwipeProgress = 0;
                    if (wasArmedAtStart)
                        shelf.resumeOrDisarmFullscreenSwipeConfirm();
                }
            }

            onCanceled: {
                const wasArmedAtStart = dragArmedAtStart;
                interrupted = true;
                dragRequiresConfirm = false;
                dragArmedAtStart = false;
                confirmTriggeredThisDrag = false;
                shelf.cancelHandleSwipe();
                if (wasArmedAtStart)
                    shelf.resumeOrDisarmFullscreenSwipeConfirm();
            }

            onPointChanged: {
                if (!active || !shelf.handleDragging)
                    return;
                const dx = point.scenePosition.x - shelf.handleDragStartSceneX;
                const inward = Math.max(0, shelf.handleOnLeft ? dx : -dx);
                // Latch the furthest inward distance for this gesture. Finger
                // tremor or the coordinate jump on lift must not retract the
                // preview and then re-expand it on release; the smoothed peak
                // drives the handle and shelf animation monotonically.
                const peak = Math.max(shelf.handleDragInward, inward);
                shelf.handleDragInward = peak;
                if (dragRequiresConfirm) {
                    shelf.handleSlide = 0;
                    shelf.handleSwipeProgress = 0;
                    if (!confirmTriggeredThisDrag && peak >= shelf.handleSwipeThreshold) {
                        confirmTriggeredThisDrag = true;
                        shelf.triggerFullscreenSwipeConfirm();
                    }
                    return;
                }
                shelf.handleSlide = Math.min(peak, shelf.handleFollowLimit);
                shelf.handleSwipeProgress = Math.max(0, Math.min(1, peak / shelf.handleSwipeRevealDistance));
            }
        }

        // External text/file/image drags over the closed handle spring-open
        // the shelf; dropping directly on the handle stores immediately.
        DropArea {
            id: handleDropArea
            anchors.fill: parent
            z: 2

            onEntered: drag => {
                drag.accept(Qt.CopyAction);
                shelf.prefetchDragData(drag);
                shelf.handleDropHover = true;
                if (!shelf.panelOpen || shelf.collapsed)
                    springOpenTimer.restart();
            }
            onExited: {
                shelf.handleDropHover = false;
                springOpenTimer.stop();
            }
            onDropped: drop => {
                shelf.handleDropHover = false;
                springOpenTimer.stop();
                drop.accept(Qt.CopyAction);
                shelf.openShelfFromHandle();
                shelf.handleDrop(drop, false);
            }
        }
    }

    // External-drag edge peek target: visible while a drag from a cooperating
    // app (Dux Files) is active. Entering it expands the full shelf; leaving
    // collapses back to the peek strip.
    DropArea {
        id: peekDropArea
        x: shelf.cardOnLeftHalf ? 0 : shelf.screenW - shelf.peekWidth
        y: shelf.posY
        width: shelf.externalDragActive && !shelf.previewMode && (shelf.externalDragPeekActive || shelf.peekExpandedByDrag) ? shelf.peekWidth : 0
        height: shelf.externalDragActive && !shelf.previewMode && (shelf.externalDragPeekActive || shelf.peekExpandedByDrag) ? shelf.cardH : 0
        enabled: width > 0 && height > 0

        onEntered: drag => {
            drag.accept(Qt.CopyAction);
            shelf.prefetchDragData(drag);
            shelf.expandPeekForDrag();
        }
        onPositionChanged: drag => {
            drag.accept(Qt.CopyAction);
            if (!shelf.panelExpanded)
                shelf.expandPeekForDrag();
        }
        onExited: {
            if (shelf.peekExpandedByDrag)
                shelf.schedulePeekCollapse();
        }
        onDropped: drop => {
            drop.accept(Qt.CopyAction);
            shelf.peekExpandedByDrag = false;
            if (shelf.daemon && !shelf.panelOpen)
                shelf.daemon.openShelfOn(shelf.screenName);
            shelf.handleDrop(drop, false);
        }
    }

    // Expanded sidebar card.
    Rectangle {
        id: card
        visible: shelf.panelExpanded || shelf.visualReveal > 0.01 || shelf.handleSwipeProgress > 0.01
        enabled: (shelf.panelExpanded && !shelf.previewMode) || shelf.peekExpandedByDrag
        x: shelf.cardVisualX
        y: shelf.posY
        width: shelf.cardW
        height: shelf.cardH
        radius: Theme.cornerRadiusL
        color: Theme.floatingWindowSurface
        border.width: 1
        border.color: Theme.outlineMedium
        opacity: shelf.cardVisualOpacity
        scale: shelf.cardVisualScale
        transformOrigin: Item.Center
        clip: true

        Behavior on scale {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: shelf.previewMode && !Theme.reduceMotion
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            enabled: shelf.previewMode && !Theme.reduceMotion
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        // Swipe the whole card outward toward the screen edge it belongs to.
        // The card follows the finger over the same travel/opacity/scale curve
        // as the edge-handle reveal, in reverse. Vertical scrolls, taps, header
        // repositioning, entry drags and the search field are left untouched.
        DragHandler {
            id: cardHideDrag
            target: null
            acceptedButtons: Qt.LeftButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
            dragThreshold: 18
            yAxis.enabled: false
            xAxis.enabled: true
            xAxis.minimum: shelf.cardOnLeftHalf ? -shelf.hideShift : 0
            xAxis.maximum: shelf.cardOnLeftHalf ? 0 : shelf.hideShift
            enabled: shelf.panelExpanded && !shelf.previewMode
                && !shelf.searchInteractive && !shelf.dragInProgress
                && !shelf.dragging && !shelf.hideCommitting
                && !shelf.externalDragActive
            grabPermissions: PointerHandler.CanTakeOverFromItems
                | PointerHandler.CanTakeOverFromHandlersOfDifferentType
            property bool interrupted: false

            onActiveChanged: {
                if (active) {
                    interrupted = false;
                    shelf.beginHideDrag();
                    shelf.updateHideDrag(activeTranslation.x);
                    return;
                }
                if (interrupted) {
                    interrupted = false;
                    shelf.cancelHideGesture();
                    return;
                }
                shelf.finishHideDrag(centroid.velocity.x);
            }

            onActiveTranslationChanged: {
                if (active)
                    shelf.updateHideDrag(activeTranslation.x);
            }

            onCanceled: {
                interrupted = true;
                shelf.cancelHideGesture();
            }
        }

        // Whole-sidebar drop target (normal drop; pinned tab is its own zone).
        DropArea {
            id: sidebarDrop
            anchors.fill: parent
            z: 0
            enabled: shelf.panelExpanded && !shelf.previewMode

            onEntered: drag => {
                drag.accept(Qt.CopyAction);
                shelf.prefetchDragData(drag);
                shelf.dropHover = true;
            }
            onExited: {
                shelf.dropHover = false;
                if (shelf.peekExpandedByDrag)
                    shelf.schedulePeekCollapse();
            }
            onDropped: drop => {
                shelf.dropHover = false;
                shelf.peekExpandedByDrag = false;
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
                    scale: shelf.pinnedDropHover ? 1.035 : 1
                    Behavior on color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: 160 }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }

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
                        enabled: shelf.panelExpanded && !shelf.previewMode

                        onEntered: drag => {
                            drag.accept(Qt.CopyAction);
                            shelf.prefetchDragData(drag);
                            shelf.pinnedDropHover = true;
                        }
                        onExited: {
                            shelf.pinnedDropHover = false;
                            if (shelf.peekExpandedByDrag)
                                shelf.schedulePeekCollapse();
                        }
                        onDropped: drop => {
                            shelf.pinnedDropHover = false;
                            shelf.peekExpandedByDrag = false;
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
                    Behavior on color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: 160 }
                    }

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
                interactive: !shelf.dragInProgress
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

        // Animated drop response (decorative; does not take input).
        Rectangle {
            id: dropOverlay
            anchors.fill: parent
            radius: card.radius
            z: 50
            enabled: false
            visible: opacity > 0.01
            opacity: (shelf.dropHover || shelf.pinnedDropHover) ? 1 : 0
            color: shelf.pinnedDropHover ? Theme.withAlpha(Theme.tertiary, 0.16) : Theme.withAlpha(Theme.primary, 0.14)
            border.width: (shelf.dropHover || shelf.pinnedDropHover) ? 2 : 0
            border.color: shelf.pinnedDropHover ? Theme.tertiary : Theme.primary

            Behavior on opacity {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }
            Behavior on color {
                enabled: !Theme.reduceMotion
                ColorAnimation { duration: 160 }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 5
                radius: Math.max(0, card.radius - 5)
                color: "transparent"
                border.width: 1
                border.color: shelf.pinnedDropHover ? Theme.withAlpha(Theme.tertiary, 0.55) : Theme.withAlpha(Theme.primary, 0.45)
                opacity: 0.7
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.spacingL
                implicitWidth: dropBadge.implicitWidth + Theme.spacingL
                height: 38
                radius: Theme.fullRadius(width, height)
                color: Theme.floatingWindowSurface
                border.width: 1
                border.color: shelf.pinnedDropHover ? Theme.tertiary : Theme.primary
                scale: (shelf.dropHover || shelf.pinnedDropHover) ? 1 : 0.86

                Behavior on scale {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 180; easing.type: Easing.OutBack }
                }

                Row {
                    id: dropBadge
                    anchors.centerIn: parent
                    spacing: Theme.spacingS

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: shelf.pinnedDropHover ? "push_pin" : "download"
                        size: 18
                        color: shelf.pinnedDropHover ? Theme.tertiary : Theme.primary
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: shelf.pinnedDropHover
                            ? I18n.trFor("transferShelf", "Release to pin")
                            : I18n.trFor("transferShelf", "Release to store")
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                    }
                }
            }
        }

        // Half-hidden shelf peek shown during an external drag. The visible
        // strip is the side that touches the screen edge; entering it expands
        // the full card above.
        Rectangle {
            id: peekOverlay
            visible: shelf.peekReveal > 0.05 && !shelf.panelExpanded
            opacity: shelf.peekReveal
            z: 80
            x: shelf.cardOnLeftHalf ? parent.width - shelf.peekWidth : 0
            y: 0
            width: shelf.peekWidth
            height: parent.height
            radius: Theme.cornerRadiusL
            color: Theme.withAlpha(Theme.floatingWindowSurface, peekDropArea.containsDrag ? 0.97 : 0.90)
            border.width: peekDropArea.containsDrag ? 2 : 1
            border.color: Theme.withAlpha(Theme.primary, peekDropArea.containsDrag ? 0.95 : 0.62)
            enabled: false

            Behavior on color {
                enabled: !Theme.reduceMotion
                ColorAnimation { duration: 150 }
            }
            Behavior on border.color {
                enabled: !Theme.reduceMotion
                ColorAnimation { duration: 150 }
            }

            Column {
                anchors.centerIn: parent
                spacing: Theme.spacingS

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48
                    height: 48
                    radius: Theme.fullRadius(width, height)
                    color: Theme.withAlpha(Theme.primary, 0.16)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.55)

                    DIcon {
                        anchors.centerIn: parent
                        name: peekDropArea.containsDrag ? "download" : "content_paste"
                        size: 26
                        color: Theme.primary
                    }
                }

                StyledText {
                    width: Math.max(0, shelf.peekWidth - Theme.spacingM)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: I18n.trFor("transferShelf", "Drop here")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    color: Theme.surfaceText
                }

                StyledText {
                    width: Math.max(0, shelf.peekWidth - Theme.spacingL)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: I18n.trFor("transferShelf", "Release to store")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
            }
        }

        // Live dimension badge while editing plugin settings.
        Rectangle {
            id: sizeBadge
            visible: shelf.previewMode
            z: 120
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.spacingM
            width: sizeBadgeText.implicitWidth + Theme.spacingL
            height: 30
            radius: Theme.fullRadius(width, height)
            color: Theme.withAlpha(Theme.surfaceContainerHighest, 0.96)
            border.width: 1
            border.color: Theme.primary
            enabled: false

            StyledText {
                id: sizeBadgeText
                anchors.centerIn: parent
                text: Math.round(shelf.cardW) + " × " + Math.round(shelf.cardH) + " px"
                    + (shelf.settingMargin > 0 ? "  ·  " + I18n.trFor("transferShelf", "margin %1 px").arg(Math.round(shelf.settingMargin)) : "")
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
            }
        }
    }

    // ── Drag-out ghost and launcher ─────────────────────────────────────────
    // Visible as soon as the long press reaches full: it confirms the entry is
    // armed for drag-out before the finger moves. Once movement starts, the
    // native drag takes over and this in-shelf preview hides.
    Rectangle {
        id: dragGhost

        property string kind: shelf.dragGhostKind
        property string previewText: shelf.dragGhostPreview
        property string imageSource: shelf.dragGhostImage
        readonly property bool isImage: kind === "image"
        readonly property bool imageReady: !isImage || imageSource === ""
            || ghostImage.status === Image.Ready || ghostImage.status === Image.Error

        x: Math.max(4, Math.min(shelf.screenW - width - 4, shelf.dragGhostAnchorX - width / 2))
        y: Math.max(4, Math.min(shelf.screenH - height - 4, shelf.dragGhostAnchorY - height - 14))
        z: 200
        enabled: false
        visible: shelf.dragGhostVisible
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
                if ((status === Image.Ready || status === Image.Error) && shelf.pendingDragLaunch)
                    shelf.flushPendingDrag();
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
        clipboardAvailable: shelf.clipboardAvailable
        maxEntryBytes: shelf.maxEntryBytes
        rawImageMaxBytes: shelf.rawImageMaxBytes
    }

    DDragLauncher {
        id: dragLauncher
        width: 1
        height: 1
        visible: true
        opacity: 0
        supportedActions: Qt.CopyAction

        onDragStarted: {
            shelf.nativeDragActive = true;
            shelf.dragGhostVisible = false;
        }
    }
}
