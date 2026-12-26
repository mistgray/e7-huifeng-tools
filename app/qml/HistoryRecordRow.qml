import QtQuick
import QtQuick.Controls

AbstractButton {
    id: row
    required property Theme theme
    property bool selected: false
    readonly property bool pointerInside: pointer.hovered

    implicitHeight: 76
    leftPadding: 7
    rightPadding: 7
    topPadding: 6
    bottomPadding: 7
    focusPolicy: Qt.StrongFocus
    Accessible.checkable: selected
    Accessible.checked: selected
    Keys.onReturnPressed: click()
    Keys.onEnterPressed: click()

    HoverHandler {
        id: pointer
        cursorShape: Qt.PointingHandCursor
    }

    background: Item {
        Rectangle {
            objectName: "historyRowHighlight"
            anchors.fill: parent
            anchors.bottomMargin: 1
            radius: 9
            color: row.theme.raised
            opacity: !row.selected && row.down ? 1 : !row.selected && row.pointerInside ? 0.8 : 0
            Behavior on opacity {
                enabled: row.theme.animations
                NumberAnimation { duration: 105; easing.type: Easing.OutCubic }
            }
        }
        Rectangle {
            objectName: "historyRowSelection"
            anchors.fill: parent
            anchors.bottomMargin: 1
            radius: 9
            visible: row.selected
            color: row.theme.wash

            Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: 1
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: 26
                radius: 2
                color: row.theme.accent
            }
        }
        Rectangle {
            visible: row.visualFocus
            anchors.fill: parent
            anchors.bottomMargin: 1
            radius: 9
            color: "transparent"
            border.color: row.theme.accent
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: row.leftPadding
            anchors.rightMargin: row.rightPadding
            height: 1
            color: row.theme.line
        }
    }
}
