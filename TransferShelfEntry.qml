import QtQuick
import qs.Common
import qs.DCommon.Widgets

Rectangle {
    id: root

    required property var entry
    required property var panel

    property string thumbSource: ""
    property bool _alive: true
    property bool _hovered: false
    property bool _longReady: false
    property bool _dragTriggered: false
    property bool _holding: false
    property real _holdProgress: 0
    property point _pressScene: Qt.point(0, 0)
    property real _thumbEntryId: -1
    readonly property bool _readyVisual: root._longReady && root.panel && root.panel.dragInProgress === true

    width: root.panel ? root.panel.rowWidth : 0
    height: 60
    radius: Theme.cornerRadiusM
    color: root._readyVisual
        ? Theme.withAlpha(Theme.primary, 0.18)
        : root._holding
            ? Theme.withAlpha(Theme.primary, 0.16 * root._holdProgress)
            : root._hovered ? Theme.chipSurface : "transparent"
    border.width: root._readyVisual ? 2 : (root._holding ? 1 : (root._hovered ? 1 : 0))
    border.color: root._readyVisual ? Theme.primary : (root._holding ? Theme.withAlpha(Theme.primary, 0.65) : Theme.outlineMedium)
    scale: root._readyVisual ? 1.035 : (root._holding ? 1 + 0.025 * root._holdProgress : 1)

    Behavior on color {
        enabled: !Theme.reduceMotion
        ColorAnimation { duration: 150 }
    }
    Behavior on border.width {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 150 }
    }
    Behavior on border.color {
        enabled: !Theme.reduceMotion
        ColorAnimation { duration: 150 }
    }
    Behavior on scale {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    Accessible.name: root.entry ? (root.entry.preview || root.entry.mimeType || I18n.trFor("transferShelf", "Clipboard entry")) : ""
    Accessible.role: Accessible.ListItem

    function loadThumb() {
        root.thumbSource = "";
        if (!root.entry || !root.panel) {
            root._thumbEntryId = -1;
            return;
        }
        root._thumbEntryId = root.entry.id;
        if (root.entry.kind !== "image")
            return;
        const requestedId = root.entry.id;
        root.panel.requestThumbnail(root.entry, function (url) {
            if (!root._alive || root._thumbEntryId !== requestedId)
                return;
            root.thumbSource = url || "";
        });
    }

    Component.onCompleted: root.loadThumb()
    Component.onDestruction: root._alive = false
    onEntryChanged: root.loadThumb()

    HoverHandler {
        id: hover
        onHoveredChanged: root._hovered = hover.hovered
    }

    TapHandler {
        id: tap

        acceptedButtons: Qt.LeftButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad

        onTapped: {
            if (root._dragTriggered) {
                root._dragTriggered = false;
                return;
            }
            root.panel.activateEntry(root.entry);
        }
    }

    // Long press (mouse and touch) arms the drag-out gesture. Releasing or
    // scrolling before the threshold cancels it; after the threshold the panel
    // builds the MIME payload and runs DDragLauncher.
    PointHandler {
        id: hold

        acceptedButtons: Qt.LeftButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad

        onActiveChanged: {
            if (active) {
                root._longReady = false;
                root._dragTriggered = false;
                root._holding = true;
                root._holdProgress = 0;
                root._pressScene = point.scenePosition;
                holdProgressAnim.restart();
                holdTimer.restart();
            } else {
                holdTimer.stop();
                holdProgressAnim.stop();
                root._holding = false;
                root._holdProgress = 0;
            }
        }

        onPointChanged: {
            if (!active || root._longReady)
                return;
            const dx = point.scenePosition.x - root._pressScene.x;
            const dy = point.scenePosition.y - root._pressScene.y;
            if (Math.hypot(dx, dy) > 24) {
                holdTimer.stop();
                holdProgressAnim.stop();
                root._holding = false;
                root._holdProgress = 0;
            }
        }
    }

    NumberAnimation {
        id: holdProgressAnim

        target: root
        property: "_holdProgress"
        from: 0
        to: 1
        duration: root.panel ? root.panel.longPressMs : 250
        easing.type: Easing.OutCubic
    }

    Timer {
        id: holdTimer

        interval: root.panel ? root.panel.longPressMs : 250
        repeat: false

        onTriggered: {
            if (!hold.active || root._longReady)
                return;
            if (ListView.view && ListView.view.moving)
                return;
            root._longReady = true;
            root._holdProgress = 1;
            root._dragTriggered = true;
            root.panel.beginEntryDrag(root.entry);
        }
    }

    Rectangle {
        id: holdProgressBar
        anchors.left: parent.left
        anchors.leftMargin: Theme.spacingM
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 3
        height: 2
        width: Math.max(0, (root.width - Theme.spacingM * 2) * root._holdProgress)
        radius: 1
        visible: root._holding && !root._longReady
        opacity: visible ? 0.9 : 0
        color: Theme.primary
        Behavior on opacity {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 120 }
        }
    }

    Rectangle {
        id: thumb

        anchors.left: parent.left
        anchors.leftMargin: Theme.spacingS
        anchors.verticalCenter: parent.verticalCenter
        width: 42
        height: 42
        radius: Theme.cornerRadiusS
        color: Theme.chipSurfaceNested
        clip: true

        Image {
            id: thumbImage

            anchors.fill: parent
            anchors.margins: 2
            visible: root.entry.kind === "image" && root.thumbSource !== "" && status === Image.Ready
            source: root.thumbSource
            sourceSize.width: 96
            sourceSize.height: 96
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
        }

        DIcon {
            anchors.centerIn: parent
            visible: !thumbImage.visible
            name: root.entry.kind === "image" ? "image" : root.entry.kind === "files" ? "folder" : root.entry.kind === "html" ? "code" : "notes"
            size: 20
            color: Theme.primary
        }
    }

    Row {
        id: actions

        anchors.right: parent.right
        anchors.rightMargin: Theme.spacingXS
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        TransferShelfIconButton {
            buttonSize: 26
            iconSize: 16
            iconName: "push_pin"
            filled: root.entry.pinned
            active: root.entry.pinned
            tooltipText: root.entry.pinned ? I18n.trFor("transferShelf", "Unpin") : I18n.trFor("transferShelf", "Pin")
            onClicked: {
                if (root.entry.pinned)
                    root.panel.unpinEntry(root.entry);
                else
                    root.panel.pinEntry(root.entry);
            }
        }

        TransferShelfIconButton {
            buttonSize: 26
            iconSize: 16
            iconName: "content_copy"
            tooltipText: I18n.trFor("transferShelf", "Copy")
            onClicked: root.panel.copyEntry(root.entry)
        }

        TransferShelfIconButton {
            buttonSize: 26
            iconSize: 16
            iconName: "delete"
            tooltipText: I18n.trFor("transferShelf", "Delete")
            onClicked: root.panel.deleteEntry(root.entry)
        }
    }

    Column {
        anchors.left: thumb.right
        anchors.leftMargin: Theme.spacingS
        anchors.right: actions.left
        anchors.rightMargin: Theme.spacingXS
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        StyledText {
            width: parent.width
            text: root.entry.preview && root.entry.preview.length > 0 ? root.entry.preview : I18n.trFor("transferShelf", "(empty)")
            color: Theme.surfaceText
            font.pixelSize: Theme.fontSizeMedium
            maximumLineCount: 2
            elide: Text.ElideRight
            wrapMode: Text.Wrap
        }

        StyledText {
            width: parent.width
            text: root.panel ? root.panel.entryMetaText(root.entry) : ""
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            maximumLineCount: 1
            elide: Text.ElideRight
        }
    }
}
