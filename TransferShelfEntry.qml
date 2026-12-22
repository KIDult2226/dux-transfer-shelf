import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "transfer-logic.js" as Logic

Rectangle {
    id: root

    required property var entry
    required property var panel

    property string thumbSource: ""
    property bool _alive: true
    property bool _hovered: false
    property bool _longReady: false
    property bool _nativeLaunched: false
    property bool _dragTriggered: false
    property bool _holding: false
    property real _holdProgress: 0
    property real _thumbEntryId: -1
    readonly property bool _readyVisual: root._longReady && root.panel && root.panel.dragInProgress === true

    // Image cards use a full-width preview with the true image aspect ratio,
    // capped only by the configurable max height; text/file rows stay compact.
    readonly property var imageInfo: Logic.imageEntryInfo(root.entry)
    readonly property bool imageCard: root.imageInfo.isImage === true
    readonly property real imageMaxWidth: Math.max(72, root.width - Theme.spacingM * 2)
    readonly property real imageHeightLimit: Math.max(40, Number(root.panel && root.panel.imageMaxHeight) > 0 ? Number(root.panel.imageMaxHeight) : 180)
    readonly property real imageInfoHeight: 40
    readonly property real naturalImageWidth: root.imageInfo.width
    readonly property real naturalImageHeight: root.imageInfo.height
    readonly property var imageFit: Logic.fitImageSize(root.naturalImageWidth, root.naturalImageHeight, root.imageMaxWidth, root.imageHeightLimit)
    readonly property real imageDisplayWidth: root.imageFit.width
    readonly property real imageDisplayHeight: root.imageFit.height

    width: root.panel ? root.panel.rowWidth : 0
    height: root.imageCard
        ? (Theme.spacingS + root.imageDisplayHeight + Theme.spacingS + root.imageInfoHeight + Theme.spacingS)
        : 60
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

    Accessible.name: root.imageCard
        ? root.imageInfo.fileName
        : (root.entry ? (root.entry.preview || root.entry.mimeType || I18n.trFor("transferShelf", "Clipboard entry")) : "")
    Accessible.role: Accessible.ListItem

    function loadThumb() {
        root.thumbSource = "";
        if (!root.entry || !root.panel) {
            root._thumbEntryId = -1;
            return;
        }
        root._thumbEntryId = root.entry.id;
        if (!root.imageCard)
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

    function anchorFor(point) {
        let anchor = Qt.point(point.scenePosition.x, point.scenePosition.y);
        if (root.panel && root.panel.isOverlayWindow !== true) {
            try {
                anchor = root.mapToItem(root.panel, point.position.x, point.position.y);
            } catch (error) {}
        }
        return anchor;
    }

    function moveGhostTo(point) {
        if (!root._longReady || !root.panel || root.panel.dragInProgress !== true)
            return;
        if (root.panel.moveEntryDragAnchor)
            root.panel.moveEntryDragAnchor(root.entry, root.anchorFor(point));
    }

    function resetPressVisual() {
        holdPrefetchTimer.stop();
        holdProgressAnim.stop();
        root._holding = false;
        root._holdProgress = 0;
    }

    // Dux Files' touch arbitration: while unarmed the DragHandler stays passive
    // with a huge threshold so the ListView Flickable owns normal scrolling.
    // TapHandler arms the drag on long press; the next 3 logical px (below the
    // Flickable's ~10 px threshold) lets DragHandler take over and launch the
    // native drag. This prevents the list from stealing slow small finger steps.
    TapHandler {
        id: tap

        acceptedButtons: Qt.LeftButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
        longPressThreshold: root.panel ? Math.max(0.15, Number(root.panel.longPressMs) / 1000) : 0.25

        onPressedChanged: {
            if (pressed) {
                root._longReady = false;
                root._nativeLaunched = false;
                root._dragTriggered = false;
                root._holding = true;
                root._holdProgress = 0;
                holdProgressAnim.restart();
                holdPrefetchTimer.restart();
                return;
            }
            const wasLongReady = root._longReady;
            const wasNative = root._nativeLaunched;
            root.resetPressVisual();
            if (entryDragHandler.active) {
                // The pointer ended during a DragHandler-owned gesture; its
                // activeChanged handler performs the cleanup below.
                root._longReady = false;
                return;
            }
            root._longReady = false;
            root._nativeLaunched = false;
            if (wasNative || wasLongReady) {
                if (root.panel && root.panel.abortEntryDrag)
                    root.panel.abortEntryDrag(root.entry);
            } else if (root.panel && root.panel.discardPreparedDrag) {
                root.panel.discardPreparedDrag(root.entry);
            }
        }

        onCanceled: {
            const wasLongReady = root._longReady;
            root.resetPressVisual();
            if (!entryDragHandler.active && !root._nativeLaunched) {
                root._longReady = false;
                if (wasLongReady) {
                    if (root.panel && root.panel.abortEntryDrag)
                        root.panel.abortEntryDrag(root.entry);
                } else if (root.panel && root.panel.discardPreparedDrag) {
                    root.panel.discardPreparedDrag(root.entry);
                }
            }
        }

        onPointChanged: {
            if (pressed && root._longReady)
                root.moveGhostTo(point);
        }

        onLongPressed: {
            root._longReady = true;
            root._holdProgress = 1;
            root._dragTriggered = true;
            holdProgressAnim.stop();
            holdPrefetchTimer.stop();
            if (root.panel && root.panel.prefetchEntryDrag)
                root.panel.prefetchEntryDrag(root.entry);
            const anchor = root.anchorFor(point);
            if (root.panel)
                root.panel.beginEntryDrag(root.entry, anchor, root.thumbSource);
        }

        onTapped: {
            if (root._dragTriggered) {
                root._dragTriggered = false;
                return;
            }
            root.panel.activateEntry(root.entry);
        }
    }

    DragHandler {
        id: entryDragHandler

        target: null
        acceptedButtons: Qt.LeftButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
        dragThreshold: root._longReady ? 3 : 32767
        grabPermissions: root._longReady
            ? (PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything)
            : PointerHandler.ApprovesTakeOverByAnything

        onActiveChanged: {
            if (active) {
                if (!root._longReady || root._nativeLaunched)
                    return;
                root._nativeLaunched = true;
                if (root.panel && root.panel.requestEntryDrag)
                    root.panel.requestEntryDrag(root.entry);
                return;
            }
            if (root._nativeLaunched) {
                if (root.panel && root.panel.abortEntryDrag)
                    root.panel.abortEntryDrag(root.entry);
                root._nativeLaunched = false;
                root._longReady = false;
            }
            root.resetPressVisual();
        }

        onCanceled: {
            if (root._nativeLaunched && root.panel && root.panel.abortEntryDrag)
                root.panel.abortEntryDrag(root.entry);
            root._nativeLaunched = false;
            root._longReady = false;
            root.resetPressVisual();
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

    // Start exporting/decoding the drag payload while the finger is still
    // building up to the long-press threshold. Image exports and base64 reads
    // take longer than text; without this head start the drag can only launch
    // after the finger has already moved or lifted.
    Timer {
        id: holdPrefetchTimer
        interval: root.panel ? Math.max(30, Math.min(90, Math.round(root.panel.longPressMs * 0.3))) : 75
        repeat: false

        onTriggered: {
            if (root._holding && !root._longReady && root.panel && root.panel.prefetchEntryDrag) {
                root.panel.prefetchEntryDrag(root.entry);
                return;
            }
            if (root._holding && !root._longReady) {
                // Keep the fallback timer running when the gesture hasn't
                // reached the threshold yet.
                restart();
            }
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


    // ── Compact thumbnail (text / HTML / ordinary files) ──────────────────
    Rectangle {
        id: thumb

        visible: !root.imageCard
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

    // ── Full image preview (true aspect ratio, bounded by Image max height) ─
    Item {
        id: imageArea
        visible: root.imageCard
        x: Math.round((root.width - root.imageDisplayWidth) / 2)
        y: Theme.spacingS
        width: root.imageDisplayWidth
        height: root.imageDisplayHeight

        Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadiusS
            color: Theme.chipSurfaceNested
            border.width: 1
            border.color: Theme.outlineMedium
            visible: !imageItem.visible
        }

        Image {
            id: imageItem

            anchors.fill: parent
            source: root.thumbSource
            sourceSize.width: Math.max(1, Math.round(root.imageDisplayWidth * 2))
            sourceSize.height: Math.max(1, Math.round(root.imageDisplayHeight * 2))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
            visible: root.thumbSource !== "" && status === Image.Ready
        }

        DIcon {
            anchors.centerIn: parent
            visible: !imageItem.visible
            name: "image"
            size: 24
            color: Theme.primary
        }
    }

    // Filename below the image, with size/MIME/dimensions underneath.
    Item {
        id: imageInfoRow
        visible: root.imageCard
        x: Theme.spacingM
        y: Theme.spacingS + root.imageDisplayHeight + Theme.spacingS
        width: Math.max(0, root.width - Theme.spacingM * 2)
        height: root.imageInfoHeight
    }

    Column {
        id: imageInfoColumn
        visible: root.imageCard
        x: Theme.spacingM
        y: imageInfoRow.y + (imageInfoRow.height - height) / 2
        width: Math.max(0, actionsHost.x - x - Theme.spacingS)
        spacing: 2

        StyledText {
            width: parent.width
            text: root.imageInfo.fileName || ""
            color: Theme.surfaceText
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            maximumLineCount: 1
            elide: Text.ElideMiddle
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

    // Action buttons: vertically centered on compact rows and aligned with
    // the filename row on image cards.
    Item {
        id: actionsHost
        z: 2
        width: actions.implicitWidth
        height: Math.max(26, actions.implicitHeight)
        x: root.width - width - Theme.spacingXS
        y: root.imageCard
            ? imageInfoRow.y + (imageInfoRow.height - height) / 2
            : (root.height - height) / 2

        Row {
            id: actions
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
    }

    Column {
        visible: !root.imageCard
        anchors.left: thumb.right
        anchors.leftMargin: Theme.spacingS
        anchors.right: actionsHost.left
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
