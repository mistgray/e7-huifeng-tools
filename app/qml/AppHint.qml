import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: hint
    objectName: "appHint"
    required property Theme theme
    required property bool active
    property int hoverDelay: 350
    function explain() { pinned.restart() }
    Timer { id: pinned; interval: 6000 }

    visible: parent && parent.visible && (active || pinned.running)
    delay: pinned.running ? 0 : hoverDelay
    margins: 8
    padding: 9
    horizontalPadding: 12
    implicitWidth: Math.min(344, label.implicitWidth + leftPadding + rightPadding)
    implicitHeight: label.implicitHeight + topPadding + bottomPadding
    x: (parent.width - width) / 2
    y: -height - 7
    contentItem: UiText {
        id: label
        objectName: "appHintText"
        theme: hint.theme
        text: hint.text
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
    background: Rectangle {
        color: hint.theme.surface
        border.color: hint.theme.titlebarLine
        radius: 9
    }
}
