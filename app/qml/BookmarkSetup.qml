import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: panel
    objectName: "bookmarkSetupCard"
    required property Theme theme
    required property var toolbox
    required property int target
    required property string customText
    required property bool fastMode
    property real arrivalProgress: 1
    readonly property real reveal: 1 - Math.pow(1 - Math.max(0, (arrivalProgress - .18) / .82), 3)
    readonly property var devices: panel.toolbox.deviceInfo
    readonly property var estimate: panel.toolbox.bookmarkEstimate(panel.target)
    readonly property bool sideBySide: width >= 845
    readonly property bool mumuConfigured: devices.ready === true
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

    implicitHeight: body.implicitHeight
    Theme { id: ticketTheme; dark: true; animations: panel.theme.animations; effectsMode: panel.theme.effectsMode }
    ColumnLayout {
        id: body
        width: parent.width
        spacing: 12
        Rectangle {
            id: ticket
            objectName: "bookmarkPlanAndEstimate"
            Layout.fillWidth: true
            implicitHeight: panel.sideBySide ? 210 : 376
            radius: 22
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: panel.theme.dark ? "#30234f" : "#493283" }
                GradientStop { position: 1; color: panel.theme.dark ? "#594497" : "#7351c9" }
            }
            AccentGlow {
                anchors.fill: parent; theme: ticketTheme; tone: "#ffc98c"
                strength: 1; lightX: .86; lightY: .2; cornerRadius: 22
            }
            readonly property int split: Math.round(width * .423)
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: 20; height: 20; radius: 10; color: panel.theme.canvas
                    x: (panel.sideBySide ? ticket.split : index * ticket.width) - 10
                    y: (panel.sideBySide ? index * ticket.height : 204) - 10
                }
            }
            Repeater {
                model: panel.sideBySide ? 19 : 50
                Rectangle {
                    required property int index
                    x: panel.sideBySide ? ticket.split : 20 + index*(ticket.width-40)/50
                    y: panel.sideBySide ? 20 + index * 9 : 204
                    width: panel.sideBySide ? 1 : 6; height: panel.sideBySide ? 4 : 1
                    color: "#66ffffff"
                }
            }
            Item {
                x: panel.sideBySide && ticket.split < 390 ? 13 : 22; y: 23; width: panel.sideBySide ? ticket.split - 44 : ticket.width - 44
                UiText { theme: ticketTheme; text: "本次计划"; font.bold: true; font.pixelSize: 16 }
                Row {
                    y: 22; spacing: 9
                    UiText {
                        theme: ticketTheme; text: panel.target || "—"; color: "white"
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20; width:Math.min(implicitWidth,ticket.split-54)
                        font.pixelSize: 56; font.bold: true
                    }
                    UiText { y: 38; theme: ticketTheme; text: "刷"; font.pixelSize: 18 }
                }
                Row {
                    objectName: "bookmarkRefreshOptions"
                    y: 119
                    spacing: 8
                    Repeater {
                        id: presets
                        model: panel.toolbox.refreshOptions
                        delegate: ActionButton {
                            required property var modelData
                            objectName: "refreshOption" + modelData
                            width: 76
                            theme: selected ? panel.theme : ticketTheme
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
            }
            Item {
                x: panel.sideBySide ? ticket.split + 26 : 24
                y: panel.sideBySide ? 23 : 218
                width: ticket.width - x - 24
                UiText { theme: ticketTheme; text: "预计获得"; font.bold: true; font.pixelSize: 16 }
                Repeater {
                    model: 2
                    Item {
                        required property int index
                        x: index * parent.width / 2; y: 37
                        width: parent.width / 2
                        CurrencyIcon {
                            name: index ? "medal" : "bookmark"; size: 50; y: 8
                            rotation: -9
                            scale: 1 + .2 * (1 - panel.reveal)
                            transform: Translate { y: 22 * (1 - panel.reveal) }
                        }
                        UiText {
                            x: 58; theme: ticketTheme; text: index ? "神秘奖牌" : "誓约书签"
                        }
                        UiText {
                            objectName: index ? "estimate_medals" : "estimate_bookmarks"
                            x: 58; y: 22; width: parent.width - 60; theme: ticketTheme; color: "white"
                            text: (panel.target ? (index ? panel.estimate.medals : panel.estimate.bookmarks) : "—") + " 抽"
                            font.bold: true; font.pixelSize: 28; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12
                        }
                    }
                }
                Rectangle { y: 111; width: parent.width; height: 1; color: "#40ffffff" }
                ShopCosts { y: 125; width: parent.width; theme: ticketTheme; stats: panel.estimate; forecast: true }
            }
        }
        UiText {
            objectName: "customRefreshError"
            theme: panel.theme; text: "请输入有效的正整数，或选择上方预设。"
            color: theme.danger; visible: panel.target <= 0
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: options.implicitHeight + 32
            opacity: panel.reveal
            transform: Translate { y: 12 * (1 - panel.reveal) }
            color: panel.theme.surface; border.color: panel.theme.line; radius: 18
            ColumnLayout {
                id: options; x: 18; y: 16; width: parent.width - 36; spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ActionButton {
                        objectName: "bookmarkSettingsButton"
                        theme: panel.theme; appearance: "link"; glyph: "monitor"; endGlyph: "arrow"
                        text: panel.devices.selected < 0 ? "设备设置" : "MuMu · 实例 " + panel.devices.selected
                        onClicked: panel.settingsRequested()
                    }
                    Switch {
                        objectName: "fastBookmarkSwitch"
                        checked: panel.fastMode
                        text: "快速刷取（推荐）"
                        palette.windowText: panel.theme.ink
                        palette.dark: panel.theme.accent
                        onToggled: panel.changeFastMode(checked)
                    }
                    Item { Layout.fillWidth: true }
                    ActionButton {
                        objectName: "openBookmarkConfirmation"
                        theme: panel.theme
                        text: "确认刷取"
                        appearance: "primary"
                        endGlyph: "arrow"
                        enabled: !panel.devices.checking && panel.mumuConfigured && panel.target > 0
                        onClicked: confirmation.open()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    UiText {
                        theme: panel.theme
                        objectName: "bookmarkGameRequirements"
                        text: panel.needsConfiguration ? "MuMu 未配置完成" :
                            "国服《第七史诗》· 1280 × 720 · 240 DPI · 咖啡馆大厅，请确认 MuMu 和游戏都已更新。"
                        color: panel.needsConfiguration ? theme.logWarning : theme.muted
                        font.pixelSize: 13; wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                    ActionButton {
                        objectName: "bookmarkSetupRequiredButton"
                        visible: panel.needsConfiguration; theme: panel.theme; appearance: "link"
                        implicitHeight: 26; text: "前往设置"; onClicked: panel.settingsRequested()
                    }
                }
            }
        }
        UiText {
            theme: panel.theme; color: theme.muted; font.pixelSize: 13
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: (panel.fastMode && panel.target > 0 ? "预计约 " + Math.ceil(panel.target * 3 / 60) + " 分钟  ·  " : "")
                + "收益按书签 4% 和奖牌 1% 估算，实际掉落随机。"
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
                enabled: !panel.devices.checking && panel.mumuConfigured && panel.target > 0
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
