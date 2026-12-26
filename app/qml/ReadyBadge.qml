import QtQuick

Rectangle {
    id: badge
    required property Theme theme
    implicitWidth: content.implicitWidth + 14
    implicitHeight: 21
    radius: height / 2
    color: Qt.alpha(theme.success, theme.dark ? .14 : .08)

    Row {
        id: content
        anchors.centerIn: parent
        spacing: 3

        Icon {
            name: "check"
            color: badge.theme.success
            width: 13
            height: 13
            anchors.verticalCenter: parent.verticalCenter
        }
        UiText {
            theme: badge.theme
            text: "路径有效"
            color: badge.theme.success
            font.pixelSize: 12
        }
    }
}
