pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root

    property bool shelfOpen: false
    property string activeScreen: ""
    property bool shelfCollapsed: false
    property bool previewActive: false
    property bool previewOpenedShelf: false
    property bool externalDragActive: false

    function syncPreview() {
        const preview = PluginService.getGlobalVar(root.pluginId, "preview", false) === true;
        if (preview === root.previewActive)
            return;
        root.previewActive = preview;
        if (preview) {
            root.previewOpenedShelf = !root.shelfOpen;
            if (!root.shelfOpen)
                root.openShelfOn(focusedScreenName());
        } else if (root.previewOpenedShelf) {
            root.previewOpenedShelf = false;
            root.closeShelf();
        }
    }

    function refreshGlobals() {
        root.shelfOpen = PluginService.getGlobalVar(root.pluginId, "open", false) === true;
        root.activeScreen = String(PluginService.getGlobalVar(root.pluginId, "activeScreen", "") || "");
        root.shelfCollapsed = PluginService.getGlobalVar(root.pluginId, "collapsed", false) === true;
        root.syncPreview();
    }

    Component.onCompleted: root.refreshGlobals()

    function focusedScreen() {
        if (typeof CompositorService !== "undefined") {
            const screen = CompositorService.getFocusedScreen();
            if (screen)
                return screen;
        }
        const screens = Quickshell.screens || [];
        return screens.length > 0 ? screens[0] : null;
    }

    function focusedScreenName() {
        const screen = focusedScreen();
        return screen && screen.name ? String(screen.name) : "default";
    }

    function ensureActiveScreen() {
        const screens = Quickshell.screens || [];
        const current = PluginService.getGlobalVar(root.pluginId, "activeScreen", "");
        const exists = screens.some(screen => screen && String(screen.name) === String(current));
        if (!exists)
            PluginService.setGlobalVar(root.pluginId, "activeScreen", focusedScreenName());
    }

    function openShelfOn(screenName) {
        const target = String(screenName || "") || focusedScreenName();
        PluginService.setGlobalVar(root.pluginId, "activeScreen", target);
        PluginService.setGlobalVar(root.pluginId, "collapsed", false);
        PluginService.setGlobalVar(root.pluginId, "open", true);
        ensureActiveScreen();
    }

    function openShelf() {
        root.openShelfOn(focusedScreenName());
    }

    function closeShelf() {
        PluginService.setGlobalVar(root.pluginId, "open", false);
    }

    function toggleShelf() {
        if (root.shelfOpen)
            root.closeShelf();
        else
            root.openShelf();
    }

    function setCollapsed(value) {
        PluginService.setGlobalVar(root.pluginId, "collapsed", value === true);
    }

    function beginExternalDrag() {
        if (!root.externalDragActive) {
            const target = focusedScreenName();
            PluginService.setGlobalVar(root.pluginId, "activeScreen", target);
            root.activeScreen = target;
            root.externalDragActive = true;
        }
        externalDragWatchdog.restart();
        return "TRANSFERSHELF_DRAG_BEGIN";
    }

    function endExternalDrag() {
        externalDragWatchdog.stop();
        root.externalDragActive = false;
        return "TRANSFERSHELF_DRAG_END";
    }

    Timer {
        id: externalDragWatchdog
        interval: 30000
        repeat: false
        onTriggered: root.endExternalDrag()
    }

    Connections {
        target: PluginService

        function onGlobalVarChanged(changedPluginId, varName) {
            if (changedPluginId !== root.pluginId)
                return;
            root.refreshGlobals();
            if (varName === "open" && PluginService.getGlobalVar(root.pluginId, "open", false) === true)
                Qt.callLater(root.ensureActiveScreen);
        }
    }

    Variants {
        model: Quickshell.screens || []

        delegate: TransferShelfPanel {
            daemon: root
            pluginId: root.pluginId
            pluginService: root.pluginService
        }
    }

    IpcHandler {
        target: "transferShelf"

        function open(): string {
            root.openShelf();
            return "TRANSFERSHELF_OPENED";
        }

        function close(): string {
            root.closeShelf();
            return "TRANSFERSHELF_CLOSED";
        }

        function toggle(): string {
            if (root.shelfOpen) {
                root.closeShelf();
                return "TRANSFERSHELF_CLOSED";
            }
            root.openShelf();
            return "TRANSFERSHELF_OPENED";
        }

        function collapse(): string {
            root.setCollapsed(true);
            return "TRANSFERSHELF_COLLAPSED";
        }

        function expand(): string {
            root.setCollapsed(false);
            return "TRANSFERSHELF_EXPANDED";
        }

        function dragBegin(): string {
            return root.beginExternalDrag();
        }

        function dragEnd(): string {
            return root.endExternalDrag();
        }

        function state(): string {
            return JSON.stringify({
                "open": root.shelfOpen,
                "activeScreen": root.activeScreen,
                "collapsed": root.shelfCollapsed,
                "preview": root.previewActive,
                "externalDrag": root.externalDragActive,
                "screens": (Quickshell.screens || []).map(screen => screen ? screen.name : "")
            });
        }
    }
}
