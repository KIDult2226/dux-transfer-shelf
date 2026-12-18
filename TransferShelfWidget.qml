pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    readonly property var clipboardPopoutLoader: PopoutService.clipboardHistoryPopoutLoader
    readonly property var clipboardPopout: PopoutService.clipboardHistoryPopout
    property bool _pendingClipboardPopout: false

    function showClipboardPopout(popout) {
        if (!popout || !root.surfaceLive || typeof popout.setTriggerPosition !== "function")
            return false;
        // pillAnchor() resolves this widget's real bar/dock position (top bars
        // open downward, bottom docks upward). DPopout's own
        // naturalPopoutAnchor would re-anchor popout-mode configs elsewhere
        // (notably a dock widget to the primary bar), so strip only that flag
        // while keeping the exact anchor geometry and position/thickness/gaps
        // used by the standard popout animation.
        const anchor = root.pillAnchor();
        if (!anchor || !anchor.trigger || !anchor.screen)
            return false;
        const anchorConfig = Object.assign({}, anchor.config || {});
        delete anchorConfig.widgetExpansion;
        popout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width,
            anchor.section || root.section || "center", anchor.screen,
            anchor.position, anchor.thickness, anchor.spacing, anchorConfig, root);
        PopoutManager.requestPopout(popout, undefined, "transferShelf:clipboard:" + root.popoutTriggerId);
        return true;
    }

    function toggleClipboardPopout() {
        const loader = PopoutService.clipboardHistoryPopoutLoader;
        if (!loader)
            return false;
        if (!loader.item) {
            root._pendingClipboardPopout = true;
            loader.active = true;
            Qt.callLater(function () {
                if (!root._pendingClipboardPopout || !loader.item)
                    return;
                root._pendingClipboardPopout = false;
                root.showClipboardPopout(loader.item);
            });
            return true;
        }
        root._pendingClipboardPopout = false;
        return root.showClipboardPopout(loader.item);
    }

    onSurfaceContextChanged: {
        if (surfaceContext && PopoutService.clipboardHistoryPopoutLoader)
            PopoutService.prewarm(PopoutService.clipboardHistoryPopoutLoader);
    }

    Component.onCompleted: {
        if (surfaceContext && PopoutService.clipboardHistoryPopoutLoader)
            PopoutService.prewarm(PopoutService.clipboardHistoryPopoutLoader);
    }

    Component.onDestruction: root._pendingClipboardPopout = false

    Connections {
        target: root.clipboardPopoutLoader

        function onItemChanged() {
            const loader = root.clipboardPopoutLoader;
            if (!root._pendingClipboardPopout || !loader || !loader.item)
                return;
            root._pendingClipboardPopout = false;
            root.showClipboardPopout(loader.item);
        }
    }

    pillIcon: "content_paste"
    pillActive: root.clipboardPopout ? root.clipboardPopout.shouldBeVisible === true : false

    pillClickAction: () => {
        root.toggleClipboardPopout();
    }
}
