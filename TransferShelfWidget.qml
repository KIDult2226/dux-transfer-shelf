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

    function focusedScreenName() {
        if (typeof CompositorService !== "undefined") {
            const screen = CompositorService.getFocusedScreen();
            if (screen && screen.name)
                return String(screen.name);
        }
        const screens = Quickshell.screens || [];
        return screens.length > 0 && screens[0].name ? String(screens[0].name) : "default";
    }

    pillIcon: "content_paste"
    pillActive: root.shelfOpen

    pillClickAction: () => {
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
