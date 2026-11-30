import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    required property Theme theme
    required property var toolbox
    required property int target
    required property bool fastMode
    readonly property var devices: panel.toolbox.deviceInfo
    signal confirmStart
    signal changeFastMode(bool enabled)

    implicitHeight: content.implicitHeight + 38
    color: panel.theme.surface
    border.color: panel.theme.line
    radius: 14

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 19
        spacing: 11

        UiText {
            theme: panel.theme
            text: "MuMu 刷取"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
        }
        UiText {
            theme: panel.theme
            text: "国服 · 1280 × 720 · 240 DPI · 咖啡馆大厅。开始前请在模拟器中登录游戏。"
            color: theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        MumuPicker {
            theme: panel.theme
            toolbox: panel.toolbox
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            visible: panel.devices.choices.length > 0
            spacing: 9
            Switch {
                checked: panel.fastMode
                text: "快速刷取"
                palette.windowText: panel.theme.ink
                onToggled: panel.changeFastMode(checked)
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                objectName: "openBookmarkConfirmation"
                theme: panel.theme
                text: "确认真实刷取"
                appearance: "primary"
                endGlyph: "arrow"
                enabled: panel.devices.selected >= 0 && panel.target > 0
                onClicked: confirmation.open()
            }
        }
    }

    ConfirmationDialog {
        id: confirmation
        objectName: "bookmarkConfirmation"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 460
        title: "确认真实刷取"
        palette.window: panel.theme.surface
        palette.windowText: panel.theme.ink

        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: panel.confirmStart()

        body: [
            UiText {
                theme: panel.theme
                text: "MuMu 实例 " + panel.devices.selected + " · " + panel.target + " 次"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "预计消耗 " + panel.toolbox.estimatedSkystones(panel.target)
                      + " 天空石，购买书签和奖牌会另外消耗金币。助手会按需启动模拟器和游戏，并在恢复时尝试重启游戏。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: panel.fastMode ? "模式：快速刷取" : "模式：普通兼容"
                color: theme.muted
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            ActionButton {
                id: cancel
                objectName: "cancelBookmarkButton"
                theme: panel.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: confirmation.reject()
            }
            ActionButton {
                objectName: "confirmBookmarkButton"
                theme: panel.theme
                text: "开始真实刷取"
                appearance: "primary"
                enabled: panel.devices.selected >= 0 && panel.target > 0
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
