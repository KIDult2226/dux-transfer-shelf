import QtQuick
import qs.Common
import qs.DCommon.Widgets

Rectangle {
    id: root

    property string iconName: ""
    property string tooltipText: ""
    property bool active: false
    property bool filled: false
    property int buttonSize: 28
    property int iconSize: 18

    signal clicked()

    implicitWidth: buttonSize
    implicitHeight: buttonSize
    width: buttonSize
    height: buttonSize
    radius: Math.min(width, height) / 2
    color: mouse.pressed ? Theme.primaryPressed : mouse.containsMouse ? Theme.surfaceHover : "transparent"
    opacity: enabled ? 1 : 0.38

    Accessible.name: root.tooltipText
    Accessible.role: Accessible.Button

    DIcon {
        anchors.centerIn: parent
        name: root.iconName
        size: root.iconSize
        filled: root.filled
        color: root.active ? Theme.primary : Theme.surfaceText
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
