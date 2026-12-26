import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: card
    objectName: "gearCheckCard"
    required property Theme theme
    required property var environment
    required property bool hasDevice
    Accessible.name: "检查配置，前往设置"
    hoverEnabled: true
    padding: 22
    implicitHeight: Math.max(306, implicitContentHeight + 44)
    scale: down ? 0.985 : 1
    Behavior on scale { enabled: card.theme.animations; NumberAnimation { duration: 100 } }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: 16
        color: card.hovered ? Qt.tint(card.theme.surface, Qt.alpha(card.theme.accent, 0.05)) : card.theme.surface
        border.color: card.hovered || card.visualFocus ? card.theme.accent : card.theme.line
        Behavior on color { enabled: card.theme.animations; ColorAnimation { duration: 140 } }
    }
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            UiText {
                theme: card.theme
                text: "检查配置"
                font.pixelSize: 19
                font.weight: Font.Bold
                Layout.fillWidth: true
            }
            UiText { theme: card.theme; text: "去设置"; color: theme.accent }
            Icon { name: "arrow"; color: card.theme.accent }
        }
        Repeater {
            model: [{name: "MuMu 实例", state: card.hasDevice ? "ready" : "missing",
                     status: card.hasDevice ? "已就绪" : "未选择"}].concat(card.environment.items)
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Rectangle {
                    implicitWidth: 7
                    implicitHeight: 7
                    radius: 4
                    color: modelData.state === "ready" ? card.theme.success : card.theme.logWarning
                }
                UiText { theme: card.theme; text: modelData.name; Layout.fillWidth: true }
                UiText {
                    theme: card.theme
                    text: modelData.status
                    color: modelData.state === "ready" ? theme.success : theme.muted
                    font.pixelSize: 13
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: card.theme.line }
        UiText {
            theme: card.theme
            text: "已有 Gear 文件？可直接在下方评分。"
            color: theme.muted
            font.pixelSize: 13
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }
}
