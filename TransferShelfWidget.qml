pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "transfer-logic.js" as Logic

PluginComponent {
    id: root

    property bool shelfOpen: PluginService.getGlobalVar(root.pluginId, "open", false) === true
    readonly property bool dockHosted: (surfaceContext && surfaceContext.kind === "dock") === true
    readonly property var clipboardPopoutLoader: PopoutService.clipboardHistoryPopoutLoader
    readonly property var clipboardPopout: PopoutService.clipboardHistoryPopout
    property bool _pendingClipboardPopout: false

    function focusedScreenName() {
        if (typeof CompositorService !== "undefined") {
            const screen = CompositorService.getFocusedScreen();
            if (screen && screen.name)
                return String(screen.name);
        }
        const screens = Quickshell.screens || [];
        return screens.length > 0 && screens[0].name ? String(screens[0].name) : "default";
    }

    function showClipboardPopout(popout) {
        if (!popout || !root.surfaceLive || typeof popout.setTriggerPosition !== "function")
            return false;
        // pillAnchor() resolves the real dock item centre. DPopout's own
        // naturalPopoutAnchor would re-anchor popout-mode configs to the
        // primary bar (the dock is not a bar), so strip only that flag while
        // keeping position/thickness/gaps for the correct upward animation.
        const anchor = root.pillAnchor();
        if (!anchor || !anchor.trigger || !anchor.screen)
            return false;
        const dockConfig = Object.assign({}, anchor.config || {});
        delete dockConfig.widgetExpansion;
        popout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width,
            anchor.section || root.section || "center", anchor.screen,
            anchor.position, anchor.thickness, anchor.spacing, dockConfig, root);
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

    onDockHostedChanged: {
        if (root.dockHosted && PopoutService.clipboardHistoryPopoutLoader)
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
    pillActive: root.dockHosted
        ? (root.clipboardPopout ? root.clipboardPopout.shouldBeVisible === true : false)
        : root.shelfOpen

    pillClickAction: () => {
        if (root.dockHosted) {
            root.toggleClipboardPopout();
            return;
        }
        if (root.shelfOpen) {
            PluginService.setGlobalVar(root.pluginId, "open", false);
            return;
        }
        PluginService.setGlobalVar(root.pluginId, "activeScreen", root.focusedScreenName());
        PluginService.setGlobalVar(root.pluginId, "collapsed", false);
        PluginService.setGlobalVar(root.pluginId, "open", true);
    }

    Connections {
        target: PluginService

        function onGlobalVarChanged(changedPluginId, varName) {
            if (changedPluginId !== root.pluginId)
                return;
            if (varName === "open")
                root.shelfOpen = PluginService.getGlobalVar(root.pluginId, "open", false) === true;
        }
    }
}
