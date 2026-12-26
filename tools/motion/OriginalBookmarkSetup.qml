import "../../app/qml"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    objectName: "bookmarkSetupCard"
    required property Theme theme
    required property var toolbox
    required property int target
    required property string customText
    required property bool fastMode
    readonly property var devices: panel.toolbox.deviceInfo
    readonly property var estimate: panel.toolbox.bookmarkEstimate(panel.target)
    readonly property bool sideBySide: width >= 760
    readonly property bool mumuConfigured: devices.directory.length > 0 && devices.selected >= 0
    readonly property bool needsConfiguration: !devices.checking && !mumuConfigured
    signal selectTarget(int target)
    signal editCustom(string value)
    signal confirmStart
    signal changeFastMode(bool enabled)
    signal settingsRequested

    function focusFirst() {
        const first = presets.itemAt(0)
        if (first)
            first.forceActiveFocus(Qt.TabFocusReason)
    }

    implicitHeight: content.implicitHeight + 44
    color: panel.theme.surface
    border.color: panel.theme.line
    radius: 14

    ColumnLayout {
        id: content
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 22
        spacing: 18

        RowLayout {
            Layout.fillWidth: true
            UiText {
                theme: panel.theme
                text: "MuMu 刷取"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                Accessible.role: Accessible.Heading
            }
            UiText {
                theme: panel.theme
                text: panel.devices.selectedLabel || "尚未设置实例"
                color: theme.muted
                elide: Text.ElideRight
            }
            ActionButton {
                objectName: "bookmarkSettingsButton"
                theme: panel.theme
                text: "设备设置"
                appearance: "link"
                endGlyph: "arrow"
                onClicked: panel.settingsRequested()
            }
        }
        UiText {
            theme: panel.theme
            objectName: "bookmarkGameRequirements"
            text: "国服《第七史诗》· 1280 × 720 · 240 DPI · 咖啡馆大厅。开始前请确认 MuMu 和游戏都已更新。"
            color: theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
        }
        GridLayout {
            objectName: "bookmarkPlanAndEstimate"
            Layout.fillWidth: true
            Layout.topMargin: 4
            columns: panel.sideBySide ? 2 : 1
            columnSpacing: 30
            rowSpacing: 22
            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.preferredWidth: 355
                Layout.minimumWidth: panel.sideBySide ? 330 : 0
                spacing: 12
                UiText {
                    theme: panel.theme
                    text: "计划刷新次数"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
                Flow {
                    objectName: "bookmarkRefreshOptions"
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        id: presets
                        model: panel.toolbox.refreshOptions
                        delegate: ActionButton {
                            required property var modelData
                            objectName: "refreshOption" + modelData
                            theme: panel.theme
                            text: modelData + " 次"
                            selected: panel.customText.length === 0 && modelData === panel.target
                            Accessible.checkable: true
                            onClicked: panel.selectTarget(modelData)
                        }
                    }
                    TextField {
                        id: customCount
                        objectName: "customRefreshCount"
                        width: 105
                        implicitHeight: 42
                        leftPadding: 11
                        rightPadding: 11
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 14
                        color: panel.theme.ink
                        selectionColor: panel.theme.accent
                        selectedTextColor: panel.theme.accentInk
                        placeholderTextColor: panel.theme.muted
                        placeholderText: "自选次数"
                        Accessible.name: "自选刷新次数"
                        inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhNoPredictiveText
                        text: panel.customText
                        onTextEdited: panel.editCustom(text)
                        background: Rectangle {
                            radius: 8
                            color: panel.theme.canvas
                            border.width: customCount.activeFocus ? 2 : 1
                            border.color: panel.target <= 0 ? panel.theme.danger
                                : customCount.activeFocus ? panel.theme.accent : panel.theme.line
                        }
                    }
                }
                UiText {
                    objectName: "customRefreshError"
                    theme: panel.theme
                    text: "请输入有效的正整数，或选择上方预设。"
                    color: theme.danger
                    visible: panel.target <= 0
                    font.pixelSize: 13
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 470
                spacing: 12
                UiText {
                    theme: panel.theme
                    text: "预计获得"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    uniformCellWidths: true
                    DrawMetric {
                        objectName: "estimate_bookmarks"
                        theme: panel.theme
                        currency: "bookmark"
                        label: "誓约书签"
                        amount: panel.estimate.bookmarks
                        iconSize: 39
                        numberSize: 34
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                    DrawMetric {
                        objectName: "estimate_medals"
                        theme: panel.theme
                        currency: "medal"
                        label: "神秘奖牌"
                        amount: panel.estimate.medals
                        iconSize: 39
                        numberSize: 34
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                }
                ShopCosts {
                    theme: panel.theme
                    stats: panel.estimate
                    forecast: true
                    Layout.fillWidth: true
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: panel.theme.line
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 9
            Switch {
                objectName: "fastBookmarkSwitch"
                checked: panel.fastMode
                text: "快速刷取（推荐）"
                palette.windowText: panel.theme.ink
                palette.dark: panel.theme.accent
                onToggled: panel.changeFastMode(checked)
            }
            Item { Layout.fillWidth: true; visible: !panel.needsConfiguration }
            ActionButton {
                objectName: "openBookmarkConfirmation"
                theme: panel.theme
                text: "确认刷取"
                appearance: "primary"
                endGlyph: "arrow"
                enabled: !panel.devices.checking && panel.mumuConfigured && panel.target > 0
                onClicked: confirmation.open()
            }
            UiText {
                theme: panel.theme
                visible: panel.needsConfiguration
                text: "MuMu 未配置完成"
                color: theme.logWarning
                font.pixelSize: 13
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ActionButton {
                objectName: "bookmarkSetupRequiredButton"
                theme: panel.theme
                appearance: "link"
                visible: panel.needsConfiguration
                text: "前往设置"
                onClicked: panel.settingsRequested()
            }
        }
    }

    ConfirmationDialog {
        id: confirmation
        objectName: "bookmarkConfirmation"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 460
        title: "确认刷取"
        palette.window: panel.theme.surface
        palette.windowText: panel.theme.ink

        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: panel.confirmStart()

        body: [
            UiText {
                theme: confirmation.dialogTheme
                text: "MuMu 实例 " + panel.devices.selected + " · " + panel.target + " 次"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            },
            UiText {
                theme: confirmation.dialogTheme
                text: "天空石上限 " + Number(panel.estimate.skystones || 0).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                      + "，预计金币 " + Number(panel.estimate.gold || 0).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                      + "。实际购买消耗随产出变化。助手会按需启动模拟器和游戏，并在恢复时尝试重启游戏。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: confirmation.dialogTheme
                text: panel.fastMode ? "模式：快速刷取（推荐）" : "模式：普通兼容"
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
                theme: confirmation.dialogTheme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: confirmation.reject()
            }
            ActionButton {
                objectName: "confirmBookmarkButton"
                theme: confirmation.dialogTheme
                text: "开始刷取"
                appearance: "primary"
                enabled: !panel.devices.checking && panel.devices.selected >= 0 && panel.target > 0
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
