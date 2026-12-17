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

    horizontalBarPill: Component {
        StyledRect {
            width: root.widgetThickness
            height: root.widgetThickness
            radius: Theme.cornerRadius
            color: root.shelfOpen ? Theme.primaryContainer : Theme.surfaceContainerHigh

            DIcon {
                anchors.centerIn: parent
                name: "content_paste"
                size: root.iconSize
                color: root.shelfOpen ? Theme.primary : Theme.surfaceText
            }
        }
    }

    verticalBarPill: Component {
        StyledRect {
            width: root.widgetThickness
            height: root.widgetThickness
            radius: Theme.cornerRadius
            color: root.shelfOpen ? Theme.primaryContainer : Theme.surfaceContainerHigh

            DIcon {
                anchors.centerIn: parent
                name: "content_paste"
                size: root.iconSize
                color: root.shelfOpen ? Theme.primary : Theme.surfaceText
            }
        }
    }
}
