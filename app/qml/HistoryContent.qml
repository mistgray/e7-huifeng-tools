import QtQuick
import QtQuick.Layouts

RowLayout {
    id: section
    required property Theme theme
    readonly property bool moving: motion.running

    function enter(direction) {
        if (!theme.animations)
            return
        offset.x = direction * Math.min(17, width * 0.025)
        opacity = 0.68
        motion.start()
    }

    transform: Translate { id: offset }

    ParallelAnimation {
        id: motion
        NumberAnimation {
            target: offset
            property: "x"
            to: 0
            duration: 235
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: section
            property: "opacity"
            to: 1
            duration: 170
            easing.type: Easing.OutCubic
        }
    }
}
