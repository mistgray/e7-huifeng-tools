pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: report
    required property Theme theme
    required property var total
    required property real progress
    readonly property bool rated: !!total && total.rated
    readonly property color hue: rated ? total.color : theme.muted
    readonly property color accent: Qt.tint(hue, Qt.alpha(theme.dark ? "white" : "#301d20", theme.dark ? .39 : .24))
    property real pulse: 0
    SequentialAnimation on pulse {
        running: report.visible && report.theme.animations && report.rated
                 && report.theme.luckAccent(report.total.tier) === 2
                 && !!report.Window.window && report.Window.window.visibility !== Window.Minimized
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: 1900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0; duration: 2200; easing.type: Easing.InOutSine }
    }
    component Star: Icon {
        name: "sparkle"; height: width; color: report.accent
        opacity: .55 + .43 * report.pulse; scale: .82 + .28 * report.pulse
    }
    component Copy: UiText { theme: report.theme }
    Item {
        anchors.centerIn: parent; width: 357; height: 340
        scale: Math.min(1,report.width/315,report.height/300)
        AccentGlow {
            anchors.fill: parent; theme: report.theme; tone: report.hue; strength: 1.05
            cornerRadius: 165; lightX: .5; lightY: .5; radiusScale: .70
            opacity: .68 + .30 * report.pulse
        }
        Item {

            anchors.centerIn: parent
            width: 288; height: 288
            readonly property real arrival: 1 - Math.pow(1 - Math.min(1, report.progress * 1.25), 3)
            opacity: arrival
            scale: .91 + .09 * arrival
            Item {
                anchors.fill: parent
                rotation: -12 * (1 - parent.arrival)
                Repeater {
                    model: 2
                    Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: 266 + index * 20; height: width; radius: width / 2
                        color: "transparent"; border.color: Qt.alpha(hue,index ? .19 : .41)
                    }
                }
                Repeater {
                    model: 24
                    Item {
                        required property int index
                        anchors.fill: parent; rotation: index * 15
                        Rectangle {
                            x: 143; y: 3; width: 2; height: index % 3 ? 4 : 9
                            color: Qt.alpha(report.accent, index % 3 ? .31 : .72)
                        }
                    }
                }
            }
            Star { x: 126; y: 33; width: 36 }
            Star { x: 235; y: 33; width: 23 }
            Star { x: 28; y: 228; width: 17 }
            Rectangle { x: 138; y: 236; width: 12; height: 12; rotation: 45; color: accent }
        }
        Copy {
            x: (parent.width - width)/2; y: 86
            text: "本次运势"; font.pixelSize: 16; color: report.theme.muted
        }
        Copy {
            id: tierName
            objectName: "settlementOverallRating"
            x: (parent.width - width)/2; y: 117
            font.bold: true; font.pixelSize: 34
            text: report.rated ? total.tier : "样本过少"
            color: Qt.tint(accent, Qt.alpha(report.theme.dark ? "white" : hue,.24 * report.pulse))
            opacity: Math.min(1, report.progress*1.8)
            scale: .93 + .07 * opacity
        }

        Copy {
            x: (parent.width-width)/2; y: 178
            text: report.rated ? report.total.percentile : "25 刷后评价"
            font.pixelSize: report.rated ? 21 : 15; font.bold: true; color: report.accent
        }
        Rectangle {
            visible: report.rated && report.theme.luckAccent(report.total.tier) > 0 && report.progress > .42 && report.progress < 1
            width: Math.min(48,tierName.width*.45); height: 3; radius: 2; color: report.accent
            x: tierName.x + (report.progress - .42) / .58 * (tierName.width - width)
            y: 169; opacity: Math.sin((report.progress-.42)/.58*Math.PI)
        }
    }
}
