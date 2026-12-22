pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "transferShelf"
    readonly property bool shelfPopoutOpen: shelfPopout.shouldBeVisible === true

    function showShelfPopout() {
        if (!root.surfaceLive)
            return false;
        // pillAnchor() gives this widget's real bar/dock position. Strip the
        // host's widgetExpansion flag only for this positioning call so
        // DPopout keeps that geometry instead of re-anchoring a dock widget
        // to the primary bar; top bars then open downward and docks upward.
        const anchor = root.pillAnchor();
        if (!anchor || !anchor.trigger || !anchor.screen)
            return false;
        const anchorConfig = Object.assign({}, anchor.config || {});
        delete anchorConfig.widgetExpansion;
        shelfPopout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width,
            anchor.section || root.section || "center", anchor.screen,
            anchor.position, anchor.thickness, anchor.spacing, anchorConfig, root);
        PopoutManager.requestPopout(shelfPopout, undefined, "transferShelf:shelf:" + root.popoutTriggerId);
        return true;
    }

    function toggleShelfPopout() {
        root.showShelfPopout();
    }

    function closeShelfPopout() {
        if (shelfPopout.shouldBeVisible)
            shelfPopout.close();
    }

    pillIcon: "content_paste"
    pillActive: root.shelfPopoutOpen

    pillClickAction: () => {
        root.toggleShelfPopout();
    }

    // Transfer Shelf rendered as an anchored DPopout (standard popout surface,
    // blur, motion and outside-click dismissal) instead of the side overlay.
    PluginPopout {
        id: shelfPopout
        pluginId: root.pluginId
        contentWidth: 430
        contentHeight: 560
        pluginContent: shelfPopupComponent
    }

    Component {
        id: shelfPopupComponent

        TransferShelfPopup {
            popupOpen: root.shelfPopoutOpen
            pluginId: root.pluginId
            dragHost: shelfPopout
            onCloseRequested: root.closeShelfPopout()
        }
    }
}
