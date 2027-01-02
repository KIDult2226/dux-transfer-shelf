import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import qs.Services
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "transferShelf"

    property var pageHost: null
    property string previewToken: ""
    readonly property bool pageIsActive: pageHost ? pageHost["pageActive"] === true : false
    readonly property color edgeHandleEffectiveColor: edgeHandleFollowThemeToggle.value ? Theme.primary : edgeColorSetting.value

    function syncPreview(active) {
        if (previewToken === "")
            return;
        let clients = PluginService.getGlobalVar("transferShelf", "previewClients", []);
        if (!Array.isArray(clients))
            clients = [];
        const index = clients.indexOf(previewToken);
        if (active && index < 0)
            clients.push(previewToken);
        else if (!active && index >= 0)
            clients.splice(index, 1);
        else
            return;
        PluginService.setGlobalVar("transferShelf", "previewClients", clients);
        PluginService.setGlobalVar("transferShelf", "preview", clients.length > 0);
    }

    Component.onCompleted: {
        previewToken = String(Date.now()) + "-" + String(Math.random()).slice(2, 10);
        let p = root.parent;
        while (p && !("pageActive" in p))
            p = p.parent;
        pageHost = p;
        syncPreview(root.pageIsActive);
    }
    Component.onDestruction: syncPreview(false)
    onPageIsActiveChanged: syncPreview(root.pageIsActive)

    StyledText {
        width: parent.width
        text: I18n.trFor("transferShelf", "Transfer Shelf uses the built-in DMS clipboard. Open it from the bar pill, the screen-edge swipe handle, or `dms ipc call transferShelf open|toggle|close` (or bind a compositor shortcut). Drag the header to move it.")
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    // ── Live preview ────────────────────────────────────────────────────────
    Rectangle {
        id: previewFrame
        width: parent.width
        height: 166
        radius: Theme.cornerRadiusL
        color: Theme.surfaceContainerLow
        border.width: 1
        border.color: Theme.outlineMedium
        clip: true

        StyledText {
            id: previewTitle
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingM
            anchors.top: parent.top
            anchors.topMargin: Theme.spacingS
            text: I18n.trFor("transferShelf", "Live preview")
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
        }

        Rectangle {
            id: previewScreen
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: previewTitle.bottom
            anchors.bottom: previewFooter.top
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            anchors.topMargin: Theme.spacingXS
            anchors.bottomMargin: Theme.spacingXS
            radius: Theme.cornerRadiusM
            color: Theme.surfaceContainer
            border.width: 1
            border.color: Theme.outlineMedium
            clip: true

            readonly property real frameScale: Math.max(0.12, Math.min(
                0.26,
                Math.min((width * 0.5) / Math.max(1, widthSlider.value),
                         (height * 0.84) / Math.max(1, heightSlider.value))))

            // Faint desktop hints behind the preview card.
            Column {
                anchors.left: parent.left
                anchors.leftMargin: Theme.spacingM
                anchors.top: parent.top
                anchors.topMargin: Theme.spacingM
                spacing: 6
                opacity: 0.5

                Repeater {
                    model: 4
                    delegate: Rectangle {
                        required property int index
                        width: 44 + (index % 2) * 22
                        height: 6
                        radius: 3
                        color: Theme.surfaceVariantText
                        opacity: 0.45
                    }
                }
            }

            // Shelf frame preview.
            Rectangle {
                id: previewCard
                width: Math.max(26, widthSlider.value * previewScreen.frameScale)
                height: Math.max(34, heightSlider.value * previewScreen.frameScale)
                x: Math.max(2, previewScreen.width - width - Math.max(2, marginSlider.value * previewScreen.frameScale))
                y: Math.max(2, (previewScreen.height - height) / 2)
                radius: Math.max(4, Theme.cornerRadiusM * previewScreen.frameScale * 3)
                color: Theme.withAlpha(Theme.floatingWindowSurface, 0.96)
                border.width: 1
                border.color: Theme.withAlpha(Theme.primary, 0.55)

                Behavior on width {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on x {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    x: 4
                    y: 4
                    width: Math.max(8, parent.width - 8)
                    height: 5
                    radius: 2
                    color: Theme.withAlpha(Theme.primary, 0.55)
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 13
                    anchors.leftMargin: 5
                    anchors.rightMargin: 5
                    spacing: 4

                    Repeater {
                        model: 2
                        delegate: Rectangle {
                            required property int index
                            width: parent.width
                            height: 4
                            radius: 2
                            color: Theme.withAlpha(Theme.surfaceText, index === 0 ? 0.35 : 0.18)
                        }
                    }
                }
            }

            // Edge handle preview (uses live colour, opacity, width and height).
            Rectangle {
                id: previewHandle
                width: Math.max(5, edgeWidthSlider.value * previewScreen.frameScale)
                height: Math.max(18, edgeHeightSlider.value * previewScreen.frameScale)
                x: edgeSideSetting.value === "left"
                    ? Math.min(Math.max(0, previewScreen.width - width), Math.max(0, edgeOffsetSlider.value * previewScreen.frameScale))
                    : Math.max(0, previewScreen.width - width - Math.max(0, edgeOffsetSlider.value * previewScreen.frameScale))
                y: Math.max(2, Math.min(previewScreen.height - height - 2,
                    2 + Math.max(0, previewScreen.height - height - 4) * edgeVerticalSlider.value / 100))
                radius: Math.min(width, height) / 2
                color: Theme.withAlpha(root.edgeHandleEffectiveColor, edgeOpacitySlider.value / 100)
                border.width: 1
                border.color: Theme.withAlpha(root.edgeHandleEffectiveColor, Math.min(1, edgeOpacitySlider.value / 100 + 0.2))
                opacity: edgeHandleEnabledToggle.value ? 1 : 0.22
                scale: edgeHandleEnabledToggle.value ? 1 : 0.88

                Behavior on width {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    enabled: !Theme.reduceMotion
                    ColorAnimation { duration: 160 }
                }
                Behavior on opacity {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 160 }
                }
                Behavior on scale {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(2, parent.width - 4)
                    height: Math.max(8, parent.height - 8)
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.withAlpha(root.edgeHandleEffectiveColor.hslLightness > 0.55 ? "#1b1b1f" : "#ffffff", 0.35)
                    visible: parent.width >= 8
                }
            }
        }

        StyledText {
            id: previewFooter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.spacingM
            anchors.rightMargin: Theme.spacingM
            anchors.bottomMargin: Theme.spacingS
            height: 30
            verticalAlignment: Text.AlignVCenter
            text: I18n.trFor("transferShelf", "Shelf %1 × %2 px · Handle W%3 L%4 · Edge offset %5 px · Opacity %6%")
                .arg(widthSlider.value).arg(heightSlider.value)
                .arg(edgeWidthSlider.value).arg(edgeHeightSlider.value)
                .arg(edgeOffsetSlider.value).arg(edgeOpacitySlider.value)
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            elide: Text.ElideRight
        }
    }

    // ── Edge swipe handle ───────────────────────────────────────────────────
    ToggleSetting {
        id: edgeHandleEnabledToggle
        settingKey: "edgeHandleEnabled"
        label: I18n.trFor("transferShelf", "Screen-edge swipe handle")
        description: I18n.trFor("transferShelf", "Keep a handle on the screen edge when the shelf is closed or collapsed. Click it or swipe inward to open the shelf; drag text, files or images onto it to spring-open and store.")
        defaultValue: true
    }

    SelectionSetting {
        id: edgeSideSetting
        settingKey: "edgeHandleSide"
        label: I18n.trFor("transferShelf", "Handle side")
        description: I18n.trFor("transferShelf", "Choose which screen edge shows the closed handle. Follow shelf side moves it with the shelf card; Left or Right pins it to that edge. Opening from a pinned handle aligns the shelf to that side.")
        defaultValue: "auto"
        options: [
            {
                "value": "auto",
                "label": I18n.trFor("transferShelf", "Follow shelf side")
            },
            {
                "value": "left",
                "label": I18n.trFor("transferShelf", "Left")
            },
            {
                "value": "right",
                "label": I18n.trFor("transferShelf", "Right")
            }
        ]
    }

    SliderSetting {
        id: edgeVerticalSlider
        settingKey: "edgeHandleVertical"
        label: I18n.trFor("transferShelf", "Handle vertical position")
        description: I18n.trFor("transferShelf", "0% is the top edge, 50% the center, 100% the bottom edge. Moves the closed handle independently of the shelf card.")
        defaultValue: 50
        minimum: 0
        maximum: 100
        unit: " %"
    }

    SliderSetting {
        id: edgeOffsetSlider
        settingKey: "edgeHandleOffset"
        label: I18n.trFor("transferShelf", "Handle edge offset")
        description: I18n.trFor("transferShelf", "Distance from the physical screen edge in logical pixels. 0 keeps the handle flush at the edge; the overlay layer takes priority over edge swipes.")
        defaultValue: 0
        minimum: 0
        maximum: 64
        unit: " px"
    }

    SliderSetting {
        id: edgeWidthSlider
        settingKey: "edgeHandleWidth"
        label: I18n.trFor("transferShelf", "Handle thickness (width)")
        description: I18n.trFor("transferShelf", "Logical pixels across the screen edge. The overlay layer takes priority over compositor edge gestures.")
        defaultValue: 30
        minimum: 12
        maximum: 64
        unit: " px"
    }

    SliderSetting {
        id: edgeHeightSlider
        settingKey: "edgeHandleHeight"
        label: I18n.trFor("transferShelf", "Handle length (height)")
        description: I18n.trFor("transferShelf", "Logical pixels along the screen edge.")
        defaultValue: 112
        minimum: 48
        maximum: 320
        unit: " px"
    }

    ToggleSetting {
        id: edgeHandleFollowThemeToggle
        settingKey: "edgeHandleFollowTheme"
        label: I18n.trFor("transferShelf", "Follow theme color")
        description: I18n.trFor("transferShelf", "Use the live Dux/matugen primary color for the edge handle. Turn off to choose a fixed color.")
        defaultValue: true
    }

    ColorSetting {
        id: edgeColorSetting
        settingKey: "edgeHandleColor"
        label: I18n.trFor("transferShelf", "Edge handle color")
        description: I18n.trFor("transferShelf", "Fill color of the closed/collapsed edge handle.")
        defaultValue: Theme.primary
        enabled: !edgeHandleFollowThemeToggle.value
        opacity: enabled ? 1 : 0.5
    }

    SliderSetting {
        id: edgeOpacitySlider
        settingKey: "edgeHandleOpacity"
        label: I18n.trFor("transferShelf", "Edge handle opacity")
        description: I18n.trFor("transferShelf", "Opacity percentage of the edge handle fill; hover and swipe feedback stay visible.")
        defaultValue: 85
        minimum: 15
        maximum: 100
        unit: " %"
    }

    ToggleSetting {
        id: edgeFullscreenTransparentToggle
        settingKey: "edgeHandleFullscreenTransparent"
        label: I18n.trFor("transferShelf", "Transparent handle in fullscreen")
        description: I18n.trFor("transferShelf", "When a fullscreen window is present on the screen, smoothly fade the edge handle to 100% transparency so it does not obstruct fullscreen content; leaving fullscreen restores the opacity set above.")
        defaultValue: true
    }

    ToggleSetting {
        id: edgeFullscreenDoubleSwipeToggle
        settingKey: "edgeHandleFullscreenDoubleSwipe"
        label: I18n.trFor("transferShelf", "Require double swipe in fullscreen")
        description: I18n.trFor("transferShelf", "While a fullscreen window is active, require two inward swipes within 2 seconds to open the shelf from the edge handle, showing a gesture notification after the first swipe to prevent accidental triggers.")
        defaultValue: true
    }

    // ── Shelf geometry ──────────────────────────────────────────────────────
    SliderSetting {
        id: widthSlider
        settingKey: "width"
        label: I18n.trFor("transferShelf", "Sidebar width")
        description: I18n.trFor("transferShelf", "Logical pixels. Clamped to fit small screens.")
        defaultValue: 360
        minimum: 260
        maximum: 640
        unit: " px"
    }

    SliderSetting {
        id: heightSlider
        settingKey: "height"
        label: I18n.trFor("transferShelf", "Sidebar height")
        description: I18n.trFor("transferShelf", "Logical pixels. Clamped to fit small screens.")
        defaultValue: 600
        minimum: 320
        maximum: 1000
        unit: " px"
    }

    SliderSetting {
        id: marginSlider
        settingKey: "margin"
        label: I18n.trFor("transferShelf", "Screen margin")
        description: I18n.trFor("transferShelf", "Minimum distance from screen edges when clamped or restored.")
        defaultValue: 16
        minimum: 0
        maximum: 64
        unit: " px"
    }

    ToggleSetting {
        settingKey: "copyOnly"
        label: I18n.trFor("transferShelf", "Copy only (never send paste keystroke)")
        description: I18n.trFor("transferShelf", "When off, clicking an entry copies it and then asks DMS to send Ctrl+V to the focused app. Pasting is skipped automatically if the backend reports paste support is unavailable.")
        defaultValue: false
    }

    SliderSetting {
        settingKey: "longPressMs"
        label: I18n.trFor("transferShelf", "Drag long-press threshold")
        description: I18n.trFor("transferShelf", "Hold an entry this long with mouse or touch to start dragging it out.")
        defaultValue: 250
        minimum: 150
        maximum: 700
        unit: " ms"
    }

    SliderSetting {
        settingKey: "dragImageMaxMiB"
        label: I18n.trFor("transferShelf", "Raw image drag limit")
        description: I18n.trFor("transferShelf", "Images up to this size also offer raw image/* bytes when dragged. Larger images are dragged as file URIs only. Maximum 50 MiB matches DMS maxEntrySize.")
        defaultValue: 16
        minimum: 1
        maximum: 50
        unit: " MiB"
    }

    SliderSetting {
        settingKey: "imageMaxHeight"
        label: I18n.trFor("transferShelf", "Image max height")
        description: I18n.trFor("transferShelf", "Maximum height of an image card in logical pixels. Images keep their true aspect ratio and scale down inside this limit; the filename is shown below the image.")
        defaultValue: 180
        minimum: 60
        maximum: 400
        unit: " px"
    }

    StyledText {
        width: parent.width
        text: I18n.trFor("transferShelf", "DMS clipboard entry limit: 50 MiB (maxEntrySize). Position is saved per screen as normalized coordinates. Drag-and-drop requires a Wayland compositor with layer-shell and data-device support; X11 targets need the xwayland-satellite XDND bridge.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }
}
