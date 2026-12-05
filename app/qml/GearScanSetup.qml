import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    objectName: "gearAcquisitionCard"
    required property Theme theme
    required property var toolbox
    signal settingsRequested
    readonly property var settings: toolbox.gearSettings
    readonly property var result: toolbox.gearScan
    readonly property var devices: toolbox.deviceInfo
    readonly property var environment: toolbox.fribbelsEnvironment
    readonly property bool configured: environment.ready && devices.directory.length > 0 && devices.selected >= 0
    readonly property bool needsConfiguration: !devices.checking && !environment.checking
                                  && !toolbox.fribbelsInstallers.state.active && !configured
    readonly property bool ready: !toolbox.busy && !devices.checking
                                  && !toolbox.fribbelsInstallers.state.active
                                  && configured
    implicitHeight: content.implicitHeight + 36
    color: theme.surface
    border.color: theme.line
    radius: 14

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 18
        spacing: 10

        UiText {
            theme: panel.theme
            text: "自动获取装备"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
        }
        UiText {
            theme: panel.theme
            text: "使用已安装且能扫描的 Fribbels，从选定的 MuMu 实例导出装备。"
            color: theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UiText {
                theme: panel.theme
                text: (panel.devices.selectedLabel || "未选择 MuMu 实例") + " · "
                      + (panel.environment.checking ? "正在复检装备环境"
                          : panel.environment.restartRequired ? "请重启 Windows 后复检"
                          : panel.environment.ready ? "装备环境就绪"
                          : "请在设置中完成 Fribbels、Java、Python 和 Npcap 配置")
                color: theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ActionButton {
                objectName: "gearSettingsButton"
                theme: panel.theme
                text: "设备设置"
                appearance: "link"
                endGlyph: "arrow"
                onClicked: panel.settingsRequested()
            }
        }
        UiText {
            theme: panel.theme
            text: panel.settings.error
            visible: text.length > 0
            color: theme.danger
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Accessible.role: Accessible.AlertMessage
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 9

            ActionButton {
                objectName: "openGearScanConfirmation"
                theme: panel.theme
                text: "确认获取装备"
                appearance: "primary"
                endGlyph: "arrow"
                enabled: panel.ready
                onClicked: confirmation.open()
            }
            UiText {
                theme: panel.theme
                visible: panel.needsConfiguration
                text: panel.environment.restartRequired ? "等待 Windows 重启后复检" : "装备环境未配置完成"
                color: theme.logWarning
                font.pixelSize: 13
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ActionButton {
                objectName: "gearSetupRequiredButton"
                theme: panel.theme
                appearance: "link"
                visible: panel.needsConfiguration
                text: "前往设置"
                onClicked: panel.settingsRequested()
            }
            Item { visible: !panel.needsConfiguration; Layout.fillWidth: true }
        }
        UiText {
            objectName: "gearScanDetail"
            theme: panel.theme
            text: panel.result.detail.length > 0
                ? panel.result.status + " · " + panel.result.detail : panel.result.status
            visible: text.length > 0
            color: panel.result.outcome === "failed" ? theme.danger : theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        UiText {
            objectName: "gearResumeHint"
            theme: panel.theme
            text: "本次装备还没保存。可直接点「继续导出」，工具箱会在需要时将 Fribbels 切到前台。切换后请让完成弹窗保持可见。"
            visible: panel.result.canResume
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        ActionButton {
            objectName: "resumeGearExportButton"
            theme: panel.theme
            text: "继续导出"
            visible: panel.result.canResume
            appearance: "primary"
            endGlyph: "arrow"
            onClicked: panel.toolbox.resumeGearExport()
        }
        UiText {
            theme: panel.theme
            text: panel.result.logPath
            visible: text.length > 0 && (panel.result.outcome === "failed" || panel.result.outcome === "pending")
            color: theme.muted
            font.pixelSize: 12
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }
    }

    ConfirmationDialog {
        id: confirmation
        objectName: "gearScanConfirmation"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 490
        title: "确认自动获取装备"
        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: panel.toolbox.startGearScan()

        body: [
            UiText {
                theme: panel.theme
                text: "获取装备约需 1–2 分钟。工具箱会在 MuMu 实例 " + panel.toolbox.deviceInfo.selected
                      + " 中重启第七史诗，打开全部装备并保存 gear.txt。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "工具箱会按需将 MuMu 和 Fribbels 切到前台。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                objectName: "gearScanHandsOffNotice"
                theme: panel.theme
                text: "运行期间请尽量不要操作电脑，避免切换、遮挡或最小化窗口。"
                color: theme.danger
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "Fribbels 会把采集数据发给自己的服务器解析。扫描开始后取消，已采集的数据仍可能发送。"
                color: theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            ActionButton {
                id: cancel
                objectName: "cancelGearScanButton"
                theme: panel.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: confirmation.reject()
            }
            ActionButton {
                objectName: "confirmGearScanButton"
                theme: panel.theme
                text: "开始获取"
                appearance: "primary"
                enabled: panel.ready
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
