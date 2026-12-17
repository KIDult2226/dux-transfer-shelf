import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "transferShelf"

    StyledText {
        width: parent.width
        text: I18n.trFor("transferShelf", "Transfer Shelf uses the built-in DMS clipboard. Open it with `dms ipc call transferShelf open|toggle|close` (or bind a compositor shortcut), click the bar pill, or drag by the header.")
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    SliderSetting {
        settingKey: "width"
        label: I18n.trFor("transferShelf", "Sidebar width")
        description: I18n.trFor("transferShelf", "Logical pixels. Clamped to fit small screens.")
        defaultValue: 360
        minimum: 260
        maximum: 640
        unit: " px"
    }

    SliderSetting {
        settingKey: "height"
        label: I18n.trFor("transferShelf", "Sidebar height")
        description: I18n.trFor("transferShelf", "Logical pixels. Clamped to fit small screens.")
        defaultValue: 600
        minimum: 320
        maximum: 1000
        unit: " px"
    }

    SliderSetting {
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

    StyledText {
        width: parent.width
        text: I18n.trFor("transferShelf", "DMS clipboard entry limit: 50 MiB (maxEntrySize). Position is saved per screen as normalized coordinates. Drag-and-drop requires a Wayland compositor with layer-shell and data-device support; X11 targets need the xwayland-satellite XDND bridge.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }
}
