import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    required property int target
    required property string customText
    required property bool fastMode
    signal selectTarget(int target)
    signal editCustom(string value)
    signal startRequested
    signal startBookmarksRequested
    signal changeFastMode(bool enabled)
    signal historyRequested

    function focusFirst() {
        if (page.toolbox.busy && page.toolbox.run.mode === "equipment")
            return
        const button = page.toolbox.busy ? historyButton : presets.itemAt(0)
        if (button)
            button.forceActiveFocus(Qt.TabFocusReason)
    }

    spacing: 20
    PageHeading {
        theme: page.theme
        title: "秘密商店"
        summary: page.toolbox.busy
            ? (page.toolbox.run.mode === "equipment" ? "装备获取完成后可以开始刷取。"
                : page.toolbox.run.mode === "real" ? "查看本次已确认的产出和消耗。" : "查看本次模拟任务的产出。")
            : "选择刷取次数并确认预计消耗。"
        Layout.fillWidth: true
    }

    Rectangle {
        visible: !page.toolbox.busy
        Layout.fillWidth: true
        implicitHeight: setup.implicitHeight + 38
        radius: 14
        color: page.theme.surface
        border.color: page.theme.line

        ColumnLayout {
            id: setup
            anchors.fill: parent
            anchors.margins: 19
            spacing: 16

            GridLayout {
                Layout.fillWidth: true
                columns: width >= 525 ? 2 : 1
                columnSpacing: 20
                rowSpacing: 16
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 9
                    UiText {
                        theme: page.theme
                        text: "计划刷新次数"
                        font.weight: Font.DemiBold
                    }
                    RowLayout {
                        spacing: 7
                        Repeater {
                            id: presets
                            model: page.toolbox.refreshOptions
                            delegate: ActionButton {
                                required property var modelData
                                objectName: "refreshOption" + modelData
                                theme: page.theme
                                text: modelData + " 次"
                                selected: page.customText.length === 0 && modelData === page.target
                                Accessible.checkable: true
                                onClicked: page.selectTarget(modelData)
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 7
                        TextField {
                            id: customCount
                            objectName: "customRefreshCount"
                            Layout.preferredWidth: 146
                            implicitHeight: 42
                            leftPadding: 11
                            rightPadding: 11
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 14
                            color: page.theme.ink
                            selectionColor: page.theme.accent
                            selectedTextColor: page.theme.accentInk
                            placeholderTextColor: page.theme.muted
                            placeholderText: "自选次数"
                            Accessible.name: "自选刷新次数"
                            inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhNoPredictiveText
                            text: page.customText
                            onTextEdited: page.editCustom(text)
                            background: Rectangle {
                                radius: 8
                                color: page.theme.canvas
                                border.width: customCount.activeFocus ? 2 : 1
                                border.color: page.target <= 0 ? page.theme.danger
                                    : customCount.activeFocus ? page.theme.accent : page.theme.line
                            }
                        }
                        UiText {
                            theme: page.theme
                            text: "次"
                            color: theme.muted
                        }
                    }
                    UiText {
                        objectName: "customRefreshError"
                        theme: page.theme
                        text: "请输入有效的正整数，或选择上方预设。"
                        color: theme.danger
                        visible: page.target <= 0
                        font.pixelSize: 13
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    RowLayout {
                        spacing: 5
                        Icon { name: "diamond"; color: page.theme.accent }
                        UiText { theme: page.theme; text: "预计天空石" }
                    }
                    UiText {
                        objectName: "estimatedSkystones"
                        theme: page.theme
                        text: page.target > 0
                            ? Number(page.toolbox.estimatedSkystones(page.target)).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                            : "—"
                        font.family: "Segoe UI"
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                    }
                    UiText {
                        theme: page.theme
                        text: "实际购买另需金币"
                        color: theme.muted
                        font.pixelSize: 12
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: page.theme.line
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ActionButton {
                    objectName: "startRunButton"
                    theme: page.theme
                    appearance: "primary"
                    glyph: "play"
                    text: "开始模拟刷取"
                    enabled: page.target > 0
                    onClicked: page.startRequested()
                }
                UiText {
                    theme: page.theme
                    text: "演示不消耗游戏资源"
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }
    }

    BookmarkSetup {
        theme: page.theme
        toolbox: page.toolbox
        target: page.target
        fastMode: page.fastMode
        visible: !page.toolbox.busy
        Layout.fillWidth: true
        onConfirmStart: page.startBookmarksRequested()
        onChangeFastMode: enabled => page.changeFastMode(enabled)
    }

    ColumnLayout {
        visible: page.toolbox.busy && page.toolbox.run.mode !== "equipment"
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            UiText {
                theme: page.theme
                text: "本次产出"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            ActionButton {
                id: historyButton
                objectName: "runHistoryButton"
                theme: page.theme
                appearance: "link"
                text: "查看刷取历史"
                endGlyph: "arrow"
                onClicked: page.historyRequested()
            }
        }
        Metrics {
            theme: page.theme
            stats: page.toolbox.run.mode === "equipment"
                ? ({ refreshes: 0, bookmarks: 0, medals: 0, skystones: 0 }) : page.toolbox.run
            Layout.fillWidth: true
        }
    }
}
