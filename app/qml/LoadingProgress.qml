import QtQuick
import QtQuick.Controls

ProgressBar {
    id: bar
    required property Theme theme
    readonly property bool moving: visible && indeterminate && theme.animations
    property real cycle: 0

    implicitHeight: 7
    padding: 0
    background: Rectangle {
        radius: height / 2
        color: bar.theme.raised
    }
    contentItem: Item {
        clip: true
        Rectangle {
            readonly property real travel: bar.cycle + 0.08 * Math.sin(bar.cycle * 2 * Math.PI)
            x: !bar.indeterminate ? 0 : bar.moving ? travel * (parent.width + width) - width : 0
            width: parent.width * (bar.indeterminate ? 0.27 : bar.visualPosition)
            height: parent.height
            radius: height / 2
            color: bar.theme.accent
            Behavior on width {
                enabled: bar.theme.animations && !bar.indeterminate
                NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
            }
        }
    }
    NumberAnimation on cycle {
        from: 0
        to: 1
        duration: 1250
        loops: Animation.Infinite
        running: bar.moving
    }
}
