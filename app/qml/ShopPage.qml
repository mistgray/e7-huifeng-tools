import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    required property int target
    required property string customText
    required property string simulationText
    required property bool fastMode
    property real arrivalProgress: 1
    signal selectTarget(int target)
    signal editCustom(string value)
    signal editSimulation(string value)
    signal startRequested(int count)
    signal startBookmarksRequested
    signal changeFastMode(bool enabled)
    signal historyRequested
    signal settingsRequested

    function focusFirst() {
        if (page.toolbox.busy && page.toolbox.run.mode === "equipment")
            return
        if (page.toolbox.busy)
            runPanel.focusFirst()
        else
            setup.focusFirst()
    }

    spacing: 14
    RowLayout {
        Layout.fillWidth: true
        PageHeading {
            theme: page.theme
            title: page.toolbox.busy && page.toolbox.run.mode !== "equipment" ? "正在刷取" : "秘密商店"
            summary: page.toolbox.busy && page.toolbox.run.mode === "equipment" ? "装备获取完成后可以开始刷取。" : ""
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            visible: !page.toolbox.busy; theme: page.theme; text: "刷取历史"; appearance: "link"
            endGlyph: "arrow"; onClicked: page.historyRequested()
        }
    }

    BookmarkSetup {
        id: setup
        arrivalProgress: page.arrivalProgress
        theme: page.theme
        toolbox: page.toolbox
        target: page.target
        customText: page.customText
        fastMode: page.fastMode
        visible: !page.toolbox.busy
        Layout.fillWidth: true
        onSelectTarget: target => page.selectTarget(target)
        onEditCustom: value => page.editCustom(value)
        onConfirmStart: page.startBookmarksRequested()
        onChangeFastMode: enabled => page.changeFastMode(enabled)
        onSettingsRequested: page.settingsRequested()
    }

    Rectangle {
        visible: !page.toolbox.busy
        Layout.fillWidth: true
        implicitHeight: simulatorContent.implicitHeight + 32
        radius: 14
        color: page.theme.surface
        border.color: page.theme.line

        RowLayout {
            id: simulatorContent
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                UiText {
                    theme: page.theme
                    text: "模拟刷取"
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                UiText {
                    theme: page.theme
                    text: "在工具箱内模拟，不消耗游戏资源。"
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
            TextField {
                id: simulationCount
                objectName: "simulationRefreshCount"
                readonly property int count: page.toolbox.parseRefreshCount(text)
                Layout.preferredWidth: 103
                implicitHeight: 42
                leftPadding: 10
                rightPadding: 10
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 14
                color: page.theme.ink
                placeholderTextColor: page.theme.muted
                placeholderText: "模拟次数"
                Accessible.name: "模拟刷新次数"
                inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhNoPredictiveText
                text: page.simulationText
                onTextEdited: page.editSimulation(text)
                background: Rectangle {
                    radius: 11
                    color: page.theme.canvas
                    border.width: simulationCount.activeFocus ? 2 : 1
                    border.color: simulationCount.count <= 0 ? page.theme.danger
                        : simulationCount.activeFocus ? page.theme.accent : page.theme.line
                }
            }
            ActionButton {
                objectName: "startRunButton"
                theme: page.theme
                glyph: "play"
                text: "开始模拟"
                enabled: simulationCount.count > 0
                onClicked: page.startRequested(simulationCount.count)
            }
        }
    }

    ShopRunPanel {
        id: runPanel
        visible: page.toolbox.busy && page.toolbox.run.mode !== "equipment"
        theme: page.theme
        toolbox: page.toolbox
        Layout.fillWidth: true
        onHistoryRequested: page.historyRequested()
    }
}
