import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

CheckBox {
    id: toggle
    required property Theme theme
    property color lineColor: "transparent"
    property bool dashed: false

    spacing: 6
    padding: 7
    hoverEnabled: true
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: 9
        color: toggle.hovered || toggle.down ? toggle.theme.raised : toggle.checked && toggle.lineColor.a === 0
            ? toggle.theme.wash : "transparent"
        border.width: toggle.visualFocus ? 1 : 0
        border.color: toggle.theme.accent
    }

    indicator: Rectangle {
        implicitWidth: 16
        implicitHeight: 16
        x: toggle.leftPadding
        y: (toggle.height - height) / 2
        radius: 4
        color: toggle.checked ? toggle.theme.accent : toggle.theme.surface
        border.color: toggle.checked ? toggle.theme.accent : toggle.theme.muted
        Icon {
            anchors.centerIn: parent
            width: 15
            height: 15
            name: "check"
            color: toggle.theme.accentInk
            opacity: toggle.checked ? 1 : 0
            scale: toggle.theme.expressive && !toggle.checked ? 0.70 : 1
            Behavior on opacity {
                enabled: toggle.theme.refined && toggle.theme.animations
                NumberAnimation { duration: 115; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                enabled: toggle.theme.expressive && toggle.theme.animations
                NumberAnimation { duration: 145; easing.type: Easing.OutCubic }
            }
        }
    }

    contentItem: RowLayout {
        spacing: toggle.spacing
        Item { implicitWidth: toggle.implicitIndicatorWidth }
        Row {
            visible: toggle.lineColor.a > 0
            spacing: 3
            opacity: toggle.checked ? 1 : 0.55
            Repeater {
                model: toggle.dashed ? 3 : 1
                delegate: Rectangle {
                    width: toggle.dashed ? 6 : 24
                    height: 2
                    radius: 1
                    color: toggle.lineColor
                }
            }
        }
        UiText {
            theme: toggle.theme
            text: toggle.text
            color: toggle.checked || toggle.lineColor.a === 0 ? theme.ink : theme.muted
            font.pixelSize: 12
            Layout.fillWidth: true
        }
    }
}
